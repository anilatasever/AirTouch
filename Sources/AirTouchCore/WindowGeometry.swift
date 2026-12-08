import Foundation

public struct Rect2D: Sendable, Equatable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var centerX: Double { x + width / 2.0 }
    public var centerY: Double { y + height / 2.0 }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func containsPoint(x px: Double, y py: Double) -> Bool {
        px >= x && px <= maxX && py >= y && py <= maxY
    }

    public func intersectionArea(with other: Rect2D) -> Double {
        let ix = max(0.0, min(maxX, other.maxX) - max(x, other.x))
        let iy = max(0.0, min(maxY, other.maxY) - max(y, other.y))
        return ix * iy
    }

    public func isApproximatelyEqual(to other: Rect2D, tolerance: Double = 6.0) -> Bool {
        abs(x - other.x) <= tolerance &&
        abs(y - other.y) <= tolerance &&
        abs(width - other.width) <= tolerance &&
        abs(height - other.height) <= tolerance
    }
}

public struct ScreenDescriptor: Sendable, Equatable {
    public var id: UInt32
    /// Full display frame in AppKit coordinates (bottom-left origin of primary screen).
    public var fullFrameAppKit: Rect2D
    /// Usable visible frame excluding menu bar and Dock (AppKit coordinates).
    public var visibleFrameAppKit: Rect2D
    public var isPrimary: Bool

    public init(
        id: UInt32,
        fullFrameAppKit: Rect2D,
        visibleFrameAppKit: Rect2D,
        isPrimary: Bool
    ) {
        self.id = id
        self.fullFrameAppKit = fullFrameAppKit
        self.visibleFrameAppKit = visibleFrameAppKit
        self.isPrimary = isPrimary
    }
}

public struct DragSnapTarget: Sendable, Equatable {
    public let action: WindowAction
    public let previewAXRect: Rect2D

    public init(action: WindowAction, previewAXRect: Rect2D) {
        self.action = action
        self.previewAXRect = previewAXRect
    }
}

/// Pure multi-monitor AppKit <-> Accessibility (Quartz top-left) coordinate math and snapping layouts.
public enum WindowGeometry {
    /// Primary screen height in AppKit coordinates defines the Y-flip baseline for ALL monitors in macOS.
    public static func primaryHeight(in screens: [ScreenDescriptor]) -> Double {
        if let primary = screens.first(where: { $0.isPrimary }) {
            return primary.fullFrameAppKit.height
        }
        return screens.first?.fullFrameAppKit.height ?? 0
    }

    /// Converts an AppKit rect (bottom-left origin) to Accessibility/Quartz rect (top-left origin).
    public static func appKitToAX(_ rect: Rect2D, primaryScreenHeight: Double) -> Rect2D {
        Rect2D(
            x: rect.x,
            y: primaryScreenHeight - (rect.y + rect.height),
            width: rect.width,
            height: rect.height
        )
    }

    /// Converts an Accessibility/Quartz rect (top-left origin) to AppKit rect (bottom-left origin).
    public static func axToAppKit(_ rect: Rect2D, primaryScreenHeight: Double) -> Rect2D {
        Rect2D(
            x: rect.x,
            y: primaryScreenHeight - (rect.y + rect.height),
            width: rect.width,
            height: rect.height
        )
    }

    /// Finds the screen containing the largest portion of `windowAXRect`.
    public static func screenIndex(
        for windowAXRect: Rect2D,
        in screens: [ScreenDescriptor]
    ) -> Int? {
        guard !screens.isEmpty else { return nil }
        let pHeight = primaryHeight(in: screens)

        var bestIndex = 0
        var bestArea = -1.0
        for (idx, screen) in screens.enumerated() {
            let screenAX = appKitToAX(screen.fullFrameAppKit, primaryScreenHeight: pHeight)
            let area = windowAXRect.intersectionArea(with: screenAX)
            if area > bestArea {
                bestArea = area
                bestIndex = idx
            }
        }
        if bestArea <= 0 {
            for (idx, screen) in screens.enumerated() {
                let screenAX = appKitToAX(screen.fullFrameAppKit, primaryScreenHeight: pHeight)
                if screenAX.containsPoint(x: windowAXRect.centerX, y: windowAXRect.centerY) {
                    return idx
                }
            }
        }
        return bestIndex
    }

