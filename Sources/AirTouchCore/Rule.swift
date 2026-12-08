import Foundation

public enum HapticStrength: String, Codable, Sendable, CaseIterable, Hashable {
    case light
    case medium
    case strong
}

public struct GestureRule: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var trigger: GestureTrigger
    public var action: Action
    public var appBundleID: String?
    public var requiredModifiers: KeyModifiers
    public var overrideSystemConflict: Bool
    public var isEnabled: Bool
    public var requiresManualConfirmation: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        trigger: GestureTrigger,
        action: Action,
        appBundleID: String? = nil,
        requiredModifiers: KeyModifiers = [],
        overrideSystemConflict: Bool = false,
        isEnabled: Bool = true,
        requiresManualConfirmation: Bool = false
    ) {
        self.id = id
        self.name = name
        self.trigger = trigger
        self.action = action
        self.appBundleID = appBundleID
        self.requiredModifiers = requiredModifiers
        self.overrideSystemConflict = overrideSystemConflict
        self.isEnabled = isEnabled
        self.requiresManualConfirmation = requiresManualConfirmation
    }

    enum CodingKeys: String, CodingKey {
        case id, name, trigger, action, appBundleID
        case requiredModifiers, overrideSystemConflict
        case isEnabled, requiresManualConfirmation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        trigger = try c.decode(GestureTrigger.self, forKey: .trigger)
        action = try c.decode(Action.self, forKey: .action)
        appBundleID = try c.decodeIfPresent(String.self, forKey: .appBundleID)
        requiredModifiers = try c.decodeIfPresent(KeyModifiers.self, forKey: .requiredModifiers) ?? []
        overrideSystemConflict = try c.decodeIfPresent(Bool.self, forKey: .overrideSystemConflict) ?? false
        isEnabled = try c.decode(Bool.self, forKey: .isEnabled)
        requiresManualConfirmation = try c.decode(Bool.self, forKey: .requiresManualConfirmation)
    }

    public static func validatedName(_ raw: String) -> String? {
        Action.validatedDisplayLabel(raw, maxLength: 120)
    }

    public var isValid: Bool {
        guard Self.validatedName(name) != nil else { return false }
        guard trigger.isValid, action.isValid, requiredModifiers.isValid else { return false }
        if let bid = appBundleID {
            guard Action.validatedBundleID(bid) != nil else { return false }
        }
        return true
    }
}

public struct WindowHotkeyBinding: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var action: WindowAction
    public var keyCode: UInt16
    public var modifiers: KeyModifiers
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        action: WindowAction,
        keyCode: UInt16,
        modifiers: KeyModifiers,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.action = action
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.isEnabled = isEnabled
    }

    public var isValid: Bool {
        keyCode <= 0x7F && modifiers.isValid && !modifiers.isEmpty
    }

    /// Classic Rectangle / Multitouch default keyboard shortcut map (⌃⌥ + arrows/keys).
    public static func defaultBindings() -> [WindowHotkeyBinding] {
        let ctrlOpt: KeyModifiers = [.control, .option]
        let ctrlOptCmd: KeyModifiers = [.control, .option, .command]
        return [
            WindowHotkeyBinding(action: .leftHalf, keyCode: 123, modifiers: ctrlOpt),          // ⌃⌥←
            WindowHotkeyBinding(action: .rightHalf, keyCode: 124, modifiers: ctrlOpt),         // ⌃⌥→
            WindowHotkeyBinding(action: .topHalf, keyCode: 126, modifiers: ctrlOpt),           // ⌃⌥↑
            WindowHotkeyBinding(action: .bottomHalf, keyCode: 125, modifiers: ctrlOpt),        // ⌃⌥↓
            WindowHotkeyBinding(action: .maximize, keyCode: 36, modifiers: ctrlOpt),           // ⌃⌥↩
            WindowHotkeyBinding(action: .almostMaximize, keyCode: 0, modifiers: ctrlOpt),      // ⌃⌥A
            WindowHotkeyBinding(action: .center, keyCode: 8, modifiers: ctrlOpt),              // ⌃⌥C
            WindowHotkeyBinding(action: .topLeftQuarter, keyCode: 32, modifiers: ctrlOpt),     // ⌃⌥U
            WindowHotkeyBinding(action: .topRightQuarter, keyCode: 34, modifiers: ctrlOpt),    // ⌃⌥I
            WindowHotkeyBinding(action: .bottomLeftQuarter, keyCode: 38, modifiers: ctrlOpt),  // ⌃⌥J
            WindowHotkeyBinding(action: .bottomRightQuarter, keyCode: 40, modifiers: ctrlOpt), // ⌃⌥K
            WindowHotkeyBinding(action: .leftThird, keyCode: 2, modifiers: ctrlOpt),           // ⌃⌥D
            WindowHotkeyBinding(action: .centerThird, keyCode: 3, modifiers: ctrlOpt),         // ⌃⌥F
            WindowHotkeyBinding(action: .rightThird, keyCode: 5, modifiers: ctrlOpt),          // ⌃⌥G
            WindowHotkeyBinding(action: .makeLarger, keyCode: 24, modifiers: ctrlOpt),         // ⌃⌥=
            WindowHotkeyBinding(action: .makeSmaller, keyCode: 27, modifiers: ctrlOpt),        // ⌃⌥-
            WindowHotkeyBinding(action: .nextDisplay, keyCode: 124, modifiers: ctrlOptCmd),    // ⌃⌥⌘→
            WindowHotkeyBinding(action: .previousDisplay, keyCode: 123, modifiers: ctrlOptCmd),// ⌃⌥⌘←
            WindowHotkeyBinding(action: .undo, keyCode: 51, modifiers: ctrlOpt)                // ⌃⌥⌫
        ]
    }
}

