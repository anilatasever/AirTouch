import Darwin
import Foundation

public enum ConfigError: Error, Sendable, Equatable {
    case fileTooLarge(Int)
    case unsupportedSchemaVersion(Int)
    case tooManyRules(Int)
    case tooManyExcludedApps(Int)
    case tooManyWindowHotkeys(Int)
    case unknownTopLevelKeys([String])
    case unknownNestedKeys(section: String, keys: [String])
    case duplicateRuleID(UUID)
    case duplicateHotkeyID(UUID)
    case unsafeFileType
    case invalidRule(index: Int)
    case invalidWindowHotkey(index: Int)
    case invalidExcludedBundleID(String)
    case invalidSensitivity
    case invalidPalmRejection
    case decodingFailed(String)
    case ioFailed(String)
}

/// Result of `ConfigStore.loadWithRecovery`. A config that cannot be used is NEVER silently overwritten.
public enum ConfigLoadOutcome: Sendable, Equatable {
    /// The config was loaded (or did not exist yet and defaults were used).
    case loaded
    /// The config could not be decoded or validated. The original file was moved aside to
    /// `backupFileName` (same directory, untouched bytes) and defaults are used.
    case recoveredFromBackup(backupFileName: String)
    /// The config could not be read safely (unsafe file type/ownership or I/O error).
    /// Defaults are used in memory only and nothing is written until the next launch.
    case unreadable(reason: String)
    /// The config was valid but its integrity MAC was missing or wrong: it was not written by this
    /// install of AirTouch (a same-user process, or a version before the MAC existed). It went through
    /// the import lock: `lockedRuleCount` rules now need manual confirmation, and `launchAtLogin` /
    /// `windowHotkeysEnabled` were reset. No rule was removed.
    case lockedUnverified(lockedRuleCount: Int)
}

