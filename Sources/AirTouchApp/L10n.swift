import AirTouchCore
import AppKit
import Foundation

@MainActor
enum L10n {
    private static let resourceBundle: Bundle = {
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

    static func label(for rotate: RotateDirection) -> String {
        tr("rotate.\(rotate.rawValue)")
    }

    static func label(for corner: CornerRegion) -> String {
        tr("corner.\(corner.rawValue)")
    }

    static func label(for modifier: ClickModifier) -> String {
        tr("mod.\(modifier.rawValue)")
    }

    static func label(for device: DeviceKind) -> String {
        tr("editor.device.\(device.rawValue)")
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
        case .trackpadRotate(let f, let dir):
            return format("trigger.trackpadRotate", f, label(for: dir))
        case .trackpadHold(let f):
            return format("trigger.trackpadHold", f)
        case .trackpadSwipe(let f, let dir):
            return format("trigger.trackpadSwipe", f, label(for: dir))
        case .trackpadCornerTap(let corner, let f):
            return format("trigger.trackpadCornerTap", label(for: corner), f)
        case .trackpadCornerClick(let corner):
            return format("trigger.trackpadCornerClick", label(for: corner))
        case .magicMouseTap(let f):
            return format("trigger.magicMouseTap", f)
        case .magicMouseMiddleTap:
            return tr("trigger.magicMouseMiddleTap")
        case .magicMouseClick(let f):
            return format("trigger.magicMouseClick", f)
        case .magicMouseMiddleClick:
            return tr("trigger.magicMouseMiddleClick")
        case .magicMouseTipTap(let side):
            return format("trigger.magicMouseTipTap", label(for: side))
        case .magicMouseSwipe(let dir):
            return format("trigger.magicMouseSwipe", label(for: dir))
        case .magicMouseThreeFingerSwipe(let dir):
            return format("trigger.magicMouseThreeFingerSwipe", label(for: dir))
        case .mouseButton(let btn):
            return format("trigger.mouseButton", btn)
        case .modifierClick(let mod):
            return format("trigger.modifierClick", label(for: mod))
        }
    }

    static func shortLabel(for trigger: GestureTrigger) -> String {
        switch trigger {
        case .trackpadTap(let f), .magicMouseTap(let f):
            return format("editor.short.tap", f)
        case .trackpadClick(let f), .magicMouseClick(let f):
            return format("editor.short.click", f)
        case .trackpadTipTap(let r, let side):
            return format("editor.short.tipTap", r, label(for: side))
        case .trackpadPinch(let f, let dir):
            return format("editor.short.pinch", f, label(for: dir))
        case .trackpadRotate(let f, let dir):
            return format("editor.short.rotate", f, label(for: dir))
        case .trackpadHold(let f):
            return format("editor.short.hold", f)
        case .trackpadSwipe(let f, let dir):
            return format("editor.short.swipe", f, label(for: dir))
        case .trackpadCornerTap(let corner, let f):
            return format("editor.short.cornerTap", label(for: corner), f)
        case .trackpadCornerClick(let corner):
            return format("editor.short.cornerClick", label(for: corner))
        case .magicMouseMiddleTap:
            return tr("editor.short.mmMiddleTap")
        case .magicMouseMiddleClick:
            return tr("editor.short.mmMiddleClick")
        case .magicMouseTipTap(let side):
            return format("editor.short.mmTipTap", label(for: side))
        case .magicMouseSwipe(let dir):
            return format("editor.short.mmSwipe2", label(for: dir))
        case .magicMouseThreeFingerSwipe(let dir):
            return format("editor.short.mmSwipe3", label(for: dir))
        case .mouseButton(let btn):
            return format("editor.short.mouseBtn", btn)
        case .modifierClick(let mod):
            return format("editor.short.modClick", label(for: mod))
        }
    }

    static func symbolName(for category: GestureCategory) -> String {
        switch category {
        case .tap: return "hand.tap.fill"
        case .click: return "cursorarrow.click.2"
        case .tipTap: return "hand.point.up.braille.fill"
        case .swipe: return "arrow.left.arrow.right"
        case .pinch: return "arrow.up.left.and.arrow.down.right"
        case .rotate: return "arrow.triangle.2.circlepath"
        case .hold: return "hand.raised.fingers.spread.fill"
        case .corner: return "viewfinder"
        case .mouseButton: return "computermouse.fill"
        }
    }

