//
//  Benchmark.swift
//  XIV on Mac
//
//  Created by Marc-Aurel Zent on 18.02.23.
//

import Cocoa
import SwiftUI

public enum BenchmarkMode {
    case benchmark
    case characterCreator
}

public enum BenchmarkType: UInt8 {
    case hd = 0
    case wqhd = 1
    case custom = 2
}

// Some options/features have only been tested against
// specific benchmarks.
public enum BenchmarkVersion: CaseIterable {
    case unknown
    case endwalker
    case dawntrail
    case evercold

    // The launcher executable in the root of the benchmark folder
    var launcherExecutable: String? {
        switch self {
        case .unknown: return nil
        case .endwalker: return "ffxiv-endwalker-bench.exe"
        case .dawntrail: return "ffxiv-dawntrail-bench.exe"
        case .evercold: return "ffxiv-evercold-bench.exe"
        }
    }

    // Whether the benchmark lets you pick a saved character appearance and a costume.
    var supportsCasting: Bool {
        return self == .dawntrail || self == .evercold
    }

    // The INI file the game executable reads its settings from and writes its results to.
    // The game looks for the launcher (e.g. ../ffxiv-evercold-bench.exe) next to its own folder and uses
    // ffxivbenchmarklauncher.ini beside it. If the launcher isn't found (say, because it was renamed),
    // the game silently falls back to a fresh INI in its own game/ folder and ignores ours.
    func gameINIFile(in folder: URL) -> URL {
        return folder.appendingPathComponent(
            "ffxivbenchmarklauncher.ini", isDirectory: false)
    }
}

public enum BenchmarkCostumes: UInt8, Equatable, CaseIterable {
    case jobGear = 0  // In Dawntrail, lvl 100 Viper
    case racialGear = 1
    case dreadwyrm = 2
    case ironworks = 3
    case alexandrian = 4
    case fallingDragon = 5
    case stormElite = 6
    case serpentElite = 7
    case flameElite = 8
    case genji = 9
    case omega = 10
    case hellhound = 11
    case dwarven = 12
    case edenmorn = 13
    case anabaseios = 14
    case legacy = 15
    case wildRose = 16
    case moonward = 17
    case strife = 18
    case leonheart = 19
    case tantalus = 20
    case highSummoner = 21
    case lightning = 22
    case sharlayanProdigy = 23
    case lucianPrince = 24
    case metian = 25
    case swine = 26

    var localizedName: LocalizedStringKey {
        LocalizedStringKey(String(format: "BENCHMARK_COSTUME_%d", rawValue))
    }
}

struct BenchmarkOptions {
    var mode: BenchmarkMode = .benchmark
    var type: BenchmarkType = .hd
    var appearanceData: URL? = nil  // A URL to a character appears .dat file, if any. Implies it needs to be copied in!
    var appearanceSlot: Int? = nil
    var costume: BenchmarkCostumes = .jobGear
}

enum Benchmark {
    public static var benchmarkFolderPref: String = "benchmarkFolder"

    // MOST but not all of these arguments are only honored at the command line, and ignored in the INI file.
    // Note that SYS.ScreenMode is required but omitted here; we dynamically fill that in before use below.
    // SYS.Language and SYS.Region are also omitted. They use XoM's settings.
    private static let args: [String] = [
        "SYS.Fps=0",
        "SYS.WaterWet_DX11=1",
        "SYS.OcclusionCulling_DX11=0",
        "SYS.LodType_DX11=0",
        "SYS.ReflectionType_DX11=3",
        "SYS.AntiAliasing_DX11=1",
        "SYS.TranslucentQuality_DX11=1",
        "SYS.GrassQuality_DX11=3",
        "SYS.ShadowLOD_DX11=0",
        "SYS.ShadowVisibilityTypeSelf_DX11=1",
        "SYS.ShadowVisibilityTypeOther_DX11=1",
        "SYS.ShadowTextureSizeType_DX11=2",
        "SYS.ShadowCascadeCountType_DX11=2",
        "SYS.ShadowSoftShadowType_DX11=1",
        "SYS.PhysicsTypeSelf_DX11=2",
        "SYS.PhysicsTypeOther_DX11=2",
        "SYS.TextureFilterQuality_DX11=2",
        "SYS.TextureAnisotropicQuality_DX11=2",
        "SYS.Vignetting_DX11=1",
        "SYS.RadialBlur_DX11=1",
        "SYS.SSAO_DX11=2",
        "SYS.Glare_DX11=2",
        "SYS.DepthOfField_DX11=1",
        "SYS.ParallaxOcclusion_DX11=1",
        "SYS.Tessellation_DX11=0",
        "SYS.GlareRepresentation_DX11=1",
        "SYS.DistortionWater_DX11=2",
    ]
    static let seDemoLocationURL = Util.userHome.appendingPathComponent(
        "/Documents/My Games/FINAL FANTASY XIV - A Realm Reborn (Benchmark)/",
        isDirectory: true)

