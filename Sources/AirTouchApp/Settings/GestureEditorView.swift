import AirTouchCore
import Combine
import SwiftUI

enum EditorActionCategory: String, CaseIterable, Identifiable {
    case mouse, shortcut, media, desktop, browser, window, launchApp, openURL, runShortcut
    var id: String { rawValue }
}

@MainActor
private final class GestureEditorModel: ObservableObject {
    @Published var name: String = ""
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
    @Published var scopeBundleID: String = ""

    init(existingRule: GestureRule?) {
        guard let rule = existingRule else { return }
        self.name = rule.name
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
        }
    }
}

struct GestureEditorView: View {
    let existingRule: GestureRule?
    let systemPreferences: SystemTrackpadPreferences
    let onSave: (GestureRule) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: GestureEditorModel

    init(
        existingRule: GestureRule?,
        systemPreferences: SystemTrackpadPreferences,
        onSave: @escaping (GestureRule) -> Void
    ) {
        self.existingRule = existingRule
        self.systemPreferences = systemPreferences
        self.onSave = onSave
        self._model = StateObject(wrappedValue: GestureEditorModel(existingRule: existingRule))
    }

    private var conflictInfo: ConflictInfo {
        ConflictDetector.evaluate(trigger: model.trigger, preferences: systemPreferences)
    }

    private var canSave: Bool {
        let trimmedScope = model.scopeBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let validScope = trimmedScope.isEmpty || Action.validatedBundleID(trimmedScope) != nil
        let trimmedName = model.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let validName = trimmedName.isEmpty || GestureRule.validatedName(trimmedName) != nil
        return validName && model.trigger.isValid && model.builtAction.isValid && validScope
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existingRule == nil ? L10n.tr("common.add") : L10n.tr("common.edit"))
                .font(.title3.bold())

            Form {
                if existingRule?.requiresManualConfirmation == true {
                    Label(L10n.tr("confirm.warningEditor"), systemImage: "exclamationmark.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                TextField("Name", text: $model.name)

                Picker("Trigger", selection: $model.trigger) {
                    ForEach(GestureTrigger.allCatalogTriggers, id: \.self) { t in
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

                Picker("Action Type", selection: $model.category) {
                    Text("Mouse").tag(EditorActionCategory.mouse)
                    Text("Shortcut").tag(EditorActionCategory.shortcut)
                    Text("Media").tag(EditorActionCategory.media)
                    Text("Desktop").tag(EditorActionCategory.desktop)
                    Text("Browser").tag(EditorActionCategory.browser)
                    Text("Window").tag(EditorActionCategory.window)
                    Text("Launch App").tag(EditorActionCategory.launchApp)
                    Text("Open URL (http/https)").tag(EditorActionCategory.openURL)
                    Text("Apple Shortcuts").tag(EditorActionCategory.runShortcut)
                }

                actionDetailFields

                TextField("App Bundle ID (empty = Global)", text: $model.scopeBundleID)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(L10n.tr("common.cancel")) { dismiss() }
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
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 520, height: 440)
    }

    @ViewBuilder
    private var actionDetailFields: some View {
        switch model.category {
        case .mouse:
            Picker("Click", selection: $model.mouseKind) {
                ForEach(MouseClickKind.allCases, id: \.self) { k in
                    Text(L10n.label(for: .mouseClick(k))).tag(k)
                }
            }
        case .shortcut:
            ShortcutRecorderView(keyCode: $model.shortcutKeyCode, modifiers: $model.shortcutModifiers)
        case .media:
            Picker("Media", selection: $model.mediaAction) {
                ForEach(MediaAction.allCases, id: \.self) { m in
                    Text(L10n.label(for: .media(m))).tag(m)
                }
            }
        case .desktop:
            Picker("Desktop", selection: $model.desktopAction) {
                ForEach(DesktopAction.allCases, id: \.self) { d in
                    Text(L10n.label(for: .desktop(d))).tag(d)
                }
            }
        case .browser:
            Picker("Browser", selection: $model.browserAction) {
                ForEach(BrowserAction.allCases, id: \.self) { b in
                    Text(L10n.label(for: .browser(b))).tag(b)
                }
            }
        case .window:
            Picker("Window", selection: $model.windowAction) {
                ForEach(WindowAction.allCases, id: \.self) { w in
                    Text(L10n.label(for: .window(w))).tag(w)
                }
            }
        case .launchApp:
            TextField("com.apple.Safari", text: $model.appBundleIDText)
        case .openURL:
            TextField("https://example.com", text: $model.urlText)
        case .runShortcut:
            TextField("Shortcut Name", text: $model.shortcutNameText)
        }
    }
}