public struct SensitivitySettings: Codable, Sendable, Equatable {
    public var tapMaxDuration: Double
    public var tapMaxMovement: Float
    public var swipeMinDistance: Float
    public var swipeDirectionRatio: Float
    public var pinchMinScaleDelta: Float
    public var rotateMinAngle: Float
    public var tipTapMaxDuration: Double
    public var holdMinDuration: Double
    public var cooldownDuration: Double
    public var cornerSize: Float
    public var windowGap: Double

    public static let `default` = SensitivitySettings(
        tapMaxDuration: 0.24,
        tapMaxMovement: 0.045,
        swipeMinDistance: 0.13,
        swipeDirectionRatio: 1.7,
        pinchMinScaleDelta: 0.18,
        rotateMinAngle: 0.32,
        tipTapMaxDuration: 0.24,
        holdMinDuration: 0.45,
        cooldownDuration: 0.24,
        cornerSize: 0.18,
        windowGap: 0.0
    )

    public init(
        tapMaxDuration: Double = 0.24,
        tapMaxMovement: Float = 0.045,
        swipeMinDistance: Float = 0.13,
        swipeDirectionRatio: Float = 1.7,
        pinchMinScaleDelta: Float = 0.18,
        rotateMinAngle: Float = 0.32,
        tipTapMaxDuration: Double = 0.24,
        holdMinDuration: Double = 0.45,
        cooldownDuration: Double = 0.24,
        cornerSize: Float = 0.18,
        windowGap: Double = 0.0
    ) {
        self.tapMaxDuration = tapMaxDuration
        self.tapMaxMovement = tapMaxMovement
        self.swipeMinDistance = swipeMinDistance
        self.swipeDirectionRatio = swipeDirectionRatio
        self.pinchMinScaleDelta = pinchMinScaleDelta
        self.rotateMinAngle = rotateMinAngle
        self.tipTapMaxDuration = tipTapMaxDuration
        self.holdMinDuration = holdMinDuration
        self.cooldownDuration = cooldownDuration
        self.cornerSize = cornerSize
        self.windowGap = windowGap
    }