    public static func findAvailableDemoCharacters() -> [CharacterDataSlot] {
        return findAvailableCharacters(
            location: seDemoLocationURL, pattern: "FFXIV_CHARA_BENCH")
    }

    public static func findAvailableRetailCharacters() -> [CharacterDataSlot] {
        return findAvailableCharacters(
            location: Settings.gameConfigPath, pattern: "FFXIV_CHARA_")
    }

    public static func findAvailableDiscordTeamCharacters()
        -> [CharacterDataSlot]
    {
        return findAvailableCharacters(
            location: Bundle.main.resourceURL!, pattern: "DISCORD_TEAM_")
    }

    // Looks for character appearances exported from the game and return the path to any we find
    public static func findAvailableCharacters(location: URL, pattern: String)
        -> [CharacterDataSlot]
    {
        var ReturnMe: [CharacterDataSlot] = [CharacterDataSlot]()

        let enumerator = FileManager.default.enumerator(
            at: location,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants],
            errorHandler: { (url, error) -> Bool in
                Log.error(
                    "Bench: directoryEnumerator error at \(url): \(error)")
                return true
            })!
        for case let oneFileURL as URL in enumerator {
            if oneFileURL.pathExtension == "dat"
                && oneFileURL.lastPathComponent.starts(with: pattern)
            {
                // Found what looks like a character appearance data file!
                // The slot number is just the end part of the filename
                if let slot: Int = Int(
                    oneFileURL.lastPathComponent.components(
                        separatedBy: CharacterSet.decimalDigits.inverted
                    ).joined())
                {
                    ReturnMe.append(
                        CharacterDataSlot(id: slot, dataURL: oneFileURL))
                }
            }
        }