    static func symbolName(for trigger: GestureTrigger) -> String {
        switch trigger {
        case .trackpadSwipe(_, let d), .magicMouseSwipe(let d), .magicMouseThreeFingerSwipe(let d):
            switch d {
            case .left: return "arrow.left"
            case .right: return "arrow.right"
            case .up: return "arrow.up"
            case .down: return "arrow.down"
            }
        case .trackpadPinch(_, let d):
            return d == .in ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        case .trackpadRotate(_, let d):
            return d == .clockwise ? "arrow.clockwise" : "arrow.counterclockwise"
        case .trackpadTipTap(_, let side), .magicMouseTipTap(let side):
            return side == .left ? "hand.point.left.fill" : "hand.point.right.fill"
        default:
            return symbolName(for: trigger.category)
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
            return AppLookup.displayName(forBundleID: bid)
        case .openURL(let url):
            return "URL: \(url)"
        case .runShortcut(let name):
            return "Shortcut: \(name)"
        case .typeText(let text):
            let preview = text.count <= 28 ? text : String(text.prefix(27)) + "…"
            return "\"\(preview)\""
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
        case .typeText:
            raw = tr("editor.cat.typeText")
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
        case .mouseClick(let k):
            switch k {
            case .middle: return "computermouse.fill"
            case .right: return "cursorarrow.click.badge.clock"
            case .left: return "cursorarrow.click"
            case .doubleLeft, .tripleLeft: return "cursorarrow.click.2"
            case .commandLeft: return "command"
            case .backButton: return "chevron.left.circle.fill"
            case .forwardButton: return "chevron.right.circle.fill"
            }
        case .keyboardShortcut: return "keyboard"
        case .media(let m):
            switch m {
            case .volumeUp: return "speaker.wave.3.fill"
            case .volumeDown: return "speaker.wave.1.fill"
            case .mute: return "speaker.slash.fill"
            case .brightnessUp: return "sun.max.fill"
            case .brightnessDown: return "sun.min.fill"
            case .keyboardBrightnessUp: return "light.max"
            case .keyboardBrightnessDown: return "light.min"
            case .playPause: return "playpause.fill"
            case .nextTrack: return "forward.fill"
            case .previousTrack: return "backward.fill"
            }
        case .desktop(let d):
            switch d {
            case .missionControl: return "rectangle.3.group"
            case .appExpose: return "macwindow.on.rectangle"
            case .showDesktop: return "menubar.dock.rectangle"
            case .launchpad: return "square.grid.3x3.fill"
            case .moveLeftSpace: return "arrow.left.square.fill"
            case .moveRightSpace: return "arrow.right.square.fill"
            case .spotlight: return "magnifyingglass"
            case .notificationCenter: return "bell.badge.fill"
            case .screenshotSelection, .screenshotFull: return "camera.viewfinder"
            case .emojiPicker: return "face.smiling"
            case .toggleDock: return "dock.rectangle"
            case .lockScreen: return "lock.fill"
            case .hideFrontApp: return "eye.slash.fill"
            case .quitFrontApp: return "xmark.octagon.fill"
            }
        case .browser(let b):
            switch b {
            case .newTab: return "plus.square.on.square"
            case .closeTab: return "xmark.square"
            case .reopenClosedTab: return "arrow.uturn.backward.square"
            case .nextTab: return "arrow.right.to.line.compact"
            case .previousTab: return "arrow.left.to.line.compact"
            case .back: return "chevron.left"
            case .forward: return "chevron.right"
            case .reload: return "arrow.clockwise"
            case .focusAddressBar: return "globe"
            case .newWindow: return "macwindow.badge.plus"
            case .newPrivateWindow: return "eye.slash"
            case .zoomIn: return "plus.magnifyingglass"
            case .zoomOut: return "minus.magnifyingglass"
            case .zoomReset: return "1.magnifyingglass"
            case .findInPage: return "doc.text.magnifyingglass"
            }
        case .window: return "macwindow"
        case .launchApp: return "app.badge"
        case .openURL: return "link"
        case .runShortcut: return "bolt.fill"
        case .typeText: return "text.cursor"
        }
    }
}

/// Lightweight cached lookup for macOS app icons & localized names (bounded to avoid unbounded RAM).
@MainActor
enum AppLookup {
    private static var iconCache: [String: NSImage] = [:]
    private static var nameCache: [String: String] = [:]

    static func displayName(forBundleID bundleID: String) -> String {
        if let cached = nameCache[bundleID] { return cached }
        let name: String
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = url.deletingPathExtension().lastPathComponent
        } else {
            name = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        }
        if nameCache.count >= 64 { nameCache.removeAll() }
        nameCache[bundleID] = name
        return name
    }

    static func icon(forBundleID bundleID: String) -> NSImage? {
        if let cached = iconCache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: 20, height: 20)
        if iconCache.count >= 64 { iconCache.removeAll() }
        iconCache[bundleID] = img
        return img
    }

    static func pickApplicationBundleID() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.resolvesAliases = false
        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundle = Bundle(url: url),
              let bid = bundle.bundleIdentifier,
              let safe = Action.validatedBundleID(bid) else {
            return nil
        }
        return safe
    }

    static func runningRegularApps() -> [(bundleID: String, name: String)] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        var seen = Set<String>()
        var result: [(String, String)] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != myPID {
            guard let bid = app.bundleIdentifier,
                  let valid = Action.validatedBundleID(bid),
                  seen.insert(valid).inserted else {
                continue
            }
            result.append((valid, app.localizedName ?? displayName(forBundleID: valid)))
        }
        return result.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }
}

enum ShortcutFormatter {
    static func formatModifiers(_ modifiers: KeyModifiers) -> String {
        var out = ""
        if modifiers.contains(.control) { out += "⌃" }
        if modifiers.contains(.option)  { out += "⌥" }
        if modifiers.contains(.shift)   { out += "⇧" }
        if modifiers.contains(.command) { out += "⌘" }
        return out
    }

    static func format(keyCode: UInt16, modifiers: KeyModifiers) -> String {
        formatModifiers(modifiers) + keyName(for: keyCode)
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
