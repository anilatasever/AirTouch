import AirTouchCore
import AppKit
import Combine
import SwiftUI

enum EditorActionCategory: String, CaseIterable, Identifiable {
    case mouse, shortcut, media, desktop, browser, window, launchApp, openURL, runShortcut, typeText
    var id: String { rawValue }
}

@MainActor
private final class GestureEditorModel: ObservableObject {
    @Published var name: String = ""
    @Published var deviceKind: DeviceKind = .trackpad
    @Published var trigger: GestureTrigger = .trackpadTap(fingers: 3)
    @Published var category: EditorActionCategory = .mouse
    @Published var mouseKind: MouseClickKind = .middle
    @Published var shortcutKeyCode: UInt16 = 17
    @Published var shortcutModifiers: KeyModifiers = [.command]
    @Published var mediaAction: MediaAction = .playPause
    @Published var desktopAction: DesktopAction = .missionControl
    @Published var browserAction: BrowserAction = .nextTab
    @Published var windowAction: WindowAction = .leftHalf
    @Published var appBundleIDText: String = "com.apple.Safari"
    @Published var urlText: String = "https://"
    @Published var shortcutNameText: String = ""
    @Published var typeTextContent: String = ""
    @Published var scopeBundleID: String = ""

    init(existingRule: GestureRule?, initialDeviceKind: DeviceKind) {
        if let rule = existingRule {
            self.name = rule.name
            self.deviceKind = rule.trigger.deviceKind
            self.trigger = rule.trigger
            self.scopeBundleID = rule.appBundleID ?? ""
            switch rule.action {
            case .mouseClick(let k):
                self.category = .mouse
                self.mouseKind = k
            case .keyboardShortcut(let code, let mods):
                self.category = .shortcut
                self.shortcutKeyCode = code
                self.shortcutModifiers = mods
            case .media(let m):
                self.category = .media
                self.mediaAction = m
            case .desktop(let d):
                self.category = .desktop
                self.desktopAction = d
            case .browser(let b):
                self.category = .browser
                self.browserAction = b
            case .window(let w):
                self.category = .window
                self.windowAction = w
            case .launchApp(let bid):
                self.category = .launchApp
                self.appBundleIDText = bid
            case .openURL(let url):
                self.category = .openURL
                self.urlText = url
            case .runShortcut(let sName):
                self.category = .runShortcut
                self.shortcutNameText = sName
            case .typeText(let text):
                self.category = .typeText
                self.typeTextContent = text
            }
        } else {
            self.deviceKind = initialDeviceKind
            self.trigger = GestureTrigger.catalogTriggers(for: initialDeviceKind).first ?? .trackpadTap(fingers: 3)
        }
    }

    var builtAction: Action {
        switch category {
        case .mouse: return .mouseClick(mouseKind)
        case .shortcut: return .keyboardShortcut(keyCode: shortcutKeyCode, modifiers: shortcutModifiers)
        case .media: return .media(mediaAction)
        case .desktop: return .desktop(desktopAction)
        case .browser: return .browser(browserAction)
        case .window: return .window(windowAction)
        case .launchApp: return .launchApp(bundleID: appBundleIDText.trimmingCharacters(in: .whitespacesAndNewlines))
        case .openURL: return .openURL(urlText.trimmingCharacters(in: .whitespacesAndNewlines))
        case .runShortcut: return .runShortcut(name: shortcutNameText.trimmingCharacters(in: .whitespacesAndNewlines))
        case .typeText: return .typeText(typeTextContent)
        }
    }
}

struct GestureEditorView: View {
    let existingRule: GestureRule?
    let initialDeviceKind: DeviceKind
    let systemPreferences: SystemTrackpadPreferences
    let onSave: (GestureRule) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: GestureEditorModel

    init(
        existingRule: GestureRule?,
        initialDeviceKind: DeviceKind = .trackpad,
        systemPreferences: SystemTrackpadPreferences,
        onSave: @escaping (GestureRule) -> Void
    ) {
        self.existingRule = existingRule
        self.initialDeviceKind = initialDeviceKind
        self.systemPreferences = systemPreferences
        self.onSave = onSave
        self._model = StateObject(
            wrappedValue: GestureEditorModel(existingRule: existingRule, initialDeviceKind: initialDeviceKind)
        )
    }