        return ReturnMe
    }

    public static func copy(
        character: CharacterDataSlot, from: URL, to: URL,
        existingCharacters: [CharacterDataSlot], format: String
    ) {
        // Need to find a free slot on the target, because the game only accepts a limited amount. (40 in Dawntrail)
        let existingCharacters: [CharacterDataSlot] = existingCharacters.sorted(
            by: { $0.id < $1.id })
        var slotNumber: Int = 1
        for oneCharacter in existingCharacters {
            if oneCharacter.id != slotNumber {
                // Found a free slot or a gap
                break
            }
            slotNumber += 1
        }
        guard slotNumber <= 40 else { return }

        let destURL = to.appendingPathComponent(
            String(format: format, slotNumber), isDirectory: false)
        try? FileManager.default.copyItem(at: from, to: destURL)
    }

    public static func importCharacterData(character: CharacterDataSlot) {
        guard let sourceURL: URL = character.path else { return }
        copy(
            character: character, from: sourceURL, to: seDemoLocationURL,
            existingCharacters: Benchmark.findAvailableDemoCharacters(),
            format: "FFXIV_CHARA_BENCH%02d.dat")
    }

    public static func exportCharacterData(character: CharacterDataSlot) {
        guard let sourceURL: URL = character.path else { return }
        copy(
            character: character, from: sourceURL, to: Settings.gameConfigPath,
            existingCharacters: Benchmark.findAvailableRetailCharacters(),
            format: "FFXIV_CHARA_%02d.dat")
    }

    public static func benchmarkVersion() -> BenchmarkVersion {
        guard
            let benchmarkPath: String = UserDefaults.standard.string(
                forKey: benchmarkFolderPref)
        else {
            return .unknown
        }
        return benchmarkVersion(
            folder: URL(fileURLWithPath: benchmarkPath, isDirectory: true))
    }

    public static func benchmarkVersion(folder: URL) -> BenchmarkVersion {
        // Newest first, in case a folder somehow contains more than one launcher.
        for version in BenchmarkVersion.allCases.reversed() {
            guard let exe = version.launcherExecutable else { continue }
            if (try? folder.appendingPathComponent(exe, isDirectory: false)
                .checkResourceIsReachable()) ?? false
            {
                return version
            }
        }
        return .unknown
    }

    private static func setupDefaultOptions(iniFilePath: URL) -> INIFile {
        var iniFile: INIFile = INIFile()

        // We're going to create a default file and write it out to the provided location.
        do {
            if (try? iniFilePath.checkResourceIsReachable()) ?? false {
                try? FileManager.default.removeItem(at: iniFilePath)
            }

            let defaultIniURL = Bundle.main.url(
                forResource: "ffxivbenchmarklauncher-Default",
                withExtension: "ini")!
            try FileManager.default.copyItem(at: defaultIniURL, to: iniFilePath)
        } catch let createError as NSError {
            Log.error(
                "Bench: Could not create default Mac settings: \(createError.localizedDescription)"
            )
        }

        // We have a few variables to set ourselves.
        guard let iniFileContents: String = try? String(contentsOf: iniFilePath)
        else {
            return iniFile
        }

        // The language and region are set in launchFrom, for both default and existing settings.
        return INIFileDecoder.decode(iniFileContents)
    }

    // The Benchmark's region is not a language. That would be far too logical, so instead
    // it uses its own mapping. Decompilation of the official Benchmark launcher revealed:
    // 1 = Japan, 2 = North America, 3 = Europe, 4 = China, 5 = Korea
    private static var benchmarkRegion: Int {
        switch Settings.language {
        case .japanese: return 1
        case .english: return 2
        case .german, .french: return 3
        }
    }

    public static func launchFrom(
        folder: URL, options: BenchmarkOptions, setDefaults: Bool
    ) async throws -> String? {
        var shouldSetDefaults: Bool = setDefaults
        Log.information("Benchmark started on folder: \(folder.path)")
        let benchmarkExe = folder.appendingPathComponent("game/ffxiv_dx11.exe")
            .path
        let version = benchmarkVersion(folder: folder)
        let iniFilePath: URL = version.gameINIFile(in: folder)

        var iniFile: INIFile = INIFile()
        if !shouldSetDefaults {
            // Make sure SOME ini file exists
            do {
                let iniContents: String = try String(contentsOf: iniFilePath)
                iniFile = INIFileDecoder.decode(iniContents)
            } catch let readError as NSError {
                Log.error(
                    "Benchmark: Could not Load existing settings: \(readError.localizedDescription)"
                )
                // Couldn't load existing file, so we need to create one after all.
                shouldSetDefaults = true
            }
        }

        if shouldSetDefaults {
            iniFile = setupDefaultOptions(iniFilePath: iniFilePath)
        }

        var screenWidth: String = "1920"
        var screenHeight: String = "1080"
        var screenMode: String = String(
            FFXIVCFGDisplay_ScreenMode.Windowed.rawValue)  // For whatever reason, it will only honor this setting on the CLI
        if let evnSection: INIFileSection = iniFile.sections["EVN"] {
            // Set the screen mode selected
            switch options.type
            {
            case .hd:
                break
            case .wqhd:
                screenWidth = "2560"
                screenHeight = "1440"
            case .custom:
                screenMode = String(
                    FFXIVCFGDisplay_ScreenMode.Borderless.rawValue)
                // It's not actually important to set these in Borderless, but if you don't it displays lies.
                // Wine puts the borderless window on the primary display (the one with the menu bar),
                // which is screens.first. NSScreen.main is whichever screen has the key window, so
                // with XIV on Mac on another display it would report that display's size instead.
                if let (frame, scale) = await MainActor.run(body: {
                    NSScreen.screens.first.map {
                        ($0.frame, $0.backingScaleFactor)
                    }
                }) {
                    let factor: CGFloat = Wine.retina ? scale : 1
                    screenWidth = String(Int(frame.width * factor))
                    screenHeight = String(Int(frame.height * factor))
                }
            }
            evnSection.setValue(key: "SCREENWIDTH_DX11", value: screenWidth)
            evnSection.setValue(key: "SCREENHEIGHT_DX11", value: screenHeight)
        }

        if let evnSection: INIFileSection = iniFile.sections["EVN"] {
            // The language must also be set here. When it is missing, Evercold falls back to Japanese,
            // even if SYS.Language is passed on the command line.
            evnSection.setValue(
                key: "LANGUAGE", value: String(Settings.language.rawValue))
            evnSection.setValue(
                key: "REGION", value: String(benchmarkRegion))
        }

        if options.mode == .benchmark {
            // The game reads the appearance and costume from here. The section may be missing,
            // for example when the game created the INI itself.
            let castingSection: INIFileSection =
                iniFile.sections["CASTING"]
                ?? {
                    let newSection = INIFileSection(name: "CASTING")
                    iniFile.addSection(newSection: newSection)
                    return newSection
                }()
            // Slot 0 is the default appearance (the benchmark's built-in hero character).
            castingSection.setValue(
                key: "CASTING_SAVEDATAINDEX",
                value: String(options.appearanceSlot ?? 0))
            castingSection.setValue(
                key: "CASTING_EQUIPMENT",
                value: String(options.costume.rawValue))
        }

        // Clear out the results of any earlier run, so a cancelled or failed run doesn't report stale results.
        iniFile.removeSection(name: "SCORE")
        iniFile.sections["STATUS"]?.setValue(key: "STATUS_CANCEL", value: "0")

        let modifiedINIContents = try INIFileEncoder.encode(iniFile)
        try modifiedINIContents.write(
            to: iniFilePath, atomically: true, encoding: .utf8)
        var finalArgs = args
        finalArgs.append("SYS.Language=\(Settings.language.rawValue)")
        finalArgs.append("SYS.Region=\(benchmarkRegion)")
        finalArgs.append("SYS.ScreenMode=\(screenMode)")
        finalArgs.append("SYS.ScreenWidth=\(screenWidth)")
        finalArgs.append("SYS.ScreenHeight=\(screenHeight)")
        if version == .evercold {
            // New in Evercold: the size used for (borderless) full screen modes.
            finalArgs.append("SYS.FullScreenWidth=\(screenWidth)")
            finalArgs.append("SYS.FullScreenHeight=\(screenHeight)")
            // In Dawntrail (and maybe earlier?) SYS.UiAssetType was set to 0 by default, it wrote that
            // in its .cfg file to. In Evercold for some reason, this causes the Character Creator to display 
            // all black. The official benchmark launcher always passes an override of 1 for this setting, so
            // we will too
            finalArgs.append("SYS.UiAssetType=1")
        }
        if options.mode == .characterCreator {
            finalArgs.append("Bench.CharacterCreation=1")
        }

        Wine.launch(
            command: "\"\(benchmarkExe)\" \(finalArgs.joined(separator: " "))",
            blocking: true)
        guard options.mode == .benchmark else { return nil }
        let iniContents = try String(contentsOf: iniFilePath, encoding: .utf8)
        let resultsINI = INIFileDecoder.decode(iniContents)
        guard let scoreSection = resultsINI.sections["SCORE"],
            let score = scoreSection.contents["SCORE"],
            let fps = scoreSection.contents["SCORE_FPSAVERAGE"]
        else {
            if resultsINI.sections["STATUS"]?.contents["STATUS_CANCEL"] == "1" {
                // The run was cancelled before it finished, so there's nothing to report.
                Log.information("Benchmark: Run was cancelled")
                return nil
            }
            Log.error(
                "Benchmark: No results found in \(iniFilePath.path)")
            throw CocoaError(.fileReadCorruptFile)
        }
        let formattedFPS =
            Double(fps).map { String(format: "%.2f", $0) } ?? fps
        return String(
            format: NSLocalizedString("BENCHMARK_RESULT", comment: ""),
            score, formattedFPS)
    }

    // The appearance slot and costume currently chosen in the INI. The character creator
    // writes these when you pick a saved character and outfit, then exits. 
    // Slot 0 means the default (Derplander) appearance. 
    // If we don't recognize the value written there we ignore it.
    public static func castingSelection(folder: URL) -> (
        slot: Int?, costume: BenchmarkCostumes?
    ) {
        let iniFilePath = benchmarkVersion(folder: folder).gameINIFile(
            in: folder)
        guard
            let iniContents = try? String(
                contentsOf: iniFilePath, encoding: .utf8),
            let castingSection = INIFileDecoder.decode(iniContents).sections[
                "CASTING"]
        else {
            return (nil, nil)
        }
        let slot = castingSection.contents["CASTING_SAVEDATAINDEX"]
            .flatMap { Int($0) }
            .flatMap { $0 >= 0 ? $0 : nil }
        let costume = castingSection.contents["CASTING_EQUIPMENT"]
            .flatMap { UInt8($0) }
            .flatMap { BenchmarkCostumes(rawValue: $0) }
        return (slot, costume)
    }

    static func check(folder: URL?) -> Bool {
        let fm = FileManager.default
        guard let folder = folder else {
            return false
        }
        guard benchmarkVersion(folder: folder) != .unknown else {
            return false
        }
        guard
            fm.fileExists(
                atPath: folder.appendingPathComponent("game/ffxiv_dx11.exe")
                    .path)
        else {
            return false
        }
        return true
    }
}
