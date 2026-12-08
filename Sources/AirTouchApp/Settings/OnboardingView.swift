import AirTouchCore
import AirTouchSystem
import AppKit
import SwiftUI

struct OnboardingView: View {
    var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroHeader
                accessibilityCard
                systemConflictMatrixCard
                privacyCard
            }
            .padding(24)
        }
    }

    private var heroHeader: some View {
        HStack(spacing: 16) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.tr("onboarding.title"))
                    .font(.title2.bold())
                Text(L10n.tr("onboarding.subtitle"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var accessibilityCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: appState.accessibilityGranted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(appState.accessibilityGranted ? .green : .orange)
                        .font(.title)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("onboarding.accessibility.title"))
                            .font(.headline)
                        Text(appState.accessibilityGranted
                             ? L10n.tr("onboarding.accessibility.granted")
                             : L10n.tr("onboarding.accessibility.missing"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(appState.accessibilityGranted ? .green : .orange)
                    }
                    Spacer()
                }

                Text(L10n.tr("onboarding.accessibility.body"))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if !appState.accessibilityGranted {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.orange)
                            .font(.callout)
                        Text(L10n.tr("onboarding.accessibility.regrantHint"))
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                }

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
            .padding(8)
        }
    }

    private var systemConflictMatrixCard: some View {
        let p = appState.systemPreferences
        let rows: [(String, Bool)] = [
            (L10n.tr("onboarding.sys.threeFingerDrag"), p.threeFingerDrag),
            (L10n.tr("onboarding.sys.fourFingerHoriz"), p.fourFingerHorizSwipe),
            (L10n.tr("onboarding.sys.fourFingerVert"), p.fourFingerVertSwipe),
            (L10n.tr("onboarding.sys.twoFingerPinch"), p.twoFingerPinch),
            (L10n.tr("onboarding.sys.twoFingerRotate"), p.trackpadRotate),
            (L10n.tr("onboarding.sys.fourFingerPinch"), p.fourFingerPinch),
            (L10n.tr("onboarding.sys.fiveFingerPinch"), p.fiveFingerPinch),
            (L10n.tr("onboarding.sys.mmHorizSwipe"), p.magicMouseHorizSwipe)
        ]

        return GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(rows, id: \.0) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.1 ? "lock.fill" : "checkmark.circle.fill")
                                .foregroundStyle(item.1 ? .orange : .green)
                                .font(.caption)
                            Text(item.0)
                                .font(.caption)
                                .lineLimit(1)
                            Spacer()
                            Text(L10n.tr(item.1 ? "onboarding.conflicts.usedByMacOS" : "onboarding.conflicts.free"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(item.1 ? .orange : .green)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    }
                }

                HStack {
                    Spacer()
                    Button(L10n.tr("common.openTrackpadSettings")) {
                        appState.openTrackpadSystemSettings()
                    }
                    .controlSize(.small)
                }
            }
            .padding(8)
        } label: {
            Label(L10n.tr("onboarding.conflicts.title"), systemImage: "rectangle.and.hand.point.up.left")
                .font(.headline)
        }
    }

    private var privacyCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(L10n.tr("onboarding.privacy.title"), systemImage: "lock.shield.fill")
                    .font(.headline)
                Text(L10n.tr("onboarding.privacy.body"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