    enum CodingKeys: String, CodingKey {
        case tapMaxDuration, tapMaxMovement, swipeMinDistance, swipeDirectionRatio
        case pinchMinScaleDelta, rotateMinAngle, tipTapMaxDuration, holdMinDuration
        case cooldownDuration, cornerSize, windowGap
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tapMaxDuration = try c.decode(Double.self, forKey: .tapMaxDuration)
        tapMaxMovement = try c.decode(Float.self, forKey: .tapMaxMovement)
        swipeMinDistance = try c.decode(Float.self, forKey: .swipeMinDistance)
        swipeDirectionRatio = try c.decode(Float.self, forKey: .swipeDirectionRatio)
        pinchMinScaleDelta = try c.decode(Float.self, forKey: .pinchMinScaleDelta)
        rotateMinAngle = try c.decodeIfPresent(Float.self, forKey: .rotateMinAngle) ?? 0.32
        tipTapMaxDuration = try c.decode(Double.self, forKey: .tipTapMaxDuration)
        holdMinDuration = try c.decode(Double.self, forKey: .holdMinDuration)
        cooldownDuration = try c.decode(Double.self, forKey: .cooldownDuration)
        cornerSize = try c.decode(Float.self, forKey: .cornerSize)
        windowGap = try c.decode(Double.self, forKey: .windowGap)
    }

    public var isValid: Bool {
        tapMaxDuration.isFinite && tapMaxDuration >= 0.08 && tapMaxDuration <= 0.60 &&
        tapMaxMovement.isFinite && tapMaxMovement >= 0.01 && tapMaxMovement <= 0.15 &&
        swipeMinDistance.isFinite && swipeMinDistance >= 0.05 && swipeMinDistance <= 0.35 &&
        swipeDirectionRatio.isFinite && swipeDirectionRatio >= 1.1 && swipeDirectionRatio <= 4.0 &&
        pinchMinScaleDelta.isFinite && pinchMinScaleDelta >= 0.08 && pinchMinScaleDelta <= 0.50 &&
        rotateMinAngle.isFinite && rotateMinAngle >= 0.12 && rotateMinAngle <= 1.00 &&
        tipTapMaxDuration.isFinite && tipTapMaxDuration >= 0.08 && tipTapMaxDuration <= 0.50 &&
        holdMinDuration.isFinite && holdMinDuration >= 0.25 && holdMinDuration <= 1.50 &&
        cooldownDuration.isFinite && cooldownDuration >= 0.05 && cooldownDuration <= 1.00 &&
        cornerSize.isFinite && cornerSize >= 0.08 && cornerSize <= 0.30 &&
        windowGap.isFinite && windowGap >= 0.0 && windowGap <= 40.0
    }
}

public struct RecognitionMatch: Sendable, Equatable {
    public let primary: GestureTrigger
    public let fallback: GestureTrigger?
    public let recognitionTimestamp: Double

    public init(primary: GestureTrigger, fallback: GestureTrigger? = nil, recognitionTimestamp: Double) {
        self.primary = primary
        self.fallback = fallback
        self.recognitionTimestamp = recognitionTimestamp
    }
}

/// O(1) indexed rule resolver: pre-indexes active global and per-app rules by `(trigger, requiredModifiers)`
/// at construction so hot-path recognition, ClickTap matching, and 2-finger scroll suppression
/// require zero heap allocations and constant time.
public struct RuleMatcher: Sendable {
    private struct IndexKey: Hashable, Sendable {
        let trigger: GestureTrigger
        let modifiers: KeyModifiers
    }

    public var rules: [GestureRule] {
        didSet { rebuildIndex() }
    }
    public var excludedAppBundleIDs: Set<String>
    public var pauseInFullScreen: Bool

    private var globalIndex: [IndexKey: GestureRule] = [:]
    private var perAppIndex: [IndexKey: [String: GestureRule]] = [:]
    private var twoFingerSwipeModifierSets: Set<KeyModifiers> = []
    private var twoFingerTapModifierSets: Set<KeyModifiers> = []
    private var twoFingerHoldModifierSets: Set<KeyModifiers> = []
    public private(set) var hasEnabledTwoFingerScrollRules: Bool = false
    public private(set) var hasEnabledTwoFingerTapRules: Bool = false
    public private(set) var hasEnabledTwoFingerHoldRules: Bool = false

    public init(
        rules: [GestureRule],
        excludedAppBundleIDs: Set<String> = [],
        pauseInFullScreen: Bool = false
    ) {
        self.rules = rules
        self.excludedAppBundleIDs = excludedAppBundleIDs
        self.pauseInFullScreen = pauseInFullScreen
        self.rebuildIndex()
    }

