import AirTouchCore
import AirTouchSystem
import AppKit
import SwiftUI

struct SettingsRootView: View {
    @Bindable var appState: AppState

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                sidebarBrandHeader

                Divider()
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)

                List(selection: $appState.selectedTab) {
                    Section(L10n.tr("sidebar.section.gestures")) {
                        sidebarRow(.trackpad, badge: badgeCount(for: .trackpad))
                        sidebarRow(.magicMouse, badge: badgeCount(for: .magicMouse))
                        sidebarRow(.mouse, badge: badgeCount(for: .mouse))
                    }

                    Section(L10n.tr("sidebar.section.productivity")) {
                        sidebarRow(.windows, badge: appState.config.windowHotkeysEnabled ? "\(appState.activeHotkeyCount)" : nil)
                    }

                    Section(L10n.tr("sidebar.section.system")) {
                        sidebarRow(.visualizer, badge: nil)
                        sidebarRow(.general, badge: nil)
                        sidebarRow(.permissions, badge: appState.accessibilityGranted ? nil : "!")
                    }
                }
                .listStyle(.sidebar)

                Divider()
                    .padding(.horizontal, 12)

                sidebarFooterStatus
            }
            .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 250)
        } detail: {
            VStack(spacing: 0) {
                if !appState.accessibilityGranted && appState.selectedTab != .permissions {
                    accessibilityAlertBanner
                    Divider()
                }
                Group {
                    switch appState.selectedTab {
                    case .trackpad:
                        GestureListView(appState: appState, deviceKind: .trackpad)
                    case .magicMouse:
                        GestureListView(appState: appState, deviceKind: .magicMouse)
                    case .mouse:
                        GestureListView(appState: appState, deviceKind: .mouse)
                    case .windows:
                        WindowSettingsView(appState: appState)
                    case .visualizer:
                        TouchVisualizerView(appState: appState)
                    case .general:
                        GeneralSettingsView(appState: appState)
                    case .permissions:
                        OnboardingView(appState: appState)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .onChange(of: appState.selectedTab) { _, newTab in
            appState.setVisualizerActive(newTab == .visualizer)
        }
        .onAppear {
            appState.setVisualizerActive(appState.selectedTab == .visualizer)
        }
        .onDisappear {
            appState.setVisualizerActive(false)
        }
        .sheet(isPresented: Binding(
            get: { appState.pendingImportConfig != nil },
            set: { if !$0 { appState.pendingImportConfig = nil } }
        )) {
            if let pending = appState.pendingImportConfig {
                ImportPreviewSheet(
                    imported: pending,
                    onMerge: { appState.applyPendingImport(merge: true) },
                    onReplace: { appState.applyPendingImport(merge: false) },
                    onCancel: { appState.pendingImportConfig = nil }
                )
            }
        }
        .alert("AirTouch", isPresented: Binding(
            get: { appState.importAlertMessage != nil },
            set: { if !$0 { appState.importAlertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { appState.importAlertMessage = nil }
        } message: {
            Text(appState.importAlertMessage ?? "")
        }
    }

    private var accessibilityAlertBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("banner.accessibilityTitle"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.red)
                Text(L10n.tr("banner.accessibilityBody"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(L10n.tr("onboarding.button.openSettings")) {
                PermissionManager.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.small)

            Button(L10n.tr("onboarding.button.recheck")) {
                appState.reloadAll()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.red.opacity(0.10))
    }

    private var sidebarBrandHeader: some View {
        HStack(spacing: 10) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: "hand.point.up.left.and.text")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(L10n.tr("app.name"))
                        .font(.system(size: 14, weight: .bold))
                    Text((Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.0.1")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(appState.statusHeadline)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    private var sidebarFooterStatus: some View {
        HStack(spacing: 8) {
            Button {
                if appState.pauseMode.isPaused {
                    appState.setPauseMode(.active)
                } else {
                    appState.setPauseMode(.pausedIndefinitely)
                }
            } label: {
                Label(
                    appState.pauseMode.isPaused ? L10n.tr("menu.resume") : L10n.tr("menu.pause"),
                    systemImage: appState.pauseMode.isPaused ? "play.fill" : "pause.fill"
                )
                .font(.caption.weight(.medium))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                appState.reloadAll()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(L10n.tr("menu.reloadDevices"))
        }
        .padding(12)
    }

    @ViewBuilder
    private func sidebarRow(_ tab: SettingsTab, badge: String?) -> some View {
        HStack(spacing: 8) {
            Label(title(for: tab), systemImage: icon(for: tab))
            Spacer(minLength: 4)
            if let badge {
                Text(badge)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(badge == "!" ? .white : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        badge == "!" ? Color.orange : Color.secondary.opacity(0.14),
                        in: Capsule()
                    )
            }
        }
        .tag(tab)
    }

    private func badgeCount(for kind: DeviceKind) -> String? {
        let active = appState.activeRuleCount(for: kind)
        return active > 0 ? "\(active)" : nil
    }

    private var statusColor: Color {
        if !appState.accessibilityGranted { return .red }
        if appState.secureInputActive { return .orange }
        if appState.pauseMode.isPaused { return .yellow }
        return appState.isHealthyRunning ? .green : .orange
    }

    private func title(for tab: SettingsTab) -> String {
        switch tab {
        case .trackpad: return L10n.tr("tab.trackpad")
        case .magicMouse: return L10n.tr("tab.magicMouse")
        case .mouse: return L10n.tr("tab.mouse")
        case .windows: return L10n.tr("tab.windows")
        case .visualizer: return L10n.tr("tab.visualizer")
        case .general: return L10n.tr("tab.general")
        case .permissions: return L10n.tr("tab.permissions")
        }
    }

    private func icon(for tab: SettingsTab) -> String {
        switch tab {
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .magicMouse: return "magicmouse"
        case .mouse: return "computermouse"
        case .windows: return "macwindow.on.rectangle"
        case .visualizer: return "waveform.path.ecg.rectangle"
        case .general: return "gearshape.2"
        case .permissions: return "checkmark.shield"
        }
    }
}

private struct ImportPreviewSheet: View {
    let imported: AirTouchConfig
    let onMerge: () -> Void
    let onReplace: () -> Void
    let onCancel: () -> Void

    private var lockedCount: Int {
        imported.rules.filter(\.requiresManualConfirmation).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                Text(L10n.tr("import.previewTitle"))
                    .font(.title3.bold())
            }

            Text(L10n.format("import.previewSummary", imported.rules.count, imported.excludedAppBundleIDs.count))
                .font(.body)

            if lockedCount > 0 {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled")
                        .foregroundStyle(.orange)
                    Text(L10n.format("import.previewLocked", lockedCount))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(imported.rules.prefix(12)) { rule in
                        HStack(spacing: 8) {
                            Image(systemName: rule.requiresManualConfirmation ? "lock.shield.fill" : "checkmark.circle.fill")
                                .foregroundStyle(rule.requiresManualConfirmation ? .orange : .green)
                                .font(.caption)
                            Text(rule.name)
                                .font(.callout)
                                .lineLimit(1)
                            Spacer()
                            Text(L10n.label(for: rule.action))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxHeight: 170)

            HStack {
                Button(L10n.tr("common.cancel"), role: .cancel, action: onCancel)
                Spacer()
                Button(L10n.tr("import.replaceAll"), action: onReplace)
                    .buttonStyle(.bordered)
                Button(L10n.tr("import.mergeRules"), action: onMerge)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
