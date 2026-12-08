import AirTouchCore
import Combine
import SwiftUI

@MainActor
private final class GestureListModel: ObservableObject {
    @Published var filterDevice: DeviceKind? = nil
    @Published var editingRule: GestureRule? = nil
    @Published var pendingConfirmRule: GestureRule? = nil
    @Published var isCreatingNew = false
}

struct GestureListView: View {
    var appState: AppState
    @StateObject private var model = GestureListModel()

    private var filteredRules: [GestureRule] {
        appState.config.rules.filter { rule in
            if let filterDevice = model.filterDevice {
                return rule.trigger.deviceKind == filterDevice
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $model.filterDevice) {
                    Text(L10n.tr("common.global")).tag(Optional<DeviceKind>.none)
                    Text("Trackpad").tag(Optional(DeviceKind.trackpad))
                    Text("Magic Mouse").tag(Optional(DeviceKind.magicMouse))
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)

                Spacer()

                Button {
                    appState.session.refreshSystemPreferences()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help(L10n.tr("menu.reloadDevices"))

                Button(L10n.tr("common.resetDefaults")) {
                    appState.resetDefaults()
                }

                Button {
                    model.isCreatingNew = true
                } label: {
                    Label(L10n.tr("common.add"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()

            Divider()

            List {
                ForEach(filteredRules) { rule in
                    ruleRow(rule)
                }
            }
            .listStyle(.inset)
        }
        .sheet(isPresented: $model.isCreatingNew) {
            GestureEditorView(
                existingRule: nil,
                systemPreferences: appState.systemPreferences
            ) { newRule in
                var updated = appState.config
                updated.rules.append(newRule)
                appState.saveConfig(updated)
            }
        }
        .sheet(item: $model.editingRule) { rule in
            GestureEditorView(
                existingRule: rule,
                systemPreferences: appState.systemPreferences
            ) { saved in
                var updated = appState.config
                if let idx = updated.rules.firstIndex(where: { $0.id == saved.id }) {
                    updated.rules[idx] = saved
                    appState.saveConfig(updated)
                }
            }
        }
        .alert(
            L10n.tr("confirm.title"),
            isPresented: Binding(
                get: { model.pendingConfirmRule != nil },
                set: { if !$0 { model.pendingConfirmRule = nil } }
            ),
            presenting: model.pendingConfirmRule
        ) { rule in
            Button(L10n.tr("common.cancel"), role: .cancel) {
                model.pendingConfirmRule = nil
            }
            Button(L10n.tr("common.confirmEnable")) {
                var updated = appState.config
                if let idx = updated.rules.firstIndex(where: { $0.id == rule.id }) {
                    updated.rules[idx].requiresManualConfirmation = false
                    updated.rules[idx].isEnabled = true
                    appState.saveConfig(updated)
                }
                model.pendingConfirmRule = nil
            }
        } message: { rule in
            let target = rule.action.confirmationTargetDescription ?? L10n.label(for: rule.action)
            Text(L10n.format("confirm.message", rule.name, target))
        }
    }

    @ViewBuilder
    private func ruleRow(_ rule: GestureRule) -> some View {
        let conflict = ConflictDetector.evaluate(trigger: rule.trigger, preferences: appState.systemPreferences)

        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { rule.isEnabled && !rule.requiresManualConfirmation && conflict.severity != .locked },
                set: { newVal in
                    guard conflict.severity != .locked, !rule.requiresManualConfirmation else { return }
                    var updated = appState.config
                    if let idx = updated.rules.firstIndex(where: { $0.id == rule.id }) {
                        updated.rules[idx].isEnabled = newVal
                        appState.saveConfig(updated)
                    }
                }
            ))
            .labelsHidden()
            .disabled(conflict.severity == .locked || rule.requiresManualConfirmation)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.name)
                        .font(.headline)
                    if let bid = rule.appBundleID {
                        Text(bid)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.blue.opacity(0.15), in: Capsule())
                    }
                    if rule.requiresManualConfirmation {
                        Button(L10n.tr("common.confirmEnable")) {
                            model.pendingConfirmRule = rule
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                }

                HStack(spacing: 6) {
                    Text(L10n.label(for: rule.trigger))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text(L10n.label(for: rule.action))
                        .font(.subheadline)
                }

                if conflict.severity != .none, let reasonKey = conflict.reasonKey {
                    Label(
                        L10n.tr(reasonKey),
                        systemImage: conflict.severity == .locked ? "lock.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(conflict.severity == .locked ? .red : .orange)
                }
            }

            Spacer()

            Button(L10n.tr("common.edit")) {
                model.editingRule = rule
            }
            .buttonStyle(.borderless)

            Button(role: .destructive) {
                var updated = appState.config
                updated.rules.removeAll { $0.id == rule.id }
                appState.saveConfig(updated)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}
