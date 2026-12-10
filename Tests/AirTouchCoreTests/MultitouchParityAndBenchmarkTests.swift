import AirTouchCore
import CMultitouchBridge
import Foundation
import Testing

@Suite("Full Multitouch Parity, Localization & Performance Benchmarks")
struct MultitouchParityAndBenchmarkTests {
    private func makeFrame(
        device: DeviceKind = .trackpad,
        t: Double,
        fingers: [(id: Int32, x: Float, y: Float, phase: TouchPhase)]
    ) -> FilteredTouchFrame {
        let pts = fingers.map {
            TouchPoint(identifier: $0.id, phase: $0.phase, x: $0.x, y: $0.y, majorAxis: 7.5, minorAxis: 6.5)
        }
        let frame = TouchFrame(deviceKind: device, timestamp: t, points: pts)
        return FilteredTouchFrame(frame: frame, rejectedPalmCount: 0, isTypingSuppressed: false)
    }

    @Test("Trackpad 3-finger and 4-finger Rotate clockwise and counter-clockwise")
    func trackpadRotateCWAndCCW() {
        // 3 fingers positioned around center (0.5, 0.5) at radius 0.16, rotated clockwise by -0.50 rad (~28.6 deg)
        func ringFingers(count: Int, baseAngle: Float, phase: TouchPhase) -> [(Int32, Float, Float, TouchPhase)] {
            (0..<count).map { i in
                let theta = baseAngle + Float(i) * (2.0 * Float.pi / Float(count))
                return (Int32(i + 1), 0.5 + 0.16 * cosf(theta), 0.5 + 0.16 * sinf(theta), phase)
            }
        }

        for count in [3, 4] {
            var cwEngine = GestureEngine()
            #expect(cwEngine.process(makeFrame(t: 1.00, fingers: ringFingers(count: count, baseAngle: 0.0, phase: .makeTouch))) == nil)
            let cwMatch = cwEngine.process(makeFrame(t: 1.08, fingers: ringFingers(count: count, baseAngle: -0.52, phase: .touching)))
            #expect(cwMatch?.primary == .trackpadRotate(fingers: count, direction: .clockwise))

            var ccwEngine = GestureEngine()
            #expect(ccwEngine.process(makeFrame(t: 2.00, fingers: ringFingers(count: count, baseAngle: Float.pi - 0.10, phase: .makeTouch))) == nil)
            // Crosses +pi / -pi wrap-around boundary!
            let ccwMatch = ccwEngine.process(makeFrame(t: 2.08, fingers: ringFingers(count: count, baseAngle: Float.pi + 0.42, phase: .touching)))
            #expect(ccwMatch?.primary == .trackpadRotate(fingers: count, direction: .counterClockwise))
        }
    }

    @Test("Trackpad 2-finger rotate locks when macOS TrackpadRotate is enabled and unlocks when disabled")
    func twoFingerRotateConflictLock() {
        var prefs = SystemTrackpadPreferences.allFree
        prefs.trackpadRotate = true
        #expect(ConflictDetector.evaluate(trigger: .trackpadRotate(fingers: 2, direction: .clockwise), preferences: prefs).severity == .locked)
        #expect(ConflictDetector.evaluate(trigger: .trackpadRotate(fingers: 3, direction: .clockwise), preferences: prefs).severity == .none)

        prefs.trackpadRotate = false
        #expect(ConflictDetector.evaluate(trigger: .trackpadRotate(fingers: 2, direction: .clockwise), preferences: prefs).severity == .none)
    }

