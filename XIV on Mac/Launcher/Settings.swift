//
//  Settings.swift
//  XIV on Mac
//
//  Created by Marc-Aurel Zent on 19.02.22.
//

import Foundation
import XIVLauncher

public enum Settings {
    static func syncToXL() {
        let gamePathCString = FileManager.default.fileSystemRepresentation(
            withPath: gamePath.path)
        let gameConfigPathCString = FileManager.default
            .fileSystemRepresentation(withPath: gameConfigPath.path)
        let patchDirCString = FileManager.default.fileSystemRepresentation(
            withPath: Patch.dir.path)
        let loadMethod: Dalamud.LoadMethod =
            dalamudEnabled
            ? (dalamudEntryPoint ? .entryPoint : .dllInject) : .ACLonly
        let delayMs = dalamudEntryPoint ? 0 : Int32(injectionDelay * 1000)
        loadConfig(
            acceptLanguage, gamePathCString, gameConfigPathCString,
            language.rawValue, encryptedArguments, freeTrial, platform.rawValue,
            patchDirCString, 0, 0, loadMethod.rawValue, delayMs, autoLogin,
            Wine.retina)
    }

    private static let platformKey = "Platform"
    static var platform: FFXIVPlatform {
        get {
            FFXIVPlatform(
                rawValue: Util.getSetting(
                    settingKey: platformKey,
                    defaultValue: FFXIVPlatform.mac.rawValue)) ?? .mac
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: platformKey)
            saveAccountProfile()
            syncToXL()
            Wine.addReg(
                key: "HKEY_CURRENT_USER\\Software\\Wine",
                value: "HideWineExports", data: newValue == .mac ? "0" : "1")
        }
    }

    private static let gamePathKey = "GamePath"
    static let defaultGameLoc = Util.applicationSupport.appendingPathComponent(
        "ffxiv")
    static var gamePath: URL {
        get {
            URL(
                fileURLWithPath: Util.getSetting(
                    settingKey: gamePathKey, defaultValue: defaultGameLoc.path))
        }
        set {
            UserDefaults.standard.set(newValue.path, forKey: gamePathKey)
            syncToXL()
        }
    }

    static func setDefaultGamepath() {
        UserDefaults.standard.removeObject(forKey: gamePathKey)
        syncToXL()
    }

    private static let gameConfigPathKey = "GameConfigPath"
    static let defaultGameConfigLoc = Util.applicationSupport
        .appendingPathComponent("ffxivConfig")
    static var gameConfigPath: URL {
        get {
            URL(
                fileURLWithPath: Util.getSetting(
                    settingKey: gameConfigPathKey,
                    defaultValue: defaultGameConfigLoc.path))
        }
        set {
            UserDefaults.standard.set(newValue.path, forKey: gameConfigPathKey)
            syncToXL()
        }
    }

    private static let usernameKey = "Username"
    private static var credentialsCache: LoginCredentials?
    static var credentials: LoginCredentials? {
        get {
            if let creds = credentialsCache {
                return creds
            }
            if let storedUsername = UserDefaults.standard.string(forKey: usernameKey) {
                return LoginCredentials.storedLogin(username: storedUsername)
            }
            return nil
        }
        set {
            if let creds = newValue {
                UserDefaults.standard.set(creds.username, forKey: usernameKey)
                creds.saveLogin()
                credentialsCache = creds
            }
        }
    }

    private static let freeTrialKey = "FreeTrial"
    static var freeTrial: Bool {
        get {
            UserDefaults.standard.bool(forKey: freeTrialKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: freeTrialKey)
            saveAccountProfile()
            syncToXL()
        }
    }

    static let accountProfileChanged = Notification.Name("AccountProfileChanged")
    private static let accountProfilesKey = "AccountProfiles"
    private static var profileUsername: String?

    static func activateAccountProfile(username: String) {
        guard !username.isEmpty, username != profileUsername else { return }
        profileUsername = username
        let profiles = UserDefaults.standard.dictionary(forKey: accountProfilesKey)
        guard let profile = profiles?[username] as? [String: Any] else {
            saveAccountProfile()
            return
        }
        if let raw = profile["Platform"] as? Int,
            let stored = FFXIVPlatform(rawValue: UInt8(raw)), stored != platform
        {
            platform = stored
        }
        if let stored = profile["FreeTrial"] as? Bool, stored != freeTrial {
            freeTrial = stored
        }
        NotificationCenter.default.post(name: accountProfileChanged, object: nil)
    }

    private static func saveAccountProfile() {
        guard let username = profileUsername else { return }
        var profiles =
            UserDefaults.standard.dictionary(forKey: accountProfilesKey) ?? [:]
        profiles[username] = [
            "Platform": Int(platform.rawValue), "FreeTrial": freeTrial,
        ]
        UserDefaults.standard.set(profiles, forKey: accountProfilesKey)
    }

    private static let verboseLoggingKey = "VerboseLogging"
    static var verboseLogging: Bool {
        get {
            #if DEBUG
                true
            #else
                UserDefaults.standard.bool(forKey: verboseLoggingKey)
            #endif
        }
        set {
            UserDefaults.standard.set(newValue, forKey: verboseLoggingKey)
        }
    }

    private static let exitWithGameKey = "ExitWithGame"
    static var exitWithGame: Bool {
        get {
            Util.getSetting(settingKey: exitWithGameKey, defaultValue: true)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: exitWithGameKey)
        }
    }

    private static let nonZeroExitErrorKey = "NonZeroExitError"
    static var nonZeroExitError: Bool {
        get {
            Util.getSetting(settingKey: nonZeroExitErrorKey, defaultValue: true)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: nonZeroExitErrorKey)
        }
    }

    private static let usesOneTimePasswordKey = "UsesOneTimePassword"
    static var usesOneTimePassword: Bool {
        get {
            UserDefaults.standard.bool(forKey: usesOneTimePasswordKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: usesOneTimePasswordKey)
        }
    }

    private static let skipAutoLoginAfterUpdateKey = "SkipAutoLoginAfterLauncherUpdate"
    static var skipAutoLoginAfterUpdate: Bool {
        get {
            UserDefaults.standard.bool(forKey: skipAutoLoginAfterUpdateKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: skipAutoLoginAfterUpdateKey)
        }
    }

    private static let autoLoginKey = "AutoLogin"
    static var autoLogin: Bool {
        get {
            UserDefaults.standard.bool(forKey: autoLoginKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: autoLoginKey)
        }
    }

    private static let acceptLanguageKey = "AcceptLanguage"
    static var acceptLanguage: String {
        guard
            let storedAcceptLanguage = UserDefaults.standard.object(forKey: acceptLanguageKey)
        else {
            let seed = Int32.random(in: 0..<420)
            let newAcceptLaungage = String(
                cString: generateAcceptLanguage(seed)!)
            UserDefaults.standard.set(newAcceptLaungage, forKey: acceptLanguageKey)
            return newAcceptLaungage
        }
        return storedAcceptLanguage as! String
    }

    private static let languageKey = "Language"
    static var language: FFXIVLanguage {
        get {
            let guess = FFXIVLanguage.guessFromLocale()
            let stored = UInt8(
                Util.getSetting(
                    settingKey: languageKey, defaultValue: guess.rawValue))
            return FFXIVLanguage(rawValue: stored) ?? guess
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: languageKey)
            syncToXL()
        }
    }

    private static let encryptedArgumentsKey = "EncryptedArguments"
    static var encryptedArguments: Bool {
        get {
            Util.getSetting(
                settingKey: encryptedArgumentsKey, defaultValue: true)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: encryptedArgumentsKey)
            syncToXL()
        }
    }

    private static let dalamudSettingsKey = "DalamudEnabled"
    static var dalamudEnabled: Bool {
        get {
            UserDefaults.standard.bool(forKey: dalamudSettingsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: dalamudSettingsKey)
            syncToXL()
        }
    }

    private static let dalamudEntryPointSettingsKey = "DalamudEntrypoint"
    static var dalamudEntryPoint: Bool {
        get {
            Util.getSetting(
                settingKey: dalamudEntryPointSettingsKey, defaultValue: true)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: dalamudEntryPointSettingsKey)
            syncToXL()
        }
    }

    private static let dalamudBetaKindKey = "DalamudBetaKind"
    static var dalamudBetaKind: String {
        get {
            Util.getSetting(settingKey: dalamudBetaKindKey, defaultValue: "")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: dalamudBetaKindKey)
        }
    }

    private static let dalamudBetaKeyKey = "DalamudBetaKey"
    static var dalamudBetaKey: String {
        get {
            Util.getSetting(settingKey: dalamudBetaKeyKey, defaultValue: "")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: dalamudBetaKeyKey)
        }
    }

    public static let defaultInjectionDelay = 4.0
    private static let injectionSettingKey = "InjectionDelaySetting"
    static var injectionDelay: Double {
        get {
            return Util.getSetting(
                settingKey: injectionSettingKey,
                defaultValue: defaultInjectionDelay)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: injectionSettingKey)
            syncToXL()
        }
    }

    public static let defaultMetal3PerformanceOverlay: Bool = false
    private static let metal3PerformanceOverlayKey =
        "Metal3PerformanceOverlayEnabled"
    static var metal3PerformanceOverlay: Bool {
        get {
            return Util.getSetting(
                settingKey: metal3PerformanceOverlayKey,
                defaultValue: defaultMetal3PerformanceOverlay)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: metal3PerformanceOverlayKey)
            DispatchQueue.main.async {
                Wine.setup()
            }
        }
    }

    private static let metalFxSpatialSettingsKey = "MetalFxSpatialEnabled"
    static var metalFxSpatialEnabled: Bool {
        get {
            Util.getSetting(
                settingKey: metalFxSpatialSettingsKey, defaultValue: false)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: metalFxSpatialSettingsKey)
            DispatchQueue.main.async {
                Wine.setup()
            }
        }
    }

    private static let metalFxSpatialFactorSettingsKey = "MetalFxSpatialFactor"
    static var metalFxSpatialFactor: Float {
        get {
            Util.getSetting(
                settingKey: metalFxSpatialFactorSettingsKey, defaultValue: 2.0)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: metalFxSpatialFactorSettingsKey)
            DispatchQueue.main.async {
                Wine.setup()
            }
        }
    }

    private static let maxFramerateSettingsKey = "MaxFramerate"
    static var maxFramerate: UInt32 {
        get {
            Util.getSetting(
                settingKey: maxFramerateSettingsKey,
                defaultValue: 0)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: maxFramerateSettingsKey)
            DispatchQueue.main.async {
                Wine.setup()
            }
        }
    }
}
