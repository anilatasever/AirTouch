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
            "file:///Users/anil/.ssh/id_rsa",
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
}
