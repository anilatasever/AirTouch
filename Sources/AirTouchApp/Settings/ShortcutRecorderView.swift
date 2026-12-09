import AirTouchCore
import AppKit
import Combine
import SwiftUI

@MainActor
private final class ShortcutRecorderModel: ObservableObject {
    @Published var isRecording = false
    // `nonisolated(unsafe)` only so the nonisolated `deinit` can tear these down.
    // They are otherwise read and written exclusively on the MainActor (start/stop).
    nonisolated(unsafe) private var monitor: Any?
    nonisolated(unsafe) private var resignObserver: NSObjectProtocol?

    private static let standaloneModifierKeyCodes: Set<UInt16> = [
        54, 55, 56, 57, 58, 59, 60, 61, 62, 63
    ]
    private static let allowedUnmodifiedSpecialKeys: Set<UInt16> = [
        36, 48, 49, 51, 53,
        96, 97, 98, 99, 100, 101, 103, 109, 111, 118, 120, 122,
        123, 124, 125, 126
    ]

    func start(onCapture: @escaping @MainActor (UInt16, KeyModifiers) -> Void) {
        stop()
        isRecording = true
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let code = event.keyCode
            if Self.standaloneModifierKeyCodes.contains(code) {
                return nil
            }
            if code == 53 && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                self.stop()
                return nil
            }
            var mods: KeyModifiers = []
            if event.modifierFlags.contains(.command) { mods.insert(.command) }
            if event.modifierFlags.contains(.option)  { mods.insert(.option) }
            if event.modifierFlags.contains(.control) { mods.insert(.control) }
            if event.modifierFlags.contains(.shift)   { mods.insert(.shift) }

            // Require at least one modifier for regular character keys so plain typing isn't accidentally captured
            guard !mods.isEmpty || Self.allowedUnmodifiedSpecialKeys.contains(code) else {
                return nil
            }
            guard code <= 0x7F else {
                return nil
            }

            onCapture(code, mods)
            self.stop()
            return nil
        }
    }

    func stop() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
        }
        monitor = nil
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        resignObserver = nil
        isRecording = false
    }

    deinit {
        if let m = monitor {
            NSEvent.removeMonitor(m)
        }
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }
}

/// Local-only shortcut recorder: monitors keyDown ONLY while the user clicks Record inside
/// this focused settings sheet (zero global keyboard event tap).
struct ShortcutRecorderView: View {
    static let emptyKeyCodeSentinel: UInt16 = 0xFFFF

    @Binding var keyCode: UInt16
    @Binding var modifiers: KeyModifiers
    @StateObject private var recorder = ShortcutRecorderModel()

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if recorder.isRecording {
                    recorder.stop()
                } else {
                    recorder.start { code, mods in
                        keyCode = code
                        modifiers = mods
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if recorder.isRecording {
                        Image(systemName: "record.circle.fill")
                            .foregroundStyle(Color.accentColor)
                            .font(.caption)
                        Text(L10n.tr("shortcut.recording"))
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    } else if keyCode > 0x7F {
                        Image(systemName: "keyboard")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(L10n.tr("shortcut.record"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(displayText)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .tracking(1.2)
                            .foregroundStyle(.primary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(minWidth: 168)
                .background(
                    recorder.isRecording
                        ? Color.accentColor.opacity(0.14)
                        : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 8)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(
                            recorder.isRecording ? Color.accentColor : Color.secondary.opacity(0.28),
                            lineWidth: recorder.isRecording ? 1.5 : 1
                        )
                )
            }
            .buttonStyle(.plain)

            if keyCode <= 0x7F {
                Button {
                    recorder.stop()
                    keyCode = Self.emptyKeyCodeSentinel
                    modifiers = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .help(L10n.tr("shortcut.clear"))
            }
        }
        .onDisappear {
            recorder.stop()
        }
    }

    private var displayText: String {
        if keyCode > 0x7F {
            return L10n.tr("shortcut.record")
        }
        return ShortcutFormatter.format(keyCode: keyCode, modifiers: modifiers)
    }
}
