import AirTouchCore
import Testing

@Suite("WindowGeometry & UndoStack Tests")
struct WindowGeometryTests {
    private let primary = ScreenDescriptor(
        id: 1,
        fullFrameAppKit: Rect2D(x: 0, y: 0, width: 1440, height: 900),
        visibleFrameAppKit: Rect2D(x: 0, y: 70, width: 1440, height: 805), // 25pt menu bar, 70pt dock
        isPrimary: true
    )

    private let externalRight = ScreenDescriptor(
        id: 2,
        fullFrameAppKit: Rect2D(x: 1440, y: -180, width: 2560, height: 1440),
        visibleFrameAppKit: Rect2D(x: 1440, y: -180, width: 2560, height: 1415),
        isPrimary: false
    )

    @Test("AppKit <-> AX coordinate round-trip across primary and tall external monitor")
    func coordinateRoundTrip() {
        let pHeight = WindowGeometry.primaryHeight(in: [primary, externalRight])
        #expect(pHeight == 900)

        let visPrimaryAX = WindowGeometry.appKitToAX(primary.visibleFrameAppKit, primaryScreenHeight: pHeight)
        #expect(visPrimaryAX == Rect2D(x: 0, y: 25, width: 1440, height: 805))
        #expect(WindowGeometry.axToAppKit(visPrimaryAX, primaryScreenHeight: pHeight) == primary.visibleFrameAppKit)

        // External display taller than primary has negative AX top-Y
        let extAX = WindowGeometry.appKitToAX(externalRight.visibleFrameAppKit, primaryScreenHeight: pHeight)
        #expect(extAX.x == 1440)
        #expect(extAX.y == 900 - (-180 + 1415)) // -335
        #expect(WindowGeometry.axToAppKit(extAX, primaryScreenHeight: pHeight) == externalRight.visibleFrameAppKit)
    }

    @Test("Halves, quarters, thirds, and gap math")
    func snappingLayouts() {
        let win = Rect2D(x: 100, y: 100, width: 600, height: 400)
        let left = WindowGeometry.targetAXRect(for: .leftHalf, currentWindowAXRect: win, screens: [primary], gap: 10)
        #expect(left == Rect2D(x: 10, y: 35, width: 705, height: 785))

        let right = WindowGeometry.targetAXRect(for: .rightHalf, currentWindowAXRect: win, screens: [primary], gap: 10)
        #expect(right == Rect2D(x: 725, y: 35, width: 705, height: 785))

        let maxRect = WindowGeometry.targetAXRect(for: .maximize, currentWindowAXRect: win, screens: [primary], gap: 0)
        #expect(maxRect == Rect2D(x: 0, y: 25, width: 1440, height: 805))

        let bottomRight = WindowGeometry.targetAXRect(for: .bottomRightQuarter, currentWindowAXRect: win, screens: [primary], gap: 0)
        #expect(bottomRight == Rect2D(x: 720, y: 427.5, width: 720, height: 402.5))
    }

    @Test("Move window to next display preserves bounds within target display")
    func nextDisplay() {
        let screens = [primary, externalRight]
        let winOnPrimary = Rect2D(x: 100, y: 100, width: 800, height: 600)
        let moved = WindowGeometry.targetAXRect(for: .nextDisplay, currentWindowAXRect: winOnPrimary, screens: screens, gap: 0)
        #expect(moved != nil)
        if let moved {
            #expect(moved.x >= 1440 && moved.maxX <= 4000)
            #expect(moved.width == 800 && moved.height == 600)
        }
    }

    @Test("WindowUndoStack enforces 20-step cap and LIFO order")
    func undoStackCap() {
        var stack = WindowUndoStack()
        for i in 1...25 {
            stack.push(Rect2D(x: Double(i), y: 0, width: 500, height: 400), forKey: "win-1")
        }
        #expect(stack.count(forKey: "win-1") == 20)
        #expect(stack.pop(forKey: "win-1")?.x == 25)
        for _ in 0..<18 {
            _ = stack.pop(forKey: "win-1")
        }
        #expect(stack.pop(forKey: "win-1")?.x == 6) // Entries 1..5 evicted
        #expect(stack.pop(forKey: "win-1") == nil)
    }
}