public struct AirTouchConfig: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let maxFileBytes = 1_048_576 // 1 MB
    public static let maxRuleCount = 500
    public static let maxExcludedAppCount = 200
    public static let maxWindowHotkeyCount = 64

    public var schemaVersion: Int
    public var rules: [GestureRule]
    public var excludedAppBundleIDs: [String]
    public var sensitivity: SensitivitySettings
    public var palmRejection: PalmRejectionConfig
    public var hapticFeedbackEnabled: Bool
    public var hapticStrength: HapticStrength
    public var hudFeedbackEnabled: Bool
    public var pauseInFullScreen: Bool
    public var launchAtLogin: Bool
    public var dragToSnapEnabled: Bool
    public var repeatedSnapCyclingEnabled: Bool
    public var fnMiddleDragEnabled: Bool
    public var windowHotkeysEnabled: Bool
    public var windowHotkeys: [WindowHotkeyBinding]

    public init(
        schemaVersion: Int = AirTouchConfig.currentSchemaVersion,
        rules: [GestureRule] = [],
        excludedAppBundleIDs: [String] = [],
        sensitivity: SensitivitySettings = .default,
        palmRejection: PalmRejectionConfig = .default,
        hapticFeedbackEnabled: Bool = true,
        hapticStrength: HapticStrength = .medium,
        hudFeedbackEnabled: Bool = true,
        pauseInFullScreen: Bool = false,
        launchAtLogin: Bool = false,
        dragToSnapEnabled: Bool = false,
        repeatedSnapCyclingEnabled: Bool = true,
        fnMiddleDragEnabled: Bool = false,
        windowHotkeysEnabled: Bool = false,
        windowHotkeys: [WindowHotkeyBinding] = WindowHotkeyBinding.defaultBindings()
    ) {
        self.schemaVersion = schemaVersion
        self.rules = rules
        self.excludedAppBundleIDs = excludedAppBundleIDs
        self.sensitivity = sensitivity
        self.palmRejection = palmRejection
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.hapticStrength = hapticStrength
        self.hudFeedbackEnabled = hudFeedbackEnabled
        self.pauseInFullScreen = pauseInFullScreen
        self.launchAtLogin = launchAtLogin
        self.dragToSnapEnabled = dragToSnapEnabled
        self.repeatedSnapCyclingEnabled = repeatedSnapCyclingEnabled
        self.fnMiddleDragEnabled = fnMiddleDragEnabled
        self.windowHotkeysEnabled = windowHotkeysEnabled
        self.windowHotkeys = windowHotkeys
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, rules, excludedAppBundleIDs, sensitivity, palmRejection
        case hapticFeedbackEnabled, hapticStrength, hudFeedbackEnabled
        case pauseInFullScreen, launchAtLogin
        case dragToSnapEnabled, repeatedSnapCyclingEnabled, fnMiddleDragEnabled
        case windowHotkeysEnabled, windowHotkeys
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        rules = try c.decode([GestureRule].self, forKey: .rules)
        excludedAppBundleIDs = try c.decode([String].self, forKey: .excludedAppBundleIDs)
        sensitivity = try c.decode(SensitivitySettings.self, forKey: .sensitivity)
        palmRejection = try c.decode(PalmRejectionConfig.self, forKey: .palmRejection)
        hapticFeedbackEnabled = try c.decode(Bool.self, forKey: .hapticFeedbackEnabled)
        hapticStrength = try c.decodeIfPresent(HapticStrength.self, forKey: .hapticStrength) ?? .medium
        hudFeedbackEnabled = try c.decode(Bool.self, forKey: .hudFeedbackEnabled)
        pauseInFullScreen = try c.decode(Bool.self, forKey: .pauseInFullScreen)
        launchAtLogin = try c.decode(Bool.self, forKey: .launchAtLogin)
        dragToSnapEnabled = try c.decodeIfPresent(Bool.self, forKey: .dragToSnapEnabled) ?? false
        repeatedSnapCyclingEnabled = try c.decodeIfPresent(Bool.self, forKey: .repeatedSnapCyclingEnabled) ?? true
        fnMiddleDragEnabled = try c.decodeIfPresent(Bool.self, forKey: .fnMiddleDragEnabled) ?? false
        windowHotkeysEnabled = try c.decodeIfPresent(Bool.self, forKey: .windowHotkeysEnabled) ?? false
        windowHotkeys = try c.decodeIfPresent([WindowHotkeyBinding].self, forKey: .windowHotkeys) ?? WindowHotkeyBinding.defaultBindings()
    }

    /// Safe default profile using ONLY gestures that do not conflict with macOS defaults
    /// (including 3-finger drag, 4-finger swipe, 2-finger pinch/rotate/right-click, Magic Mouse horiz swipe).
    public static func defaultConfig(preferEnglish: Bool = false) -> AirTouchConfig {
        let rules: [GestureRule]
        if preferEnglish {
            rules = [
                GestureRule(
                    name: "3-Finger Tap → Middle Click",
                    trigger: .trackpadTap(fingers: 3),
                    action: .mouseClick(.middle),
                    isEnabled: true
                ),
                GestureRule(
                    name: "3-Finger Click → Middle Click",
                    trigger: .trackpadClick(fingers: 3),
                    action: .mouseClick(.middle),
                    isEnabled: true
                ),
                GestureRule(
                    name: "TipTap Right → Next Tab",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .right),
                    action: .browser(.nextTab),
                    isEnabled: true
                ),
                GestureRule(
                    name: "TipTap Left → Previous Tab",
                    trigger: .trackpadTipTap(restingFingers: 1, side: .left),
                    action: .browser(.previousTab),
                    isEnabled: true
                ),
                GestureRule(
                    name: "4-Finger Tap → Maximize Window",
                    trigger: .trackpadTap(fingers: 4),
                    action: .window(.maximize),
                    isEnabled: true
                ),
                GestureRule(
                    name: "3-Finger Pinch In → Close Tab",
                    trigger: .trackpadPinch(fingers: 3, direction: .in),
                    action: .browser(.closeTab),
                    isEnabled: false
                ),
                GestureRule(
                    name: "Magic Mouse Middle Click → Middle Click",
                    trigger: .magicMouseMiddleClick,
                    action: .mouseClick(.middle),
                    isEnabled: true
                ),
                GestureRule(
                    name: "Magic Mouse Middle Tap → Middle Click",
                    trigger: .magicMouseMiddleTap,
                    action: .mouseClick(.middle),
                    isEnabled: true
                ),
                GestureRule(
                    name: "Magic Mouse 2-Finger Up → Volume Up",
                    trigger: .magicMouseSwipe(direction: .up),
                    action: .media(.volumeUp),
                    isEnabled: true
                ),
                GestureRule(
                    name: "Magic Mouse 2-Finger Down → Volume Down",
                    trigger: .magicMouseSwipe(direction: .down),
                    action: .media(.volumeDown),
                    isEnabled: true
                ),
                GestureRule(
                    name: "Mouse Button 4 → Browser Back",
                    trigger: .mouseButton(button: 4),
                    action: .browser(.back),
                    isEnabled: false
                ),
                GestureRule(
                    name: "Mouse Button 5 → Browser Forward",
                    trigger: .mouseButton(button: 5),
                    action: .browser(.forward),
                    isEnabled: false
                )
            ]
        } else {
            rules = [
                GestureRule(
                    name: "3 Parmak Tap → Orta Tık",
                    trigger: .trackpadTap(fingers: 3),
                    action: .mouseClick(.middle),
                    isEnabled: true
                ),
                GestureRule(
                    name: "3 Parmak Fiziksel Tık → Orta Tık",
                    trigger: .trackpadClick(fingers: 3),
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
                    name: "Magic Mouse Orta Tık → Orta Tık",
                    trigger: .magicMouseMiddleClick,
                    action: .mouseClick(.middle),
                    isEnabled: true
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
                ),
                GestureRule(
                    name: "Fare Tuşu 4 → Tarayıcı Geri",
                    trigger: .mouseButton(button: 4),
                    action: .browser(.back),
                    isEnabled: false
                ),
                GestureRule(
                    name: "Fare Tuşu 5 → Tarayıcı İleri",
                    trigger: .mouseButton(button: 5),
                    action: .browser(.forward),
                    isEnabled: false
                )
            ]
        }
        return AirTouchConfig(rules: rules)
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
        guard windowHotkeys.count <= Self.maxWindowHotkeyCount else {
            throw ConfigError.tooManyWindowHotkeys(windowHotkeys.count)
        }
        var seenIDs = Set<UUID>()
        seenIDs.reserveCapacity(rules.count)
        for (idx, rule) in rules.enumerated() {
            if !rule.isValid {
                throw ConfigError.invalidRule(index: idx)
            }
            if rule.isEnabled && rule.requiresManualConfirmation {
                throw ConfigError.invalidRule(index: idx)
            }
            if !seenIDs.insert(rule.id).inserted {
                throw ConfigError.duplicateRuleID(rule.id)
            }
        }
        var seenHotkeyIDs = Set<UUID>()
        seenHotkeyIDs.reserveCapacity(windowHotkeys.count)
        for (idx, binding) in windowHotkeys.enumerated() {
            if !binding.isValid {
                throw ConfigError.invalidWindowHotkey(index: idx)
            }
            if !seenHotkeyIDs.insert(binding.id).inserted {
                throw ConfigError.duplicateHotkeyID(binding.id)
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
        "hapticStrength",
        "hudFeedbackEnabled",
        "pauseInFullScreen",
        "launchAtLogin",
        "dragToSnapEnabled",
        "repeatedSnapCyclingEnabled",
        "fnMiddleDragEnabled",
        "windowHotkeysEnabled",
        "windowHotkeys"
    ]

    private static let allowedRuleKeys: Set<String> = [
        "id",
        "name",
        "trigger",
        "action",
        "appBundleID",
        "requiredModifiers",
        "overrideSystemConflict",
        "isEnabled",
        "requiresManualConfirmation"
    ]

    private static let allowedWindowHotkeyKeys: Set<String> = [
        "id",
        "action",
        "keyCode",
        "modifiers",
        "isEnabled"
    ]

    private static let allowedSensitivityKeys: Set<String> = [
        "tapMaxDuration",
        "tapMaxMovement",
        "swipeMinDistance",
        "swipeDirectionRatio",
        "pinchMinScaleDelta",
        "rotateMinAngle",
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

    public static let maxJSONNestingDepth = 16

    private static let allowedTriggerPayloadKeys: [String: Set<String>] = [
        "trackpadTap": ["fingers"],
        "trackpadClick": ["fingers"],
        "trackpadTipTap": ["restingFingers", "side"],
        "trackpadPinch": ["fingers", "direction"],
        "trackpadRotate": ["fingers", "direction"],
        "trackpadHold": ["fingers"],
        "trackpadSwipe": ["fingers", "direction"],
        "trackpadCornerTap": ["corner", "fingers"],
        "trackpadCornerClick": ["corner"],
        "magicMouseTap": ["fingers"],
        "magicMouseMiddleTap": [],
        "magicMouseClick": ["fingers"],
        "magicMouseMiddleClick": [],
        "magicMouseTipTap": ["side"],
        "magicMouseSwipe": ["direction"],
        "magicMouseThreeFingerSwipe": ["direction"],
        "mouseButton": ["button"],
        "modifierClick": ["modifier"]
    ]

    private static let allowedActionPayloadKeys: [String: Set<String>] = [
        "mouseClick": ["_0"],
        "keyboardShortcut": ["keyCode", "modifiers"],
        "media": ["_0"],
        "desktop": ["_0"],
        "browser": ["_0"],
        "window": ["_0"],
        "launchApp": ["bundleID"],
        "openURL": ["_0"],
        "runShortcut": ["name"],
        "typeText": ["_0"]
    ]

    private static func validateJSONStructureBounds(_ data: Data) throws {
        guard !data.isEmpty else {
            throw ConfigError.decodingFailed("Empty JSON payload")
        }
        guard data.count <= AirTouchConfig.maxFileBytes else {
            throw ConfigError.fileTooLarge(data.count)
        }
        var inString = false
        var escaped = false
        var depth = 0
        for byte in data {
            if byte == 0x00 {
                throw ConfigError.decodingFailed("NUL byte in JSON payload")
            }
            if inString {
                if escaped {
                    escaped = false
                } else if byte == 0x5C { // '\'
                    escaped = true
                } else if byte == 0x22 { // '"'
                    inString = false
                }
            } else {
                if byte == 0x22 {
                    inString = true
                } else if byte == 0x7B || byte == 0x5B { // '{' or '['
                    depth += 1
                    if depth > maxJSONNestingDepth {
                        throw ConfigError.decodingFailed("JSON nesting depth exceeds maximum (\(maxJSONNestingDepth))")
                    }
                } else if byte == 0x7D || byte == 0x5D { // '}' or ']'
                    depth -= 1
                    if depth < 0 {
                        throw ConfigError.decodingFailed("Unbalanced JSON delimiters")
                    }
                }
            }
        }
        if inString || depth != 0 {
            throw ConfigError.decodingFailed("Malformed or truncated JSON structure")
        }
        guard String(data: data, encoding: .utf8) != nil else {
            throw ConfigError.decodingFailed("Invalid UTF-8 encoding")
        }
    }

    private static func validateEnumPayloadDict(
        _ rawValue: Any?,
        section: String,
        allowedCases: [String: Set<String>]
    ) throws {
        guard let dict = rawValue as? [String: Any] else { return }
        let unknownCases = Set(dict.keys).subtracting(allowedCases.keys)
        if !unknownCases.isEmpty {
            throw ConfigError.unknownNestedKeys(section: section, keys: unknownCases.sorted())
        }
        guard dict.count == 1, let (caseKey, payload) = dict.first,
              let allowedFields = allowedCases[caseKey] else {
            throw ConfigError.decodingFailed("Invalid enum object at \(section)")
        }
        if let payloadDict = payload as? [String: Any] {
            let unknownFields = Set(payloadDict.keys).subtracting(allowedFields)
            if !unknownFields.isEmpty {
                throw ConfigError.unknownNestedKeys(section: "\(section).\(caseKey)", keys: unknownFields.sorted())
            }
            if caseKey == "keyboardShortcut", let modDict = payloadDict["modifiers"] as? [String: Any] {
                let extraMods = Set(modDict.keys).subtracting(["rawValue"])
                if !extraMods.isEmpty {
                    throw ConfigError.unknownNestedKeys(section: "\(section).keyboardShortcut.modifiers", keys: extraMods.sorted())
                }
            }
        }
    }

    public static func decodeStrict(from data: Data) throws -> AirTouchConfig {
        try validateJSONStructureBounds(data)

        // Strict top-level and recursive nested unknown-key validation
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
                    if let reqModDict = rDict["requiredModifiers"] as? [String: Any] {
                        let extraMods = Set(reqModDict.keys).subtracting(["rawValue"])
                        if !extraMods.isEmpty {
                            throw ConfigError.unknownNestedKeys(section: "rules[\(idx)].requiredModifiers", keys: extraMods.sorted())
                        }
                    }
                    try validateEnumPayloadDict(
                        rDict["trigger"],
                        section: "rules[\(idx)].trigger",
                        allowedCases: allowedTriggerPayloadKeys
                    )
                    try validateEnumPayloadDict(
                        rDict["action"],
                        section: "rules[\(idx)].action",
                        allowedCases: allowedActionPayloadKeys
                    )
                }
            }
        }
        if let rawHotkeys = dict["windowHotkeys"] as? [Any] {
            for (idx, item) in rawHotkeys.enumerated() {
                if let hDict = item as? [String: Any] {
                    let extra = Set(hDict.keys).subtracting(allowedWindowHotkeyKeys)
                    if !extra.isEmpty {
                        throw ConfigError.unknownNestedKeys(section: "windowHotkeys[\(idx)]", keys: extra.sorted())
                    }
                    if let modDict = hDict["modifiers"] as? [String: Any] {
                        let extraMods = Set(modDict.keys).subtracting(["rawValue"])
                        if !extraMods.isEmpty {
                            throw ConfigError.unknownNestedKeys(section: "windowHotkeys[\(idx)].modifiers", keys: extraMods.sorted())
                        }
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
    /// runs full strict validation, resets `launchAtLogin` and `windowHotkeysEnabled`,
    /// and disables all external-execution/text-injection rules (Shortcuts, Open URL, Launch App, Type Text)
    /// until the user explicitly reviews and confirms them.
    public static func importData(_ data: Data) throws -> AirTouchConfig {
        applyImportLock(to: try decodeStrict(from: data))
    }

    /// The import lock applied to any config AirTouch did not write itself (imported profiles and
    /// on-disk configs without a valid integrity MAC). Never removes rules.
    public static func applyImportLock(to config: AirTouchConfig) -> AirTouchConfig {
        var config = config
        config.launchAtLogin = false
        config.windowHotkeysEnabled = false
        for i in config.rules.indices {
            lockImportedRule(&config.rules[i])
        }
        return config
    }

    private static func lockImportedRule(_ rule: inout GestureRule) {
        // Re-enabling a gesture that conflicts with a macOS system gesture is a local decision only.
        rule.overrideSystemConflict = false
        if rule.action.requiresImportConfirmation {
            rule.isEnabled = false
            rule.requiresManualConfirmation = true
        }
    }

    /// Safely merges imported rules into an existing config while preserving local settings,
    /// excluded apps, and security lockdown on all imported external-action rules.
    public static func mergeImported(_ imported: AirTouchConfig, into existing: AirTouchConfig) throws -> AirTouchConfig {
        var merged = existing
        var seenIDs = Set(existing.rules.map(\.id))
        for var rule in imported.rules {
            lockImportedRule(&rule)
            if seenIDs.contains(rule.id) {
                rule.id = UUID()
            }
            guard merged.rules.count < AirTouchConfig.maxRuleCount else {
                throw ConfigError.tooManyRules(merged.rules.count + 1)
            }
            seenIDs.insert(rule.id)
            merged.rules.append(rule)
        }
        try merged.validate()
        return merged
    }

    /// Imports an untrusted external JSON file safely (`O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC`, <= 1 MB)
    /// without pre-loading huge files or hanging on FIFOs, and locks external-execution rules.
    public static func importFile(from url: URL) throws -> AirTouchConfig {
        guard let data = try readBoundedRegularFile(from: url, allowMissing: false, strictOwnership: false) else {
            throw ConfigError.ioFailed("Selected file does not exist")
        }
        return try importData(data)
    }

    /// Exports config atomically with 0600 permissions without altering user's chosen parent folder permissions.
    public static func exportFile(_ config: AirTouchConfig, to url: URL) throws {
        try writeAtomic0600(config, to: url, tightenParentDirPermissions: false, keyProvider: nil)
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

    /// Loads config safely without following symlinks (`O_DIRECTORY | O_NOFOLLOW`), blocking on FIFOs,
    /// trusting group/world-writable files, or trusting files/dirs owned by another UID.
    ///
    /// The config is only trusted as-is when its sidecar HMAC (`config.json.hmac`, keyed by the
    /// per-install Keychain secret) matches the exact bytes on disk. Otherwise it goes through
    /// `applyImportLock`, exactly like an imported profile.
    public static func load(
        from url: URL = defaultConfigURL,
        keyProvider: (any ConfigIntegrityKeyProviding)? = nil
    ) throws -> AirTouchConfig {
        try loadVerified(from: url, keyProvider: keyProvider).config
    }

    /// Like `load`, and also reports whether the integrity check failed (`verified == false`) and,
    /// if so, whether the import lock changed anything (`lockChanged`).
    /// A missing config yields defaults with `verified == true`.
    public static func loadVerified(
        from url: URL = defaultConfigURL,
        keyProvider: (any ConfigIntegrityKeyProviding)? = nil
    ) throws -> (config: AirTouchConfig, verified: Bool, lockChanged: Bool) {
        guard let data = try readBoundedRegularFile(from: url, allowMissing: true, strictOwnership: true) else {
            return (localizedDefaultConfig(), true, false)
        }
        let config = try decodeStrict(from: data)
        let provider = keyProvider ?? ConfigIntegrity.defaultKeyProvider(for: url)
        if ConfigIntegrity.verify(data: data, storedHexMAC: readStoredMAC(for: url), key: provider.integrityKey()) {
            return (config, true, false)
        }
        let locked = applyImportLock(to: config)
        return (locked, false, locked != config)
    }

    /// Reads the sidecar MAC with the same no-symlink / owner / 0600 rules as the config.
    /// Any problem reading it is treated as "no MAC" (fail-safe: the config gets locked).
    private static func readStoredMAC(for url: URL) -> Data? {
        let macURL = url.deletingLastPathComponent()
            .appendingPathComponent(ConfigIntegrity.macFileName(forConfigFileName: url.lastPathComponent))
        return try? readBoundedRegularFile(from: macURL, allowMissing: true, strictOwnership: true)
    }

    /// Default profile with rule names in the user's preferred language (Turkish or English).
    public static func localizedDefaultConfig() -> AirTouchConfig {
        let preferEnglish = !(Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? true)
        return .defaultConfig(preferEnglish: preferEnglish)
    }

    /// Loads the config without ever losing user data:
    /// - decode / validation / schema / size failures: the original file is renamed to
    ///   `config.broken-<timestamp>-<id>.json` (bytes untouched) before defaults are used;
    /// - unsafe file type, foreign ownership, or I/O errors: nothing is touched on disk and the
    ///   caller must not persist until the next launch (`.unreadable`).
    /// - valid config without a valid integrity MAC: the import lock is applied and the locked config
    ///   is saved (and signed) right away, so the user reviews it once (`.lockedUnverified`).
    public static func loadWithRecovery(
        from url: URL = defaultConfigURL,
        keyProvider: (any ConfigIntegrityKeyProviding)? = nil
    ) -> (config: AirTouchConfig, outcome: ConfigLoadOutcome) {
        do {
            let (config, verified, lockChanged) = try loadVerified(from: url, keyProvider: keyProvider)
            if verified {
                return (config, .loaded)
            }
            // Re-sign the locked config so the review happens once. If saving fails, the next launch
            // simply locks again; nothing is lost because no rule is ever removed.
            try? save(config, to: url, keyProvider: keyProvider)
            guard lockChanged else {
                return (config, .loaded)
            }
            let lockedCount = config.rules.filter(\.requiresManualConfirmation).count
            return (config, .lockedUnverified(lockedRuleCount: lockedCount))
        } catch let error as ConfigError {
            switch error {
            case .unsafeFileType, .ioFailed:
                return (localizedDefaultConfig(), .unreadable(reason: "\(error)"))
            default:
                do {
                    let backupName = try moveAsideBrokenConfig(at: url)
                    return (localizedDefaultConfig(), .recoveredFromBackup(backupFileName: backupName))
                } catch {
                    return (localizedDefaultConfig(), .unreadable(reason: "\(error)"))
                }
            }
        } catch {
            return (localizedDefaultConfig(), .unreadable(reason: "\(error)"))
        }
    }

    /// Renames an unusable config to a unique backup name inside the same directory using
    /// descriptor-relative syscalls (no symlink following, owner-checked, never overwrites).
    static func moveAsideBrokenConfig(at url: URL) throws -> String {
        let (dirPath, fileName) = try validatedFileName(from: url)
        let dirFD = open(dirPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else {
            throw ConfigError.ioFailed("open failed on config dir (errno \(errno))")
        }
        defer { close(dirFD) }

        var dirStat = stat()
        guard fstat(dirFD, &dirStat) == 0,
              (dirStat.st_mode & S_IFMT) == S_IFDIR,
              dirStat.st_uid == geteuid() else {
            throw ConfigError.unsafeFileType
        }
        var fileStat = stat()
        guard fstatat(dirFD, fileName, &fileStat, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw ConfigError.ioFailed("fstatat failed on config (errno \(errno))")
        }
        guard (fileStat.st_mode & S_IFMT) == S_IFREG, fileStat.st_uid == geteuid() else {
            throw ConfigError.unsafeFileType
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let shortID = UUID().uuidString.prefix(8).lowercased()
        let backupName = "config.broken-\(stamp)-\(shortID).json"

        // renameatx_np(RENAME_EXCL) never replaces an existing file.
        guard renameatx_np(dirFD, fileName, dirFD, backupName, UInt32(RENAME_EXCL)) == 0 else {
            throw ConfigError.ioFailed("renameat failed while backing up config (errno \(errno))")
        }
        _ = fchmodat(dirFD, backupName, 0o600, AT_SYMLINK_NOFOLLOW)
        _ = fsync(dirFD)
        return backupName
    }

    /// Writes config atomically via descriptor-relative (`openat`/`renameat`) syscalls with strict 0600 permissions
    /// and anti-symlink/anti-TOCTOU parent directory verification.
    /// Also writes `config.json.hmac` (HMAC-SHA256 of the exact bytes written, keyed by the per-install
    /// Keychain secret) so `load` can tell AirTouch's own writes from files planted by other processes.
    public static func save(
        _ config: AirTouchConfig,
        to url: URL = defaultConfigURL,
        keyProvider: (any ConfigIntegrityKeyProviding)? = nil
    ) throws {
        try writeAtomic0600(
            config,
            to: url,
            tightenParentDirPermissions: true,
            keyProvider: keyProvider ?? ConfigIntegrity.defaultKeyProvider(for: url)
        )
    }

    private static func validatedFileName(from url: URL) throws -> (dirPath: String, fileName: String) {
        let fileName = url.lastPathComponent
        guard !fileName.isEmpty,
              fileName != ".",
              fileName != "..",
              !fileName.contains("/"),
              !fileName.contains("\0") else {
            throw ConfigError.unsafeFileType
        }
        let dirPath = url.deletingLastPathComponent().path
        guard !dirPath.isEmpty, !dirPath.contains("\0") else {
            throw ConfigError.unsafeFileType
        }
        return (dirPath, fileName)
    }

    private static func readBoundedRegularFile(
        from url: URL,
        allowMissing: Bool,
        strictOwnership: Bool
    ) throws -> Data? {
        let (dirPath, fileName) = try validatedFileName(from: url)

        let dirFD = open(dirPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if dirFD < 0 {
            if errno == ENOENT && allowMissing {
                return nil
            }
            if errno == ELOOP || errno == ENOTDIR {
                throw ConfigError.unsafeFileType
            }
            throw ConfigError.ioFailed("Failed opening config directory (errno \(errno))")
        }
        defer { close(dirFD) }

        var dirStat = stat()
        guard fstat(dirFD, &dirStat) == 0 else {
            throw ConfigError.ioFailed("fstat failed on config dir (errno \(errno))")
        }
        guard (dirStat.st_mode & S_IFMT) == S_IFDIR else {
            throw ConfigError.unsafeFileType
        }
        if strictOwnership && dirStat.st_uid != geteuid() {
            throw ConfigError.unsafeFileType
        }

        let fd = openat(dirFD, fileName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 {
            if errno == ENOENT && allowMissing {
                return nil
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
        guard st.st_uid == geteuid() else {
            throw ConfigError.unsafeFileType
        }
        if strictOwnership && (st.st_mode & 0o022) != 0 {
            throw ConfigError.unsafeFileType
        }
        guard st.st_size >= 0, st.st_size <= off_t(AirTouchConfig.maxFileBytes) else {
            throw ConfigError.fileTooLarge(Int(clamping: st.st_size))
        }

        let currentFlags = fcntl(fd, F_GETFL)
        if currentFlags >= 0 {
            _ = fcntl(fd, F_SETFL, currentFlags & ~O_NONBLOCK)
        }

        let fileSize = Int(st.st_size)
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
        return data
    }

    private static func writeAtomic0600(
        _ config: AirTouchConfig,
        to url: URL,
        tightenParentDirPermissions: Bool,
        keyProvider: (any ConfigIntegrityKeyProviding)?
    ) throws {
        let data = try encode(config)
        let (dirPath, fileName) = try validatedFileName(from: url)
        let dirURL = url.deletingLastPathComponent()
        let fm = FileManager.default

        var dirFD = open(dirPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if dirFD < 0 {
            if errno == ELOOP || errno == ENOTDIR {
                throw ConfigError.unsafeFileType
            }
            guard errno == ENOENT else {
                throw ConfigError.ioFailed("open failed on config dir (errno \(errno))")
            }
            try fm.createDirectory(at: dirURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            dirFD = open(dirPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if dirFD < 0 {
                if errno == ELOOP || errno == ENOTDIR {
                    throw ConfigError.unsafeFileType
                }
                throw ConfigError.ioFailed("open failed after creating config dir (errno \(errno))")
            }
        }
        defer { close(dirFD) }

        var dirStat = stat()
        guard fstat(dirFD, &dirStat) == 0 else {
            throw ConfigError.ioFailed("fstat failed on config dir (errno \(errno))")
        }
        guard (dirStat.st_mode & S_IFMT) == S_IFDIR else {
            throw ConfigError.unsafeFileType
        }
        if tightenParentDirPermissions {
            guard dirStat.st_uid == geteuid() else {
                throw ConfigError.unsafeFileType
            }
            guard fchmod(dirFD, 0o700) == 0 else {
                throw ConfigError.ioFailed("fchmod failed on config dir (errno \(errno))")
            }
        }

        var dstStat = stat()
        if fstatat(dirFD, fileName, &dstStat, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (dstStat.st_mode & S_IFMT) == S_IFREG else {
                throw ConfigError.unsafeFileType
            }
            if tightenParentDirPermissions && dstStat.st_uid != geteuid() {
                throw ConfigError.unsafeFileType
            }
        } else if errno != ENOENT {
            throw ConfigError.ioFailed("fstatat failed on config target (errno \(errno))")
        }

        try writeFileAtomic0600(data, dirFD: dirFD, fileName: fileName)

        guard let keyProvider else { return }
        let macName = ConfigIntegrity.macFileName(forConfigFileName: fileName)
        if let key = keyProvider.integrityKey() {
            let macData = ConfigIntegrity.encodeMAC(ConfigIntegrity.mac(for: data, key: key))
            try writeFileAtomic0600(macData, dirFD: dirFD, fileName: macName)
        } else {
            // No key available: drop any stale MAC so the next load locks instead of trusting it.
            _ = unlinkat(dirFD, macName, 0)
        }
    }

    /// Writes `data` to a fresh `O_EXCL | O_NOFOLLOW` temp file in `dirFD` with mode 0600, fsyncs it,
    /// then `renameat`s it over `fileName` (which must be a regular file if it exists).
    private static func writeFileAtomic0600(_ data: Data, dirFD: Int32, fileName: String) throws {
        var dstStat = stat()
        if fstatat(dirFD, fileName, &dstStat, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (dstStat.st_mode & S_IFMT) == S_IFREG else {
                throw ConfigError.unsafeFileType
            }
        } else if errno != ENOENT {
            throw ConfigError.ioFailed("fstatat failed on target (errno \(errno))")
        }

        let tempName = ".config.\(UUID().uuidString).tmp"
        let fd = openat(dirFD, tempName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            throw ConfigError.ioFailed("Failed to create temp config file (errno \(errno))")
        }

        var writeOK = true
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: totalWritten), rawBuf.count - totalWritten)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeOK = false
                    break
                }
                if n == 0 {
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
            unlinkat(dirFD, tempName, 0)
            throw ConfigError.ioFailed("Failed writing/syncing temp config file")
        }

        guard renameat(dirFD, tempName, dirFD, fileName) == 0 else {
            let err = errno
            unlinkat(dirFD, tempName, 0)
            throw ConfigError.ioFailed("Atomic renameat failed (errno \(err))")
        }
        _ = fsync(dirFD)
    }
}
