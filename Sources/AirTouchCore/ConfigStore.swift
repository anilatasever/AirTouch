import Darwin
import Foundation

public enum ConfigError: Error, Sendable, Equatable {
    case fileTooLarge(Int)
    case unsupportedSchemaVersion(Int)
    case tooManyRules(Int)
    case tooManyExcludedApps(Int)
    case unknownTopLevelKeys([String])
    case invalidRule(index: Int)
    case invalidExcludedBundleID(String)
    case invalidSensitivity
    case invalidPalmRejection
    case decodingFailed(String)
    case ioFailed(String)
}

public struct AirTouchConfig: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let maxFileBytes = 1_048_576 // 1 MB
    public static let maxRuleCount = 500
    public static let maxExcludedAppCount = 200

    public var schemaVersion: Int
    public var rules: [GestureRule]
    public var excludedAppBundleIDs: [String]
    public var sensitivity: SensitivitySettings
    public var palmRejection: PalmRejectionConfig
    public var hapticFeedbackEnabled: Bool
    public var hudFeedbackEnabled: Bool
    public var pauseInFullScreen: Bool
    public var launchAtLogin: Bool

    public init(
        schemaVersion: Int = AirTouchConfig.currentSchemaVersion,
        rules: [GestureRule] = [],
        excludedAppBundleIDs: [String] = [],
        sensitivity: SensitivitySettings = .default,
        palmRejection: PalmRejectionConfig = .default,
        hapticFeedbackEnabled: Bool = true,
        hudFeedbackEnabled: Bool = true,
        pauseInFullScreen: Bool = true,
        launchAtLogin: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.rules = rules
        self.excludedAppBundleIDs = excludedAppBundleIDs
        self.sensitivity = sensitivity
        self.palmRejection = palmRejection
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.hudFeedbackEnabled = hudFeedbackEnabled
        self.pauseInFullScreen = pauseInFullScreen
        self.launchAtLogin = launchAtLogin
    }

    /// Safe default profile using ONLY gestures that do not conflict with macOS defaults
    /// (including 3-finger drag, 4-finger swipe, 2-finger pinch/right-click, Magic Mouse horiz swipe).
    public static func defaultConfig() -> AirTouchConfig {
        AirTouchConfig(
            rules: [
                GestureRule(
                    name: "3 Parmak Tap → Orta Tık",
                    trigger: .trackpadTap(fingers: 3),
                    action: .mouseClick(.middle),
                    isEnabled: true
                ),
                GestureRule(
                    name: "TipTap Sağ → Sonraki Sekme",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .right),
                    action: .browser(.nextTab),
                    isEnabled: true
                ),
                GestureRule(
                    name: "TipTap Sol → Önceki Sekme",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .left),
                    action: .browser(.previousTab),
                    isEnabled: true
                ),
                GestureRule(
                    name: "4 Parmak Tap → Pencereyi Büyüt",
                    trigger: .trackpadTap(fingers: 4),
                    action: .window(.maximize),
                    isEnabled: true
                ),
                GestureRule(
                    name: "3 Parmak Pinch İçe → Sekmeyi Kapat",
                    trigger: .trackpadPinch(fingers: 3, direction: .in),
                    action: .browser(.closeTab),
                    isEnabled: false
                ),
                GestureRule(
                    name: "Magic Mouse Orta Tap → Orta Tık",
                    trigger: .magicMouseMiddleTap,
                    action: .mouseClick(.middle),
                    isEnabled: true
                ),
                GestureRule(
                    name: "Magic Mouse 2 Parmak Yukarı → Ses Aç",
                    trigger: .magicMouseSwipe(direction: .up),
                    action: .media(.volumeUp),
                    isEnabled: true
                ),
                GestureRule(
                    name: "Magic Mouse 2 Parmak Aşağı → Ses Kıs",
                    trigger: .magicMouseSwipe(direction: .down),
                    action: .media(.volumeDown),
                    isEnabled: true
                )
            ]
        )
    }

    public func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw ConfigError.unsupportedSchemaVersion(schemaVersion)
        }
        guard rules.count <= Self.maxRuleCount else {
            throw ConfigError.tooManyRules(rules.count)
        }
        guard excludedAppBundleIDs.count <= Self.maxExcludedAppCount else {
            throw ConfigError.tooManyExcludedApps(excludedAppBundleIDs.count)
        }
        for (idx, rule) in rules.enumerated() {
            if !rule.isValid {
                throw ConfigError.invalidRule(index: idx)
            }
        }
        for bid in excludedAppBundleIDs {
            if Action.validatedBundleID(bid) == nil {
                throw ConfigError.invalidExcludedBundleID(bid)
            }
        }
        guard sensitivity.isValid else {
            throw ConfigError.invalidSensitivity
        }
        guard palmRejection.isValid else {
            throw ConfigError.invalidPalmRejection
        }
    }
}

