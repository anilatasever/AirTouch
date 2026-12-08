import AirTouchCore
import AirTouchSystem
import AppKit
import CMultitouchBridge
import Foundation
import Observation

enum SettingsTab: String, CaseIterable, Identifiable {
    case gestures
    case windows
    case visualizer
    case general
    case permissions

    var id: String { rawValue }
}

@MainActor
@Observable
final class AppState {
    let session = MultitouchSession()
    let executor = ActionExecutor()
    let hud = HUDWindowController()
    let settingsController = SettingsWindowController()

    var config: AirTouchConfig
    var bridgeStatus: ATBridgeStatus = ATBridgeStatusIdle
    var clickTapStatus: ClickTapStatus = .stopped
    var attachedDevices: [AttachedDevice] = []
    var systemPreferences: SystemTrackpadPreferences = .readCurrent()
    var pauseMode: PauseMode = .active
    var accessibilityGranted: Bool = PermissionManager.isAccessibilityGranted()
    var secureInputActive: Bool = SecurityContextGuard.isSecureInputActive()
    var lastTrigger: TriggerEventSummary?
    var visualizerSnapshot: VisualizerSnapshot?
    var selectedTab: SettingsTab = .gestures
    var importAlertMessage: String?

    init() {
        self.config = session.getConfig()
        self.systemPreferences = session.getSystemPreferences()
        session.attachActionExecutor(executor)
        session.setCallbacks(
            onTrigger: { [weak self] summary in
                self?.handleTrigger(summary)
            },
            onStateChange: { [weak self] in
                self?.syncFromSession()
            }
        )
    }

    func start() {
        accessibilityGranted = PermissionManager.isAccessibilityGranted()
        session.start()
        syncFromSession()
        if !accessibilityGranted {
            openSettings(tab: .permissions)
        }
    }

    func stop() {
        session.setVisualizerCallback(nil)
        session.stop()
    }

    func openSettings(tab: SettingsTab) {
        selectedTab = tab
        accessibilityGranted = PermissionManager.isAccessibilityGranted()
        session.refreshSystemPreferences()
        syncFromSession()
        settingsController.show(appState: self)
    }

    func setVisualizerActive(_ active: Bool) {
        if active {
            session.setVisualizerCallback { [weak self] snap in
                self?.visualizerSnapshot = snap
            }
        } else {
            session.setVisualizerCallback(nil)
            visualizerSnapshot = nil
        }
    }

    func saveConfig(_ updated: AirTouchConfig) {
        do {
            try updated.validate()
            config = updated
            session.updateConfig(updated, persist: true)
        } catch {
            importAlertMessage = "\(error)"
        }
    }

    func resetDefaults() {
        saveConfig(.defaultConfig())
    }

    func setPauseMode(_ mode: PauseMode) {
        session.setPauseMode(mode)
        pauseMode = mode
    }

    func reloadAll() {
        accessibilityGranted = PermissionManager.isAccessibilityGranted()
        session.reloadDevicesAndPermissions()
        syncFromSession()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if LaunchAtLoginManager.setEnabled(enabled) {
            var updated = config
            updated.launchAtLogin = enabled
            saveConfig(updated)
        }
    }

    func exportConfig() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "AirTouch-Profile.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ConfigStore.exportFile(config, to: url)
        } catch {
            importAlertMessage = "\(error)"
        }
    }

    func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        // Prevent AppKit from silently resolving Finder aliases/symlinks before O_NOFOLLOW verification
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            var imported = try ConfigStore.importFile(from: url)
            // Preserve local login-item preference; imported profiles cannot alter Launch at Login
            imported.launchAtLogin = LaunchAtLoginManager.isEnabled
            let hasLockedRules = imported.rules.contains { $0.requiresManualConfirmation }
            saveConfig(imported)
            if hasLockedRules {
                importAlertMessage = L10n.tr("general.importShortcutNotice")
            }
        } catch {
            importAlertMessage = "\(error)"
        }
    }

    var statusHeadline: String {
        if !accessibilityGranted {
            return L10n.tr("status.permissionRequired")
        }
        switch bridgeStatus {
        case ATBridgeStatusSanityTripped:
            return L10n.tr("status.sanityTripped")
        case ATBridgeStatusFrameworkUnavailable, ATBridgeStatusSymbolsMissing:
            return L10n.tr("status.bridgeUnavailable")
        case ATBridgeStatusNoDevices:
            return L10n.tr("status.noDevices")
        default:
            break
        }
        if SecurityContextGuard.isSecureInputActive() {
            return L10n.tr("status.secureInput")
        }
        switch pauseMode {
        case .active:
            return L10n.tr("status.active")
        case .pausedIndefinitely:
            return L10n.tr("status.paused")
        case .pausedUntil(let date):
            let fmt = DateFormatter()
            fmt.timeStyle = .short
            return L10n.format("status.pausedUntil", fmt.string(from: date))
        }
    }

    var menuBarIconName: String {
        if !accessibilityGranted || bridgeStatus == ATBridgeStatusSanityTripped {
            return "hand.raised.slash.fill"
        }
        if secureInputActive {
            return "lock.shield.fill"
        }
        if pauseMode.isPaused {
            return "pause.circle"
        }
        return "hand.point.up.left.and.text"
    }

    private func handleTrigger(_ summary: TriggerEventSummary) {
        lastTrigger = summary
        if config.hudFeedbackEnabled {
            hud.show(
                symbolName: L10n.symbolName(for: summary.action),
                title: L10n.hudLabel(for: summary.action)
            )
        }
    }

    private func syncFromSession() {
        bridgeStatus = session.getBridgeStatus()
        clickTapStatus = session.getClickTapStatus()
        attachedDevices = session.getAttachedDevices()
        systemPreferences = session.getSystemPreferences()
        pauseMode = session.getPauseMode()
        lastTrigger = session.getLastTrigger()
        accessibilityGranted = PermissionManager.isAccessibilityGranted()
        secureInputActive = SecurityContextGuard.isSecureInputActive()
        if let saveErr = session.consumeConfigSaveError(), importAlertMessage == nil {
            importAlertMessage = saveErr
        }
    }
}
