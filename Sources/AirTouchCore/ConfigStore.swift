import Darwin
import Foundation

public enum ConfigError: Error, Sendable, Equatable {
    case fileTooLarge(Int)
    case unsupportedSchemaVersion(Int)
    case tooManyRules(Int)
    case tooManyExcludedApps(Int)
    case unknownTopLevelKeys([String])
    case unknownNestedKeys(section: String, keys: [String])
    case duplicateRuleID(UUID)
    case unsafeFileType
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
        var seenIDs = Set<UUID>()
        seenIDs.reserveCapacity(rules.count)
        for (idx, rule) in rules.enumerated() {
            if !rule.isValid {
                throw ConfigError.invalidRule(index: idx)
            }
            if !seenIDs.insert(rule.id).inserted {
                throw ConfigError.duplicateRuleID(rule.id)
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

    private static let allowedRuleKeys: Set<String> = [
        "id",
        "name",
        "trigger",
        "action",
        "appBundleID",
        "isEnabled",
        "requiresManualConfirmation"
    ]

    private static let allowedSensitivityKeys: Set<String> = [
        "tapMaxDuration",
        "tapMaxMovement",
        "swipeMinDistance",
        "swipeDirectionRatio",
        "pinchMinScaleDelta",
        "tipTapMaxDuration",
        "holdMinDuration",
        "cooldownDuration",
        "cornerSize",
        "windowGap"
    ]

    private static let allowedPalmKeys: Set<String> = [
        "enabled",
        "maxMajorAxis",
        "maxMinorAxis",
        "edgeExclusionWidth",
        "typingGuardSeconds"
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
        if let sensDict = dict["sensitivity"] as? [String: Any] {
            let extra = Set(sensDict.keys).subtracting(allowedSensitivityKeys)
            if !extra.isEmpty {
                throw ConfigError.unknownNestedKeys(section: "sensitivity", keys: extra.sorted())
            }
        }
        if let palmDict = dict["palmRejection"] as? [String: Any] {
            let extra = Set(palmDict.keys).subtracting(allowedPalmKeys)
            if !extra.isEmpty {
                throw ConfigError.unknownNestedKeys(section: "palmRejection", keys: extra.sorted())
            }
        }
        if let rawRules = dict["rules"] as? [Any] {
            for (idx, item) in rawRules.enumerated() {
                if let rDict = item as? [String: Any] {
                    let extra = Set(rDict.keys).subtracting(allowedRuleKeys)
                    if !extra.isEmpty {
                        throw ConfigError.unknownNestedKeys(section: "rules[\(idx)]", keys: extra.sorted())
                    }
                }
            }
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

    /// Loads config safely without following symlinks (`O_NOFOLLOW`) or blocking on FIFOs (`O_NONBLOCK` + `S_ISREG`).
    public static func load(from url: URL = defaultConfigURL) throws -> AirTouchConfig {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        if fd < 0 {
            if errno == ENOENT {
                return .defaultConfig()
            }
            if errno == ELOOP {
                throw ConfigError.unsafeFileType
            }
            throw ConfigError.ioFailed("Failed opening config (errno \(errno))")
        }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            throw ConfigError.ioFailed("fstat failed (errno \(errno))")
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw ConfigError.unsafeFileType
        }
        let fileSize = Int(st.st_size)
        guard fileSize <= AirTouchConfig.maxFileBytes else {
            throw ConfigError.fileTooLarge(fileSize)
        }

        var data = Data()
        data.reserveCapacity(max(0, fileSize))
        var buf = [UInt8](repeating: 0, count: 16_384)
        while true {
            let n = Darwin.read(fd, &buf, buf.count)
            if n == 0 { break }
            if n < 0 {
                if errno == EINTR { continue }
                throw ConfigError.ioFailed("read failed (errno \(errno))")
            }
            if data.count + n > AirTouchConfig.maxFileBytes {
                throw ConfigError.fileTooLarge(data.count + n)
            }
            data.append(buf, count: n)
        }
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
