import AirTouchCore
import AppKit
import Combine
import SwiftUI

@MainActor
private final class GestureListModel: ObservableObject {
    @Published var searchText: String = ""
    @Published var scopeFilter: String = "__ALL__" // "__ALL__", "__GLOBAL__", or a bundleID
    @Published var editingRule: GestureRule? = nil
    @Published var pendingConfirmRule: GestureRule? = nil
    @Published var isCreatingNew = false
}

struct GestureListView: View {
    var appState: AppState
    let deviceKind: DeviceKind
    @StateObject private var model = GestureListModel()

    private var deviceRules: [GestureRule] {
        appState.config.rules.filter { $0.trigger.deviceKind == deviceKind }
    }

    private var distinctScopes: [String] {
        let bids = Set(deviceRules.compactMap(\.appBundleID))
        return bids.sorted { AppLookup.displayName(forBundleID: $0) < AppLookup.displayName(forBundleID: $1) }
    }

    private var filteredRules: [GestureRule] {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return deviceRules.filter { rule in
            switch model.scopeFilter {
            case "__ALL__":
                break
            case "__GLOBAL__":
                if rule.appBundleID != nil { return false }
            default:
                if rule.appBundleID != model.scopeFilter { return false }
            }
            if query.isEmpty { return true }
            let haystacks = [
                rule.name,
                ShortcutFormatter.formatModifiers(rule.requiredModifiers),
                L10n.label(for: rule.trigger),
                L10n.label(for: rule.action),
                rule.appBundleID ?? ""
            ]
            return haystacks.contains { $0.lowercased().contains(query) }
        }
    }

    private var duplicateIDs: Set<UUID> {
        RuleMatcher.duplicateRuleIDs(in: appState.config.rules)
    }

