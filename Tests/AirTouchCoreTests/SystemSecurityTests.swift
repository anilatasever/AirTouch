import AirTouchCore
import AirTouchSystem
import CMultitouchBridge
import Darwin
import Foundation
import Testing

@Suite("AirTouchSystem Security & Concurrency Tests")
struct SystemSecurityTests {
    @Test("Type Text chunking never splits emoji or combining characters")
    func typeTextChunksKeepGraphemesIntact() {
        // 15 ASCII characters followed by a surrogate-pair emoji: a naive 16-unit split breaks the emoji.
        let text = String(repeating: "a", count: 15) + "😀" + "çğış" + "👩‍👩‍👧‍👦" + "e\u{301}"
        let chunks = EventPoster.typeTextChunks(text)
        let rebuilt = chunks.map { String(decoding: $0, as: UTF16.self) }
        #expect(rebuilt.joined() == text)
        for chunk in rebuilt {
            #expect(!chunk.unicodeScalars.contains("\u{FFFD}"))
        }
        // Every chunk stays within the limit unless it is a single oversized character.
        for chunk in chunks where chunk.count > 16 {
            #expect(String(decoding: chunk, as: UTF16.self).count == 1)
        }
        #expect(EventPoster.typeTextChunks("").isEmpty)
    }

    @Test("SecurityContextGuard protects critical macOS security UI processes and self")
    func protectedSecurityAppsAndSelfGuard() {
        let protected = [
            "com.apple.SecurityAgent",
            "COM.APPLE.COREAUTHUI",
            "com.apple.LocalAuthentication.UIAgent",
            "com.apple.loginwindow",
            "com.apple.ScreenSaver.Engine",
            "com.apple.authorizationhost",
            "com.apple.keychainaccess",
            "com.apple.Passwords",
            "com.apple.systempreferences",
            "com.1password.1password",
            "com.bitwarden.desktop"
        ]
        for bid in protected {
            #expect(SecurityContextGuard.isProtectedSecurityApp(bid), "Expected protected: \(bid)")
            #expect(!SecurityContextGuard.canManipulateApplication(bundleID: bid, pid: 12345))
            #expect(!SecurityContextGuard.canTerminateApplication(bundleID: bid, pid: 12345))
        }

        // Self PID & invalid PID must never be manipulated or terminated
        let myPID = getpid()
        #expect(!SecurityContextGuard.canManipulateApplication(bundleID: "com.example.App", pid: myPID))
        #expect(!SecurityContextGuard.canTerminateApplication(bundleID: "com.example.App", pid: myPID))
        #expect(!SecurityContextGuard.canManipulateApplication(bundleID: "com.example.App", pid: 0))
        #expect(!SecurityContextGuard.canTerminateApplication(bundleID: "com.local.airtouch", pid: 12345))
        #expect(!SecurityContextGuard.canTerminateApplication(bundleID: "io.github.anilatasever.airtouch", pid: 12345))
        #expect(!SecurityContextGuard.canTerminateApplication(bundleID: "com.apple.dock", pid: 12345))

        // Normal third-party app with distinct PID is allowed
        #expect(SecurityContextGuard.canManipulateApplication(bundleID: "com.apple.Safari", pid: myPID + 1))
        #expect(SecurityContextGuard.canTerminateApplication(bundleID: "com.apple.Safari", pid: myPID + 1))
    }

    @Test("SecurityContextGuard.isSafeLaunchTarget rejects symlinks, world-writable bundles, and self-launch")
    func safeLaunchTargetValidation() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchLaunch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let goodApp = tmpDir.appendingPathComponent("Clean.app", isDirectory: true)
        try FileManager.default.createDirectory(at: goodApp, withIntermediateDirectories: true)
        #expect(chmod(goodApp.path, 0o755) == 0)

        #expect(SecurityContextGuard.isSafeLaunchTarget(bundleID: "com.example.Clean", appURL: goodApp))
        #expect(!SecurityContextGuard.isSafeLaunchTarget(bundleID: "com.local.airtouch", appURL: goodApp))
        #expect(!SecurityContextGuard.isSafeLaunchTarget(bundleID: "com.apple.SecurityAgent", appURL: goodApp))

        // Symlinked .app bundle must be rejected
        let symApp = tmpDir.appendingPathComponent("Symlink.app")
        try FileManager.default.createSymbolicLink(at: symApp, withDestinationURL: goodApp)
        #expect(!SecurityContextGuard.isSafeLaunchTarget(bundleID: "com.example.Sym", appURL: symApp))

        // World-writable .app bundle must be rejected
        let writableApp = tmpDir.appendingPathComponent("Writable.app", isDirectory: true)
        try FileManager.default.createDirectory(at: writableApp, withIntermediateDirectories: true)
        #expect(chmod(writableApp.path, 0o777) == 0)
        #expect(!SecurityContextGuard.isSafeLaunchTarget(bundleID: "com.example.Writable", appURL: writableApp))

        // Non-.app path must be rejected
        let notAnApp = tmpDir.appendingPathComponent("PlainDir", isDirectory: true)
        try FileManager.default.createDirectory(at: notAnApp, withIntermediateDirectories: true)
        #expect(!SecurityContextGuard.isSafeLaunchTarget(bundleID: "com.example.Plain", appURL: notAnApp))