    @Test("Trackpad 3-resting TipTap, 5-finger Hold, Magic Mouse 4-finger Tap and 3-finger Swipe")
    func extendedGesturesParity() {
        // 3 resting + 1 right TipTap
        var tipEngine = GestureEngine()
        let rest3: [(Int32, Float, Float, TouchPhase)] = [
            (1, 0.25, 0.50, .makeTouch),
            (2, 0.35, 0.50, .makeTouch),
            (3, 0.45, 0.50, .makeTouch)
        ]
        #expect(tipEngine.process(makeFrame(t: 1.00, fingers: rest3)) == nil)
        #expect(tipEngine.process(makeFrame(t: 1.09, fingers: rest3.map { ($0.0, $0.1, $0.2, .touching) })) == nil)
        var withTap = rest3.map { ($0.0, $0.1, $0.2, TouchPhase.touching) }
        withTap.append((4, 0.72, 0.50, .makeTouch))
        #expect(tipEngine.process(makeFrame(t: 1.11, fingers: withTap)) == nil)
        let tipMatch = tipEngine.process(makeFrame(t: 1.17, fingers: rest3.map { ($0.0, $0.1, $0.2, .touching) }))
        #expect(tipMatch?.primary == .trackpadTipTap(restingFingers: 3, side: .right))

        // 5-finger Hold
        var holdEngine = GestureEngine()
        let five: [(Int32, Float, Float, TouchPhase)] = (0..<5).map {
            (Int32($0 + 1), Float(0.20 + Double($0) * 0.14), 0.50, .makeTouch)
        }
        #expect(holdEngine.process(makeFrame(t: 2.00, fingers: five)) == nil)
        let holdMatch = holdEngine.process(makeFrame(t: 2.52, fingers: five.map { ($0.0, $0.1, $0.2, .touching) }))
        #expect(holdMatch?.primary == .trackpadHold(fingers: 5))

        // Magic Mouse 4-finger Tap
        var mmTapEngine = GestureEngine()
        let mm4: [(Int32, Float, Float, TouchPhase)] = (0..<4).map {
            (Int32($0 + 1), Float(0.20 + Double($0) * 0.18), 0.50, .makeTouch)
        }
        #expect(mmTapEngine.process(makeFrame(device: .magicMouse, t: 3.00, fingers: mm4)) == nil)
        let mm4Match = mmTapEngine.process(makeFrame(device: .magicMouse, t: 3.08, fingers: []))
        #expect(mm4Match?.primary == .magicMouseTap(fingers: 4))

        // Magic Mouse 3-finger Swipe (all 4 directions)
        let deltas: [(SwipeDirection, Float, Float)] = [
            (.left, -0.20, 0.0), (.right, 0.20, 0.0), (.up, 0.0, 0.20), (.down, 0.0, -0.20)
        ]
        for (dir, dx, dy) in deltas {
            var mmSwipeEngine = GestureEngine()
            let start: [(Int32, Float, Float, TouchPhase)] = [
                (1, 0.30, 0.50, .makeTouch),
                (2, 0.50, 0.50, .makeTouch),
                (3, 0.70, 0.50, .makeTouch)
            ]
            #expect(mmSwipeEngine.process(makeFrame(device: .magicMouse, t: 4.00, fingers: start)) == nil)
            let moved = start.map { ($0.0, $0.1 + dx, $0.2 + dy, TouchPhase.touching) }
            let m = mmSwipeEngine.process(makeFrame(device: .magicMouse, t: 4.08, fingers: moved))
            #expect(m?.primary == .magicMouseThreeFingerSwipe(direction: dir))
        }
    }

