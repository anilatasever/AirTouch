import AirTouchCore
import AirTouchSystem
import AppKit
import SwiftUI

@MainActor
final class AirTouchAppDelegate: NSObject, NSApplicationDelegate {
    let appState = AppState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent duplicate AirTouch instances from racing on MultitouchSupport, CGEventTap, and config.json
        if let bundleID = Bundle.main.bundleIdentifier {
            let myPID = ProcessInfo.processInfo.processIdentifier
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != myPID }
            if !others.isEmpty {
                others.first?.activate(options: [])
                NSApp.terminate(nil)
                return
            }
        }
        NSApp.setActivationPolicy(.regular)
        appState.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        appState.refreshPermissionsIfNeeded()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        appState.openSettings(tab: appState.selectedTab)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState.stop()
    }
}

@main
struct AirTouchApp: App {
    @NSApplicationDelegateAdaptor(AirTouchAppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            let state = delegate.appState

            Text("\(L10n.tr("app.name")) — \(state.statusHeadline)")
                .font(.headline)

            if !state.attachedDevices.isEmpty {
                Text(L10n.format("menu.devicesConnected", state.attachedDevices.count))
                    .font(.caption)
            }

            if let last = state.lastTrigger {
                Text(L10n.format("menu.lastTrigger", last.ruleName, last.latencyMilliseconds))
                    .font(.caption)
            }

            Divider()

            if state.pauseMode.isPaused {
                Button(L10n.tr("menu.resume")) {
                    state.setPauseMode(.active)
                }
            } else {
                Menu(L10n.tr("menu.pause")) {
                    Button(L10n.tr("menu.pause15m")) {
                        state.setPauseMode(.pausedUntil(Date().addingTimeInterval(15 * 60)))
                    }
                    Button(L10n.tr("menu.pause1h")) {
                        state.setPauseMode(.pausedUntil(Date().addingTimeInterval(60 * 60)))
                    }
                    Button(L10n.tr("menu.pauseIndefinite")) {
                        state.setPauseMode(.pausedIndefinitely)
                    }
                }
            }

            if let ext = state.lastExternalApp, let bid = ext.bundleID, Action.validatedBundleID(bid) != nil {
                let appName = ext.localizedName ?? AppLookup.displayName(forBundleID: bid)
                let ignored = state.config.excludedAppBundleIDs.contains(bid)
                Button(L10n.format(ignored ? "menu.unignoreApp" : "menu.ignoreApp", appName)) {
                    state.toggleIgnoreApp(bid)
                }
            }

            Divider()

            Button(L10n.tr("menu.trackpad")) {
                state.openSettings(tab: .trackpad)
            }
            Button(L10n.tr("menu.magicMouse")) {
                state.openSettings(tab: .magicMouse)
            }
            Button(L10n.tr("menu.windows")) {
                state.openSettings(tab: .windows)
            }
            Button(L10n.tr("menu.visualizer")) {
                state.openSettings(tab: .visualizer)
            }

            Divider()

            Button(L10n.tr("menu.settings")) {
                state.openSettings(tab: .general)
            }
            .keyboardShortcut(",", modifiers: .command)

            Button(L10n.tr("menu.reloadDevices")) {
                state.reloadAll()
            }

            if !state.accessibilityGranted {
                Button(L10n.tr("tab.permissions")) {
                    state.openSettings(tab: .permissions)
                }
            }

            Divider()

            Button(L10n.tr("menu.quit")) {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: delegate.appState.menuBarIconName)
        }
    }
}
