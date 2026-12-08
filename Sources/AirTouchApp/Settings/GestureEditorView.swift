import AirTouchCore
import AppKit
import Combine
import SwiftUI

enum EditorActionCategory: String, CaseIterable, Identifiable {
    case mouse, window, browser, desktop, media, shortcut, launchApp, openURL, runShortcut, typeText
    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .mouse: return "computermouse.fill"
        case .window: return "macwindow.on.rectangle"
        case .browser: return "safari.fill"
        case .desktop: return "sparkles.rectangle.stack"
        case .media: return "speaker.wave.2.fill"
        case .shortcut: return "keyboard"
        case .launchApp: return "app.badge"
        case .openURL: return "link"
        case .runShortcut: return "bolt.fill"
        case .typeText: return "text.cursor"
        }
    }
}

@MainActor
private final class GestureEditorModel: ObservableObject {
    @Published var name: String = ""
    @Published var deviceKind: DeviceKind = .trackpad
    @Published var gestureCategory: GestureCategory = .tap
    @Published var trigger: GestureTrigger = .trackpadTap(fingers: 3)
    @Published var hoveredTrigger: GestureTrigger? = nil
    @Published var requiredModifiers: KeyModifiers = []
    @Published var overrideSystemConflict: Bool = false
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
            self.gestureCategory = rule.trigger.category
            self.trigger = rule.trigger
            self.requiredModifiers = rule.requiredModifiers
            self.overrideSystemConflict = rule.overrideSystemConflict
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
            let first = GestureTrigger.catalogTriggers(for: initialDeviceKind).first ?? .trackpadTap(fingers: 3)
            self.trigger = first
            self.gestureCategory = first.category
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

    func availableCategories(for device: DeviceKind) -> [GestureCategory] {
        switch device {
        case .trackpad:
            return [.tap, .click, .tipTap, .swipe, .pinch, .rotate, .hold, .corner]
        case .magicMouse:
            return [.click, .tap, .tipTap, .swipe]
        case .mouse:
            return [.mouseButton, .click]
        }
    }

    func triggersForCurrentCategory() -> [GestureTrigger] {
        GestureTrigger.catalogTriggers(for: deviceKind).filter { $0.category == gestureCategory }
    }

    func selectDevice(_ newDevice: DeviceKind) {
        deviceKind = newDevice
        hoveredTrigger = nil
        let cats = availableCategories(for: newDevice)
        if !cats.contains(gestureCategory), let firstCat = cats.first {
            gestureCategory = firstCat
        }
        let matching = triggersForCurrentCategory()
        if !matching.contains(trigger), let firstTrigger = matching.first {
            selectTrigger(firstTrigger)
        }
    }

    func selectCategory(_ newCategory: GestureCategory) {
        gestureCategory = newCategory
        hoveredTrigger = nil
        let matching = triggersForCurrentCategory()
        if !matching.contains(trigger), let firstTrigger = matching.first {
            selectTrigger(firstTrigger)
        }
    }

    func selectTrigger(_ newTrigger: GestureTrigger) {
        if trigger != newTrigger {
            trigger = newTrigger
            overrideSystemConflict = false
            if case .modifierClick = newTrigger {
                requiredModifiers = []
            }
        }
    }

    func toggleModifier(_ mod: KeyModifiers) {
        if requiredModifiers.contains(mod) {
            requiredModifiers.remove(mod)
        } else {
            requiredModifiers.insert(mod)
        }
    }
}

struct GestureEditorView: View {
    let existingRule: GestureRule?
    let initialDeviceKind: DeviceKind
    let systemPreferences: SystemTrackpadPreferences
    let cornerSize: Float
    let onOpenTrackpadSettings: (() -> Void)?
    let onSave: (GestureRule) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: GestureEditorModel