    /// Rectangle-style repeated snap cycling:
    /// Pressing Left Half repeatedly cycles Left Half -> Left Two-Thirds -> Left Third -> Left Half.
    public static func cycledAction(
        for action: WindowAction,
        currentWindowAXRect: Rect2D,
        screens: [ScreenDescriptor],
        gap: Double = 0.0
    ) -> WindowAction {
        let cycle: [WindowAction]
        switch action {
        case .leftHalf:
            cycle = [.leftHalf, .leftTwoThirds, .leftThird]
        case .rightHalf:
            cycle = [.rightHalf, .rightTwoThirds, .rightThird]
        case .center:
            cycle = [.center, .centerHalf, .centerTwoThirds]
        case .maximize:
            cycle = [.maximize, .almostMaximize]
        default:
            return action
        }

        for (idx, candidate) in cycle.enumerated() {
            if let rect = targetAXRect(for: candidate, currentWindowAXRect: currentWindowAXRect, screens: screens, gap: gap),
               currentWindowAXRect.isApproximatelyEqual(to: rect, tolerance: 8.0) {
                return cycle[(idx + 1) % cycle.count]
            }
        }
        return action
    }

    /// Detects drag-to-edge/corner snap target for a Quartz/AX cursor coordinate.
    public static func dragSnapTarget(
        cursorAXPointX px: Double,
        y py: Double,
        screens: [ScreenDescriptor],
        gap: Double = 0.0,
        edgeThreshold: Double = 14.0,
        cornerThreshold: Double = 42.0
    ) -> DragSnapTarget? {
        guard px.isFinite, py.isFinite, !screens.isEmpty else { return nil }
        let pHeight = primaryHeight(in: screens)

        var matchedScreenIdx: Int?
        for (idx, screen) in screens.enumerated() {
            let fullAX = appKitToAX(screen.fullFrameAppKit, primaryScreenHeight: pHeight)
            if fullAX.containsPoint(x: px, y: py) {
                matchedScreenIdx = idx
                break
            }
        }
        guard let idx = matchedScreenIdx else { return nil }
        let vis = appKitToAX(screens[idx].visibleFrameAppKit, primaryScreenHeight: pHeight)

        let nearLeft = px <= vis.x + edgeThreshold
        let nearRight = px >= vis.maxX - edgeThreshold
        let nearTop = py <= vis.y + edgeThreshold
        let nearBottom = py >= vis.maxY - edgeThreshold

        let inCornerLeft = px <= vis.x + cornerThreshold
        let inCornerRight = px >= vis.maxX - cornerThreshold
        let inCornerTop = py <= vis.y + cornerThreshold
        let inCornerBottom = py >= vis.maxY - cornerThreshold

        let snapAction: WindowAction?
        if (nearLeft || nearTop) && inCornerLeft && inCornerTop {
            snapAction = .topLeftQuarter
        } else if (nearRight || nearTop) && inCornerRight && inCornerTop {
            snapAction = .topRightQuarter
        } else if (nearLeft || nearBottom) && inCornerLeft && inCornerBottom {
            snapAction = .bottomLeftQuarter
        } else if (nearRight || nearBottom) && inCornerRight && inCornerBottom {
            snapAction = .bottomRightQuarter
        } else if nearTop {
            snapAction = .maximize
        } else if nearLeft {
            snapAction = .leftHalf
        } else if nearRight {
            snapAction = .rightHalf
        } else if nearBottom {
            snapAction = .bottomHalf
        } else {
            snapAction = nil
        }

        guard let action = snapAction else { return nil }
        let probeWindow = Rect2D(x: vis.x + 10, y: vis.y + 10, width: min(600, vis.width), height: min(400, vis.height))
        guard let targetRect = targetAXRect(for: action, currentWindowAXRect: probeWindow, screens: screens, gap: gap) else {
            return nil
        }
        return DragSnapTarget(action: action, previewAXRect: targetRect)
    }

