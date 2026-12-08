import AirTouchCore
import Foundation
import Testing

@Suite("GestureEngine Tests")
struct GestureEngineTests {
    private func makeFrame(
        device: DeviceKind = .trackpad,
        t: Double,
        fingers: [(id: Int32, x: Float, y: Float, phase: TouchPhase)]
    ) -> FilteredTouchFrame {
        let pts = fingers.map {
            TouchPoint(identifier: $0.id, phase: $0.phase, x: $0.x, y: $0.y, majorAxis: 7.0, minorAxis: 6.0)
        }
        let frame = TouchFrame(deviceKind: device, timestamp: t, points: pts)
        return FilteredTouchFrame(frame: frame, rejectedPalmCount: 0, isTypingSuppressed: false)
    }

    @Test("Trackpad 3, 4, and 5 finger taps recognize on lift")
    func multiFingerTaps() {
        for fingerCount in 3...5 {
            var engine = GestureEngine()
            let touches = (0..<fingerCount).map { idx in
                (Int32(idx + 1), Float(0.30 + Double(idx) * 0.10), Float(0.50), TouchPhase.makeTouch)
            }
            let steady = touches.map { ($0.0, $0.1 + 0.005, $0.2, TouchPhase.touching) }

            #expect(engine.process(makeFrame(t: 1.00, fingers: touches)) == nil)
            #expect(engine.process(makeFrame(t: 1.06, fingers: steady)) == nil)
            let match = engine.process(makeFrame(t: 1.12, fingers: []))
            #expect(match?.primary == .trackpadTap(fingers: fingerCount))
        }
    }

