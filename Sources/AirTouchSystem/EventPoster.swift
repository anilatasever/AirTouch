import AirTouchCore
import AppKit
import CMultitouchBridge
import CoreGraphics
import Foundation

public enum EventPoster {
    /// Per-launch cryptographically random non-zero nonce stamped on every event posted by AirTouch
    /// so external processes cannot guess or spoof our synthetic event bypass tag.
    public static let syntheticEventTag: Int64 = {
        var rng = SystemRandomNumberGenerator()
        return Int64.random(in: 1...Int64.max, using: &rng)
    }()

    public static func postMouseClick(_ kind: MouseClickKind) {
        let location = CGEvent(source: nil)?.location ?? .zero
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }

        func emit(down: CGEventType, up: CGEventType, button: CGMouseButton, clickState: Int64 = 1) {
            guard let evDown = CGEvent(mouseEventSource: source, mouseType: down, mouseCursorPosition: location, mouseButton: button),
                  let evUp = CGEvent(mouseEventSource: source, mouseType: up, mouseCursorPosition: location, mouseButton: button) else {
                return
            }
            evDown.setIntegerValueField(.mouseEventClickState, value: clickState)
            evUp.setIntegerValueField(.mouseEventClickState, value: clickState)
            evDown.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            evUp.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            evDown.post(tap: .cghidEventTap)
            evUp.post(tap: .cghidEventTap)
        }

        switch kind {
        case .middle:
            emit(down: .otherMouseDown, up: .otherMouseUp, button: .center)
        case .right:
            emit(down: .rightMouseDown, up: .rightMouseUp, button: .right)
        case .left:
            emit(down: .leftMouseDown, up: .leftMouseUp, button: .left)
        case .doubleLeft:
            emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 1)
            emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 2)
        }
    }

    public static func postKeyboardShortcut(keyCode: UInt16, modifiers: KeyModifiers) {
        guard keyCode <= 0x7F, modifiers.isValid else { return }
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false) else {
            return
        }

        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.option)  { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.shift)   { flags.insert(.maskShift) }

        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)

        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    public static func postBrowserAction(_ action: BrowserAction) {
        // Standard macOS virtual key codes (US ANSI layout):
        // T=17, W=13, Tab=48, [=33, ]=30
        switch action {
        case .newTab:
            postKeyboardShortcut(keyCode: 17, modifiers: [.command])
        case .closeTab:
            postKeyboardShortcut(keyCode: 13, modifiers: [.command])
        case .reopenClosedTab:
            postKeyboardShortcut(keyCode: 17, modifiers: [.command, .shift])
        case .nextTab:
            postKeyboardShortcut(keyCode: 48, modifiers: [.control])
        case .previousTab:
            postKeyboardShortcut(keyCode: 48, modifiers: [.control, .shift])
        case .back:
            postKeyboardShortcut(keyCode: 33, modifiers: [.command])
        case .forward:
            postKeyboardShortcut(keyCode: 30, modifiers: [.command])
        }
    }

    /// Posts media/brightness keys using standard NX_SYSDEFINED subtype 8 events.
    @MainActor
    public static func postMediaAction(_ action: MediaAction) {
        let nxKeyType: Int
        switch action {
        case .volumeUp:       nxKeyType = 0  // NX_KEYTYPE_SOUND_UP
        case .volumeDown:     nxKeyType = 1  // NX_KEYTYPE_SOUND_DOWN
        case .brightnessUp:   nxKeyType = 2  // NX_KEYTYPE_BRIGHTNESS_UP
        case .brightnessDown: nxKeyType = 3  // NX_KEYTYPE_BRIGHTNESS_DOWN
        case .mute:           nxKeyType = 7  // NX_KEYTYPE_MUTE
        case .playPause:      nxKeyType = 16 // NX_KEYTYPE_PLAY
        case .nextTrack:      nxKeyType = 17 // NX_KEYTYPE_NEXT
        case .previousTrack:  nxKeyType = 18 // NX_KEYTYPE_PREVIOUS
        }

        func send(keyDown: Bool) {
            let flags = keyDown ? 0xa00 : 0xb00
            let data1 = (nxKeyType << 16) | flags
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )
            if let cg = event?.cgEvent {
                cg.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
                cg.post(tap: .cghidEventTap)
            }
        }

        send(keyDown: true)
        send(keyDown: false)
    }

    public static var isCoreDockAvailable: Bool {
        at_coredock_is_available()
    }

    @MainActor
    public static func postDesktopAction(_ action: DesktopAction) -> Bool {
        switch action {
        case .missionControl:
            if at_coredock_send_notification("com.apple.expose.awake") {
                return true
            }
            // Safe public fallback when optional private symbol is unavailable
            let mcURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            if FileManager.default.fileExists(atPath: mcURL.path) {
                NSWorkspace.shared.openApplication(at: mcURL, configuration: NSWorkspace.OpenConfiguration())
                return true
            }
            return false

        case .appExpose:
            return at_coredock_send_notification("com.apple.expose.front.awake")

        case .showDesktop:
            return at_coredock_send_notification("com.apple.showdesktop.awake")

        case .lockScreen:
            // Standard macOS shortcut: Ctrl+Cmd+Q (kVK_ANSI_Q = 12)
            postKeyboardShortcut(keyCode: 12, modifiers: [.control, .command])
            return true

        case .hideFrontApp:
            return NSWorkspace.shared.frontmostApplication?.hide() ?? false

        case .quitFrontApp:
            return NSWorkspace.shared.frontmostApplication?.terminate() ?? false
        }
    }
}
