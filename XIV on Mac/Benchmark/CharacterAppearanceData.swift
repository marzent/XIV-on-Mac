//
//  CharacterAppearanceData.swift
//  XIV on Mac
//
//  Created by Chris Backas on 4/17/24.
//

import Foundation
import SwiftUI

/// The on-disk layout of an `FFXIV_CHARA_*.dat` character profile. The layout depends on the
/// format version stored in the header, and it isn't strictly tied to game version/expac. By which I mean, they don't
/// bump the version for every expac automatically, and they have previously bumped it more than once in a single expac.
/// Old versions stick around until they're saved over, but that can be a long time so we maintain support for versions we've previously seen.
/// This format isn't published anywhere as far as I know, so this parsing is based on reverse engineering.
///
/// Every version seen so far starts with the same 16-byte header:
///
///     0x00  u32  Magic, always 0x2013FF14
///     0x04  u32  Format version. I'm assuming this is u32 because the other half has always been 0
///     0x08  u32  Unknownm seens to change on every save, so probably a checksum.
///     0x0C  u32  Unknown, always zero so far
///
/// After that come the appearance block (size varies in different versions), a u32 Unix timestamp of when the profile was saved, and a
/// null-padded name buffer that runs to the end of the file.
///
/// To support a new version, add a layout below and map its version in `layout(forVersion:)`.
struct CharacterProfileLayout {
    static let magic: UInt32 = 0x2013_FF14
    static let magicOffset = 0x00
    static let versionOffset = 0x04
    static let appearanceOffset = 0x10

    /// Size of the appearance block that starts at `appearanceOffset`.
    let appearanceSize: Int
    /// Size of the whole file.
    let fileSize: Int

    var timestampOffset: Int { Self.appearanceOffset + appearanceSize }
    var nameOffset: Int { timestampOffset + 4 }
    var nameLength: Int { fileSize - nameOffset }

    /// Versions 8 and earlier (4, 5, 7 and 8 have been seen (by me) in the wild)
    static let legacy = CharacterProfileLayout(appearanceSize: 28, fileSize: 212)

    /// Version 9 first seen in Evercold Benchmark.
    static let v9 = CharacterProfileLayout(appearanceSize: 60, fileSize: 244)

    static func layout(forVersion version: UInt32) -> CharacterProfileLayout? {
        switch version {
        case ...8: return .legacy
        case 9: return .v9
        default: return nil
        }
    }
}

/// A character profile file
struct CharacterProfileFile {
    let version: UInt32
    let appearance: CharacterAppearanceData
    let name: String

    enum ParseError: Error, CustomStringConvertible {
        case badMagic(UInt32?)
        case unsupportedVersion(UInt32?)
        case truncated(size: Int, expected: Int)

        var description: String {
            switch self {
            case .badMagic(let magic):
                return "bad magic \(magic.map { String(format: "0x%08X", $0) } ?? "(missing)")"
            case .unsupportedVersion(let version):
                return "unsupported format version \(version.map(String.init) ?? "(missing)")"
            case .truncated(let size, let expected):
                return "file is \(size) bytes, expected \(expected)"
            }
        }
    }

    init(data: Data) throws {
        let magic = data.littleEndianUInt32(at: CharacterProfileLayout.magicOffset)
        guard magic == CharacterProfileLayout.magic else {
            throw ParseError.badMagic(magic)
        }
        let version = data.littleEndianUInt32(at: CharacterProfileLayout.versionOffset)
        guard let version, let layout = CharacterProfileLayout.layout(forVersion: version)
        else {
            throw ParseError.unsupportedVersion(version)
        }
        guard data.count >= layout.fileSize else {
            throw ParseError.truncated(size: data.count, expected: layout.fileSize)
        }

        self.version = version
        self.appearance = CharacterAppearanceData(
            rawData: data.withUnsafeBytes {
                $0.loadUnaligned(
                    fromByteOffset: CharacterProfileLayout.appearanceOffset,
                    as: CharacterAppearanceDataRaw.self)
            })

        // Names are optional, so the buffer may be all zeroes.
        let nameStart = data.startIndex + layout.nameOffset
        let nameBytes = data[nameStart..<nameStart + layout.nameLength]
            .prefix { $0 != 0 }
        self.name = String(nameBytes.map { Character(UnicodeScalar($0)) })
    }
}

extension Data {
    fileprivate func littleEndianUInt32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }
    }
}

