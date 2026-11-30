//
//  Dxmt.swift
//  XIV on Mac
//
//  Created by Marc-Aurel Zent on 16.09.26.
//

import CryptoKit
import Darwin
import Foundation

enum Dxmt {
    private static let builtinSignature = Data("Wine builtin DLL".utf8)

    // Git blob IDs of the DLLs shipped under XIV on Mac/dxmt before
    // 4ad3168 switched to Wine builtins. Leave other native DLLs alone.
    private static let legacyDXMTBlobs: [String: Set<String>] = [
        "d3d11.dll": [
            "df0ae245bdfb7df4d8ba6f928c79af2df558be25",
            "3ed82cb065a2f28230f6df8ae69ec67301d7ce1f",
            "049b8a08945d0ef351bc8979275c5c1b1d1f9d53",
            "8b1e7d9739605fde5209adc19ebb7eeeed571408",
            "5e5e1b67194944b8c73b77b645515bb5c1ef6a62",
            "de1f379685e9fe2e4add2452dd3707144db53aab",
            "33e11a07d567c7752de3cbe2d1565cbefb35a0b4",
            "3ab88d1c16f9c8baf23c0aa68232c43e4e742e84",
            "245c74f442adb106fb9efa3026ee5fbe5d329299",
            "fac26a344f29cbaba3786708bce19e2ea0eb2ff9",
            "9a5add2a181c647cecff909c2ab2d28e377190a6",
            "71ca2bea9006fc5268f3fb83405e104f02681b0c",
            "be0353a0444827aca0ad14d290c75f2087aa32a5",
            "707ee670fb63d06367c061b16f272b891eba63a8",
            "81f6f9e6ea01f2c9d50070cbf943de603e63a56f",
        ],
        "dxgi.dll": [
            "6e97b9ce8c06c0e70bc9e84596b7c3b338799d35",
            "73c81537af1470371ebba6a4fe92b935b269157e",
            "c2b1453a8e26117e6afbd7a703f3c5fa6fcc2910",
            "842a46c34273076a7bb2b6c6dba4193e89bdb51d",
            "f82e390b155dabce8203cae61cde8e205d2a5cc7",
            "42dbd3fc9a35bc8043f7ebac1627a46607e1e885",
            "f021a4f1f9a5141c5b80b5386d574ec63013c426",
            "b2091c46e07889e09df7ea7f62c681daa78000e8",
            "68b1c09ce6f87445076830f6c9a5cb2115741b19",
            "14d466e4f6ea987e23778cc60d83b915d76cd26a",
            "f4b1e39ba16b0308e4fc9ed76b7da3a5e694c44b",
            "c510b3d3b7d106af4c183a78c7ebf248ca8b51bc",
            "7043e7b490254554a449b4de9165e110c4528487",
            "834b9167a1eb51d066b5a7a4dc2d700a7d18ec48",
        ],
    ]

    static func migrateLegacyDLLs() throws {
        let fm = FileManager.default
        let system32 = Wine.prefix.appendingPathComponent("drive_c/windows/system32")
        guard fm.fileExists(atPath: system32.path) else { return }

        // Both launch paths can reach this concurrently. Lock the directory
        // so another launcher using this prefix cannot interleave a repair.
        let descriptor = open(system32.path, O_RDONLY)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }

        var files: [(name: String, original: Data?)] = []
        var customDLL: String?
        for name in ["d3d11.dll", "dxgi.dll"] {
            let url = system32.appendingPathComponent(name)
            do {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true else {
                    customDLL = name
                    continue
                }
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                if isWineBuiltin(data) {
                    continue
                }
                if legacyDXMTBlobs[name]?.contains(gitBlobID(data)) == true {
                    files.append((name, data))
                } else {
                    customDLL = name
                }
            } catch let error as CocoaError
                where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile
            {
                files.append((name, nil))
            }
        }

        guard files.contains(where: { $0.original != nil }) else { return }
        if let customDLL {
            Log.warning("[DXMT] Preserving the system32 DLLs because \(customDLL) is unrecognized.")
            return
        }
        guard !Wine.running(processName: "ffxiv_dx11.exe") else {
            throw NSError(domain: "DXMT", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(
                    localized: "Quit Final Fantasy XIV before updating its graphics libraries.")
            ])
        }

        let bundled = Wine.wineDllURL.appendingPathComponent("x86_64-windows")
        let replacements = try files.map { file in
            let url = bundled.appendingPathComponent(file.name)
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard isWineBuiltin(data) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
            }
            return data
        }

        let backup = Util.applicationSupport.appendingPathComponent(
            "backups/legacy-dxmt-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: backup, withIntermediateDirectories: true)
        for (name, original) in files {
            try original?.write(to: backup.appendingPathComponent(name), options: .atomic)
        }

        var written = 0
        do {
            for (file, replacement) in zip(files, replacements) {
                try replacement.write(to: system32.appendingPathComponent(file.name), options: .atomic)
                written += 1
            }
        } catch {
            for (name, original) in files.prefix(written).reversed() {
                let url = system32.appendingPathComponent(name)
                do {
                    if let original {
                        try original.write(to: url, options: .atomic)
                    } else {
                        try fm.removeItem(at: url)
                    }
                } catch {
                    Log.error(
                        "[DXMT] Could not roll back \(name). Backups are at \(backup.path). \(error)")
                }
            }
            throw error
        }
        Log.information("[DXMT] Updated legacy graphics DLLs. Backups are at \(backup.path).")
    }

    private static func isWineBuiltin(_ data: Data) -> Bool {
        let signatureRange = 0x40..<(0x40 + builtinSignature.count)
        return data.count >= signatureRange.upperBound && data.starts(with: [0x4d, 0x5a])
            && data[signatureRange].elementsEqual(builtinSignature)
    }

    private static func gitBlobID(_ data: Data) -> String {
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(data.count)\0".utf8))
        hash.update(data: data)
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }


    static func resetCache() throws {
        let cacheURL = try shaderCacheURL()
        let fm = FileManager.default
        guard fm.fileExists(atPath: cacheURL.path) else {
            return
        }
        try fm.removeItem(at: cacheURL)
    }

    private static func shaderCacheURL() throws -> URL {
        try darwinUserCacheDirectory()
            .appendingPathComponent("dxmt", isDirectory: true)
            .appendingPathComponent("ffxiv_dx11.exe", isDirectory: true)
    }

    private static func darwinUserCacheDirectory() throws -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count)
        guard length > 0 else {
            throw POSIXError(.ENOENT)
        }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
    }
}
