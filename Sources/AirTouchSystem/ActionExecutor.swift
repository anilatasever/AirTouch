import AirTouchCore
import AppKit
import Darwin
import Foundation
import os

@MainActor
public final class ActionExecutor {
    public let windowManager = AXWindowManager()
    // Concurrent queue strictly gated by `shortcutLimiter.maxConcurrentShortcuts` so one slow shortcut
    // never starves the second concurrency slot.
    private let shortcutsQueue = DispatchQueue(
        label: "com.local.airtouch.shortcuts",
        qos: .utility,
        attributes: .concurrent
    )

    private struct ShortcutLimiter: Sendable {
        var activeCount: Int = 0
        var lastLaunchUptimeNs: UInt64 = 0
    }

    /// Each external action kind is rate-limited independently, so e.g. "Open URL" right after
    /// "Launch App" is not silently dropped, while rapid repeats of the same kind still are.
    private enum ExternalActionKind: Int, Sendable {
        case launchApp = 0
        case openURL = 1
        case typeText = 2
    }

    private struct ExternalLaunchLimiter: Sendable {
        var lastLaunchUptimeNs: [UInt64] = [0, 0, 0]
    }

    private let shortcutLimiter = OSAllocatedUnfairLock(initialState: ShortcutLimiter())
    private let externalLaunchLimiter = OSAllocatedUnfairLock(initialState: ExternalLaunchLimiter())
    nonisolated private static let maxConcurrentShortcuts = 2
    nonisolated private static let minShortcutIntervalNs: UInt64 = 750_000_000 // 0.75s monotonic
    nonisolated private static let minExternalLaunchIntervalNs: UInt64 = 500_000_000 // 0.50s monotonic
    nonisolated private static let shortcutTimeoutSeconds: TimeInterval = 30.0
    nonisolated private static let shortcutKillGraceSeconds: TimeInterval = 2.0

    public init() {}

    @discardableResult
    public func execute(
        _ action: Action,
        windowGap: Double = 0.0,
        repeatedSnapCycling: Bool = false,
        targetWindowPID: pid_t? = nil
    ) -> Bool {
        guard action.isValid else { return false }
        // Never inject actions while Secure Event Input is active (password fields, sudo, Keychain, Touch ID)
        guard !SecurityContextGuard.isSecureInputActive() else { return false }
        // Re-check the frontmost app at execution time (not only at gesture-match time): focus can move
        // to a protected security/credential app between recognition and this MainActor hop.
        if SecurityContextGuard.isProtectedSecurityApp(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) {
            return false
        }

        switch action {
        case .mouseClick(let kind):
            return EventPoster.postMouseClick(kind)

        case .keyboardShortcut(let keyCode, let modifiers):
            return EventPoster.postKeyboardShortcut(keyCode: keyCode, modifiers: modifiers)

        case .media(let mediaAction):
            return EventPoster.postMediaAction(mediaAction)

        case .desktop(let desktopAction):
            return EventPoster.postDesktopAction(desktopAction)

        case .browser(let browserAction):
            return EventPoster.postBrowserAction(browserAction)

        case .window(let windowAction):
            return windowManager.perform(
                windowAction,
                gap: windowGap,
                repeatedCycling: repeatedSnapCycling,
                targetPID: targetWindowPID
            )

        case .launchApp(let bundleID):
            guard allowExternalLaunch(.launchApp) else { return false }
            guard let safeID = Action.validatedBundleID(bundleID),
                  let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: safeID),
                  SecurityContextGuard.isSafeLaunchTarget(bundleID: safeID, appURL: appURL) else {
                return false
            }
            let openConfig = NSWorkspace.OpenConfiguration()
            openConfig.activates = true
            openConfig.createsNewApplicationInstance = false
            NSWorkspace.shared.openApplication(at: appURL, configuration: openConfig)
            return true

        case .openURL(let rawURL):
            guard allowExternalLaunch(.openURL) else { return false }
            guard let safeURL = Action.validatedURL(from: rawURL) else {
                return false
            }
            return NSWorkspace.shared.open(safeURL)

        case .runShortcut(let rawName):
            guard let safeName = Action.validatedShortcutName(rawName) else {
                return false
            }
            return runValidatedShortcut(named: safeName)

        case .typeText(let rawText):
            guard allowExternalLaunch(.typeText) else { return false }
            return EventPoster.postTypeText(rawText)
        }
    }

    private func allowExternalLaunch(_ kind: ExternalActionKind) -> Bool {
        let nowNs = DispatchTime.now().uptimeNanoseconds
        return externalLaunchLimiter.withLock { st in
            let last = st.lastLaunchUptimeNs[kind.rawValue]
            if last > 0 &&
                nowNs >= last &&
                (nowNs - last) < Self.minExternalLaunchIntervalNs {
                return false
            }
            st.lastLaunchUptimeNs[kind.rawValue] = nowNs
            return true
        }
    }

    /// Launches `/usr/bin/shortcuts` directly without any shell, with `--` option terminator,
    /// root-owned binary verification, monotonic rate limiting (0.75s), concurrency cap (max 2),
    /// sanitized environment, read-only `/` working directory, and SIGTERM -> SIGKILL timeout escalation.
    @discardableResult
    private func runValidatedShortcut(named safeName: String) -> Bool {
        let execPath = "/usr/bin/shortcuts"
        guard SecurityContextGuard.isTrustedSystemBinary(atPath: execPath) else {
            return false
        }

        let nowNs = DispatchTime.now().uptimeNanoseconds
        let allowed = shortcutLimiter.withLock { st -> Bool in
            if st.activeCount >= Self.maxConcurrentShortcuts {
                return false
            }
            if st.lastLaunchUptimeNs > 0 &&
                nowNs >= st.lastLaunchUptimeNs &&
                (nowNs - st.lastLaunchUptimeNs) < Self.minShortcutIntervalNs {
                return false
            }
            st.activeCount += 1
            st.lastLaunchUptimeNs = nowNs
            return true
        }
        guard allowed else { return false }

        var sanitizedEnv: [String: String] = [
            "HOME": NSHomeDirectory(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "USER": NSUserName(),
            "LANG": "en_US.UTF-8"
        ]
        if let privateTmp = SecurityContextGuard.validatedUserPrivateTempDir() {
            sanitizedEnv["TMPDIR"] = privateTmp
        }
        let envSnapshot = sanitizedEnv
        let limiter = self.shortcutLimiter

        shortcutsQueue.async {
            defer {
                limiter.withLock { st in
                    st.activeCount = max(0, st.activeCount - 1)
                }
            }

            let execPath = "/usr/bin/shortcuts"
            guard SecurityContextGuard.isTrustedSystemBinary(atPath: execPath) else {
                return
            }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: execPath)
            process.arguments = ["run", "--", safeName]
            process.environment = envSnapshot
            process.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice

            let sem = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in sem.signal() }

            do {
                try process.run()
                if sem.wait(timeout: .now() + Self.shortcutTimeoutSeconds) == .timedOut,
                   process.isRunning {
                    process.terminate()
                    if sem.wait(timeout: .now() + Self.shortcutKillGraceSeconds) == .timedOut,
                       process.isRunning {
                        let pid = process.processIdentifier
                        if pid > 0 {
                            _ = kill(pid, SIGKILL)
                            _ = sem.wait(timeout: .now() + 1.0)
                        }
                    }
                }
            } catch {
                // Failed to start; defer decrements activeCount cleanly
            }
        }
        return true
    }
}