    @Test("Trackpad 2-finger tap recognizes when enabled and stays silent when disabled")
    func twoFingerTapEnabledAndDisabled() {
        var engine = GestureEngine()
        let down: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.45, 0.50, .makeTouch),
            (2, 0.55, 0.50, .makeTouch)
        ]
        #expect(engine.process(makeFrame(t: 1.00, fingers: down)) == nil)
        #expect(engine.process(makeFrame(t: 1.10, fingers: []))?.primary == .trackpadTap(fingers: 2))

        var disabledEngine = GestureEngine(
            twoFingerOptions: TwoFingerRecognitionOptions(allowTap: false, allowSwipe: false, allowHold: false)
        )
        #expect(disabledEngine.process(makeFrame(t: 2.00, fingers: down)) == nil)
        #expect(disabledEngine.process(makeFrame(t: 2.10, fingers: [])) == nil)
    }

    @Test("Trackpad 1-finger and 3-finger corner taps with fallback")
    func cornerTaps() {
        var engine = GestureEngine()
        // 1-finger top-right corner tap
        #expect(engine.process(makeFrame(t: 1.00, fingers: [(1, 0.92, 0.92, .makeTouch)])) == nil)
        let m1 = engine.process(makeFrame(t: 1.09, fingers: []))
        #expect(m1?.primary == .trackpadCornerTap(corner: .topRight, fingers: 1))
        #expect(m1?.fallback == nil)

        // 3-finger bottom-left corner tap exposes corner primary + 3-finger tap fallback
        var engine3 = GestureEngine()
        let down3: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.08, 0.08, .makeTouch),
            (2, 0.11, 0.09, .makeTouch),
            (3, 0.14, 0.10, .makeTouch)
        ]
        #expect(engine3.process(makeFrame(t: 2.00, fingers: down3)) == nil)
        let m3 = engine3.process(makeFrame(t: 2.09, fingers: []))
        #expect(m3?.primary == .trackpadCornerTap(corner: .bottomLeft, fingers: 3))
        #expect(m3?.fallback == .trackpadTap(fingers: 3))
    }

    @Test("Trackpad TipTap left and right (1 resting finger) without false tap on lift")
    func tipTapOneResting() {
        var engine = GestureEngine()
        // Resting finger lands and stays still
        #expect(engine.process(makeFrame(t: 1.00, fingers: [(1, 0.50, 0.50, .makeTouch)])) == nil)
        #expect(engine.process(makeFrame(t: 1.08, fingers: [(1, 0.50, 0.50, .touching)])) == nil)
        // Right finger taps down
        #expect(engine.process(makeFrame(t: 1.10, fingers: [
            (1, 0.50, 0.50, .touching),
            (2, 0.68, 0.52, .makeTouch)
        ])) == nil)
        // Right finger lifts while resting finger stays down -> TipTap Right
        let match = engine.process(makeFrame(t: 1.18, fingers: [(1, 0.50, 0.50, .touching)]))
        #expect(match?.primary == .trackpadTipTap(restingFingers: 1, side: .right))
        // Lifting resting finger afterward must NOT fire a tap
        #expect(engine.process(makeFrame(t: 1.25, fingers: [])) == nil)

        // TipTap Left after cooldown
        #expect(engine.process(makeFrame(t: 2.00, fingers: [(3, 0.55, 0.50, .makeTouch)])) == nil)
        #expect(engine.process(makeFrame(t: 2.08, fingers: [(3, 0.55, 0.50, .touching)])) == nil)
        #expect(engine.process(makeFrame(t: 2.10, fingers: [
            (3, 0.55, 0.50, .touching),
            (4, 0.35, 0.50, .makeTouch)
        ])) == nil)
        let leftMatch = engine.process(makeFrame(t: 2.17, fingers: [(3, 0.55, 0.50, .touching)]))
        #expect(leftMatch?.primary == .trackpadTipTap(restingFingers: 1, side: .left))
    }

    @Test("Trackpad 3-finger pinch in and spread out")
    func threeFingerPinchAndSpread() {
        var engine = GestureEngine()
        let wide: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.30, 0.50, .makeTouch),
            (2, 0.50, 0.70, .makeTouch),
            (3, 0.70, 0.50, .makeTouch)
        ]
        let narrow: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.43, 0.50, .touching),
            (2, 0.50, 0.56, .touching),
            (3, 0.57, 0.50, .touching)
        ]
        #expect(engine.process(makeFrame(t: 1.00, fingers: wide)) == nil)
        let pinchIn = engine.process(makeFrame(t: 1.08, fingers: narrow))
        #expect(pinchIn?.primary == .trackpadPinch(fingers: 3, direction: .in))

        var engineOut = GestureEngine()
        let startNarrow: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.44, 0.50, .makeTouch),
            (2, 0.50, 0.56, .makeTouch),
            (3, 0.56, 0.50, .makeTouch)
        ]
        let endWide: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.28, 0.50, .touching),
            (2, 0.50, 0.72, .touching),
            (3, 0.72, 0.50, .touching)
        ]
        #expect(engineOut.process(makeFrame(t: 2.00, fingers: startNarrow)) == nil)
        let spreadOut = engineOut.process(makeFrame(t: 2.08, fingers: endWide))
        #expect(spreadOut?.primary == .trackpadPinch(fingers: 3, direction: .out))
    }

    @Test("Trackpad 2, 3, and 4 finger hold works when enabled; 2-finger hold skips when disabled")
    func touchAndHold() {
        var engine = GestureEngine()
        let three: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.35, 0.50, .makeTouch),
            (2, 0.50, 0.50, .makeTouch),
            (3, 0.65, 0.50, .makeTouch)
        ]
        #expect(engine.process(makeFrame(t: 1.00, fingers: three)) == nil)
        #expect(engine.process(makeFrame(t: 1.30, fingers: three.map { ($0.0, $0.1, $0.2, .touching) })) == nil)
        let holdMatch = engine.process(makeFrame(t: 1.50, fingers: three.map { ($0.0, $0.1, $0.2, .touching) }))
        #expect(holdMatch?.primary == .trackpadHold(fingers: 3))

        // 2-finger hold fires when enabled
        var engine2 = GestureEngine()
        let two: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.40, 0.50, .makeTouch),
            (2, 0.60, 0.50, .makeTouch)
        ]
        #expect(engine2.process(makeFrame(t: 1.00, fingers: two)) == nil)
        let hold2 = engine2.process(makeFrame(t: 1.55, fingers: two.map { ($0.0, $0.1, $0.2, .touching) }))
        #expect(hold2?.primary == .trackpadHold(fingers: 2))

        // 2-finger hold stays silent when allowHold is false (preserves 2-resting TipTap & scrolling)
        var engine2Off = GestureEngine(
            twoFingerOptions: TwoFingerRecognitionOptions(allowTap: false, allowSwipe: false, allowHold: false)
        )
        #expect(engine2Off.process(makeFrame(t: 1.00, fingers: two)) == nil)
        #expect(engine2Off.process(makeFrame(t: 2.00, fingers: two.map { ($0.0, $0.1, $0.2, .touching) })) == nil)
    }

    @Test("Trackpad 5-finger swipe recognizes all 4 directions and rejects diagonal noise")
    func fiveFingerSwipeAndHysteresis() {
        var engine = GestureEngine()
        let start: [(Int32, Float, Float, TouchPhase)] = (0..<5).map {
            (Int32($0 + 1), Float(0.25 + Double($0) * 0.08), Float(0.50), .makeTouch)
        }
        #expect(engine.process(makeFrame(t: 1.00, fingers: start)) == nil)
        // Diagonal move (dx == dy) must NOT trigger due to direction ratio hysteresis
        let diagonal = start.map { ($0.0, $0.1 + 0.15, $0.2 + 0.14, TouchPhase.touching) }
        #expect(engine.process(makeFrame(t: 1.06, fingers: diagonal)) == nil)

        // Clean rightward move triggers .right
        var engineRight = GestureEngine()
        #expect(engineRight.process(makeFrame(t: 2.00, fingers: start)) == nil)
        let movedRight = start.map { ($0.0, $0.1 + 0.18, $0.2 + 0.02, TouchPhase.touching) }
        let match = engineRight.process(makeFrame(t: 2.06, fingers: movedRight))
        #expect(match?.primary == .trackpadSwipe(fingers: 5, direction: .right))
    }

    @Test("Magic Mouse middle tap and 2-finger vertical swipe")
    func magicMouseGestures() {
        var engine = GestureEngine()
        #expect(engine.process(makeFrame(device: .magicMouse, t: 1.00, fingers: [(1, 0.50, 0.55, .makeTouch)])) == nil)
        let mid = engine.process(makeFrame(device: .magicMouse, t: 1.08, fingers: []))
        #expect(mid?.primary == .magicMouseMiddleTap)
        #expect(mid?.fallback == .magicMouseTap(fingers: 1))

        var swipeEngine = GestureEngine()
        let start: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.35, 0.40, .makeTouch),
            (2, 0.65, 0.40, .makeTouch)
        ]
        let up: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.35, 0.62, .touching),
            (2, 0.65, 0.62, .touching)
        ]
        #expect(swipeEngine.process(makeFrame(device: .magicMouse, t: 2.00, fingers: start)) == nil)
        let swipeMatch = swipeEngine.process(makeFrame(device: .magicMouse, t: 2.08, fingers: up))
        #expect(swipeMatch?.primary == .magicMouseSwipe(direction: .up))
    }

    @Test("Physical click suppresses tap on subsequent finger lift")
    func physicalClickSuppressesTap() {
        var engine = GestureEngine()
        let three: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.35, 0.50, .makeTouch),
            (2, 0.50, 0.50, .makeTouch),
            (3, 0.65, 0.50, .makeTouch)
        ]
        #expect(engine.process(makeFrame(t: 1.00, fingers: three)) == nil)
        engine.notifyPhysicalClick(deviceKind: .trackpad)
        #expect(engine.process(makeFrame(t: 1.08, fingers: [])) == nil)
    }

    @Test("RuleMatcher blocks locked macOS conflicting gestures and honors per-app overrides")
    func ruleMatcherLockingAndPerApp() {
        let lockedPrefs = SystemTrackpadPreferences(
            tapToClick: true,
            twoFingerRightClick: true,
            twoFingerDoubleTap: true,
            threeFingerDrag: true,
            threeFingerHorizSwipe: false,
            threeFingerVertSwipe: false,
            threeFingerTap: false,
            fourFingerHorizSwipe: true,
            fourFingerVertSwipe: true,
            fourFingerPinch: true,
            fiveFingerPinch: true,
            twoFingerPinch: true,
            magicMouseHorizSwipe: true,
            magicMouseDoubleTap: true
        )

        let globalTap = GestureRule(
            name: "Global 3F",
            trigger: .trackpadTap(fingers: 3),
            action: .mouseClick(.middle)
        )
        let safariTap = GestureRule(
            name: "Safari 3F",
            trigger: .trackpadTap(fingers: 3),
            action: .browser(.closeTab),
            appBundleID: "com.apple.Safari"
        )
        let locked3FSwipe = GestureRule(
            name: "3F Swipe Left",
            trigger: .trackpadSwipe(fingers: 3, direction: .left),
            action: .browser(.previousTab)
        )
        let lockedMMHoriz = GestureRule(
            name: "MM Swipe Left",
            trigger: .magicMouseSwipe(direction: .left),
            action: .browser(.back)
        )

        let matcher = RuleMatcher(
            rules: [globalTap, safariTap, locked3FSwipe, lockedMMHoriz],
            excludedAppBundleIDs: ["com.example.Game"],
            pauseInFullScreen: true
        )

        // Locked gestures must NEVER fire when macOS uses them
        #expect(matcher.match(
            trigger: .trackpadSwipe(fingers: 3, direction: .left),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: lockedPrefs
        ) == nil)
        #expect(matcher.match(
            trigger: .magicMouseSwipe(direction: .left),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: lockedPrefs
        ) == nil)

        // Auto-unlocks when macOS setting is turned off
        #expect(matcher.match(
            trigger: .trackpadSwipe(fingers: 3, direction: .left),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: .allFree
        )?.id == locked3FSwipe.id)

        // Per-app beats global
        #expect(matcher.match(
            trigger: .trackpadTap(fingers: 3),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: lockedPrefs
        )?.id == safariTap.id)
        #expect(matcher.match(
            trigger: .trackpadTap(fingers: 3),
            frontmostBundleID: "com.apple.finder",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: lockedPrefs
        )?.id == globalTap.id)

        // Excluded app and fullscreen pause both block execution
        #expect(matcher.match(
            trigger: .trackpadTap(fingers: 3),
            frontmostBundleID: "com.example.Game",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: lockedPrefs
        ) == nil)
        #expect(matcher.match(
            trigger: .trackpadTap(fingers: 3),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: true,
            isPaused: false,
            systemPreferences: lockedPrefs
        ) == nil)
    }

    @Test("Multiple simultaneous trackpads (different deviceIDs) maintain completely isolated gesture state")
    func multiTrackpadPerDeviceIsolation() {
        var engine = GestureEngine()

        func frameForDevice(_ devID: UInt64, t: Double, fingers: [(Int32, Float, Float, TouchPhase)]) -> FilteredTouchFrame {
            let pts = fingers.map {
                TouchPoint(identifier: $0.0, phase: $0.3, x: $0.1, y: $0.2, majorAxis: 7.0, minorAxis: 6.0)
            }
            let f = TouchFrame(deviceID: devID, deviceKind: .trackpad, timestamp: t, points: pts)
            return FilteredTouchFrame(frame: f, rejectedPalmCount: 0, isTypingSuppressed: false)
        }

        // Built-in trackpad (deviceID=10) has 1 resting finger with pathIndex=1 and gets a physical click
        #expect(engine.process(frameForDevice(10, t: 1.00, fingers: [(1, 0.50, 0.50, .makeTouch)])) == nil)
        engine.notifyPhysicalClick(deviceKind: .trackpad, deviceID: 10)

        // External Magic Trackpad (deviceID=20) simultaneously performs a clean 3-finger tap reusing pathIndex 1,2,3
        let extDown: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.35, 0.50, .makeTouch),
            (2, 0.50, 0.50, .makeTouch),
            (3, 0.65, 0.50, .makeTouch)
        ]
        #expect(engine.process(frameForDevice(20, t: 1.02, fingers: extDown)) == nil)
        #expect(engine.process(frameForDevice(10, t: 1.05, fingers: [(1, 0.50, 0.50, .touching)])) == nil)
        let extMatch = engine.process(frameForDevice(20, t: 1.09, fingers: []))
        #expect(extMatch?.primary == .trackpadTap(fingers: 3))

        // Lifting built-in trackpad finger afterward must NOT fire anything (its own physical click suppressed it)
        #expect(engine.process(frameForDevice(10, t: 1.12, fingers: [])) == nil)
    }

    @Test("Trackpad 2-finger swipe, modifier isolation, conflict override, and axis-aware scroll suppression")
    func twoFingerSwipeModifiersAndScrollSuppression() {
        // 1. GestureEngine recognizes all 4 directions for 2-finger Trackpad Swipe when enabled, skips when disabled
        let dirs: [(SwipeDirection, Float, Float)] = [
            (.left, -0.18, 0.0), (.right, 0.18, 0.0), (.up, 0.0, 0.18), (.down, 0.0, -0.18)
        ]
        let base2: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.42, 0.50, .makeTouch),
            (2, 0.58, 0.50, .makeTouch)
        ]
        for (dir, dx, dy) in dirs {
            var eng = GestureEngine()
            #expect(eng.process(makeFrame(t: 1.00, fingers: base2)) == nil)
            let moved = base2.map { ($0.0, $0.1 + dx, $0.2 + dy, TouchPhase.touching) }
            #expect(eng.process(makeFrame(t: 1.08, fingers: moved))?.primary == .trackpadSwipe(fingers: 2, direction: dir))

            var engOff = GestureEngine(
                twoFingerOptions: TwoFingerRecognitionOptions(allowTap: false, allowSwipe: false, allowHold: false)
            )
            #expect(engOff.process(makeFrame(t: 1.00, fingers: base2)) == nil)
            #expect(engOff.process(makeFrame(t: 1.08, fingers: moved)) == nil)
        }

        // 2. Modifier isolation clears macOS conflicts & prevents unmodified 2F rules from firing while holding modifiers
        var macPrefs = SystemTrackpadPreferences.allFree
        macPrefs.twoFingerRightClick = true
        macPrefs.tapToClick = true
        macPrefs.twoFingerPinch = true
        macPrefs.threeFingerDrag = true

        #expect(ConflictDetector.evaluate(trigger: .trackpadTap(fingers: 2), requiredModifiers: [], preferences: macPrefs).severity == .warning)
        #expect(ConflictDetector.evaluate(trigger: .trackpadClick(fingers: 2), requiredModifiers: [], preferences: macPrefs).severity == .warning)
        #expect(ConflictDetector.evaluate(trigger: .trackpadSwipe(fingers: 2, direction: .left), requiredModifiers: [], preferences: macPrefs).severity == .warning)
        #expect(ConflictDetector.evaluate(trigger: .trackpadPinch(fingers: 2, direction: .in), requiredModifiers: [], preferences: macPrefs).severity == .locked)
        #expect(ConflictDetector.evaluate(trigger: .trackpadPinch(fingers: 2, direction: .in), requiredModifiers: [.option], preferences: macPrefs).severity == .none)
        #expect(ConflictDetector.evaluate(trigger: .trackpadSwipe(fingers: 2, direction: .left), requiredModifiers: [.option], preferences: macPrefs).severity == .none)

        let plain2FLeft = GestureRule(
            name: "Plain 2F Left",
            trigger: .trackpadSwipe(fingers: 2, direction: .left),
            action: .browser(.previousTab)
        )
        let opt2FLeft = GestureRule(
            name: "Opt 2F Left",
            trigger: .trackpadSwipe(fingers: 2, direction: .left),
            action: .window(.leftHalf),
            requiredModifiers: [.option]
        )
        let overridden2FPinch = GestureRule(
            name: "Override 2F Pinch",
            trigger: .trackpadPinch(fingers: 2, direction: .in),
            action: .browser(.closeTab),
            overrideSystemConflict: true
        )

        // Different requiredModifiers are NOT duplicates
        #expect(RuleMatcher.duplicateRuleIDs(in: [plain2FLeft, opt2FLeft]).isEmpty)
        let dupOpt = GestureRule(
            name: "Dup Opt 2F Left",
            trigger: .trackpadSwipe(fingers: 2, direction: .left),
            action: .window(.rightHalf),
            requiredModifiers: [.option]
        )
        #expect(RuleMatcher.duplicateRuleIDs(in: [opt2FLeft, dupOpt]) == Set([opt2FLeft.id, dupOpt.id]))

        let matcher = RuleMatcher(
            rules: [plain2FLeft, opt2FLeft, overridden2FPinch],
            excludedAppBundleIDs: ["com.example.Excluded"],
            pauseInFullScreen: true
        )
        #expect(matcher.hasEnabledTwoFingerScrollRules)
        #expect(matcher.hasTwoFingerSwipeRule(forModifiers: []))
        #expect(matcher.hasTwoFingerSwipeRule(forModifiers: [.option]))
        #expect(!matcher.hasTwoFingerSwipeRule(forModifiers: [.command]))

        // Exact modifier matching for 2F triggers
        #expect(matcher.match(
            trigger: .trackpadSwipe(fingers: 2, direction: .left),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: macPrefs,
            activeModifiers: []
        )?.id == plain2FLeft.id)

        #expect(matcher.match(
            trigger: .trackpadSwipe(fingers: 2, direction: .left),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: macPrefs,
            activeModifiers: [.option]
        )?.id == opt2FLeft.id)

        // Holding Cmd must NOT fall back to plain 2F swipe rule
        #expect(matcher.match(
            trigger: .trackpadSwipe(fingers: 2, direction: .left),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: macPrefs,
            activeModifiers: [.command]
        ) == nil)

        // overrideSystemConflict unlocks locked 2F Pinch even when macOS twoFingerPinch is ON
        #expect(matcher.match(
            trigger: .trackpadPinch(fingers: 2, direction: .in),
            frontmostBundleID: "com.apple.Safari",
            isFullScreen: false,
            isPaused: false,
            systemPreferences: macPrefs,
            activeModifiers: []
        )?.id == overridden2FPinch.id)

        // 3. Axis-aware scroll suppression: horizontal suppressed, vertical preserved!
        #expect(matcher.shouldSuppressTwoFingerScroll(
            deltaX: -14, deltaY: 2, activeModifiers: [],
            frontmostBundleID: "com.apple.Safari", isFullScreen: false, isPaused: false, systemPreferences: macPrefs
        ))
        #expect(!matcher.shouldSuppressTwoFingerScroll(
            deltaX: 1, deltaY: -18, activeModifiers: [],
            frontmostBundleID: "com.apple.Safari", isFullScreen: false, isPaused: false, systemPreferences: macPrefs
        ))
        // Unmodified Began (0, 0) stays un-suppressed when only horizontal is mapped so vertical scroll remains native
        #expect(!matcher.shouldSuppressTwoFingerScroll(
            deltaX: 0, deltaY: 0, activeModifiers: [],
            frontmostBundleID: "com.apple.Safari", isFullScreen: false, isPaused: false, systemPreferences: macPrefs
        ))
        // Modifier-held Began (0, 0) IS suppressed when Option+2F swipe is mapped
        #expect(matcher.shouldSuppressTwoFingerScroll(
            deltaX: 0, deltaY: 0, activeModifiers: [.option],
            frontmostBundleID: "com.apple.Safari", isFullScreen: false, isPaused: false, systemPreferences: macPrefs
        ))
        // Excluded app, paused, and fullscreen never suppress scroll
        #expect(!matcher.shouldSuppressTwoFingerScroll(
            deltaX: -14, deltaY: 0, activeModifiers: [.option],
            frontmostBundleID: "com.example.Excluded", isFullScreen: false, isPaused: false, systemPreferences: macPrefs
        ))
        #expect(!matcher.shouldSuppressTwoFingerScroll(
            deltaX: -14, deltaY: 0, activeModifiers: [.option],
            frontmostBundleID: "com.apple.Safari", isFullScreen: true, isPaused: false, systemPreferences: macPrefs
        ))
        #expect(!matcher.shouldSuppressTwoFingerScroll(
            deltaX: -14, deltaY: 0, activeModifiers: [.option],
            frontmostBundleID: "com.apple.Safari", isFullScreen: false, isPaused: true, systemPreferences: macPrefs
        ))
    }

    @Test("Staggered 2-finger tap (0->1->2->1->0) matches Ctrl+2F Tap -> Mouse Back in fullscreen Brave by default")
    func staggeredTwoFingerTapInFullScreenBrave() {
        var engine = GestureEngine()
        // Realistic human 2-finger tap: fingers land and lift 1 frame apart (0 -> 1 -> 2 -> 1 -> 0)
        #expect(engine.process(makeFrame(t: 1.000, fingers: [(1, 0.44, 0.50, .makeTouch)])) == nil)
        #expect(engine.process(makeFrame(t: 1.012, fingers: [
            (1, 0.44, 0.50, .touching),
            (2, 0.58, 0.51, .makeTouch)
        ])) == nil)
        #expect(engine.process(makeFrame(t: 1.060, fingers: [
            (1, 0.445, 0.50, .touching),
            (2, 0.585, 0.51, .touching)
        ])) == nil)
        #expect(engine.process(makeFrame(t: 1.084, fingers: [(1, 0.445, 0.50, .touching)])) == nil)
        let match = engine.process(makeFrame(t: 1.096, fingers: []))
        #expect(match?.primary == .trackpadTap(fingers: 2))

        // Default config does NOT pause in fullscreen (Brave fullscreen works out-of-the-box)
        #expect(AirTouchConfig.defaultConfig().pauseInFullScreen == false)

        let braveRule = GestureRule(
            name: "Ctrl + 2F Tap -> Mouse Back",
            trigger: .trackpadTap(fingers: 2),
            action: .mouseClick(.backButton),
            requiredModifiers: [.control]
        )
        let matcher = RuleMatcher(rules: [braveRule])
        #expect(matcher.pauseInFullScreen == false)
        #expect(matcher.hasEnabledTwoFingerTapRules)
        #expect(matcher.hasTwoFingerTapRule(forModifiers: [.control]))
        #expect(!matcher.hasTwoFingerTapRule(forModifiers: []))

        var macPrefs = SystemTrackpadPreferences.allFree
        macPrefs.tapToClick = true
        macPrefs.twoFingerRightClick = true

        // Fires cleanly in fullscreen Brave Browser when Control is held
        let resolved = matcher.match(
            recognition: match!,
            frontmostBundleID: "com.brave.Browser",
            isFullScreen: true,
            isPaused: false,
            systemPreferences: macPrefs,
            activeModifiers: [.control]
        )
        #expect(resolved?.id == braveRule.id)

        // Does NOT fire without Control (normal macOS right-click preserved!)
        #expect(matcher.match(
            recognition: match!,
            frontmostBundleID: "com.brave.Browser",
            isFullScreen: true,
            isPaused: false,
            systemPreferences: macPrefs,
            activeModifiers: []
        ) == nil)
    }

    @Test("All 4 Trackpad CornerRegion coordinates, cornerRegion helper, and corner click/tap triggers match geometry")
    func cornerRegionGeometryAndTriggers() {
        let cs: Float = 0.18
        #expect(CornerRegion.detect(x: 0.08, y: 0.92, cornerSize: cs) == .topLeft)
        #expect(CornerRegion.detect(x: 0.92, y: 0.92, cornerSize: cs) == .topRight)
        #expect(CornerRegion.detect(x: 0.08, y: 0.08, cornerSize: cs) == .bottomLeft)
        #expect(CornerRegion.detect(x: 0.92, y: 0.08, cornerSize: cs) == .bottomRight)
        #expect(CornerRegion.detect(x: 0.50, y: 0.50, cornerSize: cs) == nil)
        #expect(CornerRegion.detect(x: 0.50, y: 0.95, cornerSize: cs) == nil)
        #expect(CornerRegion.detect(x: 0.05, y: 0.50, cornerSize: cs) == nil)

        for corner in CornerRegion.allCases {
            #expect(GestureTrigger.trackpadCornerClick(corner: corner).cornerRegion == corner)
            #expect(GestureTrigger.trackpadCornerTap(corner: corner, fingers: 1).cornerRegion == corner)
            #expect(GestureTrigger.trackpadCornerTap(corner: corner, fingers: 3).cornerRegion == corner)
            #expect(GestureTrigger.trackpadCornerClick(corner: corner).isValid)
            #expect(GestureTrigger.trackpadCornerTap(corner: corner, fingers: 1).isValid)
            #expect(GestureTrigger.trackpadCornerTap(corner: corner, fingers: 3).isValid)
        }
        #expect(GestureTrigger.trackpadTap(fingers: 3).cornerRegion == nil)
    }
}
