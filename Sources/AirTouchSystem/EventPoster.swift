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

    @discardableResult
    public static func postMouseClick(_ kind: MouseClickKind) -> Bool {
        guard PermissionManager.isAccessibilityGranted(),
              !SecurityContextGuard.isSecureInputActive() else {
            return false
        }
        let location = CGEvent(source: nil)?.location ?? .zero
        guard let source = CGEventSource(stateID: .hidSystemState) else { return false }

        func emit(down: CGEventType, up: CGEventType, button: CGMouseButton, clickState: Int64 = 1) -> Bool {
            guard let evDown = CGEvent(mouseEventSource: source, mouseType: down, mouseCursorPosition: location, mouseButton: button),
                  let evUp = CGEvent(mouseEventSource: source, mouseType: up, mouseCursorPosition: location, mouseButton: button) else {
                return false
            }
            evDown.setIntegerValueField(.mouseEventClickState, value: clickState)
            evUp.setIntegerValueField(.mouseEventClickState, value: clickState)
            evDown.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            evUp.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            evDown.post(tap: .cghidEventTap)
            evUp.post(tap: .cghidEventTap)
            return true
        }

        switch kind {
        case .middle:
            return emit(down: .otherMouseDown, up: .otherMouseUp, button: .center)
        case .right:
            return emit(down: .rightMouseDown, up: .rightMouseUp, button: .right)
        case .left:
            return emit(down: .leftMouseDown, up: .leftMouseUp, button: .left)
        case .doubleLeft:
            let first = emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 1)
            let second = emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 2)
            return first && second
        }
    }

    @discardableResult
    public static func postKeyboardShortcut(keyCode: UInt16, modifiers: KeyModifiers) -> Bool {
        guard keyCode <= 0x7F,
              modifiers.isValid,
              PermissionManager.isAccessibilityGranted(),
              !SecurityContextGuard.isSecureInputActive() else {
            return false
        }
        guard let source = CGEventSource(stateID: .hidSystemState) else { return false }
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false) else {
            return false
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
        return true
    }

    @discardableResult
    public static func postBrowserAction(_ action: BrowserAction) -> Bool {
        // Standard macOS virtual key codes (US ANSI layout):
        // T=17, W=13, Tab=48, [=33, ]=30
        switch action {
        case .newTab:
            return postKeyboardShortcut(keyCode: 17, modifiers: [.command])
        case .closeTab:
            return postKeyboardShortcut(keyCode: 13, modifiers: [.command])
        case .reopenClosedTab:
            return postKeyboardShortcut(keyCode: 17, modifiers: [.command, .shift])
        case .nextTab:
            return postKeyboardShortcut(keyCode: 48, modifiers: [.control])
        case .previousTab:
            return postKeyboardShortcut(keyCode: 48, modifiers: [.control, .shift])
        case .back:
            return postKeyboardShortcut(keyCode: 33, modifiers: [.command])
        case .forward:
            return postKeyboardShortcut(keyCode: 30, modifiers: [.command])
        }
    }

    /// Posts media/brightness keys using standard NX_SYSDEFINED subtype 8 events.
    @MainActor
    @discardableResult
    public static func postMediaAction(_ action: MediaAction) -> Bool {
        guard PermissionManager.isAccessibilityGranted(),
              !SecurityContextGuard.isSecureInputActive() else {
            return false
        }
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

        func send(keyDown: Bool) -> Bool {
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
            guard let cg = event?.cgEvent else { return false }
            cg.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            cg.post(tap: .cghidEventTap)
            return true
        }

        let downOK = send(keyDown: true)
        let upOK = send(keyDown: false)
        return downOK && upOK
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
            return postKeyboardShortcut(keyCode: 12, modifiers: [.control, .command])

        case .hideFrontApp:
            guard let app = NSWorkspace.shared.frontmostApplication,
                  SecurityContextGuard.canManipulateApplication(
                      bundleID: app.bundleIdentifier,
                      pid: app.processIdentifier
                  ) else {
                return false
            }
            return app.hide()

        case .quitFrontApp:
            guard let app = NSWorkspace.shared.frontmostApplication,
                  SecurityContextGuard.canTerminateApplication(
                      bundleID: app.bundleIdentifier,
                      pid: app.processIdentifier
                  ) else {
                return false
            }
            return app.terminate()
        }
    }
}
