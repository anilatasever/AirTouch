import AppKit
import SwiftUI

/// Manually managed NSWindow for Settings so closing the window genuinely deallocates
/// the NSHostingController and all SwiftUI views from memory (unlike SwiftUI's Settings scene).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var boundAppState: AppState?

    func show(appState: AppState) {
        boundAppState = appState
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsRootView(appState: appState)
        let hosting = NSHostingController(rootView: rootView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = L10n.tr("app.name")
        win.minSize = NSSize(width: 680, height: 460)
        win.isReleasedWhenClosed = false
        win.contentViewController = hosting
        win.delegate = self
        win.center()

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Stop live visualizer stream and fully release SwiftUI view hierarchy
        boundAppState?.setVisualizerActive(false)
        window?.contentViewController = nil
        window?.delegate = nil
        window = nil
    }
}
