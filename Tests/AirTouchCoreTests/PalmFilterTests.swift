import AirTouchCore
import Testing

@Suite("PalmFilter & TypingGuard Tests")
struct PalmFilterTests {
    @Test("Oversized palm ellipse is stripped while normal fingertip passes")
    func oversizedPalmRejected() {
        let filter = PalmFilter(config: .default)
        let palm = TouchPoint(identifier: 1, phase: .touching, x: 0.2, y: 0.3, majorAxis: 30.0, minorAxis: 20.0)
        let finger = TouchPoint(identifier: 2, phase: .touching, x: 0.5, y: 0.5, majorAxis: 8.0, minorAxis: 7.0)
        let frame = TouchFrame(deviceKind: .trackpad, timestamp: 1.0, points: [palm, finger])

        let filtered = filter.filter(frame: frame, secondsSinceLastKeyDown: 5.0)
        #expect(filtered.rejectedPalmCount == 1)
        #expect(filtered.frame.activeCount == 1)
        #expect(filtered.frame.touches[0].identifier == 2)
        #expect(!filtered.isTypingSuppressed)
    }

    @Test("Lower side-edge wide contact is rejected while crisp top-right corner fingertip passes")
    func edgePalmVsCornerTip() {
        let filter = PalmFilter(config: .default)
        let edgePalm = TouchPoint(identifier: 1, phase: .touching, x: 0.03, y: 0.25, majorAxis: 16.0, minorAxis: 11.0)
        let cornerTip = TouchPoint(identifier: 2, phase: .makeTouch, x: 0.96, y: 0.95, majorAxis: 7.5, minorAxis: 6.5)
        let frame = TouchFrame(deviceKind: .trackpad, timestamp: 1.0, points: [edgePalm, cornerTip])

        let filtered = filter.filter(frame: frame, secondsSinceLastKeyDown: 10.0)
        #expect(filtered.rejectedPalmCount == 1)
        #expect(filtered.frame.activeCount == 1)
        #expect(filtered.frame.touches[0].identifier == 2)
    }

    @Test("Typing guard suppresses taps within typing window without keyboard tap")
    func typingGuardSuppressesAccidentalTap() {
        let filter = PalmFilter(config: .default) // 0.25s typing guard
        var engine = GestureEngine()

        let down = TouchFrame(deviceKind: .trackpad, timestamp: 1.00, points: [
            TouchPoint(identifier: 1, phase: .makeTouch, x: 0.35, y: 0.5),
            TouchPoint(identifier: 2, phase: .makeTouch, x: 0.50, y: 0.5),
            TouchPoint(identifier: 3, phase: .makeTouch, x: 0.65, y: 0.5)
        ])
        let lift = TouchFrame(deviceKind: .trackpad, timestamp: 1.08, points: [])

        let fDown = filter.filter(frame: down, secondsSinceLastKeyDown: 0.08)
        #expect(fDown.isTypingSuppressed)
        #expect(engine.process(fDown) == nil)
        #expect(engine.process(filter.filter(frame: lift, secondsSinceLastKeyDown: 0.16)) == nil)

        // Outside typing window (0.50s > 0.25s) tap succeeds normally
        let down2 = TouchFrame(deviceKind: .trackpad, timestamp: 2.00, points: down.touches.toArray())
        let lift2 = TouchFrame(deviceKind: .trackpad, timestamp: 2.08, points: [])
        #expect(engine.process(filter.filter(frame: down2, secondsSinceLastKeyDown: 0.50)) == nil)
        let ok = engine.process(filter.filter(frame: lift2, secondsSinceLastKeyDown: 0.58))
        #expect(ok?.primary == .trackpadTap(fingers: 3))
    }

    @Test("Mid-session palm rejection of a tracked finger never produces a false tap on drop")
    func midSessionPalmDropSuppressesFalseTap() {
        let filter = PalmFilter(config: .default)
        var engine = GestureEngine()

        // 3 contacts initially look small enough to pass PalmFilter
        let initial = TouchFrame(deviceKind: .trackpad, timestamp: 1.00, points: [
            TouchPoint(identifier: 1, phase: .makeTouch, x: 0.35, y: 0.50, majorAxis: 9.0, minorAxis: 7.0),
            TouchPoint(identifier: 2, phase: .makeTouch, x: 0.50, y: 0.50, majorAxis: 9.0, minorAxis: 7.0),
            TouchPoint(identifier: 3, phase: .makeTouch, x: 0.65, y: 0.50, majorAxis: 9.0, minorAxis: 7.0)
        ])
        // Mid-session, all 3 flatten into palm-sized contacts and get dropped by PalmFilter (activeCount -> 0!)
        let flattenedToPalm = TouchFrame(deviceKind: .trackpad, timestamp: 1.07, points: [
            TouchPoint(identifier: 1, phase: .touching, x: 0.35, y: 0.50, majorAxis: 28.0, minorAxis: 20.0),
            TouchPoint(identifier: 2, phase: .touching, x: 0.50, y: 0.50, majorAxis: 28.0, minorAxis: 20.0),
            TouchPoint(identifier: 3, phase: .touching, x: 0.65, y: 0.50, majorAxis: 28.0, minorAxis: 20.0)
        ])

        #expect(engine.process(filter.filter(frame: initial, secondsSinceLastKeyDown: 5.0)) == nil)
        let afterPalmDrop = filter.filter(frame: flattenedToPalm, secondsSinceLastKeyDown: 5.0)
        #expect(afterPalmDrop.rejectedPalmCount == 3)
        #expect(afterPalmDrop.rejectedPalmIDs.contains(1))
        // Must NOT false-fire a 3-finger tap!
        #expect(engine.process(afterPalmDrop) == nil)

        // Meanwhile, a separate resting palm on the edge (id=99, never tracked) must NOT block a genuine 3-finger tap
        var cleanEngine = GestureEngine()
        let edgePalm = TouchPoint(identifier: 99, phase: .touching, x: 0.02, y: 0.20, majorAxis: 26.0, minorAxis: 19.0)
        let tapDown = TouchFrame(deviceKind: .trackpad, timestamp: 2.00, points: [
            edgePalm,
            TouchPoint(identifier: 10, phase: .makeTouch, x: 0.35, y: 0.55, majorAxis: 8.0, minorAxis: 7.0),
            TouchPoint(identifier: 11, phase: .makeTouch, x: 0.50, y: 0.55, majorAxis: 8.0, minorAxis: 7.0),
            TouchPoint(identifier: 12, phase: .makeTouch, x: 0.65, y: 0.55, majorAxis: 8.0, minorAxis: 7.0)
        ])
        let tapLift = TouchFrame(deviceKind: .trackpad, timestamp: 2.08, points: [edgePalm])
        #expect(cleanEngine.process(filter.filter(frame: tapDown, secondsSinceLastKeyDown: 5.0)) == nil)
        let genuine = cleanEngine.process(filter.filter(frame: tapLift, secondsSinceLastKeyDown: 5.0))
        #expect(genuine?.primary == .trackpadTap(fingers: 3))
    }
}