public enum ConfigStore {
    private static let allowedTopLevelKeys: Set<String> = [
        "schemaVersion",
        "rules",
        "excludedAppBundleIDs",
        "sensitivity",
        "palmRejection",
        "hapticFeedbackEnabled",
        "hudFeedbackEnabled",
        "pauseInFullScreen",
        "launchAtLogin"
    ]

    public static var defaultConfigURL: URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("AirTouch", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public static func decodeStrict(from data: Data) throws -> AirTouchConfig {
        guard data.count <= AirTouchConfig.maxFileBytes else {
            throw ConfigError.fileTooLarge(data.count)
        }

        // Strict top-level unknown-key check
        let rawObj: Any
        do {
            rawObj = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw ConfigError.decodingFailed(error.localizedDescription)
        }
        guard let dict = rawObj as? [String: Any] else {
            throw ConfigError.decodingFailed("Top-level JSON must be an object")
        }
        let unknownKeys = Set(dict.keys).subtracting(allowedTopLevelKeys)
        if !unknownKeys.isEmpty {
            throw ConfigError.unknownTopLevelKeys(unknownKeys.sorted())
        }

        let decoder = JSONDecoder()
        let config: AirTouchConfig
        do {
            config = try decoder.decode(AirTouchConfig.self, from: data)
        } catch {
            throw ConfigError.decodingFailed(error.localizedDescription)
        }

        try config.validate()
        return config
    }

    /// Imports an untrusted external JSON profile:
    /// runs full strict validation and disables all Shortcuts execution rules until user confirms.
    public static func importData(_ data: Data) throws -> AirTouchConfig {
        var config = try decodeStrict(from: data)
        for i in config.rules.indices {
            if config.rules[i].action.isShortcutExecution {
                config.rules[i].isEnabled = false
                config.rules[i].requiresManualConfirmation = true
            }
        }
        return config
    }

    public static func encode(_ config: AirTouchConfig) throws -> Data {
        try config.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        guard data.count <= AirTouchConfig.maxFileBytes else {
            throw ConfigError.fileTooLarge(data.count)
        }
        return data
    }

    public static func load(from url: URL = defaultConfigURL) throws -> AirTouchConfig {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return .defaultConfig()
        }
        let attrs = try fm.attributesOfItem(atPath: url.path)
        if let size = attrs[.size] as? Int, size > AirTouchConfig.maxFileBytes {
            throw ConfigError.fileTooLarge(size)
        }
        let data = try Data(contentsOf: url)
        return try decodeStrict(from: data)
    }

    /// Writes config atomically with strict 0600 permissions (no TOCTOU window where file is world-readable).
    public static func save(_ config: AirTouchConfig, to url: URL = defaultConfigURL) throws {
        let data = try encode(config)
        let dir = url.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let tempURL = dir.appendingPathComponent(".config.\(UUID().uuidString).tmp")
        let fd = open(tempURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw ConfigError.ioFailed("Failed to create temp config file (errno \(errno))")
        }

        var writeOK = true
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: totalWritten), rawBuf.count - totalWritten)
                if n <= 0 {
                    writeOK = false
                    break
                }
                totalWritten += n
            }
        }

        let syncOK = fsync(fd) == 0
        let chmodOK = fchmod(fd, 0o600) == 0
        close(fd)

        guard writeOK && syncOK && chmodOK else {
            unlink(tempURL.path)
            throw ConfigError.ioFailed("Failed writing/syncing temp config file")
        }

        guard rename(tempURL.path, url.path) == 0 else {
            let err = errno
            unlink(tempURL.path)
            throw ConfigError.ioFailed("Atomic rename failed (errno \(err))")
        }
    }
}