    private var conflictInfo: ConflictInfo {
        ConflictDetector.evaluate(trigger: model.trigger, preferences: systemPreferences)
    }

    private var triggersForDevice: [GestureTrigger] {
        GestureTrigger.catalogTriggers(for: model.deviceKind)
    }

    private var canSave: Bool {
        let trimmedScope = model.scopeBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let validScope = trimmedScope.isEmpty || Action.validatedBundleID(trimmedScope) != nil
        let trimmedName = model.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let validName = trimmedName.isEmpty || GestureRule.validatedName(trimmedName) != nil
        return validName && model.trigger.isValid && model.builtAction.isValid && validScope
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: L10n.symbolName(for: model.trigger))
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                Text(existingRule == nil ? L10n.tr("editor.titleNew") : L10n.tr("editor.titleEdit"))
                    .font(.title3.bold())
                Spacer()
            }

            Form {
                if existingRule?.requiresManualConfirmation == true {
                    Label(L10n.tr("confirm.warningEditor"), systemImage: "exclamationmark.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Section(L10n.tr("editor.sectionGeneral")) {
                    TextField(L10n.tr("editor.nameLabel"), text: $model.name, prompt: Text(L10n.tr("editor.namePlaceholder")))

                    Picker(L10n.tr("editor.deviceLabel"), selection: $model.deviceKind) {
                        Text(L10n.tr("editor.device.trackpad")).tag(DeviceKind.trackpad)
                        Text(L10n.tr("editor.device.magicMouse")).tag(DeviceKind.magicMouse)
                        Text(L10n.tr("editor.device.mouse")).tag(DeviceKind.mouse)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.deviceKind) { _, newKind in
                        if model.trigger.deviceKind != newKind,
                           let first = GestureTrigger.catalogTriggers(for: newKind).first {
                            model.trigger = first
                        }
                    }

                    Picker(L10n.tr("editor.triggerLabel"), selection: $model.trigger) {
                        ForEach(triggersForDevice, id: \.self) { t in
                            let c = ConflictDetector.evaluate(trigger: t, preferences: systemPreferences)
                            let suffix = c.severity == .locked ? " [🔒]" : (c.severity == .warning ? " [⚠️]" : "")
                            Text(L10n.label(for: t) + suffix).tag(t)
                        }
                    }

                    if conflictInfo.severity != .none, let reasonKey = conflictInfo.reasonKey {
                        Label(
                            L10n.tr(reasonKey),
                            systemImage: conflictInfo.severity == .locked ? "lock.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(conflictInfo.severity == .locked ? .red : .orange)
                    }
                }

                Section(L10n.tr("editor.actionDetailLabel")) {
                    Picker(L10n.tr("editor.actionCategoryLabel"), selection: $model.category) {
                        ForEach(EditorActionCategory.allCases) { cat in
                            Text(L10n.tr("editor.cat.\(cat.rawValue)")).tag(cat)
                        }
                    }

                    actionDetailFields
                }

                Section(L10n.tr("editor.scopeLabel")) {
                    HStack(spacing: 8) {
                        if let validScope = Action.validatedBundleID(model.scopeBundleID),
                           let icon = AppLookup.icon(forBundleID: validScope) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 18, height: 18)
                        }
                        TextField(
                            "",
                            text: $model.scopeBundleID,
                            prompt: Text(L10n.tr("editor.scopePlaceholder"))
                        )
                        .labelsHidden()

                        Menu(L10n.tr("common.chooseApp")) {
                            Button(L10n.tr("common.global")) {
                                model.scopeBundleID = ""
                            }
                            Divider()
                            Button(L10n.tr("common.chooseApp")) {
                                if let picked = AppLookup.pickApplicationBundleID() {
                                    model.scopeBundleID = picked
                                }
                            }
                            let running = AppLookup.runningRegularApps()
                            if !running.isEmpty {
                                Divider()
                                ForEach(running, id: \.bundleID) { item in
                                    Button(item.name) {
                                        model.scopeBundleID = item.bundleID
                                    }
                                }
                            }
                        }
                        .frame(width: 145)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(L10n.tr("common.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.tr("common.save")) {
                    let trimmedScope = model.scopeBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                    let autoName = String("\(L10n.label(for: model.trigger)) → \(L10n.label(for: model.builtAction))".prefix(120))
                    let finalName = GestureRule.validatedName(model.name) ?? autoName

                    // Preserve confirmation lock for imported external rules so editing/saving cannot bypass
                    // the explicit anti-spoofing confirmation prompt in GestureListView.
                    let preserveConfirmation = existingRule?.requiresManualConfirmation ?? false
                    let rule = GestureRule(
                        id: existingRule?.id ?? UUID(),
                        name: finalName,
                        trigger: model.trigger,
                        action: model.builtAction,
                        appBundleID: trimmedScope.isEmpty ? nil : trimmedScope,
                        isEnabled: !preserveConfirmation && conflictInfo.severity != .locked && (existingRule?.isEnabled ?? true),
                        requiresManualConfirmation: preserveConfirmation
                    )
                    onSave(rule)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 580, height: 520)
    }

    @ViewBuilder
    private var actionDetailFields: some View {
        switch model.category {
        case .mouse:
            Picker(L10n.tr("editor.cat.mouse"), selection: $model.mouseKind) {
                ForEach(MouseClickKind.allCases, id: \.self) { k in
                    Text(L10n.label(for: .mouseClick(k))).tag(k)
                }
            }
        case .shortcut:
            ShortcutRecorderView(keyCode: $model.shortcutKeyCode, modifiers: $model.shortcutModifiers)
        case .media:
            Picker(L10n.tr("editor.cat.media"), selection: $model.mediaAction) {
                ForEach(MediaAction.allCases, id: \.self) { m in
                    Text(L10n.label(for: .media(m))).tag(m)
                }
            }
        case .desktop:
            Picker(L10n.tr("editor.cat.desktop"), selection: $model.desktopAction) {
                ForEach(DesktopAction.allCases, id: \.self) { d in
                    Text(L10n.label(for: .desktop(d))).tag(d)
                }
            }
        case .browser:
            Picker(L10n.tr("editor.cat.browser"), selection: $model.browserAction) {
                ForEach(BrowserAction.allCases, id: \.self) { b in
                    Text(L10n.label(for: .browser(b))).tag(b)
                }
            }
        case .window:
            Picker(L10n.tr("editor.cat.window"), selection: $model.windowAction) {
                ForEach(WindowAction.allCases, id: \.self) { w in
                    Text(L10n.label(for: .window(w))).tag(w)
                }
            }
        case .launchApp:
            HStack(spacing: 8) {
                if let validID = Action.validatedBundleID(model.appBundleIDText),
                   let icon = AppLookup.icon(forBundleID: validID) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 18, height: 18)
                }
                TextField(
                    "",
                    text: $model.appBundleIDText,
                    prompt: Text(L10n.tr("editor.appBundlePlaceholder"))
                )
                .labelsHidden()
                Button(L10n.tr("common.chooseApp")) {
                    if let picked = AppLookup.pickApplicationBundleID() {
                        model.appBundleIDText = picked
                    }
                }
            }
        case .openURL:
            HStack {
                TextField(
                    "",
                    text: $model.urlText,
                    prompt: Text(L10n.tr("editor.urlPlaceholder"))
                )
                .labelsHidden()
                validationPill(Action.validatedURL(from: model.urlText) != nil)
            }
        case .runShortcut:
            HStack {
                TextField(
                    "",
                    text: $model.shortcutNameText,
                    prompt: Text(L10n.tr("editor.shortcutNamePlaceholder"))
                )
                .labelsHidden()
                validationPill(Action.validatedShortcutName(model.shortcutNameText) != nil)
            }
        case .typeText:
            HStack {
                TextField(
                    "",
                    text: $model.typeTextContent,
                    prompt: Text(L10n.tr("editor.typeTextPlaceholder"))
                )
                .labelsHidden()
                Text("\(model.typeTextContent.utf16.count)/256")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                validationPill(Action.validatedTypeText(model.typeTextContent) != nil)
            }
        }
    }

    private func validationPill(_ valid: Bool) -> some View {
        Text(L10n.tr(valid ? "editor.validBadge" : "editor.invalidBadge"))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(valid ? .green : .red)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background((valid ? Color.green : Color.red).opacity(0.12), in: Capsule())
    }
}
