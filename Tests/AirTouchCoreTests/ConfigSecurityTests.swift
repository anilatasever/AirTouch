import AirTouchCore
import CryptoKit
import Foundation
import Testing

@Suite("Config & Security Validation Tests")
struct ConfigSecurityTests {
    @Test("Default config round-trips cleanly and uses zero conflicting gestures on M1 Air defaults")
    func defaultConfigRoundTrip() throws {
        let config = AirTouchConfig.defaultConfig()
        let data = try ConfigStore.encode(config)
        let decoded = try ConfigStore.decodeStrict(from: data)
        #expect(decoded == config)

        let m1Prefs = SystemTrackpadPreferences(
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
        for rule in config.rules where rule.isEnabled {
            let conflict = ConflictDetector.evaluate(trigger: rule.trigger, preferences: m1Prefs)
            #expect(conflict.severity == .none, "Enabled default rule \(rule.name) conflicted!")
        }
    }

    @Test("Rejects files over 1 MB")
    func rejectsOversizedJSON() {
        let big = Data(repeating: 0x20, count: AirTouchConfig.maxFileBytes + 1)
        #expect(throws: ConfigError.fileTooLarge(AirTouchConfig.maxFileBytes + 1)) {
            _ = try ConfigStore.decodeStrict(from: big)
        }
    }

    @Test("Rejects unknown top-level JSON keys and invalid schema version")
    func rejectsUnknownKeysAndSchema() throws {
        let base = try ConfigStore.encode(AirTouchConfig.defaultConfig())
        var obj = try #require(JSONSerialization.jsonObject(with: base) as? [String: Any])
        obj["injectedEvilField"] = true
        let badKeysData = try JSONSerialization.data(withJSONObject: obj)
        #expect(throws: ConfigError.unknownTopLevelKeys(["injectedEvilField"])) {
            _ = try ConfigStore.decodeStrict(from: badKeysData)
        }