        // Shared world-writable /tmp .app path must be rejected even if the bundle itself is 0755
        let sharedTmpApp = URL(fileURLWithPath: "/tmp/AirTouchSharedTmp-\(UUID().uuidString).app", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedTmpApp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sharedTmpApp) }
        #expect(chmod(sharedTmpApp.path, 0o755) == 0)
        #expect(!SecurityContextGuard.isSafeLaunchTarget(bundleID: "com.example.TmpApp", appURL: sharedTmpApp))

        // Bundle ID with leading/trailing whitespace must be rejected
        #expect(!SecurityContextGuard.isSafeLaunchTarget(bundleID: " com.example.Clean ", appURL: goodApp))
    }

    @Test("SecurityContextGuard.isTrustedSystemBinary verifies /usr/bin/shortcuts and rejects user/symlink binaries")
    func trustedSystemBinaryCheck() throws {
        #expect(SecurityContextGuard.isTrustedSystemBinary(atPath: "/usr/bin/shortcuts"))

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirTouchBin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // User-owned fake binary must fail (not owned by root)
        let fakeBin = tmpDir.appendingPathComponent("shortcuts")
        try Data("#!/bin/sh\n".utf8).write(to: fakeBin)
        #expect(chmod(fakeBin.path, 0o755) == 0)
        #expect(!SecurityContextGuard.isTrustedSystemBinary(atPath: fakeBin.path))

        // Symlink to /usr/bin/shortcuts must fail (lstat S_IFLNK != S_IFREG)
        let symBin = tmpDir.appendingPathComponent("sym_shortcuts")
        try FileManager.default.createSymbolicLink(at: symBin, withDestinationURL: URL(fileURLWithPath: "/usr/bin/shortcuts"))
        #expect(!SecurityContextGuard.isTrustedSystemBinary(atPath: symBin.path))
    }

    @Test("EventPoster synthetic event tag is a positive non-zero random nonce and layout keyCode resolver stays in bounds")
    @MainActor
    func syntheticEventTagAndLayoutResolver() {
        #expect(EventPoster.syntheticEventTag > 0)
        for ch: Character in ["t", "w", "r", "l", "n", "f", "0", "-"] {
            if let code = EventPoster.resolveLayoutKeyCode(for: ch) {
                #expect(code <= 0x7F, "Resolved keyCode out of bounds for '\(ch)': \(code)")
            }
        }
    }

    @Test("ActionExecutor rejects invalid URLs, flag-injected shortcuts, and self-launch")
    @MainActor
    func actionExecutorRejectsDangerousActions() {
        let executor = ActionExecutor()
        #expect(!executor.execute(.openURL("file:///etc/passwd")))
        #expect(!executor.execute(.openURL("javascript:alert(1)")))
        #expect(!executor.execute(.runShortcut(name: "--input-path=/etc/passwd")))
        #expect(!executor.execute(.runShortcut(name: "Evil\u{202E}Name")))
        #expect(!executor.execute(.launchApp(bundleID: "com.local.airtouch")))
        #expect(!executor.execute(.launchApp(bundleID: "../bad.bundle")))
        #expect(!executor.execute(.keyboardShortcut(keyCode: 0xFFFF, modifiers: [])))
        #expect(!executor.execute(.typeText("bad\nnewline")))
        #expect(!executor.execute(.typeText("spoof\u{202E}bidi")))
        #expect(!executor.execute(.typeText("")))
    }

    @Test("GlobalHotkeyManager cleanly configures, disables, and tears down without leaks or crashes")
    @MainActor
    func globalHotkeyManagerLifecycle() {
        let mgr = GlobalHotkeyManager()
        mgr.configure(enabled: false, bindings: WindowHotkeyBinding.defaultBindings()) { _ in }
        #expect(mgr.activeCount == 0)
        // Configure with valid bindings then stop cleanly
        mgr.configure(enabled: true, bindings: WindowHotkeyBinding.defaultBindings()) { _ in }
        mgr.stop()
        #expect(mgr.activeCount == 0)
    }

    @Test("WindowSnapPreviewController safely ignores degenerate rects")
    @MainActor
    func windowSnapPreviewSafety() {
        let preview = WindowSnapPreviewController()
        let screen = ScreenDescriptor(
            id: 1,
            fullFrameAppKit: Rect2D(x: 0, y: 0, width: 1440, height: 900),
            visibleFrameAppKit: Rect2D(x: 0, y: 60, width: 1440, height: 815),
            isPrimary: true
        )
        preview.show(axRect: Rect2D(x: 0, y: 0, width: 0, height: 0), screens: [screen])
        #expect(!preview.isVisible)
        preview.hide()
        #expect(!preview.isVisible)
    }

    @Test("DeviceMonitor rapid start/stop/deinit lifecycle has zero UAF or race conditions")
    func deviceMonitorLifecycleStress() {
        for _ in 0..<10 {
            let monitor = DeviceMonitor(onWillSleep: {}, onReloadNeeded: {})
            monitor.start()
            monitor.stop()
        }
    }

    @Test("C bridge seqlock snapshot and monotonic click timestamp are thread-safe under TSan")
    func cBridgeConcurrentSeqlockAndMonotonicClick() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for _ in 0..<200 {
                    at_bridge_record_physical_click()
                    let elapsed = at_bridge_seconds_since_last_click()
                    #expect(elapsed >= 0.0 && elapsed < 5.0)
                }
            }
            group.addTask {
                for _ in 0..<200 {
                    let snap = at_bridge_get_atomic_snapshot()
                    #expect(snap.activeFingers >= 0)
                }
            }
            group.addTask {
                for _ in 0..<20 {
                    at_bridge_suspend()
                }
            }
        }
    }
}
