import AirTouchCore
import AppKit
import Combine
import SwiftUI

@MainActor
private final class ShortcutRecorderModel: ObservableObject {
    @Published var isRecording = false
    private var monitor: Any?

    func start(onCapture: @escaping @MainActor (UInt16, KeyModifiers) -> Void) {
        stop()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                self.stop()
                return nil
            }
            var mods: KeyModifiers = []
            if event.modifierFlags.contains(.command) { mods.insert(.command) }
            if event.modifierFlags.contains(.option)  { mods.insert(.option) }
            if event.modifierFlags.contains(.control) { mods.insert(.control) }
            if event.modifierFlags.contains(.shift)   { mods.insert(.shift) }
            onCapture(event.keyCode, mods)
            self.stop()
            return nil
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        isRecording = false
    }
}

/// Local-only shortcut recorder: monitors keyDown ONLY while the user clicks Record inside
/// this focused settings sheet (zero global keyboard event tap).
struct ShortcutRecorderView: View {
    @Binding var keyCode: UInt16
    @Binding var modifiers: KeyModifiers
    @StateObject private var recorder = ShortcutRecorderModel()

    var body: some View {
        HStack(spacing: 10) {
            Button(recorder.isRecording ? L10n.tr("shortcut.recording") : displayText) {
                if recorder.isRecording {
                    recorder.stop()
                } else {
                    recorder.start { code, mods in
                        keyCode = code
                        modifiers = mods
                    }
                }
            }
            .buttonStyle(.bordered)
            .frame(minWidth: 160)

            Button(L10n.tr("shortcut.clear")) {
                recorder.stop()
                keyCode = 0
                modifiers = []
            }
            .buttonStyle(.borderless)
        }
        .onDisappear {
            recorder.stop()
        }
    }

    private var displayText: String {
        if modifiers.isEmpty && keyCode == 0 {
            return L10n.tr("shortcut.record")
        }
        return ShortcutFormatter.format(keyCode: keyCode, modifiers: modifiers)
    }
}
