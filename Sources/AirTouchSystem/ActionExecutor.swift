import AirTouchCore
import AppKit
import Foundation
import os

@MainActor
public final class ActionExecutor {
    public let windowManager = AXWindowManager()
    private let shortcutsQueue = DispatchQueue(label: "com.local.airtouch.shortcuts", qos: .utility)

    private struct ShortcutLimiter: Sendable {
        var activeCount: Int = 0
        var lastLaunchTime: CFAbsoluteTime = 0
    }

    private let shortcutLimiter = OSAllocatedUnfairLock(initialState: ShortcutLimiter())
    nonisolated private static let maxConcurrentShortcuts = 2
    nonisolated private static let minShortcutIntervalSeconds: CFAbsoluteTime = 0.75
    nonisolated private static let shortcutTimeoutSeconds: TimeInterval = 30.0

    public init() {}

    @discardableResult
    public func execute(_ action: Action, windowGap: Double = 0.0) -> Bool {
        guard action.isValid else { return false }

        switch action {
        case .mouseClick(let kind):
            EventPoster.postMouseClick(kind)
            return true

        case .keyboardShortcut(let keyCode, let modifiers):
            EventPoster.postKeyboardShortcut(keyCode: keyCode, modifiers: modifiers)
            return true

        case .media(let mediaAction):
            EventPoster.postMediaAction(mediaAction)
            return true

        case .desktop(let desktopAction):
            return EventPoster.postDesktopAction(desktopAction)

        case .browser(let browserAction):
            EventPoster.postBrowserAction(browserAction)
            return true

        case .window(let windowAction):
            return windowManager.perform(windowAction, gap: windowGap)

        case .launchApp(let bundleID):
            guard let safeID = Action.validatedBundleID(bundleID),
                  let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: safeID) else {
                return false
            }
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            return true

        case .openURL(let rawURL):
            guard let safeURL = Action.validatedURL(from: rawURL) else {
                return false
            }
            return NSWorkspace.shared.open(safeURL)

        case .runShortcut(let rawName):
            guard let safeName = Action.validatedShortcutName(rawName) else {
                return false
            }
            return runValidatedShortcut(named: safeName)
        }
    }

    /// Launches `/usr/bin/shortcuts` directly without any shell, with `--` option terminator,
    /// concurrency cap (max 2), rate limit (0.75s), and 30s timeout guard.
    @discardableResult
    private func runValidatedShortcut(named safeName: String) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        let allowed = shortcutLimiter.withLock { st -> Bool in
            if st.activeCount >= Self.maxConcurrentShortcuts {
                return false
            }
            if (now - st.lastLaunchTime) < Self.minShortcutIntervalSeconds {
                return false
            }
            st.activeCount += 1
            st.lastLaunchTime = now
            return true
        }
        guard allowed else { return false }

        let sanitizedEnv: [String: String] = [
            "HOME": NSHomeDirectory(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "USER": NSUserName(),
            "LANG": "en_US.UTF-8"
        ]
        let limiter = self.shortcutLimiter
        shortcutsQueue.async {
            let execURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            guard FileManager.default.isExecutableFile(atPath: execURL.path) else {
                limiter.withLock { st in
                    st.activeCount = max(0, st.activeCount - 1)
                }
                return
            }

            let process = Process()
            process.executableURL = execURL
            process.arguments = ["run", "--", safeName]
            process.environment = sanitizedEnv
            process.currentDirectoryURL = URL(fileURLWithPath: "/tmp", isDirectory: true)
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
                }
            } catch {
                // Failed to start; fall through to decrement active count
            }

            limiter.withLock { st in
                st.activeCount = max(0, st.activeCount - 1)
            }
        }
        return true
    }
}
