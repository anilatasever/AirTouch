import AirTouchCore
import AppKit
import SwiftUI

struct WindowSettingsView: View {
    var appState: AppState

    private let halvesAndQuarters: [WindowAction] = [
        .leftHalf, .rightHalf, .topHalf, .bottomHalf,
        .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter
    ]

    private let thirdsAndSixths: [WindowAction] = [
        .leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds,
        .centerHalf, .centerTwoThirds,
        .topLeftSixth, .topCenterSixth, .topRightSixth,
        .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth
    ]

    private let sizingAndDisplays: [WindowAction] = [
        .maximize, .almostMaximize, .maximizeHeight, .maximizeWidth,
        .center, .makeLarger, .makeSmaller,
        .nextDisplay, .previousDisplay,
        .minimize, .toggleFullScreen, .undo
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection
                behaviorCard
                quickLayoutTestCard
                globalHotkeysCard
            }
            .padding(22)
        }
    }

    private var headerSection: some View {
        HStack(spacing: 12) {
            Image(systemName: "macwindow.on.rectangle")
                .font(.title2.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 38, height: 38)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.tr("window.title"))
                    .font(.title3.bold())
                Text(L10n.tr("window.info"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var behaviorCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(L10n.tr("window.gap"))
                        .font(.callout.weight(.medium))
                    Spacer()
                    Slider(
                        value: Binding(
                            get: { appState.config.sensitivity.windowGap },
                            set: { newVal in
                                var cfg = appState.config
                                cfg.sensitivity.windowGap = newVal.rounded()
                                appState.saveConfig(cfg)
                            }
                        ),
                        in: 0...32,
                        step: 2
                    )
                    .frame(maxWidth: 240)
                    Text("\(Int(appState.config.sensitivity.windowGap)) px")
                        .font(.caption.monospacedDigit())
                        .frame(width: 48, alignment: .trailing)
                }

                Divider()

                Toggle(isOn: Binding(
                    get: { appState.config.dragToSnapEnabled },
                    set: { v in
                        var cfg = appState.config
                        cfg.dragToSnapEnabled = v
                        appState.saveConfig(cfg)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("window.dragToSnap"))
                            .font(.callout.weight(.medium))
                        Text(L10n.tr("window.dragToSnapHint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Toggle(L10n.tr("window.repeatCycling"), isOn: Binding(
                    get: { appState.config.repeatedSnapCyclingEnabled },
                    set: { v in
                        var cfg = appState.config
                        cfg.repeatedSnapCyclingEnabled = v
                        appState.saveConfig(cfg)
                    }
                ))
                .toggleStyle(.switch)

                HStack {
                    Spacer()
                    Button(L10n.tr("window.clearUndo")) {
                        appState.executor.windowManager.clearUndoHistory()
                    }
                    .controlSize(.small)
                }
            }
            .padding(8)
        } label: {
            Label(L10n.tr("window.behavior"), systemImage: "slider.horizontal.3")
                .font(.headline)
        }
    }

    private var quickLayoutTestCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    if let ext = appState.lastExternalApp {
                        if let bid = ext.bundleID, let icon = AppLookup.icon(forBundleID: bid) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 16, height: 16)
                        }
                        let name = ext.localizedName ?? ext.bundleID ?? "Window"
                        Text(L10n.format("window.quickTestTarget", name))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.orange)
                        Text(L10n.tr("window.quickTestNoTarget"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                layoutGroup(L10n.tr("window.group.halves"), actions: halvesAndQuarters)
                Divider()
                layoutGroup(L10n.tr("window.group.thirds"), actions: thirdsAndSixths)
                Divider()
                layoutGroup(L10n.tr("window.group.sizing"), actions: sizingAndDisplays)
            }
            .padding(8)
        } label: {
            Label(L10n.tr("window.quickTest"), systemImage: "square.grid.2x2")
                .font(.headline)
        }
    }

    private func layoutGroup(_ title: String, actions: [WindowAction]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 8)], spacing: 8) {
                ForEach(actions, id: \.self) { action in
                    Button {
                        appState.testAction(.window(action))
                    } label: {
                        HStack(spacing: 7) {
                            WindowLayoutIcon(action: action)
                                .frame(width: 24, height: 17)
                            Text(L10n.label(for: .window(action)))
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(appState.lastExternalApp == nil)
                }
            }
        }
    }

    private var globalHotkeysCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Toggle(isOn: Binding(
                        get: { appState.config.windowHotkeysEnabled },
                        set: { v in
                            var cfg = appState.config
                            cfg.windowHotkeysEnabled = v
                            appState.saveConfig(cfg)
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("window.hotkeysEnable"))
                                .font(.callout.weight(.medium))
                            Text(L10n.tr("window.hotkeysHint"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Spacer()

                    Button(L10n.tr("window.hotkeysReset")) {
                        var cfg = appState.config
                        cfg.windowHotkeys = WindowHotkeyBinding.defaultBindings()
                        appState.saveConfig(cfg)
                    }
                    .controlSize(.small)
                }

                if appState.config.windowHotkeysEnabled {
                    Divider()
                    VStack(spacing: 6) {
                        ForEach(Array(appState.config.windowHotkeys.enumerated()), id: \.element.id) { index, binding in
                            HStack(spacing: 10) {
                                Toggle("", isOn: Binding(
                                    get: { binding.isEnabled },
                                    set: { newVal in
                                        var cfg = appState.config
                                        if index < cfg.windowHotkeys.count {
                                            cfg.windowHotkeys[index].isEnabled = newVal
                                            appState.saveConfig(cfg)
                                        }
                                    }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)

                                WindowLayoutIcon(action: binding.action)
                                    .frame(width: 22, height: 15)

                                Text(L10n.label(for: .window(binding.action)))
                                    .font(.callout)
                                    .frame(width: 170, alignment: .leading)

                                Spacer()

                                ShortcutRecorderView(
                                    keyCode: Binding(
                                        get: { binding.keyCode },
                                        set: { newCode in
                                            guard newCode <= 0x7F else { return }
                                            var cfg = appState.config
                                            if index < cfg.windowHotkeys.count {
                                                cfg.windowHotkeys[index].keyCode = newCode
                                                appState.saveConfig(cfg)
                                            }
                                        }
                                    ),
                                    modifiers: Binding(
                                        get: { binding.modifiers },
                                        set: { newMods in
                                            guard !newMods.isEmpty else { return }
                                            var cfg = appState.config
                                            if index < cfg.windowHotkeys.count {
                                                cfg.windowHotkeys[index].modifiers = newMods
                                                appState.saveConfig(cfg)
                                            }
                                        }
                                    )
                                )
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .padding(8)
        } label: {
            Label(L10n.tr("window.hotkeysTitle"), systemImage: "command.square")
                .font(.headline)
        }
    }
}

/// Crisp miniature macOS screen wireframe showing the target snap region for any WindowAction.
struct WindowLayoutIcon: View {
    let action: WindowAction

    var body: some View {
        Canvas { ctx, size in
            let outer = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
            let outerPath = Path(roundedRect: outer, cornerRadius: 3)
            ctx.stroke(outerPath, with: .color(.secondary.opacity(0.65)), lineWidth: 1.1)

            if let norm = normalizedHighlightRect {
                let inner = outer.insetBy(dx: 2, dy: 2)
                let rect = CGRect(
                    x: inner.minX + norm.minX * inner.width,
                    y: inner.minY + norm.minY * inner.height,
                    width: norm.width * inner.width,
                    height: norm.height * inner.height
                )
                let fillPath = Path(roundedRect: rect, cornerRadius: 1.5)
                ctx.fill(fillPath, with: .color(.accentColor.opacity(0.85)))
            } else {
                // Non-rect special indicator dot
                let dot = Path(ellipseIn: CGRect(x: size.width / 2 - 2.5, y: size.height / 2 - 2.5, width: 5, height: 5))
                ctx.fill(dot, with: .color(.accentColor))
            }
        }
    }

    private var normalizedHighlightRect: CGRect? {
        switch action {
        case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeftQuarter: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRightQuarter: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeftQuarter: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRightQuarter: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return CGRect(x: 0, y: 0, width: 0.34, height: 1)
        case .centerThird: return CGRect(x: 0.33, y: 0, width: 0.34, height: 1)
        case .rightThird: return CGRect(x: 0.66, y: 0, width: 0.34, height: 1)
        case .leftTwoThirds: return CGRect(x: 0, y: 0, width: 0.67, height: 1)
        case .rightTwoThirds: return CGRect(x: 0.33, y: 0, width: 0.67, height: 1)
        case .centerHalf: return CGRect(x: 0.25, y: 0, width: 0.5, height: 1)
        case .centerTwoThirds: return CGRect(x: 0.17, y: 0, width: 0.66, height: 1)
        case .topLeftSixth: return CGRect(x: 0, y: 0, width: 0.34, height: 0.5)
        case .topCenterSixth: return CGRect(x: 0.33, y: 0, width: 0.34, height: 0.5)
        case .topRightSixth: return CGRect(x: 0.66, y: 0, width: 0.34, height: 0.5)
        case .bottomLeftSixth: return CGRect(x: 0, y: 0.5, width: 0.34, height: 0.5)
        case .bottomCenterSixth: return CGRect(x: 0.33, y: 0.5, width: 0.34, height: 0.5)
        case .bottomRightSixth: return CGRect(x: 0.66, y: 0.5, width: 0.34, height: 0.5)
        case .maximize, .toggleFullScreen: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .almostMaximize: return CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
        case .maximizeHeight: return CGRect(x: 0.28, y: 0, width: 0.44, height: 1)
        case .maximizeWidth: return CGRect(x: 0, y: 0.28, width: 1, height: 0.44)
        case .center: return CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
        case .makeLarger: return CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        case .makeSmaller: return CGRect(x: 0.28, y: 0.28, width: 0.44, height: 0.44)
        case .nextDisplay, .previousDisplay, .minimize, .close, .undo: return nil
        }
    }
}
