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
            VStack(alignment: .leading, spacing: 18) {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(L10n.tr("general.launchAtLogin"), isOn: Binding(
                            get: { LaunchAtLoginManager.isEnabled },
                            set: { appState.setLaunchAtLogin($0) }
                        ))

                        Toggle(L10n.tr("general.haptic"), isOn: Binding(
                            get: { appState.config.hapticFeedbackEnabled },
                            set: { v in
                                var cfg = appState.config
                                cfg.hapticFeedbackEnabled = v
                                appState.saveConfig(cfg)
                            }
                        ))

                        Toggle(L10n.tr("general.hud"), isOn: Binding(
                            get: { appState.config.hudFeedbackEnabled },
                            set: { v in
                                var cfg = appState.config
                                cfg.hudFeedbackEnabled = v
                                appState.saveConfig(cfg)
                            }
                        ))

                        Toggle(L10n.tr("general.pauseFullScreen"), isOn: Binding(
                            get: { appState.config.pauseInFullScreen },
                            set: { v in
                                var cfg = appState.config
                                cfg.pauseInFullScreen = v
                                appState.saveConfig(cfg)
                            }
                        ))
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox(L10n.tr("general.excludedApps")) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("com.example.App", text: $model.newExcludedBundleID)
                            Button(L10n.tr("common.add")) {
                                let trimmed = model.newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard let valid = Action.validatedBundleID(trimmed) else { return }
                                var cfg = appState.config
                                if !cfg.excludedAppBundleIDs.contains(valid) {
                                    cfg.excludedAppBundleIDs.append(valid)
                                    appState.saveConfig(cfg)
                                }
                                model.newExcludedBundleID = ""
                            }
                            .disabled(Action.validatedBundleID(model.newExcludedBundleID) == nil)
                        }

                        ForEach(appState.config.excludedAppBundleIDs, id: \.self) { bid in
                            HStack {
                                Text(bid).font(.callout.monospaced())
                                Spacer()
                                Button(role: .destructive) {
                                    var cfg = appState.config
                                    cfg.excludedAppBundleIDs.removeAll { $0 == bid }
                                    appState.saveConfig(cfg)
                                } label: {
                                    Image(systemName: "xmark.circle")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox(L10n.tr("general.securityStatus")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Bridge: \(bridgeStatusText) • ClickTap: \(clickTapText)")
                            .font(.callout.monospaced())
                        Text("Secure Input: \(appState.secureInputActive ? L10n.tr("status.secureInput") : L10n.tr("general.secureInputInactive"))")
                            .font(.callout.monospaced())
                            .foregroundStyle(appState.secureInputActive ? .orange : .primary)
                        Text("Devices: \(appState.attachedDevices.count) (\(appState.attachedDevices.map { $0.deviceKind.rawValue }.joined(separator: ", ")))")
                            .font(.callout.monospaced())
                        Text(EventPoster.isCoreDockAvailable
                             ? L10n.tr("general.coredockAvailable")
                             : L10n.tr("general.coredockFallback"))
                            .font(.callout.monospaced())
                        Text("Config: \(ConfigStore.defaultConfigURL.path) (0600)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 10) {
                    Button(L10n.tr("general.export")) {
                        appState.exportConfig()
                    }
                    Button(L10n.tr("general.import")) {
                        appState.importConfig()
                    }
                    Spacer()
                    Button(L10n.tr("menu.reloadDevices")) {
                        appState.reloadAll()
                    }
                }
            }
            .padding(20)
        }
    }

    private var bridgeStatusText: String {
        switch appState.bridgeStatus {
        case ATBridgeStatusIdle: return "Idle"
        case ATBridgeStatusRunning: return "Running"
        case ATBridgeStatusFrameworkUnavailable: return "Framework Unavailable"
        case ATBridgeStatusSymbolsMissing: return "Symbols Missing"
        case ATBridgeStatusNoDevices: return "No Devices"
        case ATBridgeStatusSanityTripped: return "Sanity Tripped"
        default: return "Unknown"
        }
    }

    private var clickTapText: String {
        switch appState.clickTapStatus {
        case .stopped: return "Stopped"
        case .running: return "Running (Mouse Only)"
        case .permissionDenied: return "Permission Needed"
        case .disabledByUserInput: return "Disabled by System/User"
        }
    }
}
