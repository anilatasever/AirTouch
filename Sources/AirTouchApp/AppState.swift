import AirTouchCore
import AirTouchSystem
import AppKit
import CMultitouchBridge
import Foundation
import Observation

enum SettingsTab: String, CaseIterable, Identifiable {
    case trackpad
    case magicMouse
    case mouse
    case windows
    case visualizer
    case general
    case permissions

    var id: String { rawValue }
}

@MainActor
@Observable
final class AppState {
    private static let shortTimeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        return fmt
    }()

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
    var activeHotkeyCount: Int = 0
    var lastExternalApp: FrontmostAppSnapshot?
    var lastTrigger: TriggerEventSummary?
    var lastDiagnostic: GestureDiagnosticEvent?
    var visualizerSnapshot: VisualizerSnapshot?
    var selectedTab: SettingsTab = .trackpad
    var importAlertMessage: String?
    var pendingImportConfig: AirTouchConfig?
    private var accessibilityWatchTimer: Timer?

    init() {
        self.config = session.getConfig()
        self.systemPreferences = session.getSystemPreferences()
        self.lastExternalApp = session.getLastExternalApp()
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
        updateAccessibilityWatcher()
        openSettings(tab: accessibilityGranted ? selectedTab : .permissions)
    }

    func stop() {
        accessibilityWatchTimer?.invalidate()
        accessibilityWatchTimer = nil
        session.setVisualizerCallback(nil)
        session.stop()
    }

    /// Re-checks Accessibility when returning from System Settings and auto-restarts ClickTap on grant.
    func refreshPermissionsIfNeeded() {
        let nowGranted = PermissionManager.isAccessibilityGranted()
        if nowGranted != accessibilityGranted {
            accessibilityGranted = nowGranted
            if nowGranted {
                reloadAll()
            } else {
                syncFromSession()
            }
            updateAccessibilityWatcher()
        } else if nowGranted && clickTapStatus != .running {
            reloadAll()
        }
    }

    /// Lightweight watcher active ONLY while Accessibility is missing (zero CPU/wakeups once granted).
    private func updateAccessibilityWatcher() {
        if accessibilityGranted {
            accessibilityWatchTimer?.invalidate()
            accessibilityWatchTimer = nil
            return
        }
        guard accessibilityWatchTimer == nil else { return }
        accessibilityWatchTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissionsIfNeeded()
            }
        }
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

    func resetVisualizerCalibration() {
        session.resetVisualizerBounds()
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
        let preferEnglish = !(Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? true)
        var fresh = AirTouchConfig.defaultConfig(preferEnglish: preferEnglish)
        fresh.launchAtLogin = LaunchAtLoginManager.isEnabled
        saveConfig(fresh)
    }

    func applyPreset(_ preset: AirTouchPreset) {
        let preferEnglish = !(Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? true)
        do {
            let result = try AirTouchPreset.apply(preset, into: config, preferEnglish: preferEnglish)
            saveConfig(result.config)
            if config.hudFeedbackEnabled {
                let title = result.addedCount > 0
                    ? L10n.format("preset.appliedHUD", L10n.tr(preset.localizationTitleKey), result.addedCount)
                    : L10n.tr("preset.alreadyAppliedHUD")
                hud.show(symbolName: preset.symbolName, title: title)
            }
        } catch {
            importAlertMessage = "\(error)"
        }
    }

    func setPauseMode(_ mode: PauseMode) {
        session.setPauseMode(mode)
        pauseMode = mode
    }

    func reloadAll() {
        accessibilityGranted = PermissionManager.isAccessibilityGranted()
        session.reloadDevicesAndPermissions()
        syncFromSession()
        updateAccessibilityWatcher()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if LaunchAtLoginManager.setEnabled(enabled) {
            var updated = config
            updated.launchAtLogin = enabled
            saveConfig(updated)
        }
    }

    func toggleIgnoreApp(_ bundleID: String) {
        guard let safe = Action.validatedBundleID(bundleID) else { return }
        var updated = config
        if updated.excludedAppBundleIDs.contains(safe) {
            updated.excludedAppBundleIDs.removeAll { $0 == safe }
        } else {
            updated.excludedAppBundleIDs.append(safe)
        }
        saveConfig(updated)
    }

    func testAction(_ action: Action) {
        let targetPID: pid_t?
        if case .window = action {
            targetPID = lastExternalApp?.processID
        } else {
            targetPID = nil
        }
        let ok = executor.execute(
            action,
            windowGap: config.sensitivity.windowGap,
            repeatedSnapCycling: config.repeatedSnapCyclingEnabled,
            targetWindowPID: targetPID
        )
        if ok && config.hudFeedbackEnabled {
            hud.show(
                symbolName: L10n.symbolName(for: action),
                title: L10n.hudLabel(for: action)
            )
        }
    }

    func openTrackpadSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
            NSWorkspace.shared.open(url)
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

    func beginImportConfig() {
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
            imported.launchAtLogin = LaunchAtLoginManager.isEnabled
            pendingImportConfig = imported
        } catch {
            importAlertMessage = "\(error)"
        }
    }

    func applyPendingImport(merge: Bool) {
        guard let imported = pendingImportConfig else { return }
        pendingImportConfig = nil
        do {
            let finalConfig: AirTouchConfig
            if merge {
                finalConfig = try ConfigStore.mergeImported(imported, into: config)
            } else {
                var replaced = imported
                replaced.launchAtLogin = LaunchAtLoginManager.isEnabled
                finalConfig = replaced
            }
            let hasLockedRules = finalConfig.rules.contains { $0.requiresManualConfirmation }
            saveConfig(finalConfig)
            if hasLockedRules {
                importAlertMessage = L10n.tr("general.importShortcutNotice")
            }
        } catch {
            importAlertMessage = "\(error)"
        }
    }

    func activeRuleCount(for deviceKind: DeviceKind) -> Int {
        config.rules.filter {
            $0.trigger.deviceKind == deviceKind &&
            $0.isEnabled &&
            !$0.requiresManualConfirmation &&
            ($0.overrideSystemConflict ||
             ConflictDetector.evaluate(
                 trigger: $0.trigger,
                 requiredModifiers: $0.requiredModifiers,
                 preferences: systemPreferences
             ).severity != .locked)
        }.count
    }

    func totalRuleCount(for deviceKind: DeviceKind) -> Int {
        config.rules.filter { $0.trigger.deviceKind == deviceKind }.count
    }

    var isHealthyRunning: Bool {
        accessibilityGranted &&
        bridgeStatus == ATBridgeStatusRunning &&
        !pauseMode.isPaused &&
        !secureInputActive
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
            return L10n.format("status.pausedUntil", Self.shortTimeFormatter.string(from: date))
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
        lastDiagnostic = session.getLastDiagnostic()
        activeHotkeyCount = session.getActiveHotkeyCount()
        lastExternalApp = session.getLastExternalApp()
        accessibilityGranted = PermissionManager.isAccessibilityGranted()
        secureInputActive = SecurityContextGuard.isSecureInputActive()
        updateAccessibilityWatcher()
        if let loadOutcome = session.consumeConfigLoadOutcome() {
            switch loadOutcome {
            case .loaded:
                break
            case .recoveredFromBackup(let backupFileName):
                importAlertMessage = L10n.format("config.recoveredFromBackup", backupFileName)
            case .unreadable(let reason):
                importAlertMessage = L10n.format("config.unreadable", reason)
            case .lockedUnverified(let lockedRuleCount):
                // Same review flow as an imported profile: locked rules show "Confirm & Enable"
                // with their exact targets in the gesture list.
                importAlertMessage = L10n.format("config.lockedUnverified", lockedRuleCount)
            }
        }
        if let saveErr = session.consumeConfigSaveError(), importAlertMessage == nil {
            importAlertMessage = saveErr
        }
    }
}