    init(
        existingRule: GestureRule?,
        initialDeviceKind: DeviceKind = .trackpad,
        systemPreferences: SystemTrackpadPreferences,
        cornerSize: Float = SensitivitySettings.default.cornerSize,
        onOpenTrackpadSettings: (() -> Void)? = nil,
        onSave: @escaping (GestureRule) -> Void
    ) {
        self.existingRule = existingRule
        self.initialDeviceKind = initialDeviceKind
        self.systemPreferences = systemPreferences
        self.cornerSize = cornerSize
        self.onOpenTrackpadSettings = onOpenTrackpadSettings
        self.onSave = onSave
        self._model = StateObject(
            wrappedValue: GestureEditorModel(existingRule: existingRule, initialDeviceKind: initialDeviceKind)
        )
    }

    private var conflictInfo: ConflictInfo {
        ConflictDetector.evaluate(
            trigger: model.trigger,
            requiredModifiers: model.requiredModifiers,
            preferences: systemPreferences
        )
    }

    private var showsModifierStrip: Bool {
        if case .modifierClick = model.trigger {
            return false
        }
        return true
    }

    private var canSave: Bool {
        let trimmedScope = model.scopeBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let validScope = trimmedScope.isEmpty || Action.validatedBundleID(trimmedScope) != nil
        let trimmedName = model.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let validName = trimmedName.isEmpty || GestureRule.validatedName(trimmedName) != nil
        return validName && model.trigger.isValid && model.builtAction.isValid && validScope
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeaderBar
            Divider()
            nameAndScopeStrip
            Divider()

            // Main two-column visual studio workspace + dedicated full-width Live Animation & Modifier Dock
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    triggerStudioPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    actionStudioPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomStudioDock
            }
            .padding(12)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()
            footerBar
        }
        .frame(width: 900, height: 650)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Top Live Preview Header

    private var topHeaderBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(existingRule == nil ? L10n.tr("editor.titleNew") : L10n.tr("editor.titleEdit"))
                    .font(.system(size: 16, weight: .bold))
                Text(L10n.tr("editor.previewTitle"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Live Trigger -> Action visual badge
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    if !model.requiredModifiers.isEmpty {
                        Text(ShortcutFormatter.formatModifiers(model.requiredModifiers))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                        Text("+")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    if let corner = model.trigger.cornerRegion {
                        TrackpadCornerIcon(corner: corner)
                            .frame(width: 22, height: 16)
                    } else {
                        Image(systemName: L10n.symbolName(for: model.trigger))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(model.trigger.fingerCountBadge)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.accentColor, in: Capsule())
                    Text(L10n.shortLabel(for: model.trigger))
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                }

                Image(systemName: "arrow.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    if case .window(let winAct) = model.builtAction {
                        WindowLayoutIcon(action: winAct)
                            .frame(width: 20, height: 14)
                    } else {
                        Image(systemName: L10n.symbolName(for: model.builtAction))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(L10n.label(for: model.builtAction))
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor.opacity(0.32), lineWidth: 1)
            )
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
    }

    // MARK: - Name & App Scope Strip

    private var nameAndScopeStrip: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "tag")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(L10n.tr("editor.namePlaceholder"), text: $model.name)
                    .textFieldStyle(.plain)
                if !model.name.isEmpty {
                    Button {
                        model.name = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
            )

            // Clean App Scope selector
            Menu {
                Button {
                    model.scopeBundleID = ""
                } label: {
                    Label(L10n.tr("common.global"), systemImage: "globe")
                }
                Divider()
                Button {
                    if let picked = AppLookup.pickApplicationBundleID() {
                        model.scopeBundleID = picked
                    }
                } label: {
                    Label(L10n.tr("common.chooseApp"), systemImage: "folder")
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
            } label: {
                HStack(spacing: 7) {
                    if let validScope = Action.validatedBundleID(model.scopeBundleID) {
                        if let icon = AppLookup.icon(forBundleID: validScope) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 15, height: 15)
                        }
                        Text(AppLookup.displayName(forBundleID: validScope))
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                    } else {
                        Image(systemName: "globe")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(L10n.tr("common.global"))
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .frame(width: 210)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .frame(width: 210)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    // MARK: - Left Panel: Visual Trigger Picker

    private var triggerStudioPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L10n.tr("editor.stepTrigger"))
                    .font(.headline)
                Spacer()
            }

            // Clean Device Segmented Pills
            HStack(spacing: 6) {
                devicePill(.trackpad, icon: "rectangle.and.hand.point.up.left", title: L10n.tr("editor.device.trackpad"))
                devicePill(.magicMouse, icon: "magicmouse", title: L10n.tr("editor.device.magicMouse"))
                devicePill(.mouse, icon: "computermouse", title: L10n.tr("editor.device.mouse"))
            }

            // Gesture Category Pill Grid
            let cats = model.availableCategories(for: model.deviceKind)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                ForEach(cats, id: \.self) { cat in
                    let isSelected = model.gestureCategory == cat
                    Button {
                        model.selectCategory(cat)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: L10n.symbolName(for: cat))
                                .font(.caption2.weight(.semibold))
                            Text(L10n.tr("editor.gcat.\(cat.rawValue)"))
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .background(
                            isSelected ? Color.accentColor : Color(nsColor: .windowBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.20), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            // Spacious unobstructed Gesture Selection Area (ZERO vertical squeezing!)
            if model.deviceKind == .trackpad && model.gestureCategory == .corner {
                TrackpadCornerPickerView(
                    selectedTrigger: model.trigger,
                    requiredModifiers: model.requiredModifiers,
                    systemPreferences: systemPreferences,
                    cornerSize: cornerSize,
                    onHoverTrigger: { hovered in
                        model.hoveredTrigger = hovered
                    }
                ) { picked in
                    model.selectTrigger(picked)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(model.triggersForCurrentCategory(), id: \.self) { t in
                            triggerTile(t)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    // MARK: - Full-Width Bottom Live Animation & Modifier Dock

    private var bottomStudioDock: some View {
        let previewTrigger = model.hoveredTrigger ?? model.trigger
        let isHovering = model.hoveredTrigger != nil && model.hoveredTrigger != model.trigger

        return HStack(spacing: 14) {
            // Left: Live 60fps Gesture How-To Animation Theater
            GestureAnimationPreviewView(
                trigger: previewTrigger,
                requiredModifiers: model.requiredModifiers,
                isHoveringCandidate: isHovering,
                isEmbeddedInDock: true
            )
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
                .frame(height: 84)

            // Right: Optional Modifier Keycaps + Conflict Guidance (zero layout shift above!)
            VStack(alignment: .leading, spacing: 7) {
                if showsModifierStrip {
                    HStack(spacing: 6) {
                        Text(L10n.tr("editor.modifiersLabel"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        HStack(spacing: 5) {
                            modifierKeycap(.control, symbol: "⌃")
                            modifierKeycap(.option, symbol: "⌥")
                            modifierKeycap(.shift, symbol: "⇧")
                            modifierKeycap(.command, symbol: "⌘")
                            if !model.requiredModifiers.isEmpty {
                                Button {
                                    model.requiredModifiers = []
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help(L10n.tr("shortcut.clear"))
                            }
                        }
                    }
                }

                if conflictInfo.severity != .none, let reasonKey = conflictInfo.reasonKey {
                    let isLockedUnoverridden = conflictInfo.severity == .locked && !model.overrideSystemConflict
                    let accentColor: Color = isLockedUnoverridden ? .red : .orange

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: isLockedUnoverridden ? "lock.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(accentColor)
                                .font(.caption2)
                                .padding(.top, 1.5)
                            Text(L10n.tr(reasonKey))
                                .font(.system(size: 10.5))
                                .foregroundStyle(accentColor)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }

                        HStack(spacing: 8) {
                            if showsModifierStrip && !model.requiredModifiers.contains(.option) {
                                Button(L10n.tr("editor.quickAddOption")) {
                                    model.requiredModifiers.insert(.option)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }

                            if conflictInfo.severity == .locked {
                                Toggle(L10n.tr("editor.overrideConflict"), isOn: $model.overrideSystemConflict)
                                    .toggleStyle(.checkbox)
                                    .controlSize(.mini)
                                    .font(.system(size: 10.5, weight: .medium))
                            }

                            Spacer(minLength: 0)

                            if conflictInfo.severity == .locked, let openSettings = onOpenTrackpadSettings {
                                Button(L10n.tr("common.openTrackpadSettings"), action: openSettings)
                                    .buttonStyle(.link)
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                } else if showsModifierStrip {
                    Text(L10n.tr("editor.modifiersHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
            .frame(width: 405, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(height: 114)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isHovering ? Color.accentColor.opacity(0.50) : Color.secondary.opacity(0.18),
                    lineWidth: 1
                )
        )
    }

    private func modifierKeycap(_ mod: KeyModifiers, symbol: String) -> some View {
        let active = model.requiredModifiers.contains(mod)
        return Button {
            model.toggleModifier(mod)
        } label: {
            Text(symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 22)
                .foregroundStyle(active ? .white : .primary)
                .background(
                    active ? Color.accentColor : Color(nsColor: .windowBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(active ? Color.accentColor : Color.secondary.opacity(0.28), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func devicePill(_ kind: DeviceKind, icon: String, title: String) -> some View {
        let selected = model.deviceKind == kind
        return Button {
            model.selectDevice(kind)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption.weight(.medium))
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .foregroundStyle(selected ? Color.accentColor : .secondary)
            .background(
                selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .windowBackgroundColor),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.65) : Color.secondary.opacity(0.18), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func triggerTile(_ t: GestureTrigger) -> some View {
        let isSelected = model.trigger == t
        let isHovered = model.hoveredTrigger == t
        let conflict = ConflictDetector.evaluate(
            trigger: t,
            requiredModifiers: model.requiredModifiers,
            preferences: systemPreferences
        )
        let isLocked = conflict.severity == .locked && !(isSelected && model.overrideSystemConflict)
        let isWarning = conflict.severity == .warning

        return Button {
            model.selectTrigger(t)
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.12))
                        .frame(width: 30, height: 30)
                    Image(systemName: L10n.symbolName(for: t))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isLocked ? .red.opacity(0.8) : (isSelected || isHovered ? Color.accentColor : .primary))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.shortLabel(for: t))
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isLocked ? .secondary : .primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(t.fingerCountBadge)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 2)

                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.red)
                } else if isWarning {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                } else if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected
                    ? Color.accentColor.opacity(0.12)
                    : (isHovered ? Color.accentColor.opacity(0.06) : Color(nsColor: .windowBackgroundColor)),
                in: RoundedRectangle(cornerRadius: 9)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(
                        isSelected
                            ? Color.accentColor
                            : (isHovered
                                ? Color.accentColor.opacity(0.55)
                                : (isLocked ? Color.red.opacity(0.25) : Color.secondary.opacity(0.16))),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                model.hoveredTrigger = t
            } else if model.hoveredTrigger == t {
                model.hoveredTrigger = nil
            }
        }
    }

    // MARK: - Right Panel: Visual Action Picker

    private var actionStudioPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L10n.tr("editor.stepAction"))
                    .font(.headline)
                Spacer()
            }

            // 2-row crisp Action Category pills
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(EditorActionCategory.allCases) { cat in
                    let isSelected = model.category == cat
                    Button {
                        model.category = cat
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: cat.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                            Text(L10n.tr("editor.acat.\(cat.rawValue)"))
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .padding(.vertical, 7)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .background(
                            isSelected ? Color.accentColor : Color(nsColor: .windowBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            actionDetailWorkspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var actionDetailWorkspace: some View {
        switch model.category {
        case .mouse:
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(MouseClickKind.allCases, id: \.self) { k in
                        actionOptionTile(
                            title: L10n.label(for: .mouseClick(k)),
                            symbol: L10n.symbolName(for: .mouseClick(k)),
                            isSelected: model.mouseKind == k
                        ) {
                            model.mouseKind = k
                        }
                    }
                }
                .padding(.vertical, 2)
            }

        case .window:
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(WindowAction.allCases, id: \.self) { w in
                        let isSelected = model.windowAction == w
                        Button {
                            model.windowAction = w
                        } label: {
                            HStack(spacing: 8) {
                                WindowLayoutIcon(action: w)
                                    .frame(width: 24, height: 17)
                                Text(L10n.label(for: .window(w)))
                                    .font(.caption.weight(isSelected ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .windowBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.16), lineWidth: isSelected ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

        case .browser:
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(BrowserAction.allCases, id: \.self) { b in
                        actionOptionTile(
                            title: L10n.label(for: .browser(b)),
                            symbol: L10n.symbolName(for: .browser(b)),
                            isSelected: model.browserAction == b
                        ) {
                            model.browserAction = b
                        }
                    }
                }
                .padding(.vertical, 2)
            }

        case .desktop:
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(DesktopAction.allCases, id: \.self) { d in
                        actionOptionTile(
                            title: L10n.label(for: .desktop(d)),
                            symbol: L10n.symbolName(for: .desktop(d)),
                            isSelected: model.desktopAction == d
                        ) {
                            model.desktopAction = d
                        }
                    }
                }
                .padding(.vertical, 2)
            }

        case .media:
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(MediaAction.allCases, id: \.self) { m in
                        actionOptionTile(
                            title: L10n.label(for: .media(m)),
                            symbol: L10n.symbolName(for: .media(m)),
                            isSelected: model.mediaAction == m
                        ) {
                            model.mediaAction = m
                        }
                    }
                }
                .padding(.vertical, 2)
            }

        case .shortcut:
            VStack(spacing: 14) {
                Spacer()
                Image(systemName: "keyboard")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.accentColor.opacity(0.85))
                Text(L10n.tr("editor.cat.shortcut"))
                    .font(.headline)
                ShortcutRecorderView(keyCode: $model.shortcutKeyCode, modifiers: $model.shortcutModifiers)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

        case .launchApp:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if let validID = Action.validatedBundleID(model.appBundleIDText),
                       let icon = AppLookup.icon(forBundleID: validID) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 20, height: 20)
                    }
                    TextField(L10n.tr("editor.appBundlePlaceholder"), text: $model.appBundleIDText)
                        .textFieldStyle(.roundedBorder)
                    Button(L10n.tr("common.chooseApp")) {
                        if let picked = AppLookup.pickApplicationBundleID() {
                            model.appBundleIDText = picked
                        }
                    }
                    .controlSize(.small)
                }

                let running = AppLookup.runningRegularApps()
                if !running.isEmpty {
                    Text(L10n.tr("editor.runningApps"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(running, id: \.bundleID) { item in
                                let isSelected = model.appBundleIDText == item.bundleID
                                Button {
                                    model.appBundleIDText = item.bundleID
                                } label: {
                                    HStack(spacing: 8) {
                                        if let icon = AppLookup.icon(forBundleID: item.bundleID) {
                                            Image(nsImage: icon)
                                                .resizable()
                                                .frame(width: 18, height: 18)
                                        }
                                        Text(item.name)
                                            .font(.caption.weight(isSelected ? .semibold : .medium))
                                            .lineLimit(1)
                                        Spacer(minLength: 2)
                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 7)
                                    .background(
                                        isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .windowBackgroundColor),
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.16), lineWidth: isSelected ? 1.5 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    Spacer()
                }
            }

        case .openURL:
            inputDetailCard(
                icon: "link",
                title: L10n.tr("editor.cat.openURL"),
                placeholder: L10n.tr("editor.urlPlaceholder"),
                text: $model.urlText,
                isValid: Action.validatedURL(from: model.urlText) != nil,
                counter: nil
            )

        case .runShortcut:
            inputDetailCard(
                icon: "bolt.fill",
                title: L10n.tr("editor.cat.runShortcut"),
                placeholder: L10n.tr("editor.shortcutNamePlaceholder"),
                text: $model.shortcutNameText,
                isValid: Action.validatedShortcutName(model.shortcutNameText) != nil,
                counter: nil
            )

        case .typeText:
            inputDetailCard(
                icon: "text.cursor",
                title: L10n.tr("editor.cat.typeText"),
                placeholder: L10n.tr("editor.typeTextPlaceholder"),
                text: $model.typeTextContent,
                isValid: Action.validatedTypeText(model.typeTextContent) != nil,
                counter: "\(model.typeTextContent.utf16.count)/256"
            )
        }
    }

    private func actionOptionTile(
        title: String,
        symbol: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 20)
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 2)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .windowBackgroundColor),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.16), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func inputDetailCard(
        icon: String,
        title: String,
        placeholder: String,
        text: Binding<String>,
        isValid: Bool,
        counter: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                Text(title)
                    .font(.headline)
                Spacer()
                if let counter {
                    Text(counter)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                validationPill(isValid)
            }

            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)

            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    private func validationPill(_ valid: Bool) -> some View {
        Text(L10n.tr(valid ? "editor.validBadge" : "editor.invalidBadge"))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(valid ? .green : .red)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background((valid ? Color.green : Color.red).opacity(0.12), in: Capsule())
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        HStack(spacing: 12) {
            if existingRule?.requiresManualConfirmation == true {
                Label(L10n.tr("confirm.warningEditor"), systemImage: "exclamationmark.shield.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
            Spacer()
            Button(L10n.tr("common.cancel")) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(L10n.tr("common.save")) {
                let trimmedScope = model.scopeBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                let modPrefix = model.requiredModifiers.isEmpty ? "" : "\(ShortcutFormatter.formatModifiers(model.requiredModifiers)) + "
                let autoName = String("\(modPrefix)\(L10n.label(for: model.trigger)) → \(L10n.label(for: model.builtAction))".prefix(120))
                let finalName = GestureRule.validatedName(model.name) ?? autoName

                // Preserve confirmation lock for imported external rules so editing/saving cannot bypass
                // the explicit anti-spoofing confirmation prompt in GestureListView.
                let preserveConfirmation = existingRule?.requiresManualConfirmation ?? false
                let effectivelyLocked = conflictInfo.severity == .locked && !model.overrideSystemConflict
                let wasPreviouslyLocked: Bool
                if let existing = existingRule {
                    let prevConflict = ConflictDetector.evaluate(
                        trigger: existing.trigger,
                        requiredModifiers: existing.requiredModifiers,
                        preferences: systemPreferences
                    )
                    wasPreviouslyLocked = prevConflict.severity == .locked && !existing.overrideSystemConflict
                } else {
                    wasPreviouslyLocked = false
                }
                let desiredEnabled = wasPreviouslyLocked ? true : (existingRule?.isEnabled ?? true)

                let rule = GestureRule(
                    id: existingRule?.id ?? UUID(),
                    name: finalName,
                    trigger: model.trigger,
                    action: model.builtAction,
                    appBundleID: trimmedScope.isEmpty ? nil : trimmedScope,
                    requiredModifiers: model.requiredModifiers,
                    overrideSystemConflict: model.overrideSystemConflict,
                    isEnabled: !preserveConfirmation && !effectivelyLocked && desiredEnabled,
                    requiresManualConfirmation: preserveConfirmation
                )
                onSave(rule)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!canSave)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}
