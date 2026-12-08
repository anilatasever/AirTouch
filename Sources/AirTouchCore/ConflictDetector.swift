import Foundation

public struct SystemTrackpadPreferences: Sendable, Equatable {
    public var tapToClick: Bool
    public var twoFingerRightClick: Bool
    public var twoFingerDoubleTap: Bool
    public var threeFingerDrag: Bool
    public var threeFingerHorizSwipe: Bool
    public var threeFingerVertSwipe: Bool
    public var threeFingerTap: Bool
    public var fourFingerHorizSwipe: Bool
    public var fourFingerVertSwipe: Bool
    public var fourFingerPinch: Bool
    public var fiveFingerPinch: Bool
    public var twoFingerPinch: Bool
    public var magicMouseHorizSwipe: Bool
    public var magicMouseDoubleTap: Bool
    public var trackpadRotate: Bool

    public static let allFree = SystemTrackpadPreferences(
        tapToClick: false,
        twoFingerRightClick: false,
        twoFingerDoubleTap: false,
        threeFingerDrag: false,
        threeFingerHorizSwipe: false,
        threeFingerVertSwipe: false,
        threeFingerTap: false,
        fourFingerHorizSwipe: false,
        fourFingerVertSwipe: false,
        fourFingerPinch: false,
        fiveFingerPinch: false,
        twoFingerPinch: false,
        magicMouseHorizSwipe: false,
        magicMouseDoubleTap: false,
        trackpadRotate: false
    )

    public init(
        tapToClick: Bool,
        twoFingerRightClick: Bool,
        twoFingerDoubleTap: Bool,
        threeFingerDrag: Bool,
        threeFingerHorizSwipe: Bool,
        threeFingerVertSwipe: Bool,
        threeFingerTap: Bool,
        fourFingerHorizSwipe: Bool,
        fourFingerVertSwipe: Bool,
        fourFingerPinch: Bool,
        fiveFingerPinch: Bool,
        twoFingerPinch: Bool,
        magicMouseHorizSwipe: Bool,
        magicMouseDoubleTap: Bool,
        trackpadRotate: Bool = false
    ) {
        self.tapToClick = tapToClick
        self.twoFingerRightClick = twoFingerRightClick
        self.twoFingerDoubleTap = twoFingerDoubleTap
        self.threeFingerDrag = threeFingerDrag
        self.threeFingerHorizSwipe = threeFingerHorizSwipe
        self.threeFingerVertSwipe = threeFingerVertSwipe
        self.threeFingerTap = threeFingerTap
        self.fourFingerHorizSwipe = fourFingerHorizSwipe
        self.fourFingerVertSwipe = fourFingerVertSwipe
        self.fourFingerPinch = fourFingerPinch
        self.fiveFingerPinch = fiveFingerPinch
        self.twoFingerPinch = twoFingerPinch
        self.magicMouseHorizSwipe = magicMouseHorizSwipe
        self.magicMouseDoubleTap = magicMouseDoubleTap
        self.trackpadRotate = trackpadRotate
    }

    /// Reads current macOS trackpad and Magic Mouse preferences (read-only, no extra permissions).
    public static func readCurrent() -> SystemTrackpadPreferences {
        let tp = UserDefaults(suiteName: "com.apple.AppleMultitouchTrackpad")
        let btTp = UserDefaults(suiteName: "com.apple.driver.AppleBluetoothMultitouch.trackpad")
        let mm = UserDefaults(suiteName: "com.apple.driver.AppleBluetoothMultitouch.mouse")

        func intVal(_ key: String, in primary: UserDefaults?, fallback: UserDefaults? = nil) -> Int {
            if let obj = primary?.object(forKey: key) as? NSNumber {
                return obj.intValue
            }
            if let obj = fallback?.object(forKey: key) as? NSNumber {
                return obj.intValue
            }
            return 0
        }

        return SystemTrackpadPreferences(
            tapToClick: intVal("Clicking", in: tp, fallback: btTp) != 0,
            twoFingerRightClick: intVal("TrackpadRightClick", in: tp, fallback: btTp) != 0,
            twoFingerDoubleTap: intVal("TrackpadTwoFingerDoubleTapGesture", in: tp, fallback: btTp) != 0,
            threeFingerDrag: intVal("TrackpadThreeFingerDrag", in: tp, fallback: btTp) != 0,
            threeFingerHorizSwipe: intVal("TrackpadThreeFingerHorizSwipeGesture", in: tp, fallback: btTp) != 0,
            threeFingerVertSwipe: intVal("TrackpadThreeFingerVertSwipeGesture", in: tp, fallback: btTp) != 0,
            threeFingerTap: intVal("TrackpadThreeFingerTapGesture", in: tp, fallback: btTp) != 0,
            fourFingerHorizSwipe: intVal("TrackpadFourFingerHorizSwipeGesture", in: tp, fallback: btTp) != 0,
            fourFingerVertSwipe: intVal("TrackpadFourFingerVertSwipeGesture", in: tp, fallback: btTp) != 0,
            fourFingerPinch: intVal("TrackpadFourFingerPinchGesture", in: tp, fallback: btTp) != 0,
            fiveFingerPinch: intVal("TrackpadFiveFingerPinchGesture", in: tp, fallback: btTp) != 0,
            twoFingerPinch: intVal("TrackpadPinch", in: tp, fallback: btTp) != 0,
            magicMouseHorizSwipe: intVal("MouseTwoFingerHorizSwipeGesture", in: mm) != 0,
            magicMouseDoubleTap: intVal("MouseTwoFingerDoubleTapGesture", in: mm) != 0,
            trackpadRotate: intVal("TrackpadRotate", in: tp, fallback: btTp) != 0
        )
    }
}