    private var isDeviceConnected: Bool {
        switch deviceKind {
        case .trackpad:
            return appState.attachedDevices.contains { $0.deviceKind == .trackpad }
        case .magicMouse:
            return appState.attachedDevices.contains { $0.deviceKind == .magicMouse }
        case .mouse:
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if deviceKind == .mouse {
                fnMiddleDragCard
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
            }

            if filteredRules.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredRules) { rule in
                            ruleCard(rule)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .sheet(isPresented: $model.isCreatingNew) {
            GestureEditorView(
                existingRule: nil,
                initialDeviceKind: deviceKind,
                systemPreferences: appState.systemPreferences,
                cornerSize: appState.config.sensitivity.cornerSize,
                onOpenTrackpadSettings: { appState.openTrackpadSystemSettings() }
            ) { newRule in
                var updated = appState.config
                updated.rules.append(newRule)
                appState.saveConfig(updated)
            }
        }
        .sheet(item: $model.editingRule) { rule in
            GestureEditorView(
                existingRule: rule,
                initialDeviceKind: rule.trigger.deviceKind,
                systemPreferences: appState.systemPreferences,
                cornerSize: appState.config.sensitivity.cornerSize,
                onOpenTrackpadSettings: { appState.openTrackpadSystemSettings() }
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

    private var headerBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: deviceHeaderIcon)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(deviceHeaderTitle)
                            .font(.title3.bold())
                        Text(L10n.format("common.enabledCount", appState.activeRuleCount(for: deviceKind), deviceRules.count))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12), in: Capsule())

                        if deviceKind != .mouse {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(isDeviceConnected ? Color.green : Color.secondary.opacity(0.4))
                                    .frame(width: 6, height: 6)
                                Text(isDeviceConnected ? L10n.tr("status.active") : L10n.tr("general.bridge.noDevices"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.08), in: Capsule())
                        }
                    }
                    if deviceKind == .mouse {
                        Text(L10n.tr("mouse.extraButtonsInfo"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Menu {
                    Menu(L10n.tr("preset.menuTitle")) {
                        ForEach(AirTouchPreset.allCases) { preset in
                            Button {
                                appState.applyPreset(preset)
                            } label: {
                                Label(L10n.tr(preset.localizationTitleKey), systemImage: preset.symbolName)
                            }
                        }
                    }
                    Divider()
                    Button(L10n.tr("menu.reloadDevices")) {
                        appState.reloadAll()
                    }
                    Divider()
                    Button(L10n.tr("common.resetDefaults"), role: .destructive) {
                        appState.resetDefaults()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                }
                .menuStyle(.borderlessButton)
                .frame(width: 28)

                Button {
                    model.isCreatingNew = true
                } label: {
                    Label(L10n.tr("common.add"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField(L10n.tr("common.search"), text: $model.searchText)
                        .textFieldStyle(.plain)
                    if !model.searchText.isEmpty {
                        Button {
                            model.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
                )

                Picker("", selection: $model.scopeFilter) {
                    Text(L10n.tr("common.allApps")).tag("__ALL__")
                    Text(L10n.tr("common.global")).tag("__GLOBAL__")
                    if !distinctScopes.isEmpty {
                        Divider()
                        ForEach(distinctScopes, id: \.self) { bid in
                            Text(AppLookup.displayName(forBundleID: bid)).tag(bid)
                        }
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var fnMiddleDragCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 40, height: 40)
                Text("fn")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("mouse.fnMiddleTitle"))
                    .font(.headline)
                Text(L10n.tr("mouse.fnMiddleSubtitle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { appState.config.fnMiddleDragEnabled },
                set: { newVal in
                    var cfg = appState.config
                    cfg.fnMiddleDragEnabled = newVal
                    appState.saveConfig(cfg)
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.accentColor.opacity(appState.config.fnMiddleDragEnabled ? 0.45 : 0.16), lineWidth: 1)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: deviceHeaderIcon)
                .font(.system(size: 42))
                .foregroundStyle(.tertiary)
            Text(L10n.tr("common.emptyRulesTitle"))
                .font(.headline)
            Text(L10n.tr("common.emptyRulesBody"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Button {
                model.isCreatingNew = true
            } label: {
                Label(L10n.tr("common.add"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func ruleCard(_ rule: GestureRule) -> some View {
        let conflict = ConflictDetector.evaluate(
            trigger: rule.trigger,
            requiredModifiers: rule.requiredModifiers,
            preferences: appState.systemPreferences
        )
        let isEffectivelyLocked = conflict.severity == .locked && !rule.overrideSystemConflict
        let isEffectivelyOn = rule.isEnabled && !rule.requiresManualConfirmation && !isEffectivelyLocked
        let isDuplicate = duplicateIDs.contains(rule.id)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // Gesture visual badge
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isEffectivelyOn ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.10))
                        .frame(width: 42, height: 42)
                    if let corner = rule.trigger.cornerRegion {
                        TrackpadCornerIcon(
                            corner: corner,
                            activeColor: isEffectivelyOn ? Color.accentColor : Color.secondary
                        )
                        .frame(width: 26, height: 20)
                        .frame(width: 42, height: 42)
                    } else {
                        Image(systemName: L10n.symbolName(for: rule.trigger))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(isEffectivelyOn ? Color.accentColor : Color.secondary)
                            .frame(width: 42, height: 42)
                    }

                    Text(rule.trigger.fingerCountBadge)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(isEffectivelyOn ? Color.accentColor : Color.secondary, in: Capsule())
                        .offset(x: 4, y: 4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(rule.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(isEffectivelyOn ? .primary : .secondary)
                            .lineLimit(1)

                        if let bid = rule.appBundleID {
                            HStack(spacing: 4) {
                                if let appIcon = AppLookup.icon(forBundleID: bid) {
                                    Image(nsImage: appIcon)
                                        .resizable()
                                        .frame(width: 13, height: 13)
                                }
                                Text(AppLookup.displayName(forBundleID: bid))
                                    .font(.caption2.weight(.medium))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                        }

                        if rule.overrideSystemConflict && conflict.severity == .locked {
                            Text(L10n.tr("common.overriddenBadge"))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.14), in: Capsule())
                        }

                        if rule.requiresManualConfirmation {
                            Button(L10n.tr("common.confirmEnable")) {
                                model.pendingConfirmRule = rule
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .controlSize(.mini)
                        }
                    }

                    HStack(spacing: 6) {
                        if !rule.requiredModifiers.isEmpty {
                            Text(ShortcutFormatter.formatModifiers(rule.requiredModifiers))
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(isEffectivelyOn ? Color.accentColor : .secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    (isEffectivelyOn ? Color.accentColor : Color.secondary).opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 4)
                                )
                            Text("+")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                        }
                        Text(L10n.label(for: rule.trigger))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                        Image(systemName: L10n.symbolName(for: rule.action))
                            .font(.caption)
                            .foregroundStyle(Color.accentColor.opacity(0.85))
                        Text(L10n.label(for: rule.action))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary.opacity(isEffectivelyOn ? 0.9 : 0.55))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                // Quick actions
                HStack(spacing: 4) {
                    Button {
                        appState.testAction(rule.action)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("common.test"))
                    .disabled(rule.requiresManualConfirmation)

                    Button {
                        var copy = rule
                        copy.id = UUID()
                        copy.name = String("\(rule.name) (2)".prefix(120))
                        copy.isEnabled = false
                        var updated = appState.config
                        updated.rules.append(copy)
                        appState.saveConfig(updated)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("common.duplicate"))

                    Button {
                        model.editingRule = rule
                    } label: {
                        Image(systemName: "pencil")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("common.edit"))

                    Button(role: .destructive) {
                        var updated = appState.config
                        updated.rules.removeAll { $0.id == rule.id }
                        appState.saveConfig(updated)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("common.delete"))
                }
                .padding(.trailing, 4)

                Toggle("", isOn: Binding(
                    get: { isEffectivelyOn },
                    set: { newVal in
                        guard !isEffectivelyLocked, !rule.requiresManualConfirmation else { return }
                        var updated = appState.config
                        if let idx = updated.rules.firstIndex(where: { $0.id == rule.id }) {
                            updated.rules[idx].isEnabled = newVal
                            appState.saveConfig(updated)
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(isEffectivelyLocked || rule.requiresManualConfirmation)
            }

            if (isEffectivelyLocked || conflict.severity == .warning), let reasonKey = conflict.reasonKey {
                let bannerColor: Color = isEffectivelyLocked ? .red : .orange
                HStack(spacing: 8) {
                    Image(systemName: isEffectivelyLocked ? "lock.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(bannerColor)
                        .font(.caption)
                    Text(L10n.tr(reasonKey))
                        .font(.caption)
                        .foregroundStyle(bannerColor)
                    Spacer()
                    if isEffectivelyLocked {
                        Button(L10n.tr("common.overrideAndEnable")) {
                            var updated = appState.config
                            if let idx = updated.rules.firstIndex(where: { $0.id == rule.id }) {
                                updated.rules[idx].overrideSystemConflict = true
                                if !updated.rules[idx].requiresManualConfirmation {
                                    updated.rules[idx].isEnabled = true
                                }
                                appState.saveConfig(updated)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button(L10n.tr("common.openTrackpadSettings")) {
                            appState.openTrackpadSystemSettings()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(bannerColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            if isDuplicate {
                Label(L10n.tr("common.duplicateWarning"), systemImage: "exclamationmark.2")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(Color.secondary.opacity(isEffectivelyOn ? 0.22 : 0.12), lineWidth: 1)
        )
    }

    private var deviceHeaderTitle: String {
        switch deviceKind {
        case .trackpad: return L10n.tr("tab.trackpad")
        case .magicMouse: return L10n.tr("tab.magicMouse")
        case .mouse: return L10n.tr("tab.mouse")
        }
    }

    private var deviceHeaderIcon: String {
        switch deviceKind {
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .magicMouse: return "magicmouse"
        case .mouse: return "computermouse"
        }
    }
}