/// The start of the appearance block. We've only mapped out as much of it as we need for display in XoM, plus
/// some "easy"/obvious fields. So far this has remained consistent in every version of the file I've seen.
struct CharacterAppearanceDataRaw {
    // We do NOT directly declare these as their enums if available, because raw values that don't
    // fit within the enum will cause runtime crashes in the event of a corrupt file.
    // Fields appear in Byte order as they do in the raw file. Do not re-order.
    // Field  - Byte #
    var race: UInt8  // 1
    var gender: UInt8  // 2
    var age: UInt8  // 3
    var height: UInt8  // 4
    var tribe: UInt8  // 5
    var headType: UInt8  // 6
    var hairType: UInt8  // 7
    var highlightsEnabled: UInt8  // 8
    var skintone: UInt8  // 9
    var rightEyeColor: UInt8  // 10
    var hairTone: UInt8  // 11
    var highlights: UInt8  // 12
    var facialFeatures: UInt8  // 13
    var limbalEyes: UInt8  // 14
    var eyebrows: UInt8  // 15
    var leftEyeColor: UInt8  // 16
    var eyeType: UInt8  // 17
    var noseType: UInt8  // 18
    var jawType: UInt8  // 19
    var mouthType: UInt8  // 20
    var lipToneOrFurPattern: UInt8  // 21
    var earMuscleTailSize: UInt8  // 22
    var tailEarsType: UInt8  // 23
    var bustSize: UInt8  // 24
    var facePaintType: UInt8  // 25
    var facePaintColor: UInt8  // 26
}

struct CharacterAppearanceData {
    public enum Genders: UInt8 {
        case masculine = 0
        case feminine = 1
        case unknown = 255

        var localizedName: String.LocalizationValue {
            String.LocalizationValue(
                stringLiteral: String(format: "APPEARANCE_GENDER_%d", rawValue))
        }
    }

    public var gender: Genders {
        return Genders(rawValue: rawData.gender) ?? Genders.unknown
    }

    public enum Ages: UInt8 {
        case unknown = 0
        case normal = 1
        case old = 3
        case young = 4
    }

    public enum Races: UInt8 {
        case unknown = 0
        case hyur = 1
        case elezen = 2
        case lalafel = 3
        case miqote = 4
        case roegadyn = 5
        case aura = 6
        case hrothgar = 7
        case viera = 8

        var localizedName: String.LocalizationValue {
            String.LocalizationValue(
                stringLiteral: String(format: "APPEARANCE_RACE_%d", rawValue))
        }
    }

    public var race: Races {
        return Races(rawValue: rawData.race) ?? Races.unknown
    }

    public enum Tribes: UInt8 {
        case unknown = 0
        case midlander = 1
        case highlander = 2
        case wildwood = 3
        case duskwight = 4
        case plainsfolk = 5
        case dunesfolk = 6
        case seekerOfTheSun = 7
        case keeperOfTheMoon = 8
        case seaWolf = 9
        case hellsguard = 10
        case raen = 11
        case xaela = 12
        case helions = 13
        case theLost = 14
        case rava = 15
        case veena = 16

        var localizedName: String.LocalizationValue {
            String.LocalizationValue(
                stringLiteral: (String(format: "APPEARANCE_TRIBE_%d", rawValue))
            )
        }

    }

    public var tribe: Tribes {
        return Tribes(rawValue: rawData.tribe) ?? Tribes.unknown
    }

    private let rawData: CharacterAppearanceDataRaw

    init(rawData: CharacterAppearanceDataRaw) {
        self.rawData = rawData
    }
}

struct CharacterDataSlot: Identifiable, Comparable {
    var id: Int
    var name: String
    var path: URL?
    var appearanceData: CharacterAppearanceData?
    var modDate: Date?

    static func == (lhs: CharacterDataSlot, rhs: CharacterDataSlot) -> Bool {
        return lhs.id == rhs.id
    }

    static func < (lhs: CharacterDataSlot, rhs: CharacterDataSlot) -> Bool {
        return lhs.id < rhs.id
    }

    init(id: Int, dataURL: URL?) {
        self.id = id
        name = ""
        path = dataURL
        if path != nil {
            loadData()
        }
    }

    var displayName: String {
        return (name.count == 0)
            ? NSLocalizedString("BENCHMARK_CHARACTER_UNNAMED", comment: "")
            : name
    }

    var longDisplayName: String {
        guard let appearanceData = appearanceData else {
            return self.displayName
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .short
        dateFormatter.timeStyle = .short
        let modDate = modDate ?? Date()

        return String(
            format: "%@ – %@ %@ %@ – %@",
            self.displayName,
            String(localized: appearanceData.race.localizedName),
            String(localized: appearanceData.tribe.localizedName),
            String(localized: appearanceData.gender.localizedName),
            dateFormatter.string(from: modDate))
    }

    private mutating func loadData() {
        guard let path = path else { return }

        modDate = try? path.resourceValues(forKeys: [
            .contentModificationDateKey
        ]).contentModificationDate

        do {
            let profile = try CharacterProfileFile(data: Data(contentsOf: path))
            appearanceData = profile.appearance
            name = profile.name
        } catch {
            Log.warning(
                "Couldn't read character profile \(path.lastPathComponent): \(error)")
        }
    }
}
