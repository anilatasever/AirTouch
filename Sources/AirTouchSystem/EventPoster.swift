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

        func emit(
            down: CGEventType,
            up: CGEventType,
            button: CGMouseButton,
            clickState: Int64 = 1,
            flags: CGEventFlags = [],
            buttonNumber: Int64? = nil
        ) -> Bool {
            guard let evDown = CGEvent(mouseEventSource: source, mouseType: down, mouseCursorPosition: location, mouseButton: button),
                  let evUp = CGEvent(mouseEventSource: source, mouseType: up, mouseCursorPosition: location, mouseButton: button) else {
                return false
            }
            evDown.setIntegerValueField(.mouseEventClickState, value: clickState)
            evUp.setIntegerValueField(.mouseEventClickState, value: clickState)
            if let buttonNumber {
                evDown.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
                evUp.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
            }
            if !flags.isEmpty {
                evDown.flags = flags
                evUp.flags = flags
            }
            evDown.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            evUp.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            evDown.post(tap: .cghidEventTap)
            evUp.post(tap: .cghidEventTap)
            return true
        }

        switch kind {
        case .middle:
            return emit(down: .otherMouseDown, up: .otherMouseUp, button: .center, buttonNumber: 2)
        case .right:
            return emit(down: .rightMouseDown, up: .rightMouseUp, button: .right)
        case .left:
            return emit(down: .leftMouseDown, up: .leftMouseUp, button: .left)
        case .doubleLeft:
            let first = emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 1)
            let second = emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 2)
            return first && second
        case .tripleLeft:
            let c1 = emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 1)
            let c2 = emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 2)
            let c3 = emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, clickState: 3)
            return c1 && c2 && c3
        case .commandLeft:
            return emit(down: .leftMouseDown, up: .leftMouseUp, button: .left, flags: .maskCommand)
        case .backButton:
            let btn = CGMouseButton(rawValue: 3) ?? .center
            return emit(down: .otherMouseDown, up: .otherMouseUp, button: btn, buttonNumber: 3)
        case .forwardButton:
            let btn = CGMouseButton(rawValue: 4) ?? .center
            return emit(down: .otherMouseDown, up: .otherMouseUp, button: btn, buttonNumber: 4)
        }
    }

    /// Synthesizes individual middle mouse down/drag/up events for `fn` + Left Click Middle-Click Drag.
    @discardableResult
    public static func postMiddleMousePhase(_ type: CGEventType, at location: CGPoint) -> Bool {
        guard PermissionManager.isAccessibilityGranted(),
              !SecurityContextGuard.isSecureInputActive(),
              let source = CGEventSource(stateID: .hidSystemState),
              let ev = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: .center) else {
            return false
        }
        ev.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        ev.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        ev.post(tap: .cghidEventTap)
        return true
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

    /// Types validated Unicode text directly via CGEvent without touching the system clipboard.
    @discardableResult
    public static func postTypeText(_ raw: String) -> Bool {
        guard let safe = Action.validatedTypeText(raw),
              PermissionManager.isAccessibilityGranted(),
              !SecurityContextGuard.isSecureInputActive(),
              let source = CGEventSource(stateID: .hidSystemState) else {
            return false
        }
        let units = Array(safe.utf16)
        let chunkSize = 16
        var offset = 0
        while offset < units.count {
            let end = min(offset + chunkSize, units.count)
            var slice = Array(units[offset..<end])
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                return false
            }
            down.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
            up.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
            down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            offset = end
        }
        return true
    }

    @discardableResult
    public static func postBrowserAction(_ action: BrowserAction) -> Bool {
        // Standard macOS virtual key codes (US ANSI layout):
        // F=3, W=13, R=15, T=17, ==24, -=27, 0=29, ]=30, [=33, L=37, N=45, Tab=48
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
        case .reload:
            return postKeyboardShortcut(keyCode: 15, modifiers: [.command])
        case .focusAddressBar:
            return postKeyboardShortcut(keyCode: 37, modifiers: [.command])
        case .newWindow:
            return postKeyboardShortcut(keyCode: 45, modifiers: [.command])
        case .newPrivateWindow:
            return postKeyboardShortcut(keyCode: 45, modifiers: [.command, .shift])
        case .zoomIn:
            return postKeyboardShortcut(keyCode: 24, modifiers: [.command])
        case .zoomOut:
            return postKeyboardShortcut(keyCode: 27, modifiers: [.command])
        case .zoomReset:
            return postKeyboardShortcut(keyCode: 29, modifiers: [.command])
        case .findInPage:
            return postKeyboardShortcut(keyCode: 3, modifiers: [.command])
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
        case .volumeUp:               nxKeyType = 0  // NX_KEYTYPE_SOUND_UP
        case .volumeDown:             nxKeyType = 1  // NX_KEYTYPE_SOUND_DOWN
        case .brightnessUp:           nxKeyType = 2  // NX_KEYTYPE_BRIGHTNESS_UP
        case .brightnessDown:         nxKeyType = 3  // NX_KEYTYPE_BRIGHTNESS_DOWN
        case .mute:                   nxKeyType = 7  // NX_KEYTYPE_MUTE
        case .playPause:              nxKeyType = 16 // NX_KEYTYPE_PLAY
        case .nextTrack:              nxKeyType = 17 // NX_KEYTYPE_NEXT
        case .previousTrack:          nxKeyType = 18 // NX_KEYTYPE_PREVIOUS
        case .keyboardBrightnessUp:   nxKeyType = 21 // NX_KEYTYPE_ILLUMINATION_UP
        case .keyboardBrightnessDown: nxKeyType = 22 // NX_KEYTYPE_ILLUMINATION_DOWN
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

        case .launchpad:
            if at_coredock_send_notification("com.apple.launchpad.toggle") {
                return true
            }
            let lpURL = URL(fileURLWithPath: "/System/Applications/Launchpad.app")
            if FileManager.default.fileExists(atPath: lpURL.path) {
                NSWorkspace.shared.openApplication(at: lpURL, configuration: NSWorkspace.OpenConfiguration())
                return true
            }
            return false

        case .moveLeftSpace:
            // Standard macOS Move Left a Space: Ctrl+Left (123)
            return postKeyboardShortcut(keyCode: 123, modifiers: [.control])

        case .moveRightSpace:
            // Standard macOS Move Right a Space: Ctrl+Right (124)
            return postKeyboardShortcut(keyCode: 124, modifiers: [.control])

        case .spotlight:
            // Standard macOS Spotlight: Cmd+Space (49)
            return postKeyboardShortcut(keyCode: 49, modifiers: [.command])

        case .notificationCenter:
            // Click menu bar clock item via Accessibility on ControlCenter (public AX API, no private IPC)
            return triggerNotificationCenterClock()

        case .screenshotSelection:
            // Standard macOS Screenshot Selection: Shift+Cmd+4 (21)
            return postKeyboardShortcut(keyCode: 21, modifiers: [.shift, .command])

        case .screenshotFull:
            // Standard macOS Screenshot Full Screen: Shift+Cmd+3 (20)
            return postKeyboardShortcut(keyCode: 20, modifiers: [.shift, .command])

        case .emojiPicker:
            // Standard macOS Emoji & Symbols: Ctrl+Cmd+Space (49)
            return postKeyboardShortcut(keyCode: 49, modifiers: [.control, .command])

        case .toggleDock:
            // Standard macOS Show/Hide Dock: Opt+Cmd+D (2)
            return postKeyboardShortcut(keyCode: 2, modifiers: [.option, .command])

        case .lockScreen:
            // Standard macOS Lock Screen: Ctrl+Cmd+Q (12)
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

    @MainActor
    private static func triggerNotificationCenterClock() -> Bool {
        guard PermissionManager.isAccessibilityGranted(),
              !SecurityContextGuard.isSecureInputActive() else {
            return false
        }
        guard let ccApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else {
            return false
        }
        let appElem = AXUIElementCreateApplication(ccApp.processIdentifier)
        AXUIElementSetMessagingTimeout(appElem, 0.5)
        var extrasRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
              let extrasObj = extrasRef,
              CFGetTypeID(extrasObj) == AXUIElementGetTypeID() else {
            return false
        }
        let menuBar = unsafeDowncast(extrasObj as AnyObject, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(menuBar, 0.5)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, "AXChildren" as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AnyObject] else {
            return false
        }
        for child in children {
            guard CFGetTypeID(child) == AXUIElementGetTypeID() else { continue }
            let elem = unsafeDowncast(child, to: AXUIElement.self)
            var idRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(elem, "AXIdentifier" as CFString, &idRef) == .success,
               let idStr = idRef as? String,
               idStr.localizedCaseInsensitiveContains("clock") {
                return AXUIElementPerformAction(elem, "AXPress" as CFString) == .success
            }
        }
        return false
    }
}