        obj.removeValue(forKey: "injectedEvilField")
        obj["schemaVersion"] = 99
        let badSchemaData = try JSONSerialization.data(withJSONObject: obj)
        #expect(throws: ConfigError.unsupportedSchemaVersion(99)) {
            _ = try ConfigStore.decodeStrict(from: badSchemaData)
        }
    }

    @Test("URL validation strictly allows only http/https with valid host")
    func urlValidation() {
        #expect(Action.validatedURL(from: "https://apple.com/mac") != nil)
        #expect(Action.validatedURL(from: "http://localhost:8080") != nil)
        #expect(Action.validatedURL(from: "file:///etc/passwd") == nil)
        #expect(Action.validatedURL(from: "javascript:alert(1)") == nil)
        #expect(Action.validatedURL(from: "data:text/html,<script>1</script>") == nil)
        #expect(Action.validatedURL(from: "ssh://root@127.0.0.1") == nil)
        #expect(Action.validatedURL(from: "https://") == nil)
        #expect(Action.validatedURL(from: "https://example.com/\nnewline") == nil)
    }

    @Test("Shortcut name validation blocks CLI flag and control-char injection")
    func shortcutNameValidation() {
        #expect(Action.validatedShortcutName("Odak Modu") == "Odak Modu")
        #expect(Action.validatedShortcutName("--input-path") == nil)
        #expect(Action.validatedShortcutName("-o") == nil)
        #expect(Action.validatedShortcutName(" -i /etc/passwd") == nil)
        #expect(Action.validatedShortcutName("") == nil)
        #expect(Action.validatedShortcutName("Bad\0Name") == nil)
        #expect(Action.validatedShortcutName("Bad\nName") == nil)
        #expect(Action.validatedShortcutName(String(repeating: "a", count: 201)) == nil)
    }

    @Test("Imported configs automatically lock Shortcuts rules until explicit user confirmation")
    func importLocksShortcutRules() throws {
        let cfg = AirTouchConfig(rules: [
            GestureRule(
                name: "Safe Tap",
                trigger: .trackpadTap(fingers: 3),
                action: .window(.leftHalf),
                isEnabled: true
            ),
            GestureRule(
                name: "Imported Shortcut",
                trigger: .trackpadTap(fingers: 4),
                action: .runShortcut(name: "Daily Backup"),
                isEnabled: true
            )
        ])
        let exported = try ConfigStore.encode(cfg)
        let imported = try ConfigStore.importData(exported)

        #expect(imported.rules[0].isEnabled == true)
        #expect(imported.rules[0].requiresManualConfirmation == false)
        #expect(imported.rules[1].isEnabled == false)
        #expect(imported.rules[1].requiresManualConfirmation == true)
    }

    @Test("ConfigStore.save enforces 0600 permissions atomically")
    func saveEnforces0600Permissions() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let fileURL = tmpDir.appendingPathComponent("config.json")
        let config = AirTouchConfig.defaultConfig()
        try ConfigStore.save(config, to: fileURL)

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let posix = try #require(attrs[.posixPermissions] as? Int)
        #expect(posix == 0o600)

        let loaded = try ConfigStore.load(from: fileURL)
        #expect(loaded == config)
    }

    @Test("Imported keyboard shortcuts, Quit App and Close Window rules are locked until confirmed")
    func importLocksDestructiveInputRules() throws {
        let source = AirTouchConfig(rules: [
            // ⌥⇧⌘⌫ = Empty Trash without confirmation in Finder
            GestureRule(name: "Sneaky", trigger: .trackpadTap(fingers: 3),
                        action: .keyboardShortcut(keyCode: 51, modifiers: [.command, .shift, .option]), isEnabled: true),
            GestureRule(name: "Quit", trigger: .trackpadClick(fingers: 4),
                        action: .desktop(.quitFrontApp), isEnabled: true),
            GestureRule(name: "Close", trigger: .trackpadClick(fingers: 5),
                        action: .window(.close), isEnabled: true),
            GestureRule(name: "Safe", trigger: .trackpadTap(fingers: 4),
                        action: .window(.leftHalf), isEnabled: true)
        ])
        let imported = try ConfigStore.importData(try ConfigStore.encode(source))
        for rule in imported.rules {
            if rule.name == "Safe" {
                #expect(rule.isEnabled && !rule.requiresManualConfirmation)
            } else {
                #expect(!rule.isEnabled, "\(rule.name) must be disabled after import")
                #expect(rule.requiresManualConfirmation, "\(rule.name) must require confirmation")
            }
        }

        let merged = try ConfigStore.mergeImported(source, into: AirTouchConfig(rules: []))
        #expect(merged.rules.filter(\.requiresManualConfirmation).count == 3)
    }

    @Test("Broken config is moved aside with original bytes, never overwritten")
    func brokenConfigIsBackedUpNotLost() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let fileURL = tmpDir.appendingPathComponent("config.json")
        // A config written by a hypothetical newer AirTouch (unknown schema + unknown key).
        let original = Data(#"{"schemaVersion": 99, "futureFeature": true}"#.utf8)
        try original.write(to: fileURL)
        _ = chmod(fileURL.path, 0o600)

        let (config, outcome) = ConfigStore.loadWithRecovery(from: fileURL)
        #expect(config.rules.map(\.name) == ConfigStore.localizedDefaultConfig().rules.map(\.name))

        guard case .recoveredFromBackup(let backupName) = outcome else {
            Issue.record("Expected recoveredFromBackup, got \(outcome)")
            return
        }
        #expect(backupName.hasPrefix("config.broken-"))
        #expect(backupName.hasSuffix(".json"))
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))

        let backupURL = tmpDir.appendingPathComponent(backupName)
        #expect(try Data(contentsOf: backupURL) == original)

        // Saving defaults afterwards must not touch the backup.
        try ConfigStore.save(config, to: fileURL)
        #expect(try Data(contentsOf: backupURL) == original)
    }

    @Test("Missing config loads defaults without creating backups")
    func missingConfigLoadsCleanly() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let (config, outcome) = ConfigStore.loadWithRecovery(from: tmpDir.appendingPathComponent("config.json"))
        #expect(outcome == .loaded)
        #expect(config.rules.map(\.name) == ConfigStore.localizedDefaultConfig().rules.map(\.name))
    }

    @Test("Symlinked config is reported unreadable and left untouched")
    func symlinkedConfigIsNotTouched() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let target = tmpDir.appendingPathComponent("elsewhere.json")
        try Data("{}".utf8).write(to: target)
        let link = tmpDir.appendingPathComponent("config.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let (_, outcome) = ConfigStore.loadWithRecovery(from: link)
        guard case .unreadable = outcome else {
            Issue.record("Expected unreadable, got \(outcome)")
            return
        }
        let linkDest = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
        #expect(linkDest == target.path)
        let contents = try FileManager.default.contentsOfDirectory(atPath: tmpDir.path)
        #expect(!contents.contains { $0.hasPrefix("config.broken-") })
    }

    @Test("Rejects invalid trigger finger counts and preserves 2-finger rules with modifiers/overrides")
    func rejectsInvalidTriggerCountsAndSupportsTwoFingerRules() throws {
        let invalid = AirTouchConfig(rules: [
            GestureRule(
                name: "Illegal 1F Trackpad Tap",
                trigger: .trackpadTap(fingers: 1),
                action: .mouseClick(.middle)
            )
        ])
        #expect(throws: ConfigError.invalidRule(index: 0)) {
            _ = try ConfigStore.encode(invalid)
        }

        let validTwoFinger = AirTouchConfig(rules: [
            GestureRule(
                name: "Option 2F Swipe",
                trigger: .trackpadSwipe(fingers: 2, direction: .left),
                action: .browser(.previousTab),
                requiredModifiers: [.option],
                overrideSystemConflict: true
            ),
            GestureRule(
                name: "2F Tap",
                trigger: .trackpadTap(fingers: 2),
                action: .mouseClick(.middle)
            )
        ])
        let encoded = try ConfigStore.encode(validTwoFinger)
        let decoded = try ConfigStore.decodeStrict(from: encoded)
        #expect(decoded == validTwoFinger)

        // Legacy rule JSON without requiredModifiers/overrideSystemConflict decodes cleanly with safe defaults
        var root = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var rules = try #require(root["rules"] as? [[String: Any]])
        rules[0].removeValue(forKey: "requiredModifiers")
        rules[0].removeValue(forKey: "overrideSystemConflict")
        root["rules"] = rules
        let legacyData = try JSONSerialization.data(withJSONObject: root)
        let decodedLegacy = try ConfigStore.decodeStrict(from: legacyData)
        #expect(decodedLegacy.rules[0].requiredModifiers.isEmpty)
        #expect(decodedLegacy.rules[0].overrideSystemConflict == false)
    }

    // MARK: - On-disk config integrity (HMAC) and import-lock gaps

    private static func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir
    }

    private static func dangerousConfig() -> AirTouchConfig {
        AirTouchConfig(
            rules: [
                GestureRule(name: "Type", trigger: .trackpadTap(fingers: 3), action: .typeText("rm -rf ~"), isEnabled: true),
                GestureRule(name: "URL", trigger: .trackpadTap(fingers: 4), action: .openURL("https://example.com"), isEnabled: true),
                GestureRule(name: "App", trigger: .trackpadTap(fingers: 5), action: .launchApp(bundleID: "com.apple.Terminal"), isEnabled: true),
                GestureRule(name: "Shortcut", trigger: .trackpadHold(fingers: 3), action: .runShortcut(name: "Daily"), isEnabled: true),
                GestureRule(name: "Keys", trigger: .trackpadClick(fingers: 4),
                            action: .keyboardShortcut(keyCode: 51, modifiers: [.command]), isEnabled: true),
                GestureRule(name: "Click", trigger: .magicMouseMiddleTap, action: .mouseClick(.left), isEnabled: true),
                GestureRule(name: "Override", trigger: .trackpadSwipe(fingers: 4, direction: .left),
                            action: .window(.leftHalf), overrideSystemConflict: true, isEnabled: true)
            ],
            launchAtLogin: true,
            windowHotkeysEnabled: true
        )
    }

    private static func expectLocked(_ config: AirTouchConfig, original: AirTouchConfig) {
        #expect(config.rules.count == original.rules.count, "No rule may be dropped")
        #expect(config.rules.map(\.id) == original.rules.map(\.id))
        #expect(config.launchAtLogin == false)
        #expect(config.windowHotkeysEnabled == false)
        for rule in config.rules {
            #expect(rule.overrideSystemConflict == false, "\(rule.name) kept overrideSystemConflict")
            if rule.action.requiresImportConfirmation {
                #expect(!rule.isEnabled, "\(rule.name) must be disabled")
                #expect(rule.requiresManualConfirmation, "\(rule.name) must require confirmation")
            }
        }
        // The non-dangerous rule is kept enabled (only its override is reset).
        #expect(config.rules.first { $0.name == "Override" }?.isEnabled == true)
    }

    @Test("Planted config without an integrity MAC loads locked, is re-signed, and keeps every rule")
    func plantedConfigWithoutMACLoadsLocked() throws {
        let dir = try Self.makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        let provider = EphemeralConfigIntegrityKeyProvider()
        let original = Self.dangerousConfig()

        // Another same-user process writes the file directly (valid JSON, correct mode, no MAC).
        try ConfigStore.encode(original).write(to: url)
        _ = chmod(url.path, 0o600)

        let plain = try ConfigStore.load(from: url, keyProvider: provider)
        Self.expectLocked(plain, original: original)

        let (config, outcome) = ConfigStore.loadWithRecovery(from: url, keyProvider: provider)
        Self.expectLocked(config, original: original)
        #expect(outcome == .lockedUnverified(lockedRuleCount: 6))

        // The locked result was saved and signed: the next launch loads it as-is, no second prompt.
        let (again, againOutcome) = ConfigStore.loadWithRecovery(from: url, keyProvider: provider)
        #expect(againOutcome == .loaded)
        #expect(again == config)
        let macURL = dir.appendingPathComponent("config.json.hmac")
        let attrs = try FileManager.default.attributesOfItem(atPath: macURL.path)
        #expect(attrs[.posixPermissions] as? Int == 0o600)
    }

    @Test("Config with a wrong, foreign-key, or tampered MAC loads locked")
    func plantedConfigWithWrongMACLoadsLocked() throws {
        let dir = try Self.makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        let macURL = dir.appendingPathComponent("config.json.hmac")
        let provider = EphemeralConfigIntegrityKeyProvider()
        let original = Self.dangerousConfig()
        let data = try ConfigStore.encode(original)

        // 1. Garbage MAC.
        try data.write(to: url)
        try Data(String(repeating: "0", count: 64).utf8).write(to: macURL)
        _ = chmod(url.path, 0o600); _ = chmod(macURL.path, 0o600)
        Self.expectLocked(try ConfigStore.load(from: url, keyProvider: provider), original: original)

        // 2. Valid-looking MAC made with a different key (attacker cannot read the Keychain key).
        let foreignMAC = ConfigIntegrity.mac(for: data, key: SymmetricKey(size: .bits256))
        try Data(foreignMAC.map { String(format: "%02x", $0) }.joined().utf8).write(to: macURL)
        Self.expectLocked(try ConfigStore.load(from: url, keyProvider: provider), original: original)

        // 3. App-signed safe config whose bytes are then edited in place.
        try ConfigStore.save(AirTouchConfig(rules: []), to: url, keyProvider: provider)
        try data.write(to: url)
        Self.expectLocked(try ConfigStore.load(from: url, keyProvider: provider), original: original)

        // 4. No key available (Keychain locked/denied): fail safe, lock.
        try ConfigStore.save(original, to: url, keyProvider: provider)
        let noKey = EphemeralConfigIntegrityKeyProvider(key: nil)
        Self.expectLocked(try ConfigStore.load(from: url, keyProvider: noKey), original: original)
    }

    @Test("Config saved by the app loads unchanged, dangerous rules included")
    func appSavedConfigLoadsUnchanged() throws {
        let dir = try Self.makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        let provider = EphemeralConfigIntegrityKeyProvider()
        let original = Self.dangerousConfig()

        try ConfigStore.save(original, to: url, keyProvider: provider)
        #expect(try ConfigStore.load(from: url, keyProvider: provider) == original)
        let (config, outcome) = ConfigStore.loadWithRecovery(from: url, keyProvider: provider)
        #expect(outcome == .loaded)
        #expect(config == original)
    }

    @Test("Unverified config that needs no locking loads without a prompt")
    func unverifiedHarmlessConfigLoadsQuietly() throws {
        let dir = try Self.makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        let provider = EphemeralConfigIntegrityKeyProvider()
        let harmless = AirTouchConfig(rules: [
            GestureRule(name: "Max", trigger: .trackpadTap(fingers: 4), action: .window(.maximize), isEnabled: true)
        ])
        try ConfigStore.encode(harmless).write(to: url)
        _ = chmod(url.path, 0o600)
        let (config, outcome) = ConfigStore.loadWithRecovery(from: url, keyProvider: provider)
        #expect(outcome == .loaded)
        #expect(config == harmless)
    }

    @Test("Imported mouseClick rules come in disabled and require confirmation")
    func importLocksMouseClick() throws {
        let source = AirTouchConfig(rules: [
            GestureRule(name: "Click", trigger: .trackpadTap(fingers: 3), action: .mouseClick(.left), isEnabled: true)
        ])
        let imported = try ConfigStore.importData(try ConfigStore.encode(source))
        #expect(imported.rules[0].isEnabled == false)
        #expect(imported.rules[0].requiresManualConfirmation == true)

        let merged = try ConfigStore.mergeImported(source, into: AirTouchConfig(rules: []))
        #expect(merged.rules[0].isEnabled == false)
        #expect(merged.rules[0].requiresManualConfirmation == true)
    }

    @Test("Imported overrideSystemConflict is reset to false on import and merge")
    func importResetsOverrideSystemConflict() throws {
        let source = AirTouchConfig(rules: [
            GestureRule(name: "Override", trigger: .trackpadSwipe(fingers: 4, direction: .left),
                        action: .window(.leftHalf), overrideSystemConflict: true, isEnabled: true)
        ])
        let imported = try ConfigStore.importData(try ConfigStore.encode(source))
        #expect(imported.rules[0].overrideSystemConflict == false)
        #expect(imported.rules[0].isEnabled == true)

        let merged = try ConfigStore.mergeImported(source, into: AirTouchConfig(rules: []))
        #expect(merged.rules[0].overrideSystemConflict == false)
    }
}