    private mutating func rebuildIndex() {
        globalIndex.removeAll(keepingCapacity: true)
        perAppIndex.removeAll(keepingCapacity: true)
        twoFingerSwipeModifierSets.removeAll(keepingCapacity: true)
        twoFingerTapModifierSets.removeAll(keepingCapacity: true)
        twoFingerHoldModifierSets.removeAll(keepingCapacity: true)
        hasEnabledTwoFingerScrollRules = false
        hasEnabledTwoFingerTapRules = false
        hasEnabledTwoFingerHoldRules = false

        for rule in rules where rule.isEnabled && !rule.requiresManualConfirmation {
            switch rule.trigger {
            case .trackpadSwipe(let f, _) where f == 2:
                hasEnabledTwoFingerScrollRules = true
                twoFingerSwipeModifierSets.insert(rule.requiredModifiers)
            case .trackpadTap(let f) where f == 2:
                hasEnabledTwoFingerTapRules = true
                twoFingerTapModifierSets.insert(rule.requiredModifiers)
            case .trackpadHold(let f) where f == 2:
                hasEnabledTwoFingerHoldRules = true
                twoFingerHoldModifierSets.insert(rule.requiredModifiers)
            default:
                break
            }
            let key = IndexKey(trigger: rule.trigger, modifiers: rule.requiredModifiers)
            if let bid = rule.appBundleID {
                var byApp = perAppIndex[key] ?? [:]
                if byApp[bid] == nil {
                    byApp[bid] = rule
                    perAppIndex[key] = byApp
                }
            } else if globalIndex[key] == nil {
                globalIndex[key] = rule
            }
        }
    }

    public func hasTwoFingerSwipeRule(forModifiers modifiers: KeyModifiers) -> Bool {
        twoFingerSwipeModifierSets.contains(modifiers)
    }

    public func hasTwoFingerTapRule(forModifiers modifiers: KeyModifiers) -> Bool {
        twoFingerTapModifierSets.contains(modifiers)
    }

    public func hasTwoFingerHoldRule(forModifiers modifiers: KeyModifiers) -> Bool {
        twoFingerHoldModifierSets.contains(modifiers)
    }

    /// Returns rule IDs that share an identical `(trigger, requiredModifiers, appBundleID)` with another enabled rule.
    public static func duplicateRuleIDs(in rules: [GestureRule]) -> Set<UUID> {
        struct ScopeKey: Hashable {
            let trigger: GestureTrigger
            let modifiers: KeyModifiers
            let bundleID: String?
        }
        var groups: [ScopeKey: [UUID]] = [:]
        for rule in rules where rule.isEnabled && !rule.requiresManualConfirmation {
            let key = ScopeKey(trigger: rule.trigger, modifiers: rule.requiredModifiers, bundleID: rule.appBundleID)
            groups[key, default: []].append(rule.id)
        }
        var dupes = Set<UUID>()
        for (_, ids) in groups where ids.count > 1 {
            dupes.formUnion(ids)
        }
        return dupes
    }

    private static func isTwoFingerTrackpadTrigger(_ trigger: GestureTrigger) -> Bool {
        switch trigger {
        case .trackpadTap(let f), .trackpadClick(let f), .trackpadSwipe(let f, _),
             .trackpadPinch(let f, _), .trackpadRotate(let f, _), .trackpadHold(let f):
            return f == 2
        default:
            return false
        }
    }

    private func lookupCandidate(
        trigger: GestureTrigger,
        modifiers: KeyModifiers,
        frontmostBundleID: String?,
        systemPreferences: SystemTrackpadPreferences
    ) -> GestureRule? {
        let key = IndexKey(trigger: trigger, modifiers: modifiers)

        func isAllowed(_ rule: GestureRule) -> Bool {
            if !rule.requiredModifiers.isEmpty || rule.overrideSystemConflict {
                return true
            }
            return ConflictDetector.evaluate(trigger: trigger, preferences: systemPreferences).severity != .locked
        }

        // 1. O(1) per-app override has strict priority over global rules
        if let bid = frontmostBundleID, let perApp = perAppIndex[key]?[bid], isAllowed(perApp) {
            return perApp
        }

        // 2. O(1) global fallback
        if let global = globalIndex[key], isAllowed(global) {
            return global
        }
        return nil
    }

