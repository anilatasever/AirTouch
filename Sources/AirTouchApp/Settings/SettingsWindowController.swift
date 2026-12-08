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
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsRootView(appState: appState)
        let hosting = NSHostingController(rootView: rootView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 650),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let toolbar = NSToolbar(identifier: "AirTouchSettingsToolbar")
        toolbar.showsBaselineSeparator = false
        win.toolbar = toolbar
        win.title = L10n.tr("app.name")
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.toolbarStyle = .unified
        win.minSize = NSSize(width: 860, height: 610)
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