    /// Computes the target Accessibility rect for a snap/display window action.
    /// Returns `nil` for non-geometric actions (`.minimize`, `.close`, `.toggleFullScreen`, `.undo`).
    public static func targetAXRect(
        for action: WindowAction,
        currentWindowAXRect: Rect2D,
        screens: [ScreenDescriptor],
        gap: Double = 0.0
    ) -> Rect2D? {
        guard currentWindowAXRect.x.isFinite,
              currentWindowAXRect.y.isFinite,
              currentWindowAXRect.width.isFinite,
              currentWindowAXRect.height.isFinite,
              currentWindowAXRect.width > 0,
              currentWindowAXRect.height > 0,
              gap.isFinite else {
            return nil
        }
        guard let currentIdx = screenIndex(for: currentWindowAXRect, in: screens) else {
            return nil
        }
        let pHeight = primaryHeight(in: screens)
        let clampedGap = max(0.0, min(gap, 40.0))

        func visibleAX(for idx: Int) -> Rect2D {
            appKitToAX(screens[idx].visibleFrameAppKit, primaryScreenHeight: pHeight)
        }

        let vis = visibleAX(for: currentIdx)
        let innerX = vis.x + clampedGap
        let innerY = vis.y + clampedGap
        let innerW = max(100.0, vis.width - clampedGap * 2.0)
        let innerH = max(100.0, vis.height - clampedGap * 2.0)
        let halfW = (innerW - clampedGap) / 2.0
        let halfH = (innerH - clampedGap) / 2.0
        let thirdW = (innerW - clampedGap * 2.0) / 3.0

        switch action {
        case .leftHalf:
            return Rect2D(x: innerX, y: innerY, width: halfW, height: innerH)
        case .rightHalf:
            return Rect2D(x: innerX + halfW + clampedGap, y: innerY, width: halfW, height: innerH)
        case .topHalf:
            return Rect2D(x: innerX, y: innerY, width: innerW, height: halfH)
        case .bottomHalf:
            return Rect2D(x: innerX, y: innerY + halfH + clampedGap, width: innerW, height: halfH)

        case .topLeftQuarter:
            return Rect2D(x: innerX, y: innerY, width: halfW, height: halfH)
        case .topRightQuarter:
            return Rect2D(x: innerX + halfW + clampedGap, y: innerY, width: halfW, height: halfH)
        case .bottomLeftQuarter:
            return Rect2D(x: innerX, y: innerY + halfH + clampedGap, width: halfW, height: halfH)
        case .bottomRightQuarter:
            return Rect2D(x: innerX + halfW + clampedGap, y: innerY + halfH + clampedGap, width: halfW, height: halfH)

        case .leftThird:
            return Rect2D(x: innerX, y: innerY, width: thirdW, height: innerH)
        case .centerThird:
            return Rect2D(x: innerX + thirdW + clampedGap, y: innerY, width: thirdW, height: innerH)
        case .rightThird:
            return Rect2D(x: innerX + (thirdW + clampedGap) * 2.0, y: innerY, width: thirdW, height: innerH)
        case .leftTwoThirds:
            return Rect2D(x: innerX, y: innerY, width: thirdW * 2.0 + clampedGap, height: innerH)
        case .rightTwoThirds:
            return Rect2D(x: innerX + thirdW + clampedGap, y: innerY, width: thirdW * 2.0 + clampedGap, height: innerH)

        case .centerHalf:
            return Rect2D(x: innerX + (innerW - halfW) / 2.0, y: innerY, width: halfW, height: innerH)
        case .centerTwoThirds:
            let w = thirdW * 2.0 + clampedGap
            return Rect2D(x: innerX + (innerW - w) / 2.0, y: innerY, width: w, height: innerH)

        case .topLeftSixth:
            return Rect2D(x: innerX, y: innerY, width: thirdW, height: halfH)
        case .topCenterSixth:
            return Rect2D(x: innerX + thirdW + clampedGap, y: innerY, width: thirdW, height: halfH)
        case .topRightSixth:
            return Rect2D(x: innerX + (thirdW + clampedGap) * 2.0, y: innerY, width: thirdW, height: halfH)
        case .bottomLeftSixth:
            return Rect2D(x: innerX, y: innerY + halfH + clampedGap, width: thirdW, height: halfH)
        case .bottomCenterSixth:
            return Rect2D(x: innerX + thirdW + clampedGap, y: innerY + halfH + clampedGap, width: thirdW, height: halfH)
        case .bottomRightSixth:
            return Rect2D(x: innerX + (thirdW + clampedGap) * 2.0, y: innerY + halfH + clampedGap, width: thirdW, height: halfH)

        case .maximize:
            return Rect2D(x: innerX, y: innerY, width: innerW, height: innerH)

        case .almostMaximize:
            let w = innerW * 0.90
            let h = innerH * 0.90
            return Rect2D(
                x: innerX + (innerW - w) / 2.0,
                y: innerY + (innerH - h) / 2.0,
                width: w,
                height: h
            )

        case .maximizeHeight:
            let w = min(currentWindowAXRect.width, innerW)
            let clampedX = min(max(currentWindowAXRect.x, innerX), innerX + innerW - w)
            return Rect2D(x: clampedX, y: innerY, width: w, height: innerH)

        case .maximizeWidth:
            let h = min(currentWindowAXRect.height, innerH)
            let clampedY = min(max(currentWindowAXRect.y, innerY), innerY + innerH - h)
            return Rect2D(x: innerX, y: clampedY, width: innerW, height: h)

        case .center:
            let w = min(currentWindowAXRect.width, innerW)
            let h = min(currentWindowAXRect.height, innerH)
            return Rect2D(
                x: innerX + (innerW - w) / 2.0,
                y: innerY + (innerH - h) / 2.0,
                width: w,
                height: h
            )

        case .makeLarger:
            let stepW = max(48.0, innerW * 0.08)
            let stepH = max(36.0, innerH * 0.08)
            let newW = min(innerW, currentWindowAXRect.width + stepW)
            let newH = min(innerH, currentWindowAXRect.height + stepH)
            let rawX = currentWindowAXRect.centerX - newW / 2.0
            let rawY = currentWindowAXRect.centerY - newH / 2.0
            let clampedX = min(max(rawX, innerX), innerX + innerW - newW)
            let clampedY = min(max(rawY, innerY), innerY + innerH - newH)
            return Rect2D(x: clampedX, y: clampedY, width: newW, height: newH)

        case .makeSmaller:
            let stepW = max(48.0, innerW * 0.08)
            let stepH = max(36.0, innerH * 0.08)
            let minW = min(innerW, 280.0)
            let minH = min(innerH, 200.0)
            let newW = max(minW, currentWindowAXRect.width - stepW)
            let newH = max(minH, currentWindowAXRect.height - stepH)
            let rawX = currentWindowAXRect.centerX - newW / 2.0
            let rawY = currentWindowAXRect.centerY - newH / 2.0
            let clampedX = min(max(rawX, innerX), innerX + innerW - newW)
            let clampedY = min(max(rawY, innerY), innerY + innerH - newH)
            return Rect2D(x: clampedX, y: clampedY, width: newW, height: newH)

        case .nextDisplay, .previousDisplay:
            guard screens.count > 1 else { return nil }
            let delta = (action == .nextDisplay) ? 1 : -1
            let nextIdx = (currentIdx + delta + screens.count) % screens.count
            let dst = visibleAX(for: nextIdx)
            let dstInnerX = dst.x + clampedGap
            let dstInnerY = dst.y + clampedGap
            let dstInnerW = max(100.0, dst.width - clampedGap * 2.0)
            let dstInnerH = max(100.0, dst.height - clampedGap * 2.0)

            let relX = vis.width > 0 ? (currentWindowAXRect.x - vis.x) / vis.width : 0
            let relY = vis.height > 0 ? (currentWindowAXRect.y - vis.y) / vis.height : 0
            let newW = min(currentWindowAXRect.width, dstInnerW)
            let newH = min(currentWindowAXRect.height, dstInnerH)
            let rawX = dstInnerX + relX * dstInnerW
            let rawY = dstInnerY + relY * dstInnerH
            let clampedX = min(max(rawX, dstInnerX), dstInnerX + dstInnerW - newW)
            let clampedY = min(max(rawY, dstInnerY), dstInnerY + dstInnerH - newH)
            return Rect2D(x: clampedX, y: clampedY, width: newW, height: newH)

        case .minimize, .close, .toggleFullScreen, .undo:
            return nil
        }
    }
}

