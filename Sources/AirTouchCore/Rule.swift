import Foundation

public struct GestureRule: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var trigger: GestureTrigger
    public var action: Action
    public var appBundleID: String?
    public var isEnabled: Bool
    public var requiresManualConfirmation: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        trigger: GestureTrigger,
        action: Action,
        appBundleID: String? = nil,
        isEnabled: Bool = true,
        requiresManualConfirmation: Bool = false
    ) {
        self.id = id
        self.name = name
        self.trigger = trigger
        self.action = action
        self.appBundleID = appBundleID
        self.isEnabled = isEnabled
        self.requiresManualConfirmation = requiresManualConfirmation
    }

    public static func validatedName(_ raw: String) -> String? {
        Action.validatedDisplayLabel(raw, maxLength: 120)
    }

    public var isValid: Bool {
        guard Self.validatedName(name) != nil else { return false }
        guard trigger.isValid, action.isValid else { return false }
        if let bid = appBundleID {
            guard Action.validatedBundleID(bid) != nil else { return false }
        }
        return true
    }
}

public struct SensitivitySettings: Codable, Sendable, Equatable {
    public var tapMaxDuration: Double
    public var tapMaxMovement: Float
    public var swipeMinDistance: Float
    public var swipeDirectionRatio: Float
    public var pinchMinScaleDelta: Float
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
        self.tipTapMaxDuration = tipTapMaxDuration
        self.holdMinDuration = holdMinDuration
        self.cooldownDuration = cooldownDuration
        self.cornerSize = cornerSize
        self.windowGap = windowGap
    }

    public var isValid: Bool {
        tapMaxDuration.isFinite && tapMaxDuration >= 0.08 && tapMaxDuration <= 0.60 &&
        tapMaxMovement.isFinite && tapMaxMovement >= 0.01 && tapMaxMovement <= 0.15 &&
        swipeMinDistance.isFinite && swipeMinDistance >= 0.05 && swipeMinDistance <= 0.35 &&
        swipeDirectionRatio.isFinite && swipeDirectionRatio >= 1.1 && swipeDirectionRatio <= 4.0 &&
        pinchMinScaleDelta.isFinite && pinchMinScaleDelta >= 0.08 && pinchMinScaleDelta <= 0.50 &&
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

public struct RuleMatcher: Sendable {
    public var rules: [GestureRule]
    public var excludedAppBundleIDs: Set<String>
    public var pauseInFullScreen: Bool

    public init(
        rules: [GestureRule],
        excludedAppBundleIDs: Set<String> = [],
        pauseInFullScreen: Bool = true
    ) {
        self.rules = rules
        self.excludedAppBundleIDs = excludedAppBundleIDs
        self.pauseInFullScreen = pauseInFullScreen
    }

    public func match(
        trigger: GestureTrigger,
        frontmostBundleID: String?,
        isFullScreen: Bool,
        isPaused: Bool,
        systemPreferences: SystemTrackpadPreferences
    ) -> GestureRule? {
        guard !isPaused else { return nil }
        if pauseInFullScreen && isFullScreen {
            return nil
        }
        if let bid = frontmostBundleID, excludedAppBundleIDs.contains(bid) {
            return nil
        }
        // Locked system-conflicting gestures never fire until user disables conflicting macOS setting.
        if ConflictDetector.evaluate(trigger: trigger, preferences: systemPreferences).severity == .locked {
            return nil
        }

        // 1. Per-app override has strict priority over global rules
        if let bid = frontmostBundleID {
            if let perApp = rules.first(where: {
                $0.isEnabled && !$0.requiresManualConfirmation &&
                $0.appBundleID == bid && $0.trigger == trigger
            }) {
                return perApp
            }
        }

        // 2. Global fallback
        return rules.first(where: {
            $0.isEnabled && !$0.requiresManualConfirmation &&
            $0.appBundleID == nil && $0.trigger == trigger
        })
    }

    public func match(
        recognition: RecognitionMatch,
        frontmostBundleID: String?,
        isFullScreen: Bool,
        isPaused: Bool,
        systemPreferences: SystemTrackpadPreferences
    ) -> GestureRule? {
        if let primaryRule = match(
            trigger: recognition.primary,
            frontmostBundleID: frontmostBundleID,
            isFullScreen: isFullScreen,
            isPaused: isPaused,
            systemPreferences: systemPreferences
        ) {
            return primaryRule
        }
        if let fallback = recognition.fallback {
            return match(
                trigger: fallback,
                frontmostBundleID: frontmostBundleID,
                isFullScreen: isFullScreen,
                isPaused: isPaused,
                systemPreferences: systemPreferences
            )
        }
        return nil
    }
}
