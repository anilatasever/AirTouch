import SwiftUI

struct SettingsRootView: View {
    @Bindable var appState: AppState

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $appState.selectedTab) { tab in
                Label(title(for: tab), systemImage: icon(for: tab))
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            Group {
                switch appState.selectedTab {
                case .gestures:
                    GestureListView(appState: appState)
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
        .onChange(of: appState.selectedTab) { _, newTab in
            appState.setVisualizerActive(newTab == .visualizer)
        }
        .onAppear {
            appState.setVisualizerActive(appState.selectedTab == .visualizer)
        }
        .onDisappear {
            appState.setVisualizerActive(false)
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

    private func title(for tab: SettingsTab) -> String {
        switch tab {
        case .gestures: return L10n.tr("tab.gestures")
        case .windows: return L10n.tr("tab.windows")
        case .visualizer: return L10n.tr("tab.visualizer")
        case .general: return L10n.tr("tab.general")
        case .permissions: return L10n.tr("tab.permissions")
        }
    }

    private func icon(for tab: SettingsTab) -> String {
        switch tab {
        case .gestures: return "hand.tap"
        case .windows: return "rectangle.split.2x1"
        case .visualizer: return "dot.radiowaves.left.and.right"
        case .general: return "gearshape.2"
        case .permissions: return "checkmark.shield"
        }
    }
}
