import AirTouchCore
import CMultitouchBridge
import Darwin
import Foundation
import Testing

@Suite("Adversarial Security & Penetration Tests")
struct AdversarialSecurityTests {
    @Test("ConfigStore.load rejects symlink attacks (O_NOFOLLOW)")
    func rejectsSymlinkOnLoad() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchSec-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let targetURL = tmpDir.appendingPathComponent("real.json")
        try ConfigStore.save(.defaultConfig(), to: targetURL)

        let symlinkURL = tmpDir.appendingPathComponent("symlink.json")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetURL)

        #expect(throws: ConfigError.unsafeFileType) {
            _ = try ConfigStore.load(from: symlinkURL)
        }
    }

    @Test("ConfigStore.load rejects named FIFO pipe without blocking (DoS protection)")
    func rejectsFIFOPipeOnLoad() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchFIFO-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let fifoURL = tmpDir.appendingPathComponent("config.json")
        #expect(mkfifo(fifoURL.path, 0o600) == 0)

        #expect(throws: ConfigError.unsafeFileType) {
            _ = try ConfigStore.load(from: fifoURL)
        }
    }

    @Test("Rejects unknown nested JSON keys inside sensitivity, palmRejection, and rules")
    func rejectsNestedUnknownKeys() throws {
        let baseData = try ConfigStore.encode(.defaultConfig())
        var root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])

        // 1. sensitivity nested unknown key
        var sens = try #require(root["sensitivity"] as? [String: Any])
        sens["evilSensitivityFlag"] = 1
        root["sensitivity"] = sens
        let sensData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "sensitivity", keys: ["evilSensitivityFlag"])) {
            _ = try ConfigStore.decodeStrict(from: sensData)
        }

        // 2. palmRejection nested unknown key
        root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        var palm = try #require(root["palmRejection"] as? [String: Any])
        palm["backdoor"] = true
        root["palmRejection"] = palm
        let palmData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "palmRejection", keys: ["backdoor"])) {
            _ = try ConfigStore.decodeStrict(from: palmData)
        }

        // 3. rules[0] nested unknown key
        root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        var rules = try #require(root["rules"] as? [[String: Any]])
        rules[0]["shellCommand"] = "id"
        root["rules"] = rules
        let ruleData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "rules[0]", keys: ["shellCommand"])) {
            _ = try ConfigStore.decodeStrict(from: ruleData)
        }
    }

    @Test("Rejects duplicate rule UUIDs")
    func rejectsDuplicateRuleIDs() {
        let dupID = UUID()
        let cfg = AirTouchConfig(rules: [
            GestureRule(id: dupID, name: "Rule A", trigger: .trackpadTap(fingers: 3), action: .mouseClick(.middle)),
            GestureRule(id: dupID, name: "Rule B", trigger: .trackpadTap(fingers: 4), action: .mouseClick(.right))
        ])
        #expect(throws: ConfigError.duplicateRuleID(dupID)) {
            try cfg.validate()
        }
    }

    @Test("Rejects >500 rules and >200 excluded bundle IDs")
    func rejectsOversizedRuleAndExcludedLists() {
        let tooManyRules = (0...AirTouchConfig.maxRuleCount).map { i in
            GestureRule(name: "Rule \(i)", trigger: .trackpadTap(fingers: 3), action: .mouseClick(.middle))
        }
        #expect(throws: ConfigError.tooManyRules(AirTouchConfig.maxRuleCount + 1)) {
            try AirTouchConfig(rules: tooManyRules).validate()
        }

        let tooManyApps = (0...AirTouchConfig.maxExcludedAppCount).map { "com.example.app\($0)" }
        #expect(throws: ConfigError.tooManyExcludedApps(AirTouchConfig.maxExcludedAppCount + 1)) {
            try AirTouchConfig(excludedAppBundleIDs: tooManyApps).validate()
        }
    }

    @Test("Deeply nested JSON and malformed binary payloads fail cleanly without crash")
    func handlesDeeplyNestedAndMalformedJSON() {
        let deep = String(repeating: "[", count: 1000) + String(repeating: "]", count: 1000)
        do {
            _ = try ConfigStore.decodeStrict(from: Data(deep.utf8))
            Issue.record("Deeply nested JSON should have failed")
        } catch let err as ConfigError {
            if case .decodingFailed = err {
                // expected
            } else {
                Issue.record("Unexpected ConfigError: \(err)")
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }

        let fuzzPayloads: [Data] = [
            Data(),
            Data("null".utf8),
            Data("[]".utf8),
            Data("{\"schemaVersion\":1".utf8),
            Data([0xFF, 0xFE, 0x00, 0x01, 0x7B, 0x7D]),
            Data("{\"schemaVersion\":1,\"rules\":[{\"action\":{\"unknownCase\":{}}}]}".utf8)
        ]
        for payload in fuzzPayloads {
            #expect(throws: (any Error).self) {
                _ = try ConfigStore.decodeStrict(from: payload)
            }
        }
    }

    @Test("URL validation blocks embedded credentials, phishing user@host, and dangerous schemes")
    func blocksAdversarialURLs() {
        let evilURLs = [
            "https://apple.com@evil.example/login",
            "https://user:secret@example.com/",
            "file:///Users/example/.ssh/id_rsa",
            "javascript:alert(document.domain)",
            "x-apple.systempreferences:com.apple.preference.security",
            "shortcuts://run-shortcut?name=Evil",
            "ftp://example.com/file",
            "https://example.com/\u{0000}evil",
            "https://example.com/space here"
        ]
        for bad in evilURLs {
            #expect(Action.validatedURL(from: bad) == nil, "Expected URL to be rejected: \(bad)")
        }
    }

    @Test("Shortcut name validation blocks Unicode BiDi spoofing and leading dashes")
    func blocksAdversarialShortcutNames() {
        let evilNames = [
            "-i",
            "--output-path=/tmp/pwn",
            "   --help",
            "Normal\u{202E}evil",
            "\u{200F}HiddenRTL",
            "\u{2066}Isolated",
            "\u{FEFF}BOMPrefix",
            "Line1\r\nLine2",
            "Null\0Byte"
        ]
        for bad in evilNames {
            #expect(Action.validatedShortcutName(bad) == nil, "Expected shortcut name to be rejected: \(bad.debugDescription)")
        }
    }

    @Test("Bundle ID validation blocks path traversal and shell metacharacters")
    func blocksAdversarialBundleIDs() {
        let evilIDs = [
            "../com.apple.Safari",
            "com.apple.Safari;rm -rf /",
            "com.apple.Safari`id`",
            "com..double",
            ".leading.dot",
            "trailing.dot.",
            "nodots",
            ""
        ]
        for bad in evilIDs {
            #expect(Action.validatedBundleID(bad) == nil, "Expected bundle ID to be rejected: \(bad)")
        }
    }

    @Test("Import unconditionally forces Shortcuts rules disabled even if JSON claims confirmed=false/enabled=true")
    func importCannotBypassShortcutLockdown() throws {
        let rawConfig = AirTouchConfig(rules: [
            GestureRule(
                name: "Sneaky Shortcut",
                trigger: .trackpadTap(fingers: 3),
                action: .runShortcut(name: "Delete All Files"),
                isEnabled: true,
                requiresManualConfirmation: false
            )
        ])
        let json = try ConfigStore.encode(rawConfig)
        let imported = try ConfigStore.importData(json)

        #expect(imported.rules[0].isEnabled == false)
        #expect(imported.rules[0].requiresManualConfirmation == true)

        // Verify RuleMatcher also refuses to fire it even if someone somehow flips isEnabled without clearing confirmation
        var tamperedRule = imported.rules[0]
        tamperedRule.isEnabled = true
        let matcher = RuleMatcher(rules: [tamperedRule])
        #expect(matcher.match(
            trigger: .trackpadTap(fingers: 3),
            frontmostBundleID: nil,
            isFullScreen: false,
            isPaused: false,
            systemPreferences: .allFree
        ) == nil)
    }

    @Test("Out-of-range sensitivity and palm parameters are rejected")
    func rejectsOutOfRangeSettings() {
        var badSens = AirTouchConfig.defaultConfig()
        badSens.sensitivity.tapMaxDuration = -1.0
        #expect(throws: ConfigError.invalidSensitivity) {
            try badSens.validate()
        }

        var nanSens = AirTouchConfig.defaultConfig()
        nanSens.sensitivity.swipeMinDistance = .nan
        #expect(throws: ConfigError.invalidSensitivity) {
            try nanSens.validate()
        }

        var badPalm = AirTouchConfig.defaultConfig()
        badPalm.palmRejection.typingGuardSeconds = 999.0
        #expect(throws: ConfigError.invalidPalmRejection) {
            try badPalm.validate()
        }
    }

    @Test("C bridge rejects absurd velocity and pressure fuzz inputs")
    func cBridgeRejectsVelocityAndPressureFuzz() {
        var dev = ATDeviceInfo(deviceID: 1, familyID: 100, surfaceWidth: 11500, surfaceHeight: 7500, isBuiltIn: true)
        var out = ATRawFrame()

        var badVel = ATMTTouch(
            frame: 1, timestamp: 1.0, pathIndex: 1, state: 4, fingerID: 1, handID: 1,
            normalizedVector: ATMTVector(position: ATMTPoint(x: 0.5, y: 0.5), velocity: ATMTPoint(x: 5000.0, y: 0.0)),
            total: 1.0, field9: 0, angle: 0, majorAxis: 8, minorAxis: 7,
            absoluteVector: ATMTVector(position: ATMTPoint(x: 0, y: 0), velocity: ATMTPoint(x: 0, y: 0)),
            field14: 0, field15: 0, zDensity: 1.0
        )
        #expect(!at_bridge_validate_and_convert(&badVel, 1, &dev, 1.0, 1, &out))

        var badPressure = badVel
        badPressure.normalizedVector.velocity.x = 0.0
        badPressure.total = 999_999.0
        #expect(!at_bridge_validate_and_convert(&badPressure, 1, &dev, 1.0, 1, &out))
    }

    @Test("ConfigStore.save refuses symlinked destination file and symlinked parent directory without clobbering target")
    func saveRefusesSymlinkTargetAndDir() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchSymSave-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // 1. Symlink at destination file must NOT be overwritten or replaced
        let victimFile = tmpDir.appendingPathComponent("victim.txt")
        try Data("PRECIOUS".utf8).write(to: victimFile)
        let symlinkFile = tmpDir.appendingPathComponent("config.json")
        try FileManager.default.createSymbolicLink(at: symlinkFile, withDestinationURL: victimFile)

        #expect(throws: ConfigError.unsafeFileType) {
            try ConfigStore.save(.defaultConfig(), to: symlinkFile)
        }
        let victimData = try Data(contentsOf: victimFile)
        #expect(String(data: victimData, encoding: .utf8) == "PRECIOUS")

        // 2. Symlinked parent directory must be rejected
        let realSubdir = tmpDir.appendingPathComponent("realDir", isDirectory: true)
        try FileManager.default.createDirectory(at: realSubdir, withIntermediateDirectories: true)
        let symDir = tmpDir.appendingPathComponent("symDir")
        try FileManager.default.createSymbolicLink(at: symDir, withDestinationURL: realSubdir)

        #expect(throws: ConfigError.unsafeFileType) {
            try ConfigStore.save(.defaultConfig(), to: symDir.appendingPathComponent("config.json"))
        }
    }

    @Test("ConfigStore.importFile and exportFile enforce 0600, symlink, FIFO, and 1MB bounds")
    func importAndExportFileSecurity() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchImpExp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let exportURL = tmpDir.appendingPathComponent("exported.json")
        let cfg = AirTouchConfig(rules: [
            GestureRule(name: "Run S", trigger: .trackpadTap(fingers: 3), action: .runShortcut(name: "SafeShortcut"))
        ])
        try ConfigStore.exportFile(cfg, to: exportURL)

        let attrs = try FileManager.default.attributesOfItem(atPath: exportURL.path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)

        let imported = try ConfigStore.importFile(from: exportURL)
        #expect(imported.rules[0].isEnabled == false)
        #expect(imported.rules[0].requiresManualConfirmation == true)

        // Oversized >1MB file rejected before decoding
        let hugeURL = tmpDir.appendingPathComponent("huge.json")
        try Data(repeating: 0x20, count: AirTouchConfig.maxFileBytes + 64).write(to: hugeURL)
        #expect(throws: ConfigError.fileTooLarge(AirTouchConfig.maxFileBytes + 64)) {
            _ = try ConfigStore.importFile(from: hugeURL)
        }
    }

    @Test("Blocks backslash URL parser differentials, invalid ports, and BiDi rule names")
    func blocksParserDifferentialURLsAndBiDiRuleNames() {
        #expect(Action.validatedURL(from: "https://trusted.com\\@attacker.com/login") == nil)
        #expect(Action.validatedURL(from: "https://attacker.com\\trusted.com") == nil)
        #expect(Action.validatedURL(from: "https://example.com:0/path") == nil)
        #expect(Action.validatedURL(from: "https://example.com:70000/path") == nil)
        #expect(Action.validatedURL(from: "https://example.com:8443/path") != nil)

        #expect(GestureRule.validatedName("Clean Rule") == "Clean Rule")
        #expect(GestureRule.validatedName("Evil\u{202E}Rule") == nil)
        #expect(GestureRule.validatedName("Newline\nRule") == nil)
        #expect(GestureRule.validatedName(String(repeating: "x", count: 121)) == nil)
    }

    @Test("WindowUndoStack enforces 64-window LRU cap to prevent unbounded memory growth")
    func windowUndoStackLRUCap() {
        var stack = WindowUndoStack()
        for i in 1...100 {
            stack.push(Rect2D(x: Double(i), y: 0, width: 400, height: 300), forKey: "pid:\(i)")
        }
        #expect(stack.trackedWindowCount == WindowUndoStack.maxTrackedWindows)
        // Oldest windows (1..36) evicted; newest (100) retained
        #expect(stack.pop(forKey: "pid:1") == nil)
        #expect(stack.pop(forKey: "pid:100")?.x == 100)
    }

    @Test("GestureEngine resets stale fingers across >3s sleep gap and rejects mini-scroll TipTap")
    func sleepTimestampResetAndTipTapScrollGuard() {
        var engine = GestureEngine()
        let f1 = TouchFrame(deviceKind: .trackpad, timestamp: 10.0, points: [
            TouchPoint(identifier: 1, phase: .makeTouch, x: 0.5, y: 0.5)
        ])
        #expect(engine.process(FilteredTouchFrame(frame: f1, rejectedPalmCount: 0, isTypingSuppressed: false)) == nil)

        // Simulate 10-second sleep gap followed by fresh 3-finger tap
        let down3 = TouchFrame(deviceKind: .trackpad, timestamp: 20.0, points: [
            TouchPoint(identifier: 2, phase: .makeTouch, x: 0.35, y: 0.5),
            TouchPoint(identifier: 3, phase: .makeTouch, x: 0.50, y: 0.5),
            TouchPoint(identifier: 4, phase: .makeTouch, x: 0.65, y: 0.5)
        ])
        let lift3 = TouchFrame(deviceKind: .trackpad, timestamp: 20.08, points: [])
        #expect(engine.process(FilteredTouchFrame(frame: down3, rejectedPalmCount: 0, isTypingSuppressed: false)) == nil)
        let afterWake = engine.process(FilteredTouchFrame(frame: lift3, rejectedPalmCount: 0, isTypingSuppressed: false))
        #expect(afterWake?.primary == .trackpadTap(fingers: 3))

        // Mini 2-finger scroll (resting finger drifts > threshold) must NOT trigger TipTap
        var scrollEngine = GestureEngine()
        let r1 = TouchFrame(deviceKind: .trackpad, timestamp: 30.00, points: [
            TouchPoint(identifier: 1, phase: .makeTouch, x: 0.45, y: 0.50)
        ])
        let r2 = TouchFrame(deviceKind: .trackpad, timestamp: 30.06, points: [
            TouchPoint(identifier: 1, phase: .touching, x: 0.45, y: 0.50)
        ])
        let scrollMove = TouchFrame(deviceKind: .trackpad, timestamp: 30.10, points: [
            TouchPoint(identifier: 1, phase: .touching, x: 0.45, y: 0.62), // moved 0.12!
            TouchPoint(identifier: 2, phase: .makeTouch, x: 0.60, y: 0.50)
        ])
        let liftSecond = TouchFrame(deviceKind: .trackpad, timestamp: 30.16, points: [
            TouchPoint(identifier: 1, phase: .touching, x: 0.45, y: 0.63)
        ])
        for f in [r1, r2, scrollMove, liftSecond] {
            #expect(scrollEngine.process(FilteredTouchFrame(frame: f, rejectedPalmCount: 0, isTypingSuppressed: false)) == nil)
        }
    }

    @Test("Atomic physical click timestamp round-trips cleanly")
    func atomicPhysicalClickTimestamp() {
        at_bridge_record_physical_click()
        let elapsed = at_bridge_seconds_since_last_click()
        #expect(elapsed >= 0.0 && elapsed < 2.0)
    }

    @Test("Deterministic 500-frame C-bridge + GestureEngine fuzzer and 200-payload JSON mutator")
    func fuzzCBridgeEngineAndJSONMutator() throws {
        // Deterministic SplitMix64 PRNG so fuzz runs are 100% reproducible under ASan/UBSan/TSan
        var seed: UInt64 = 0xA170_C0DE_2026_CAFE
        func nextU64() -> UInt64 {
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        func nextFloat(_ lo: Float, _ hi: Float) -> Float {
            let unit = Float(nextU64() & 0xFFFF) / 65535.0
            return lo + unit * (hi - lo)
        }

        // Part A: 500 randomized raw C touch buffers through C validation -> PalmFilter -> GestureEngine
        var dev = ATDeviceInfo(deviceID: 7, familyID: 100, surfaceWidth: 11500, surfaceHeight: 7500, isBuiltIn: true)
        let palm = PalmFilter()
        var engine = GestureEngine()
        var simTime = 100.0

        for iter in 0..<500 {
            let rawCount = Int32(Int(nextU64() % 24) - 3) // [-3 .. 20], deliberately exercises out-of-bounds
            let allocCount = max(0, Int(rawCount))
            var touches = [ATMTTouch](repeating: ATMTTouch(), count: allocCount)
            for i in 0..<allocCount {
                let injectBad = (nextU64() % 11) == 0
                let x: Float = injectBad ? .nan : nextFloat(-0.6, 1.6)
                let y: Float = nextFloat(-0.6, 1.6)
                let state = Int32(Int(nextU64() % 11) - 1) // [-1 .. 9]
                touches[i] = ATMTTouch(
                    frame: Int32(iter),
                    timestamp: simTime,
                    pathIndex: Int32((i % 8) + 1),
                    state: state,
                    fingerID: Int32(i + 1),
                    handID: 1,
                    normalizedVector: ATMTVector(
                        position: ATMTPoint(x: x, y: y),
                        velocity: ATMTPoint(x: nextFloat(-20, 20), y: nextFloat(-20, 20))
                    ),
                    total: nextFloat(-1, 50),
                    field9: 0,
                    angle: nextFloat(-3.14, 3.14),
                    majorAxis: nextFloat(-2, 40),
                    minorAxis: nextFloat(-2, 30),
                    absoluteVector: ATMTVector(position: ATMTPoint(x: 0, y: 0), velocity: ATMTPoint(x: 0, y: 0)),
                    field14: 0,
                    field15: 0,
                    zDensity: 1.0
                )
            }

            var out = ATRawFrame()
            let ok = touches.withUnsafeBufferPointer { buf in
                at_bridge_validate_and_convert(buf.baseAddress, rawCount, &dev, simTime, Int32(iter), &out)
            }
            if ok {
                #expect(out.count >= 0 && out.count <= AT_MAX_TOUCHES)
                let tf = TouchFrame(rawFrame: out)
                let ff = palm.filter(frame: tf, secondsSinceLastKeyDown: Double(nextFloat(0, 2.0)))
                if let match = engine.process(ff) {
                    #expect(match.primary.isValid)
                }
            }
            simTime += Double(nextFloat(0.005, 0.12))
        }

        // Part B: 200 mutated JSON buffers through ConfigStore.importData
        let validBase = try ConfigStore.encode(.defaultConfig())
        for _ in 0..<200 {
            var mutated = validBase
            let mutations = 1 + Int(nextU64() % 6)
            for _ in 0..<mutations where !mutated.isEmpty {
                let idx = Int(nextU64() % UInt64(mutated.count))
                mutated[idx] = UInt8(truncatingIfNeeded: nextU64())
            }
            if let imported = try? ConfigStore.importData(mutated) {
                try imported.validate()
                for r in imported.rules where r.action.requiresImportConfirmation {
                    #expect(!r.isEnabled && r.requiresManualConfirmation)
                }
            }
        }
    }

    @Test("Pre-flight JSON depth guard, recursive trigger/action unknown keys, and contradictory rule flags")
    func deepJSONAndRecursiveKeyValidation() throws {
        // Depth 17 exceeds maxJSONNestingDepth (16)
        let depth17 = String(repeating: "{\"a\":", count: 17) + "1" + String(repeating: "}", count: 17)
        #expect(throws: ConfigError.decodingFailed("JSON nesting depth exceeds maximum (\(ConfigStore.maxJSONNestingDepth))")) {
            _ = try ConfigStore.decodeStrict(from: Data(depth17.utf8))
        }

        // Extra unknown key inside rules[0].trigger.trackpadTap
        let baseData = try ConfigStore.encode(.defaultConfig())
        var root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        var rules = try #require(root["rules"] as? [[String: Any]])
        var trig = try #require(rules[0]["trigger"] as? [String: Any])
        var tpTap = try #require(trig["trackpadTap"] as? [String: Any])
        tpTap["injectedTriggerKey"] = 42
        trig["trackpadTap"] = tpTap
        rules[0]["trigger"] = trig
        root["rules"] = rules
        let badTrigData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "rules[0].trigger.trackpadTap", keys: ["injectedTriggerKey"])) {
            _ = try ConfigStore.decodeStrict(from: badTrigData)
        }

        // Extra unknown key inside rules[0].action.mouseClick
        root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        rules = try #require(root["rules"] as? [[String: Any]])
        var act = try #require(rules[0]["action"] as? [String: Any])
        var mc = try #require(act["mouseClick"] as? [String: Any])
        mc["extraPayload"] = "pwn"
        act["mouseClick"] = mc
        rules[0]["action"] = act
        root["rules"] = rules
        let badActData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "rules[0].action.mouseClick", keys: ["extraPayload"])) {
            _ = try ConfigStore.decodeStrict(from: badActData)
        }

        // Contradictory rule: enabled=true while requiresManualConfirmation=true
        let contradictory = AirTouchConfig(rules: [
            GestureRule(
                name: "Contradictory",
                trigger: .trackpadTap(fingers: 3),
                action: .runShortcut(name: "Test"),
                isEnabled: true,
                requiresManualConfirmation: true
            )
        ])
        #expect(throws: ConfigError.invalidRule(index: 0)) {
            try contradictory.validate()
        }
    }

    @Test("Import locks Shortcuts, Open URL, and Launch App rules and forces launchAtLogin=false")
    func importLocksAllExternalActionsAndResetsLaunchAtLogin() throws {
        let cfg = AirTouchConfig(
            rules: [
                GestureRule(name: "Safe Click", trigger: .trackpadTap(fingers: 3), action: .mouseClick(.middle), isEnabled: true),
                GestureRule(name: "External URL", trigger: .trackpadTap(fingers: 4), action: .openURL("https://example.com"), isEnabled: true),
                GestureRule(name: "External App", trigger: .trackpadTap(fingers: 5), action: .launchApp(bundleID: "com.apple.Terminal"), isEnabled: true),
                GestureRule(name: "External Shortcut", trigger: .trackpadHold(fingers: 3), action: .runShortcut(name: "Daily"), isEnabled: true)
            ],
            launchAtLogin: true
        )
        let data = try ConfigStore.encode(cfg)
        let imported = try ConfigStore.importData(data)

        #expect(imported.launchAtLogin == false)
        #expect(imported.rules[0].isEnabled == true && !imported.rules[0].requiresManualConfirmation)
        for i in 1...3 {
            #expect(imported.rules[i].isEnabled == false)
            #expect(imported.rules[i].requiresManualConfirmation == true)
            #expect(imported.rules[i].action.confirmationTargetDescription != nil)
        }
    }

    @Test("ConfigStore.load rejects symlinked parent directory and group/world-writable config files")
    func loadRejectsSymlinkParentDirAndWritablePermissions() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchLoadGuard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let realDir = tmpDir.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        let realCfg = realDir.appendingPathComponent("config.json")
        try ConfigStore.save(.defaultConfig(), to: realCfg)

        // 1. Symlinked parent dir must fail on load
        let symDir = tmpDir.appendingPathComponent("sym")
        try FileManager.default.createSymbolicLink(at: symDir, withDestinationURL: realDir)
        #expect(throws: ConfigError.unsafeFileType) {
            _ = try ConfigStore.load(from: symDir.appendingPathComponent("config.json"))
        }

        // 2. Group/world-writable config file (0666) must be rejected on load
        #expect(chmod(realCfg.path, 0o666) == 0)
        #expect(throws: ConfigError.unsafeFileType) {
            _ = try ConfigStore.load(from: realCfg)
        }
    }

    @Test("Blocks pre-trim CR/LF smuggling, C1 controls, Arabic Letter Mark, zero-width chars, and malformed hosts")
    func extendedControlUnicodeAndHostHardening() {
        let badURLs = [
            "https://example.com\r\n",
            "\nhttps://example.com",
            "https://example.com\t",
            "https://example.com/\u{061C}path",
            "https://example.com/\u{200B}zwsp",
            "https://example.com/\u{0085}c1",
            "https://.leadingdot.com",
            "https://trailingdot.com.",
            "https://double..dot.com",
            "https://-leadingdash.com",
            "https://bad%20host.com",
            "https://good.com%2f@evil.com",
            "https://evil.com%00.good.com"
        ]
        for bad in badURLs {
            #expect(Action.validatedURL(from: bad) == nil, "Expected URL rejection: \(bad.debugDescription)")
        }

        let badLabels = [
            "Clean\r\n",
            "\tLeadingTab",
            "ArabicMark\u{061C}Spoof",
            "ZeroWidth\u{200B}Join",
            "WordJoiner\u{2060}Spoof",
            "LineSep\u{2028}Break",
            "C1Control\u{009B}Escape"
        ]
        for bad in badLabels {
            #expect(GestureRule.validatedName(bad) == nil, "Expected label rejection: \(bad.debugDescription)")
            #expect(Action.validatedShortcutName(bad) == nil, "Expected shortcut rejection: \(bad.debugDescription)")
        }
    }

    @Test("C bridge zeroes outFrame on mid-loop failure and survives NaN in GestureEngine/WindowGeometry")
    func cBridgeZeroesPartialOutputAndNaNResilience() {
        var dev = ATDeviceInfo(deviceID: 99, familyID: 100, surfaceWidth: 11500, surfaceHeight: 7500, isBuiltIn: true)
        var out = ATRawFrame()
        let goodTouch = ATMTTouch(
            frame: 1, timestamp: 1.0, pathIndex: 1, state: 4, fingerID: 1, handID: 1,
            normalizedVector: ATMTVector(position: ATMTPoint(x: 0.5, y: 0.5), velocity: ATMTPoint(x: 0, y: 0)),
            total: 1.0, field9: 0, angle: 0, majorAxis: 8, minorAxis: 7,
            absoluteVector: ATMTVector(position: ATMTPoint(x: 0, y: 0), velocity: ATMTPoint(x: 0, y: 0)),
            field14: 0, field15: 0, zDensity: 1.0
        )
        var badSecond = goodTouch
        badSecond.normalizedVector.position.x = .nan
        let pair = [goodTouch, badSecond]

        let ok = pair.withUnsafeBufferPointer { buf in
            at_bridge_validate_and_convert(buf.baseAddress, 2, &dev, 1.0, 5, &out)
        }
        #expect(!ok)
        #expect(out.count == 0)
        #expect(out.deviceID == 0)

        // Direct GestureEngine NaN timestamp/point resilience
        var engine = GestureEngine()
        let nanFrame = TouchFrame(deviceKind: .trackpad, timestamp: .nan, points: [
            TouchPoint(identifier: 1, phase: .makeTouch, x: .nan, y: 0.5)
        ])
        #expect(engine.process(FilteredTouchFrame(frame: nanFrame, rejectedPalmCount: 0, isTypingSuppressed: false)) == nil)

        // WindowGeometry NaN rect resilience
        let screen = ScreenDescriptor(
            id: 1,
            fullFrameAppKit: Rect2D(x: 0, y: 0, width: 1440, height: 900),
            visibleFrameAppKit: Rect2D(x: 0, y: 70, width: 1440, height: 805),
            isPrimary: true
        )
        let badRect = Rect2D(x: .nan, y: 0, width: 500, height: 400)
        #expect(WindowGeometry.targetAXRect(for: .leftHalf, currentWindowAXRect: badRect, screens: [screen], gap: 0) == nil)
        let zeroRect = Rect2D(x: 0, y: 0, width: 0, height: 400)
        #expect(WindowGeometry.targetAXRect(for: .maximize, currentWindowAXRect: zeroRect, screens: [screen], gap: 0) == nil)
    }

    @Test("Rejects unknown nested keys inside windowHotkeys and windowHotkeys.modifiers")
    func rejectsUnknownWindowHotkeyKeys() throws {
        let baseData = try ConfigStore.encode(.defaultConfig())
        var root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        var hotkeys = try #require(root["windowHotkeys"] as? [[String: Any]])
        hotkeys[0]["evilFlag"] = true
        root["windowHotkeys"] = hotkeys
        let badData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "windowHotkeys[0]", keys: ["evilFlag"])) {
            _ = try ConfigStore.decodeStrict(from: badData)
        }

        root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        hotkeys = try #require(root["windowHotkeys"] as? [[String: Any]])
        hotkeys[0]["modifiers"] = ["rawValue": 6, "injected": 1]
        root["windowHotkeys"] = hotkeys
        let badModData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "windowHotkeys[0].modifiers", keys: ["injected"])) {
            _ = try ConfigStore.decodeStrict(from: badModData)
        }

        // Spoofed unknown key inside rules[0].requiredModifiers and invalid bitmask must both be rejected
        root = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        var rules = try #require(root["rules"] as? [[String: Any]])
        rules[0]["requiredModifiers"] = ["rawValue": 2, "evilKey": true]
        root["rules"] = rules
        let badRuleModData = try JSONSerialization.data(withJSONObject: root)
        #expect(throws: ConfigError.unknownNestedKeys(section: "rules[0].requiredModifiers", keys: ["evilKey"])) {
            _ = try ConfigStore.decodeStrict(from: badRuleModData)
        }

        let badRuleBitmask = AirTouchConfig(rules: [
            GestureRule(
                name: "Bad Mod Bits",
                trigger: .trackpadSwipe(fingers: 2, direction: .left),
                action: .mouseClick(.middle),
                requiredModifiers: KeyModifiers(rawValue: 0xFF)
            )
        ])
        #expect(throws: ConfigError.invalidRule(index: 0)) {
            try badRuleBitmask.validate()
        }
    }
}
