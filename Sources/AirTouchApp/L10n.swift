import AirTouchCore
import Foundation

enum L10n {
    private static let resourceBundle: Bundle = {
        // When packaged inside AirTouch.app, tr.lproj/en.lproj live directly in Bundle.main/Contents/Resources.
        if Bundle.main.path(forResource: "Localizable", ofType: "strings") != nil {
            return Bundle.main
        }
        return Bundle.module
    }()

    static func tr(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: resourceBundle, value: key, comment: "")
    }

    static func format(_ key: String, _ args: CVarArg...) -> String {
        String(format: tr(key), locale: Locale.current, arguments: args)
    }

    static func label(for direction: SwipeDirection) -> String {
        tr("dir.\(direction.rawValue)")
    }

    static func label(for side: TipTapSide) -> String {
        tr("dir.\(side.rawValue)")
    }

    static func label(for pinch: PinchDirection) -> String {
        tr("pinch.\(pinch.rawValue)")
    }

    static func label(for corner: CornerRegion) -> String {
        tr("corner.\(corner.rawValue)")
    }

    static func label(for trigger: GestureTrigger) -> String {
        switch trigger {
        case .trackpadTap(let f):
            return format("trigger.trackpadTap", f)
        case .trackpadClick(let f):
            return format("trigger.trackpadClick", f)
        case .trackpadTipTap(let r, let side):
            return format("trigger.trackpadTipTap", r, label(for: side))
        case .trackpadPinch(let f, let dir):
            return format("trigger.trackpadPinch", f, label(for: dir))
        case .trackpadHold(let f):
            return format("trigger.trackpadHold", f)
        case .trackpadSwipe(let f, let dir):
            return format("trigger.trackpadSwipe", f, label(for: dir))
        case .trackpadCornerTap(let corner, let f):
            return format("trigger.trackpadCornerTap", label(for: corner), f)
        case .magicMouseTap(let f):
            return format("trigger.magicMouseTap", f)
        case .magicMouseMiddleTap:
            return tr("trigger.magicMouseMiddleTap")
        case .magicMouseTipTap(let side):
            return format("trigger.magicMouseTipTap", label(for: side))
        case .magicMouseSwipe(let dir):
            return format("trigger.magicMouseSwipe", label(for: dir))
        }
    }

    static func label(for action: Action) -> String {
        switch action {
        case .mouseClick(let k):
            return tr("action.mouse.\(k.rawValue)")
        case .keyboardShortcut(let code, let mods):
            return ShortcutFormatter.format(keyCode: code, modifiers: mods)
        case .media(let m):
            return tr("action.media.\(m.rawValue)")
        case .desktop(let d):
            return tr("action.desktop.\(d.rawValue)")
        case .browser(let b):
            return tr("action.browser.\(b.rawValue)")
        case .window(let w):
            return tr("action.window.\(w.rawValue)")
        case .launchApp(let bid):
            return "App: \(bid)"
        case .openURL(let url):
            return "URL: \(url)"
        case .runShortcut(let name):
            return "Shortcut: \(name)"
        }
    }

    /// Compact, bounded label for HUD display (avoids exposing full query strings or overly long strings).
    static func hudLabel(for action: Action) -> String {
        let raw: String
        switch action {
        case .openURL(let urlString):
            if let host = Action.validatedURL(from: urlString)?.host {
                raw = "URL: \(host)"
            } else {
                raw = "URL"
            }
        default:
            raw = label(for: action)
        }
        if raw.count <= 48 {
            return raw
        }
        return String(raw.prefix(47)) + "…"
    }

    static func symbolName(for action: Action) -> String {
        switch action {
        case .mouseClick: return "computermouse"
        case .keyboardShortcut: return "keyboard"
        case .media(let m):
            switch m {
            case .volumeUp: return "speaker.wave.3.fill"
            case .volumeDown: return "speaker.wave.1.fill"
            case .mute: return "speaker.slash.fill"
            case .brightnessUp: return "sun.max.fill"
            case .brightnessDown: return "sun.min.fill"
            case .playPause: return "playpause.fill"
            case .nextTrack: return "forward.fill"
            case .previousTrack: return "backward.fill"
            }
        case .desktop: return "macwindow.on.rectangle"
        case .browser: return "safari"
        case .window: return "rectangle.split.2x1"
        case .launchApp: return "app.badge"
        case .openURL: return "link"
        case .runShortcut: return "bolt.fill"
        }
    }
}

enum ShortcutFormatter {
    static func format(keyCode: UInt16, modifiers: KeyModifiers) -> String {
        var out = ""
        if modifiers.contains(.control) { out += "⌃" }
        if modifiers.contains(.option)  { out += "⌥" }
        if modifiers.contains(.shift)   { out += "⇧" }
        if modifiers.contains(.command) { out += "⌘" }
        out += keyName(for: keyCode)
        return out
    }

    static func keyName(for keyCode: UInt16) -> String {
        let map: [UInt16: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
            27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
            45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
            123: "←", 124: "→", 125: "↓", 126: "↑"
        ]
        return map[keyCode] ?? "Key(\(keyCode))"
    }
}