    public func match(
        trigger: GestureTrigger,
        frontmostBundleID: String?,
        isFullScreen: Bool,
        isPaused: Bool,
        systemPreferences: SystemTrackpadPreferences,
        activeModifiers: KeyModifiers = []
    ) -> GestureRule? {
        guard !isPaused else { return nil }
        if pauseInFullScreen && isFullScreen {
            return nil
        }
        if let bid = frontmostBundleID, excludedAppBundleIDs.contains(bid) {
            return nil
        }

        // Exact modifier match first (e.g. Option + 2-Finger Swipe, or unmodified rule when no modifiers held)
        if let exact = lookupCandidate(
            trigger: trigger,
            modifiers: activeModifiers,
            frontmostBundleID: frontmostBundleID,
            systemPreferences: systemPreferences
        ) {
            return exact
        }

        // For 3+ finger / non-2F triggers, fall back to unmodified rule if user happens to hold a modifier
        // (2-finger unmodified rules never fire while holding modifiers so Cmd+Scroll zoom stays untouched).
        if !activeModifiers.isEmpty && !Self.isTwoFingerTrackpadTrigger(trigger) {
            return lookupCandidate(
                trigger: trigger,
                modifiers: [],
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            )
        }

        return nil
    }

    public func match(
        recognition: RecognitionMatch,
        frontmostBundleID: String?,
        isFullScreen: Bool,
        isPaused: Bool,
        systemPreferences: SystemTrackpadPreferences,
        activeModifiers: KeyModifiers = []
    ) -> GestureRule? {
        if let primaryRule = match(
            trigger: recognition.primary,
            frontmostBundleID: frontmostBundleID,
            isFullScreen: isFullScreen,
            isPaused: isPaused,
            systemPreferences: systemPreferences,
            activeModifiers: activeModifiers
        ) {
            return primaryRule
        }
        if let fallback = recognition.fallback {
            return match(
                trigger: fallback,
                frontmostBundleID: frontmostBundleID,
                isFullScreen: isFullScreen,
                isPaused: isPaused,
                systemPreferences: systemPreferences,
                activeModifiers: activeModifiers
            )
        }
        return nil
    }

    /// Axis-aware O(1) check for ClickTap: returns true if a continuous 2-finger trackpad scroll event
    /// along `(deltaX, deltaY)` should be suppressed because a matching 2-finger Swipe rule is active.
    public func shouldSuppressTwoFingerScroll(
        deltaX: Double,
        deltaY: Double,
        activeModifiers: KeyModifiers,
        frontmostBundleID: String?,
        isFullScreen: Bool,
        isPaused: Bool,
        systemPreferences: SystemTrackpadPreferences
    ) -> Bool {
        guard hasEnabledTwoFingerScrollRules, !isPaused else { return false }
        if pauseInFullScreen && isFullScreen { return false }
        if let bid = frontmostBundleID, excludedAppBundleIDs.contains(bid) { return false }

        let absX = abs(deltaX)
        let absY = abs(deltaY)

        if absX == 0 && absY == 0 {
            let hasHoriz = lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .left),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil || lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .right),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil
            let hasVert = lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .up),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil || lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .down),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil
            // If user holds a modifier key (e.g. Option), suppress Began packet if any 2F swipe matches.
            // Without modifiers, only suppress zero-delta Began if BOTH axes are mapped so native scrolling on the unmapped axis stays smooth.
            return !activeModifiers.isEmpty ? (hasHoriz || hasVert) : (hasHoriz && hasVert)
        }

        // Only suppress the dominant axis so e.g. mapping Left/Right 2F swipe preserves vertical scrolling!
        if absX > absY {
            return lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .left),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil || lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .right),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil
        } else {
            return lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .up),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil || lookupCandidate(
                trigger: .trackpadSwipe(fingers: 2, direction: .down),
                modifiers: activeModifiers,
                frontmostBundleID: frontmostBundleID,
                systemPreferences: systemPreferences
            ) != nil
        }
    }
}
