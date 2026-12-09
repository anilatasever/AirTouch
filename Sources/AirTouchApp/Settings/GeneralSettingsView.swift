import AirTouchCore
import AirTouchSystem
import AppKit
import CMultitouchBridge
import Combine
import SwiftUI

@MainActor
private final class GeneralSettingsModel: ObservableObject {
    @Published var newExcludedBundleID: String = ""
}

struct GeneralSettingsView: View {
    var appState: AppState
    @StateObject private var model = GeneralSettingsModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                behaviorCard
                excludedAppsCard
                profilesCard
                telemetryCard
            }
            .padding(22)
        }
    }

    private var behaviorCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(L10n.tr("general.launchAtLogin"), isOn: Binding(
                    get: { LaunchAtLoginManager.isEnabled },
                    set: { appState.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)

                Divider()

                Toggle(L10n.tr("general.haptic"), isOn: Binding(
                    get: { appState.config.hapticFeedbackEnabled },
                    set: { v in
                        var cfg = appState.config
                        cfg.hapticFeedbackEnabled = v
                        appState.saveConfig(cfg)
                    }
                ))
                .toggleStyle(.switch)

                if appState.config.hapticFeedbackEnabled {
                    HStack {
                        Text(L10n.tr("general.hapticStrength"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { appState.config.hapticStrength },
                            set: { newVal in
                                var cfg = appState.config
                                cfg.hapticStrength = newVal
                                appState.saveConfig(cfg)
                                HapticFeedback.performTriggerPulse(strength: newVal)
                            }
                        )) {
                            Text(L10n.tr("general.haptic.light")).tag(HapticStrength.light)
                            Text(L10n.tr("general.haptic.medium")).tag(HapticStrength.medium)
                            Text(L10n.tr("general.haptic.strong")).tag(HapticStrength.strong)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 220)
                    }
                }

                Toggle(L10n.tr("general.hud"), isOn: Binding(
                    get: { appState.config.hudFeedbackEnabled },
                    set: { v in
                        var cfg = appState.config
                        cfg.hudFeedbackEnabled = v
                        appState.saveConfig(cfg)
                    }
                ))
                .toggleStyle(.switch)

                Toggle(L10n.tr("general.pauseFullScreen"), isOn: Binding(
                    get: { appState.config.pauseInFullScreen },
                    set: { v in
                        var cfg = appState.config
                        cfg.pauseInFullScreen = v
                        appState.saveConfig(cfg)
                    }
                ))
                .toggleStyle(.switch)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(L10n.tr("general.behavior"), systemImage: "gearshape.2")
                .font(.headline)
        }
    }

    private var excludedAppsCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("com.example.App", text: $model.newExcludedBundleID)
                        .textFieldStyle(.roundedBorder)

                    Button(L10n.tr("common.addSimple")) {
                        addExcluded(model.newExcludedBundleID)
                        model.newExcludedBundleID = ""
                    }
                    .disabled(Action.validatedBundleID(model.newExcludedBundleID) == nil)
                }

                HStack(spacing: 8) {
                    Button {
                        if let picked = AppLookup.pickApplicationBundleID() {
                            addExcluded(picked)
                        }
                    } label: {
                        Label(L10n.tr("common.chooseApp"), systemImage: "folder.badge.plus")
                    }
                    .controlSize(.small)

                    if let ext = appState.lastExternalApp,
                       let bid = ext.bundleID,
                       Action.validatedBundleID(bid) != nil {
                        Button {
                            addExcluded(bid)
                        } label: {
                            Label(L10n.tr("general.addFrontmost"), systemImage: "plus.app")
                        }
                        .controlSize(.small)
                        .disabled(appState.config.excludedAppBundleIDs.contains(bid))
                    }
                    Spacer()
                }

                if appState.config.excludedAppBundleIDs.isEmpty {
                    Text(L10n.tr("general.noExcludedApps"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 6) {
                        ForEach(appState.config.excludedAppBundleIDs, id: \.self) { bid in
                            HStack(spacing: 10) {
                                if let icon = AppLookup.icon(forBundleID: bid) {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 20, height: 20)
                                } else {
                                    Image(systemName: "app.dashed")
                                        .frame(width: 20, height: 20)
                                        .foregroundStyle(.secondary)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(AppLookup.displayName(forBundleID: bid))
                                        .font(.callout.weight(.medium))
                                    Text(bid)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    var cfg = appState.config
                                    cfg.excludedAppBundleIDs.removeAll { $0 == bid }
                                    appState.saveConfig(cfg)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(8)
        } label: {
            Label(L10n.tr("general.excludedApps"), systemImage: "nosign")
                .font(.headline)
        }
    }

    private var profilesCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Menu {
                        ForEach(AirTouchPreset.allCases) { preset in
                            Button {
                                appState.applyPreset(preset)
                            } label: {
                                Label(L10n.tr(preset.localizationTitleKey), systemImage: preset.symbolName)
                            }
                        }
                    } label: {
                        Label(L10n.tr("preset.menuTitle"), systemImage: "sparkles")
                    }
                    .fixedSize()

                    Spacer()

                    Button {
                        appState.reloadAll()
                    } label: {
                        Label(L10n.tr("menu.reloadDevices"), systemImage: "arrow.clockwise")
                    }
                }

                Divider()

                HStack(spacing: 10) {
                    Button {
                        appState.exportConfig()
                    } label: {
                        Label(L10n.tr("general.export"), systemImage: "square.and.arrow.up")
                    }
                    Button {
                        appState.beginImportConfig()
                    } label: {
                        Label(L10n.tr("general.import"), systemImage: "square.and.arrow.down")
                    }
                    Spacer()
                }
            }
            .padding(8)
        } label: {
            Label(L10n.tr("general.profiles"), systemImage: "doc.badge.gearshape")
                .font(.headline)
        }
    }

    private var telemetryCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    telemetryTile(
                        title: L10n.tr("general.telemetry.bridge"),
                        value: bridgeStatusText,
                        color: appState.bridgeStatus == ATBridgeStatusRunning ? .green : .orange
                    )
                    telemetryTile(
                        title: L10n.tr("general.telemetry.clickTap"),
                        value: clickTapText,
                        color: appState.clickTapStatus == .running ? .green : .orange
                    )
                    telemetryTile(
                        title: L10n.tr("general.telemetry.secureInput"),
                        value: appState.secureInputActive ? L10n.tr("status.secureInput") : L10n.tr("general.secureInputInactive"),
                        color: appState.secureInputActive ? .orange : .green
                    )
                    telemetryTile(
                        title: L10n.tr("general.telemetry.devices"),
                        value: appState.attachedDevices.isEmpty
                            ? L10n.tr("general.bridge.noDevices")
                            : appState.attachedDevices.map { L10n.label(for: $0.deviceKind) }.joined(separator: ", "),
                        color: appState.attachedDevices.isEmpty ? .orange : .green
                    )
                    telemetryTile(
                        title: L10n.tr("general.telemetry.coreDock"),
                        value: EventPoster.isCoreDockAvailable
                            ? L10n.tr("general.coredockAvailable")
                            : L10n.tr("general.coredockFallback"),
                        color: EventPoster.isCoreDockAvailable ? .green : .secondary
                    )
                    telemetryTile(
                        title: L10n.tr("general.telemetry.network"),
                        value: L10n.tr("general.telemetry.networkZero"),
                        color: .green
                    )
                }

                Text("Config (0600): \(ConfigStore.defaultConfigURL.path)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(L10n.tr("general.securityStatus"), systemImage: "lock.shield.fill")
                .font(.headline)
        }
    }

    private func telemetryTile(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.callout.weight(.medium))
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private func addExcluded(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let valid = Action.validatedBundleID(trimmed) else { return }
        var cfg = appState.config
        if !cfg.excludedAppBundleIDs.contains(valid) {
            cfg.excludedAppBundleIDs.append(valid)
            appState.saveConfig(cfg)
        }
    }

    private var bridgeStatusText: String {
        switch appState.bridgeStatus {
        case ATBridgeStatusIdle: return L10n.tr("general.bridge.idle")
        case ATBridgeStatusRunning: return L10n.tr("general.bridge.running")
        case ATBridgeStatusFrameworkUnavailable: return L10n.tr("general.bridge.unavailable")
        case ATBridgeStatusSymbolsMissing: return L10n.tr("general.bridge.symbolsMissing")
        case ATBridgeStatusNoDevices: return L10n.tr("general.bridge.noDevices")
        case ATBridgeStatusSanityTripped: return L10n.tr("general.bridge.sanityTripped")
        default: return "?"
        }
    }

    private var clickTapText: String {
        switch appState.clickTapStatus {
        case .stopped: return L10n.tr("general.clickTap.stopped")
        case .running: return L10n.tr("general.clickTap.running")
        case .permissionDenied: return L10n.tr("general.clickTap.permissionDenied")
        case .disabledByUserInput: return L10n.tr("general.clickTap.disabledByUser")
        }
    }
}
