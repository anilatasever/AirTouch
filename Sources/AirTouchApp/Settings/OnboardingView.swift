import AirTouchSystem
import SwiftUI

struct OnboardingView: View {
    var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.tr("onboarding.title"))
                        .font(.title2.bold())
                    Text(L10n.tr("onboarding.subtitle"))
                        .foregroundStyle(.secondary)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: appState.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(appState.accessibilityGranted ? .green : .orange)
                                .font(.title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.tr("onboarding.accessibility.title"))
                                    .font(.headline)
                                Text(appState.accessibilityGranted
                                     ? L10n.tr("onboarding.accessibility.granted")
                                     : L10n.tr("onboarding.accessibility.missing"))
                                    .font(.subheadline)
                                    .foregroundStyle(appState.accessibilityGranted ? .green : .orange)
                            }
                            Spacer()
                        }

                        Text(L10n.tr("onboarding.accessibility.body"))
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            Button(L10n.tr("onboarding.button.prompt")) {
                                PermissionManager.requestAccessibilityPrompt()
                                appState.reloadAll()
                            }
                            .buttonStyle(.borderedProminent)

                            Button(L10n.tr("onboarding.button.openSettings")) {
                                PermissionManager.openAccessibilitySettings()
                            }
                            .buttonStyle(.bordered)

                            Button(L10n.tr("onboarding.button.recheck")) {
                                appState.reloadAll()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(6)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(L10n.tr("onboarding.privacy.title"), systemImage: "lock.shield.fill")
                            .font(.headline)
                        Text(L10n.tr("onboarding.privacy.body"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(24)
        }
    }
}
