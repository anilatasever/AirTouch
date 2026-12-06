import AirTouchCore
import AppKit
import Foundation

@MainActor
public final class ActionExecutor {
    public let windowManager = AXWindowManager()
    private let shortcutsQueue = DispatchQueue(label: "com.local.airtouch.shortcuts", qos: .utility)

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
            runValidatedShortcut(named: safeName)
            return true
        }
    }

    /// Launches `/usr/bin/shortcuts` directly without any shell and with `--` option terminator.
    private func runValidatedShortcut(named safeName: String) {
        shortcutsQueue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", "--", safeName]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
        }
    }
}
