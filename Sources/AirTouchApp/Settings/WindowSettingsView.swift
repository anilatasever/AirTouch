import AirTouchCore
import SwiftUI

struct WindowSettingsView: View {
    var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(L10n.tr("window.title"))
                    .font(.title3.bold())

                Text(L10n.tr("window.info"))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(L10n.tr("window.gap"))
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
                            Text("\(Int(appState.config.sensitivity.windowGap)) px")
                                .font(.caption.monospaced())
                                .frame(width: 48, alignment: .trailing)
                        }

                        Button(L10n.tr("window.clearUndo")) {
                            appState.executor.windowManager.clearUndoHistory()
                        }
                    }
                    .padding(6)
                }

                GroupBox("Quick Layout Test (Current Window)") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135))], spacing: 8) {
                        ForEach([
                            WindowAction.leftHalf, .rightHalf, .topHalf, .bottomHalf,
                            .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter,
                            .leftThird, .centerThird, .rightThird,
                            .maximize, .almostMaximize, .center, .nextDisplay, .undo
                        ], id: \.self) { action in
                            Button(L10n.label(for: .window(action))) {
                                _ = appState.executor.execute(
                                    .window(action),
                                    windowGap: appState.config.sensitivity.windowGap
                                )
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(6)
                }
            }
            .padding(20)
        }
    }
}