    @Test("Staggered 3-finger tap landing 45ms apart recognizes as 3-finger tap and does NOT misfire TipTap")
    func staggeredTapDoesNotMisfireTipTap() {
        var engine = GestureEngine()
        #expect(engine.process(makeFrame(t: 1.00, fingers: [(1, 0.35, 0.50, .makeTouch)])) == nil)
        #expect(engine.process(makeFrame(t: 1.045, fingers: [
            (1, 0.35, 0.50, .touching),
            (2, 0.50, 0.50, .makeTouch)
        ])) == nil)
        #expect(engine.process(makeFrame(t: 1.06, fingers: [
            (1, 0.35, 0.50, .touching),
            (2, 0.50, 0.50, .touching),
            (3, 0.65, 0.50, .makeTouch)
        ])) == nil)
        let lift = engine.process(makeFrame(t: 1.12, fingers: []))
        #expect(lift?.primary == .trackpadTap(fingers: 3))
    }

    @Test("All 34 Rectangle-style WindowGeometry layouts, repeat cycling, and Drag-to-Snap zones")
    func fullWindowManagementParity() {
        let primary = ScreenDescriptor(
            id: 1,
            fullFrameAppKit: Rect2D(x: 0, y: 0, width: 1440, height: 900),
            visibleFrameAppKit: Rect2D(x: 0, y: 60, width: 1440, height: 815), // AX y=25..840
            isPrimary: true
        )
        let external = ScreenDescriptor(
            id: 2,
            fullFrameAppKit: Rect2D(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrameAppKit: Rect2D(x: 1440, y: 0, width: 1920, height: 1055),
            isPrimary: false
        )
        let win = Rect2D(x: 200, y: 120, width: 700, height: 500)

        // All 6 sixths tile the visible frame cleanly
        let sixths: [WindowAction] = [
            .topLeftSixth, .topCenterSixth, .topRightSixth,
            .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth
        ]
        var totalSixthArea = 0.0
        for s in sixths {
            let r = WindowGeometry.targetAXRect(for: s, currentWindowAXRect: win, screens: [primary], gap: 0)
            #expect(r != nil)
            if let r { totalSixthArea += r.width * r.height }
        }
        #expect(abs(totalSixthArea - (1440.0 * 815.0)) < 1.0)

        // Maximize height/width, centerHalf, centerTwoThirds, larger/smaller
        let maxH = WindowGeometry.targetAXRect(for: .maximizeHeight, currentWindowAXRect: win, screens: [primary], gap: 0)
        #expect(maxH?.y == 25 && maxH?.height == 815 && maxH?.width == 700)

        let maxW = WindowGeometry.targetAXRect(for: .maximizeWidth, currentWindowAXRect: win, screens: [primary], gap: 0)
        #expect(maxW?.x == 0 && maxW?.width == 1440 && maxW?.height == 500)

        let larger = WindowGeometry.targetAXRect(for: .makeLarger, currentWindowAXRect: win, screens: [primary], gap: 0)
        #expect((larger?.width ?? 0) > win.width && (larger?.height ?? 0) > win.height)

        let smaller = WindowGeometry.targetAXRect(for: .makeSmaller, currentWindowAXRect: win, screens: [primary], gap: 0)
        #expect((smaller?.width ?? 9999) < win.width && (smaller?.height ?? 9999) < win.height)

        // Repeated cycling: Left Half -> Left Two-Thirds -> Left Third -> Left Half
        let leftHalfRect = WindowGeometry.targetAXRect(for: .leftHalf, currentWindowAXRect: win, screens: [primary], gap: 0)!
        #expect(WindowGeometry.cycledAction(for: .leftHalf, currentWindowAXRect: leftHalfRect, screens: [primary], gap: 0) == .leftTwoThirds)
        let leftTwoThirdsRect = WindowGeometry.targetAXRect(for: .leftTwoThirds, currentWindowAXRect: win, screens: [primary], gap: 0)!
        #expect(WindowGeometry.cycledAction(for: .leftHalf, currentWindowAXRect: leftTwoThirdsRect, screens: [primary], gap: 0) == .leftThird)
        let leftThirdRect = WindowGeometry.targetAXRect(for: .leftThird, currentWindowAXRect: win, screens: [primary], gap: 0)!
        #expect(WindowGeometry.cycledAction(for: .leftHalf, currentWindowAXRect: leftThirdRect, screens: [primary], gap: 0) == .leftHalf)

        // Drag-to-Snap hot zones
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 5, y: 30, screens: [primary, external])?.action == .topLeftQuarter)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 1435, y: 30, screens: [primary, external])?.action == .topRightQuarter)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 5, y: 835, screens: [primary, external])?.action == .bottomLeftQuarter)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 1435, y: 835, screens: [primary, external])?.action == .bottomRightQuarter)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 720, y: 28, screens: [primary, external])?.action == .maximize)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 4, y: 420, screens: [primary, external])?.action == .leftHalf)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 1436, y: 420, screens: [primary, external])?.action == .rightHalf)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 720, y: 836, screens: [primary, external])?.action == .bottomHalf)
        #expect(WindowGeometry.dragSnapTarget(cursorAXPointX: 720, y: 420, screens: [primary, external]) == nil)
    }

    @Test("ConfigStore v1 backward compatibility, typeText security, WindowHotkeys validation, and Merge")
    func configV1CompatibilityTypeTextAndMergeSecurity() throws {
        // 1. Legacy v1 JSON (missing v2 optional fields) decodes cleanly with safe defaults
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "rules": [],
          "excludedAppBundleIDs": ["com.apple.Terminal"],
          "sensitivity": {
            "tapMaxDuration": 0.24,
            "tapMaxMovement": 0.045,
            "swipeMinDistance": 0.13,
            "swipeDirectionRatio": 1.7,
            "pinchMinScaleDelta": 0.18,
            "tipTapMaxDuration": 0.24,
            "holdMinDuration": 0.45,
            "cooldownDuration": 0.24,
            "cornerSize": 0.18,
            "windowGap": 0.0
          },
          "palmRejection": {
            "enabled": true,
            "maxMajorAxis": 22.0,
            "maxMinorAxis": 16.0,
            "edgeExclusionWidth": 0.06,
            "typingGuardSeconds": 0.25
          },
          "hapticFeedbackEnabled": true,
          "hudFeedbackEnabled": true,
          "pauseInFullScreen": true,
          "launchAtLogin": false
        }
        """
        let decodedLegacy = try ConfigStore.decodeStrict(from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.sensitivity.rotateMinAngle == 0.32)
        #expect(decodedLegacy.dragToSnapEnabled == false)
        #expect(decodedLegacy.windowHotkeysEnabled == false)
        #expect(decodedLegacy.hapticStrength == .medium)

        // 2. typeText validation blocks control/newline/BiDi/oversized/empty strings
        #expect(Action.validatedTypeText("Merhaba AirTouch!") == "Merhaba AirTouch!")
        #expect(Action.validatedTypeText("") == nil)
        #expect(Action.validatedTypeText("   ") == nil)
        #expect(Action.validatedTypeText("line1\nline2") == nil)
        #expect(Action.validatedTypeText("spoof\u{202E}text") == nil)
        #expect(Action.validatedTypeText(String(repeating: "a", count: 257)) == nil)

        // 3. Import locks typeText and disables windowHotkeysEnabled; Merge preserves existing config
        let incoming = AirTouchConfig(
            rules: [
                GestureRule(name: "Snippet", trigger: .mouseButton(button: 4), action: .typeText("hello@example.com"), isEnabled: true),
                GestureRule(name: "Corner Click", trigger: .trackpadCornerClick(corner: .topRight), action: .desktop(.notificationCenter), isEnabled: true)
            ],
            excludedAppBundleIDs: ["com.other.App"],
            launchAtLogin: true,
            windowHotkeysEnabled: true
        )
        let imported = try ConfigStore.importData(try ConfigStore.encode(incoming))
        #expect(imported.launchAtLogin == false)
        #expect(imported.windowHotkeysEnabled == false)
        #expect(imported.rules[0].isEnabled == false && imported.rules[0].requiresManualConfirmation == true)
        #expect(imported.rules[1].isEnabled == true && imported.rules[1].requiresManualConfirmation == false)

        let existing = AirTouchConfig.defaultConfig()
        let merged = try ConfigStore.mergeImported(imported, into: existing)
        #expect(merged.rules.count == existing.rules.count + 2)
        #expect(merged.excludedAppBundleIDs == existing.excludedAppBundleIDs)
        let mergedSnippet = merged.rules.first { $0.name == "Snippet" }
        #expect(mergedSnippet?.isEnabled == false && mergedSnippet?.requiresManualConfirmation == true)

        // 4. Reject invalid WindowHotkeyBinding (unmodified key) & invalid trigger bounds
        var badHotkeyCfg = AirTouchConfig.defaultConfig()
        badHotkeyCfg.windowHotkeys = [WindowHotkeyBinding(action: .leftHalf, keyCode: 0, modifiers: [])]
        #expect(throws: ConfigError.invalidWindowHotkey(index: 0)) {
            try badHotkeyCfg.validate()
        }

        let badTriggers: [GestureTrigger] = [
            .trackpadRotate(fingers: 5, direction: .clockwise),
            .trackpadTipTap(restingFingers: 4, side: .left),
            .trackpadHold(fingers: 1),
            .trackpadSwipe(fingers: 1, direction: .left),
            .magicMouseClick(fingers: 5),
            .mouseButton(button: 1)
        ]
        for t in badTriggers {
            #expect(!t.isValid)
        }

        let validTwoFingerTriggers: [GestureTrigger] = [
            .trackpadTap(fingers: 2),
            .trackpadClick(fingers: 2),
            .trackpadHold(fingers: 2),
            .trackpadSwipe(fingers: 2, direction: .left),
            .trackpadPinch(fingers: 2, direction: .in),
            .trackpadRotate(fingers: 2, direction: .clockwise)
        ]
        for t in validTwoFingerTriggers {
            #expect(t.isValid)
        }
    }

    @Test("RuleMatcher duplicate detector catches identical trigger+scope pairs")
    func duplicateRuleDetection() {
        let r1 = GestureRule(name: "A", trigger: .trackpadTap(fingers: 3), action: .mouseClick(.middle))
        let r2 = GestureRule(name: "B", trigger: .trackpadTap(fingers: 3), action: .browser(.newTab))
        let r3 = GestureRule(name: "Safari", trigger: .trackpadTap(fingers: 3), action: .browser(.closeTab), appBundleID: "com.apple.Safari")
        let dupes = RuleMatcher.duplicateRuleIDs(in: [r1, r2, r3])
        #expect(dupes.contains(r1.id))
        #expect(dupes.contains(r2.id))
        #expect(!dupes.contains(r3.id))
    }

    @Test("Turkish and English Localizable.strings have 100% key parity")
    func localizationKeyParity() throws {
        let trPath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/AirTouchApp/Resources/tr.lproj/Localizable.strings")
        let enPath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/AirTouchApp/Resources/en.lproj/Localizable.strings")

        let trDict = try #require(NSDictionary(contentsOf: trPath) as? [String: String])
        let enDict = try #require(NSDictionary(contentsOf: enPath) as? [String: String])

        let missingInEN = Set(trDict.keys).subtracting(enDict.keys)
        let missingInTR = Set(enDict.keys).subtracting(trDict.keys)
        #expect(missingInEN.isEmpty, "Missing in en.lproj: \(missingInEN.sorted())")
        #expect(missingInTR.isEmpty, "Missing in tr.lproj: \(missingInTR.sorted())")
        #expect(trDict.count >= 150)
    }

    @Test("Hot-path throughput benchmark: 20,000 touch frames & 50,000 O(1) RuleMatcher lookups")
    func hotPathPerformanceBenchmark() {
        var dev = ATDeviceInfo(deviceID: 1, familyID: 100, surfaceWidth: 11500, surfaceHeight: 7500, isBuiltIn: true)
        let palm = PalmFilter()
        var engine = GestureEngine()

        // Build 200 active rules to stress RuleMatcher O(1) index
        var rules: [GestureRule] = []
        for i in 0..<200 {
            rules.append(
                GestureRule(
                    name: "Rule \(i)",
                    trigger: .trackpadTap(fingers: 3 + (i % 3)),
                    action: .mouseClick(.middle),
                    appBundleID: i == 0 ? nil : "com.example.App\(i)"
                )
            )
        }
        let matcher = RuleMatcher(rules: rules, excludedAppBundleIDs: ["com.blocked.Game"])

        var touches = [ATMTTouch](repeating: ATMTTouch(), count: 3)
        for i in 0..<3 {
            touches[i] = ATMTTouch(
                frame: 1, timestamp: 1.0, pathIndex: Int32(i + 1), state: 4, fingerID: Int32(i + 1), handID: 1,
                normalizedVector: ATMTVector(
                    position: ATMTPoint(x: Float(0.30 + Double(i) * 0.15), y: 0.50),
                    velocity: ATMTPoint(x: 0.01, y: 0.0)
                ),
                total: 1.2, field9: 0, angle: 0.1, majorAxis: 8.5, minorAxis: 7.0,
                absoluteVector: ATMTVector(position: ATMTPoint(x: 0, y: 0), velocity: ATMTPoint(x: 0, y: 0)),
                field14: 0, field15: 0, zDensity: 1.0
            )
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        var out = ATRawFrame()
        var matchCount = 0
        for iter in 0..<20_000 {
            let phase: Int32 = (iter % 10 == 9) ? 0 : 4
            let cnt: Int32 = (phase == 0) ? 0 : 3
            let ts = Double(iter) * 0.008 // 125Hz stream
            let ok = touches.withUnsafeBufferPointer { buf in
                at_bridge_validate_and_convert(cnt > 0 ? buf.baseAddress : nil, cnt, &dev, ts, Int32(iter), &out)
            }
            if ok {
                let tf = TouchFrame(rawFrame: out)
                let ff = palm.filter(frame: tf, secondsSinceLastKeyDown: 5.0)
                if let rec = engine.process(ff),
                   matcher.match(
                       recognition: rec,
                       frontmostBundleID: "com.example.App150",
                       isFullScreen: false,
                       isPaused: false,
                       systemPreferences: .allFree
                   ) != nil {
                    matchCount += 1
                }
            }
        }
        let pipelineElapsed = CFAbsoluteTimeGetCurrent() - t0
        #expect(matchCount > 0)
        // Must comfortably process 20,000 frames well under 2.0s even under Debug/ASan/TSan!
        #expect(pipelineElapsed < 2.0, "20,000 frames took \(pipelineElapsed)s")

        let t1 = CFAbsoluteTimeGetCurrent()
        var lookupHits = 0
        for _ in 0..<50_000 {
            if matcher.match(
                trigger: .trackpadTap(fingers: 3),
                frontmostBundleID: "com.example.App199",
                isFullScreen: false,
                isPaused: false,
                systemPreferences: .allFree
            ) != nil {
                lookupHits += 1
            }
        }
        let lookupElapsed = CFAbsoluteTimeGetCurrent() - t1
        #expect(lookupHits == 50_000)
        #expect(lookupElapsed < 1.5, "50,000 O(1) lookups took \(lookupElapsed)s")
    }

    @Test("All Workflow Presets are valid, macOS-conflict-free, safe, and merge idempotently")
    func workflowPresetsValidationAndSafety() throws {
        let strictMacOSPrefs = SystemTrackpadPreferences(
            tapToClick: true,
            twoFingerRightClick: true,
            twoFingerDoubleTap: true,
            threeFingerDrag: true,
            threeFingerHorizSwipe: true,
            threeFingerVertSwipe: true,
            threeFingerTap: false,
            fourFingerHorizSwipe: true,
            fourFingerVertSwipe: true,
            fourFingerPinch: true,
            fiveFingerPinch: true,
            twoFingerPinch: true,
            magicMouseHorizSwipe: true,
            magicMouseDoubleTap: true,
            trackpadRotate: true
        )

        for preset in AirTouchPreset.allCases {
            for english in [true, false] {
                let rules = preset.rules(preferEnglish: english)
                #expect(!rules.isEmpty)
                for rule in rules {
                    #expect(rule.isValid, "Invalid rule in preset \(preset): \(rule.name)")
                    // Presets are first-party and applied locally (not imported), so built-in mouse
                    // clicks are fine; anything that runs external targets or injects input is not.
                    let isMouseClick: Bool = { if case .mouseClick = rule.action { return true }; return false }()
                    #expect(isMouseClick || !rule.action.requiresImportConfirmation, "Preset \(preset) must only use built-in safe actions")
                    let conflict = ConflictDetector.evaluate(
                        trigger: rule.trigger,
                        requiredModifiers: rule.requiredModifiers,
                        preferences: strictMacOSPrefs
                    )
                    #expect(conflict.severity != .locked, "Preset \(preset) rule '\(rule.name)' locked under default macOS prefs")
                }

                let base = AirTouchConfig.defaultConfig(preferEnglish: english)
                let first = try AirTouchPreset.apply(preset, into: base, preferEnglish: english)
                let second = try AirTouchPreset.apply(preset, into: first.config, preferEnglish: english)
                #expect(second.addedCount == 0, "Applying preset \(preset) twice must be idempotent")
                #expect(second.config.rules.count == first.config.rules.count)
                if preset == .windowTiling {
                    #expect(first.config.dragToSnapEnabled)
                }
            }
        }
    }
}
