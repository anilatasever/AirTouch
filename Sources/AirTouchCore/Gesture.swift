import Foundation

public enum SwipeDirection: String, Codable, Sendable, CaseIterable, Hashable {
    case left
    case right
    case up
    case down
}

public enum TipTapSide: String, Codable, Sendable, CaseIterable, Hashable {
    case left
    case right
}

public enum PinchDirection: String, Codable, Sendable, CaseIterable, Hashable {
    case `in`
    case out
}

public enum RotateDirection: String, Codable, Sendable, CaseIterable, Hashable {
    case clockwise
    case counterClockwise
}

public enum ClickModifier: String, Codable, Sendable, CaseIterable, Hashable {
    case fn
    case control
    case option
    case command
}

public enum CornerRegion: String, Codable, Sendable, CaseIterable, Hashable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public static func detect(x: Float, y: Float, cornerSize: Float) -> CornerRegion? {
        let low = cornerSize
        let high = 1.0 - cornerSize
        let isLeft = x <= low
        let isRight = x >= high
        let isBottom = y <= low
        let isTop = y >= high

        if isLeft && isTop { return .topLeft }
        if isRight && isTop { return .topRight }
        if isLeft && isBottom { return .bottomLeft }
        if isRight && isBottom { return .bottomRight }
        return nil
    }
}

public enum GestureCategory: String, Sendable, CaseIterable, Hashable {
    case tap
    case click
    case tipTap
    case swipe
    case pinch
    case rotate
    case hold
    case corner
    case mouseButton
}

public enum GestureTrigger: Codable, Sendable, Equatable, Hashable {
    // Trackpad
    case trackpadTap(fingers: Int)
    case trackpadClick(fingers: Int)
    case trackpadTipTap(restingFingers: Int, side: TipTapSide)
    case trackpadPinch(fingers: Int, direction: PinchDirection)
    case trackpadRotate(fingers: Int, direction: RotateDirection)
    case trackpadHold(fingers: Int)
    case trackpadSwipe(fingers: Int, direction: SwipeDirection)
    case trackpadCornerTap(corner: CornerRegion, fingers: Int)
    case trackpadCornerClick(corner: CornerRegion)

    // Magic Mouse
    case magicMouseTap(fingers: Int)
    case magicMouseMiddleTap
    case magicMouseClick(fingers: Int)
    case magicMouseMiddleClick
    case magicMouseTipTap(side: TipTapSide)
    case magicMouseSwipe(direction: SwipeDirection)
    case magicMouseThreeFingerSwipe(direction: SwipeDirection)

    // Standard Mouse Buttons & Modifier Clicks
    case mouseButton(button: Int)
    case modifierClick(modifier: ClickModifier)

    public var deviceKind: DeviceKind {
        switch self {
        case .trackpadTap, .trackpadClick, .trackpadTipTap, .trackpadPinch,
             .trackpadRotate, .trackpadHold, .trackpadSwipe,
             .trackpadCornerTap, .trackpadCornerClick:
            return .trackpad
        case .magicMouseTap, .magicMouseMiddleTap, .magicMouseClick,
             .magicMouseMiddleClick, .magicMouseTipTap,
             .magicMouseSwipe, .magicMouseThreeFingerSwipe:
            return .magicMouse
        case .mouseButton, .modifierClick:
            return .mouse
        }
    }

    public var category: GestureCategory {
        switch self {
        case .trackpadTap, .magicMouseTap, .magicMouseMiddleTap:
            return .tap
        case .trackpadClick, .magicMouseClick, .magicMouseMiddleClick, .modifierClick:
            return .click
        case .trackpadTipTap, .magicMouseTipTap:
            return .tipTap
        case .trackpadSwipe, .magicMouseSwipe, .magicMouseThreeFingerSwipe:
            return .swipe
        case .trackpadPinch:
            return .pinch
        case .trackpadRotate:
            return .rotate
        case .trackpadHold:
            return .hold
        case .trackpadCornerTap, .trackpadCornerClick:
            return .corner
        case .mouseButton:
            return .mouseButton
        }
    }

    public var cornerRegion: CornerRegion? {
        switch self {
        case .trackpadCornerClick(let corner), .trackpadCornerTap(let corner, _):
            return corner
        default:
            return nil
        }
    }