/// Bounded Undo Stack (max 20 steps per window, max 64 tracked windows with LRU eviction).
public struct WindowUndoStack: Sendable {
    public static let maxEntriesPerWindow = 20
    public static let maxTrackedWindows = 64
    private var storage: [String: [Rect2D]] = [:]
    private var windowOrder: [String] = []

    public init() {}

    public var trackedWindowCount: Int {
        storage.count
    }

    public mutating func push(_ rect: Rect2D, forKey key: String) {
        var stack = storage[key] ?? []
        if stack.last == rect {
            return
        }
        stack.append(rect)
        if stack.count > Self.maxEntriesPerWindow {
            stack.removeFirst(stack.count - Self.maxEntriesPerWindow)
        }
        storage[key] = stack

        windowOrder.removeAll { $0 == key }
        windowOrder.append(key)
        while windowOrder.count > Self.maxTrackedWindows {
            let oldest = windowOrder.removeFirst()
            storage.removeValue(forKey: oldest)
        }
    }

    public mutating func pop(forKey key: String) -> Rect2D? {
        guard var stack = storage[key], !stack.isEmpty else {
            return nil
        }
        let popped = stack.removeLast()
        if stack.isEmpty {
            storage.removeValue(forKey: key)
            windowOrder.removeAll { $0 == key }
        } else {
            storage[key] = stack
        }
        return popped
    }

    public func count(forKey key: String) -> Int {
        storage[key]?.count ?? 0
    }

    public mutating func clear() {
        storage.removeAll()
        windowOrder.removeAll()
    }
}