public enum ConflictSeverity: String, Sendable, Equatable {
    case none
    case warning
    case locked
}

public struct ConflictInfo: Sendable, Equatable {
    public let severity: ConflictSeverity
    public let reasonKey: String?

    public static let none = ConflictInfo(severity: .none, reasonKey: nil)

    public init(severity: ConflictSeverity, reasonKey: String?) {
        self.severity = severity
        self.reasonKey = reasonKey
    }
}

public enum ConflictDetector {
    /// Evaluates conflict taking optional rule modifiers into account:
    /// Holding a modifier key (⌃ / ⌥ / ⇧ / ⌘) isolates the gesture from native macOS gestures.
    public static func evaluate(
        trigger: GestureTrigger,
        requiredModifiers: KeyModifiers,
        preferences: SystemTrackpadPreferences
    ) -> ConflictInfo {
        if !requiredModifiers.isEmpty {
            return .none
        }
        return evaluate(trigger: trigger, preferences: preferences)
    }

    /// Evaluates whether a gesture conflicts with active macOS Trackpad/Magic Mouse settings.
    /// Locked gestures automatically unlock when the user turns off the conflicting macOS setting.
    public static func evaluate(
        trigger: GestureTrigger,
        preferences: SystemTrackpadPreferences
    ) -> ConflictInfo {
        switch trigger {
        case .trackpadTap(let fingers):
            if fingers == 2 && preferences.twoFingerRightClick && preferences.tapToClick {
                return ConflictInfo(severity: .warning, reasonKey: "conflict.twoFingerTap")
            }
            if fingers == 3 && preferences.threeFingerTap {
                return ConflictInfo(severity: .warning, reasonKey: "conflict.threeFingerTap")
            }
            return .none

        case .trackpadClick(let fingers):
            if fingers == 2 && preferences.twoFingerRightClick {
                return ConflictInfo(severity: .warning, reasonKey: "conflict.twoFingerClick")
            }
            return .none

        case .trackpadSwipe(let fingers, let direction):
            if fingers == 2 {
                return ConflictInfo(severity: .warning, reasonKey: "conflict.twoFingerSwipe")
            }
            if fingers == 3 {
                if preferences.threeFingerDrag {
                    return ConflictInfo(severity: .locked, reasonKey: "conflict.threeFingerDrag")
                }
                if (direction == .left || direction == .right) && preferences.threeFingerHorizSwipe {
                    return ConflictInfo(severity: .locked, reasonKey: "conflict.threeFingerHorizSwipe")
                }
                if (direction == .up || direction == .down) && preferences.threeFingerVertSwipe {
                    return ConflictInfo(severity: .locked, reasonKey: "conflict.threeFingerVertSwipe")
                }
            }
            if fingers == 4 {
                if (direction == .left || direction == .right) && preferences.fourFingerHorizSwipe {
                    return ConflictInfo(severity: .locked, reasonKey: "conflict.fourFingerHorizSwipe")
                }
                if (direction == .up || direction == .down) && preferences.fourFingerVertSwipe {
                    return ConflictInfo(severity: .locked, reasonKey: "conflict.fourFingerVertSwipe")
                }
            }
            return .none

        case .trackpadPinch(let fingers, _):
            if fingers == 2 && preferences.twoFingerPinch {
                return ConflictInfo(severity: .locked, reasonKey: "conflict.twoFingerPinch")
            }
            if fingers == 4 && preferences.fourFingerPinch {
                return ConflictInfo(severity: .locked, reasonKey: "conflict.fourFingerPinch")
            }
            if fingers == 5 && preferences.fiveFingerPinch {
                return ConflictInfo(severity: .locked, reasonKey: "conflict.fiveFingerPinch")
            }
            return .none

        case .trackpadRotate(let fingers, _):
            if fingers == 2 && preferences.trackpadRotate {
                return ConflictInfo(severity: .locked, reasonKey: "conflict.twoFingerRotate")
            }
            return .none

        case .trackpadCornerTap(_, let fingers):
            if fingers == 1 && preferences.tapToClick {
                return ConflictInfo(severity: .warning, reasonKey: "conflict.cornerTapWithTapToClick")
            }
            return .none

        case .magicMouseSwipe(let direction):
            if (direction == .left || direction == .right) && preferences.magicMouseHorizSwipe {
                return ConflictInfo(severity: .locked, reasonKey: "conflict.magicMouseHorizSwipe")
            }
            return .none

        case .trackpadTipTap, .trackpadHold, .trackpadCornerClick,
             .magicMouseTap, .magicMouseMiddleTap, .magicMouseClick, .magicMouseMiddleClick,
             .magicMouseTipTap, .magicMouseThreeFingerSwipe,
             .mouseButton, .modifierClick:
            return .none
        }
    }
}