    public var fingerCountBadge: String {
        switch self {
        case .trackpadTap(let f), .trackpadClick(let f), .trackpadPinch(let f, _),
             .trackpadRotate(let f, _), .trackpadHold(let f), .trackpadSwipe(let f, _),
             .trackpadCornerTap(_, let f), .magicMouseTap(let f), .magicMouseClick(let f):
            return "\(f)F"
        case .trackpadTipTap(let r, _):
            return "\(r)+1"
        case .trackpadCornerClick:
            return "1C"
        case .magicMouseMiddleTap, .magicMouseMiddleClick:
            return "M"
        case .magicMouseTipTap:
            return "1+1"
        case .magicMouseSwipe:
            return "2F"
        case .magicMouseThreeFingerSwipe:
            return "3F"
        case .mouseButton(let b):
            return "B\(b)"
        case .modifierClick(let m):
            switch m {
            case .fn: return "fn"
            case .control: return "⌃"
            case .option: return "⌥"
            case .command: return "⌘"
            }
        }
    }

    public var isValid: Bool {
        switch self {
        case .trackpadTap(let f):
            return f >= 2 && f <= 5
        case .trackpadClick(let f):
            return f >= 2 && f <= 5
        case .trackpadTipTap(let resting, _):
            return resting >= 1 && resting <= 3
        case .trackpadPinch(let f, _):
            return f >= 2 && f <= 5
        case .trackpadRotate(let f, _):
            return f >= 2 && f <= 4
        case .trackpadHold(let f):
            return f >= 2 && f <= 5
        case .trackpadSwipe(let f, _):
            return f >= 2 && f <= 5
        case .trackpadCornerTap(_, let f):
            return f == 1 || f == 3
        case .trackpadCornerClick:
            return true
        case .magicMouseTap(let f):
            return f >= 1 && f <= 4
        case .magicMouseMiddleTap:
            return true
        case .magicMouseClick(let f):
            return f == 2 || f == 3
        case .magicMouseMiddleClick:
            return true
        case .magicMouseTipTap:
            return true
        case .magicMouseSwipe:
            return true
        case .magicMouseThreeFingerSwipe:
            return true
        case .mouseButton(let b):
            return b >= 3 && b <= 5
        case .modifierClick:
            return true
        }
    }

    /// Triggers scoped to a specific device kind for cleaner grouped editors.
    public static func catalogTriggers(for deviceKind: DeviceKind) -> [GestureTrigger] {
        allCatalogTriggers.filter { $0.deviceKind == deviceKind }
    }

    /// Complete catalog of user-selectable triggers shown in the editor.
    public static var allCatalogTriggers: [GestureTrigger] {
        var list: [GestureTrigger] = []
        // Trackpad (including full 2-finger support matching multitouch.app)
        for f in 2...5 { list.append(.trackpadTap(fingers: f)) }
        for f in 2...5 { list.append(.trackpadClick(fingers: f)) }
        for r in 1...3 {
            for s in TipTapSide.allCases { list.append(.trackpadTipTap(restingFingers: r, side: s)) }
        }
        for f in [2, 3, 4, 5] {
            for d in PinchDirection.allCases { list.append(.trackpadPinch(fingers: f, direction: d)) }
        }
        for f in [2, 3, 4] {
            for d in RotateDirection.allCases { list.append(.trackpadRotate(fingers: f, direction: d)) }
        }
        for f in 2...5 { list.append(.trackpadHold(fingers: f)) }
        for f in [2, 3, 4, 5] {
            for d in SwipeDirection.allCases { list.append(.trackpadSwipe(fingers: f, direction: d)) }
        }
        for c in CornerRegion.allCases {
            list.append(.trackpadCornerClick(corner: c))
            list.append(.trackpadCornerTap(corner: c, fingers: 1))
            list.append(.trackpadCornerTap(corner: c, fingers: 3))
        }
        // Magic Mouse
        list.append(.magicMouseMiddleClick)
        for f in 2...3 { list.append(.magicMouseClick(fingers: f)) }
        list.append(.magicMouseMiddleTap)
        for f in 1...4 { list.append(.magicMouseTap(fingers: f)) }
        for s in TipTapSide.allCases { list.append(.magicMouseTipTap(side: s)) }
        for d in [SwipeDirection.up, .down, .left, .right] { list.append(.magicMouseSwipe(direction: d)) }
        for d in [SwipeDirection.up, .down, .left, .right] { list.append(.magicMouseThreeFingerSwipe(direction: d)) }
        // Standard Mouse & Modifiers
        for b in 3...5 { list.append(.mouseButton(button: b)) }
        for m in ClickModifier.allCases { list.append(.modifierClick(modifier: m)) }
        return list
    }
}
