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

public enum GestureTrigger: Codable, Sendable, Equatable, Hashable {
    // Trackpad
    case trackpadTap(fingers: Int)
    case trackpadClick(fingers: Int)
    case trackpadTipTap(restingFingers: Int, side: TipTapSide)
    case trackpadPinch(fingers: Int, direction: PinchDirection)
    case trackpadHold(fingers: Int)
    case trackpadSwipe(fingers: Int, direction: SwipeDirection)
    case trackpadCornerTap(corner: CornerRegion, fingers: Int)

    // Magic Mouse
    case magicMouseTap(fingers: Int)
    case magicMouseMiddleTap
    case magicMouseTipTap(side: TipTapSide)
    case magicMouseSwipe(direction: SwipeDirection)

    public var deviceKind: DeviceKind {
        switch self {
        case .trackpadTap, .trackpadClick, .trackpadTipTap, .trackpadPinch,
             .trackpadHold, .trackpadSwipe, .trackpadCornerTap:
            return .trackpad
        case .magicMouseTap, .magicMouseMiddleTap, .magicMouseTipTap, .magicMouseSwipe:
            return .magicMouse
        }
    }

    public var isValid: Bool {
        switch self {
        case .trackpadTap(let f):
            return f >= 3 && f <= 5
        case .trackpadClick(let f):
            return f >= 3 && f <= 5
        case .trackpadTipTap(let resting, _):
            return resting == 1 || resting == 2
        case .trackpadPinch(let f, _):
            return f >= 2 && f <= 5
        case .trackpadHold(let f):
            return f == 3 || f == 4
        case .trackpadSwipe(let f, _):
            return f >= 3 && f <= 5
        case .trackpadCornerTap(_, let f):
            return f == 1 || f == 3
        case .magicMouseTap(let f):
            return f >= 1 && f <= 3
        case .magicMouseMiddleTap:
            return true
        case .magicMouseTipTap:
            return true
        case .magicMouseSwipe:
            return true
        }
    }

    /// Complete catalog of user-selectable triggers shown in the editor.
    public static var allCatalogTriggers: [GestureTrigger] {
        var list: [GestureTrigger] = []
        for f in 3...5 { list.append(.trackpadTap(fingers: f)) }
        for f in 3...5 { list.append(.trackpadClick(fingers: f)) }
        for r in 1...2 {
            for s in TipTapSide.allCases { list.append(.trackpadTipTap(restingFingers: r, side: s)) }
        }
        for f in [3, 4, 5, 2] {
            for d in PinchDirection.allCases { list.append(.trackpadPinch(fingers: f, direction: d)) }
        }
        for f in 3...4 { list.append(.trackpadHold(fingers: f)) }
        for f in [5, 4, 3] {
            for d in SwipeDirection.allCases { list.append(.trackpadSwipe(fingers: f, direction: d)) }
        }
        for c in CornerRegion.allCases {
            list.append(.trackpadCornerTap(corner: c, fingers: 1))
            list.append(.trackpadCornerTap(corner: c, fingers: 3))
        }
        for f in 1...3 { list.append(.magicMouseTap(fingers: f)) }
        list.append(.magicMouseMiddleTap)
        for s in TipTapSide.allCases { list.append(.magicMouseTipTap(side: s)) }
        for d in [SwipeDirection.up, .down, .left, .right] { list.append(.magicMouseSwipe(direction: d)) }
        return list
    }
}
