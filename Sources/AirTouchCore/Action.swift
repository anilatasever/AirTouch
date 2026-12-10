import Foundation

public struct KeyModifiers: OptionSet, Codable, Sendable, Hashable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let option  = KeyModifiers(rawValue: 1 << 1)
    public static let control = KeyModifiers(rawValue: 1 << 2)
    public static let shift   = KeyModifiers(rawValue: 1 << 3)

    public static let allowedMask: KeyModifiers = [.command, .option, .control, .shift]

    public var isValid: Bool {
        (rawValue & ~Self.allowedMask.rawValue) == 0
    }
}

public enum MouseClickKind: String, Codable, Sendable, CaseIterable, Hashable {
    case middle
    case right
    case left
    case doubleLeft
    case tripleLeft
    case commandLeft
    case backButton
    case forwardButton
}

public enum MediaAction: String, Codable, Sendable, CaseIterable, Hashable {
    case volumeUp
    case volumeDown
    case mute
    case brightnessUp
    case brightnessDown
    case keyboardBrightnessUp
    case keyboardBrightnessDown
    case playPause
    case nextTrack
    case previousTrack
}

public enum DesktopAction: String, Codable, Sendable, CaseIterable, Hashable {
    case missionControl
    case appExpose
    case showDesktop
    case launchpad
    case moveLeftSpace
    case moveRightSpace
    case spotlight
    case notificationCenter
    case screenshotSelection
    case screenshotFull
    case emojiPicker
    case toggleDock
    case lockScreen
    case hideFrontApp
    case quitFrontApp
}

public enum BrowserAction: String, Codable, Sendable, CaseIterable, Hashable {
    case newTab
    case closeTab
    case reopenClosedTab
    case nextTab
    case previousTab
    case back
    case forward
    case reload
    case focusAddressBar
    case newWindow
    case newPrivateWindow
    case zoomIn
    case zoomOut
    case zoomReset
    case findInPage
}

public enum WindowAction: String, Codable, Sendable, CaseIterable, Hashable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter
    case leftThird
    case centerThird
    case rightThird
    case leftTwoThirds
    case rightTwoThirds
    case centerHalf
    case centerTwoThirds
    case topLeftSixth
    case topCenterSixth
    case topRightSixth
    case bottomLeftSixth
    case bottomCenterSixth
    case bottomRightSixth
    case maximize
    case almostMaximize
    case maximizeHeight
    case maximizeWidth
    case center
    case makeLarger
    case makeSmaller
    case nextDisplay
    case previousDisplay
    case minimize
    case close
    case toggleFullScreen
    case undo
}

public enum Action: Codable, Sendable, Equatable, Hashable {
    case mouseClick(MouseClickKind)
    case keyboardShortcut(keyCode: UInt16, modifiers: KeyModifiers)
    case media(MediaAction)
    case desktop(DesktopAction)
    case browser(BrowserAction)
    case window(WindowAction)
    case launchApp(bundleID: String)
    case openURL(String)
    case runShortcut(name: String)
    case typeText(String)

    private static func containsForbiddenControlOrSpoofingScalar(_ raw: String) -> Bool {
        for scalar in raw.unicodeScalars {
            let v = scalar.value
            if v < 0x20 || v == 0x7F || (v >= 0x80 && v <= 0x9F) ||
               v == 0x061C || // Arabic Letter Mark (BiDi)
               v == 0xFEFF || // BOM / ZWNBSP
               (v >= 0x200B && v <= 0x200F) || // Zero-width & LRM/RLM
               (v >= 0x2028 && v <= 0x202E) || // Line/Para sep & BiDi overrides/embeddings
               (v >= 0x2060 && v <= 0x2069) {  // Word Joiner, invisible ops & BiDi isolates
                return true
            }
        }
        return false
    }

    private static func trimPlainSpaces(_ raw: String) -> String {
        var start = raw.startIndex
        var end = raw.endIndex
        while start < end && raw[start] == " " {
            start = raw.index(after: start)
        }
        while end > start && raw[raw.index(before: end)] == " " {
            end = raw.index(before: end)
        }
        return String(raw[start..<end])
    }

    /// Validates an HTTP/HTTPS URL strictly. Rejects file:, javascript:, data:, custom schemes,
    /// control characters (including leading/trailing CR/LF/TAB/NUL), C1 controls, zero-width & BiDi chars,
    /// backslashes (RFC3986 vs WHATWG parser differential), malformed hosts, invalid ports,
    /// and embedded user/password credentials (phishing/confusion protection).
    public static func validatedURL(from raw: String) -> URL? {
        guard !containsForbiddenControlOrSpoofingScalar(raw) else { return nil }
        let trimmed = trimPlainSpaces(raw)
        guard !trimmed.isEmpty, trimmed.count <= 2048 else { return nil }
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if v < 0x21 || v == 0x5C {
                return nil
            }
        }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host,
              let encodedHost = components.percentEncodedHost,
              !host.isEmpty,
              !host.hasPrefix("."),
              !host.hasSuffix("."),
              !host.contains(".."),
              !host.hasPrefix("-"),
              !host.hasSuffix("-"),
              !encodedHost.contains("%") else {
            return nil
        }
        // Reject any whitespace, control, or authority/path delimiter decoded into host
        for scalar in host.unicodeScalars {
            let v = scalar.value
            if v <= 0x20 || v == 0x2F || v == 0x3F || v == 0x23 || v == 0x40 || v == 0x5C {
                return nil
            }
        }
        if let port = components.port, !(1...65535).contains(port) {
            return nil
        }
        guard let url = components.url,
              url.scheme?.lowercased() == scheme,
              url.host?.lowercased() == host.lowercased() else {
            return nil
        }
        return url
    }

    /// Validates user-visible labels (rule names, shortcut names) against C0/C1 control chars,
    /// zero-width invisible characters, and Unicode BiDi spoofing (Trojan Source class).
    public static func validatedDisplayLabel(_ raw: String, maxLength: Int) -> String? {
        guard !containsForbiddenControlOrSpoofingScalar(raw) else { return nil }
        let trimmed = trimPlainSpaces(raw)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return nil }
        return trimmed
    }

    /// Validates text snippets for safe Unicode CGEvent typing (never accesses the system clipboard,
    /// blocks C0/C1 controls, newlines/Return injection, zero-width & BiDi spoofing, capped at 256 UTF-16 units).
    public static func validatedTypeText(_ raw: String) -> String? {
        guard !containsForbiddenControlOrSpoofingScalar(raw) else { return nil }
        guard !raw.isEmpty, raw.utf16.count <= 256 else { return nil }
        guard raw.contains(where: { $0 != " " }) else { return nil }
        return raw
    }

    /// Validates a Shortcuts.app shortcut name against CLI flag injection, control chars,
    /// and Unicode BiDi/format spoofing characters.
    public static func validatedShortcutName(_ raw: String) -> String? {
        guard let clean = validatedDisplayLabel(raw, maxLength: 200),
              !clean.hasPrefix("-") else {
            return nil
        }
        return clean
    }

    /// Validates a macOS reverse-DNS bundle identifier.
    public static func validatedBundleID(_ raw: String) -> String? {
        guard !containsForbiddenControlOrSpoofingScalar(raw) else { return nil }
        let trimmed = trimPlainSpaces(raw)
        guard !trimmed.isEmpty, trimmed.count <= 256, trimmed.contains(".") else { return nil }
        guard !trimmed.hasPrefix("."), !trimmed.hasSuffix("."), !trimmed.contains("..") else { return nil }
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            let ok = (v >= 0x30 && v <= 0x39) || // 0-9
                     (v >= 0x41 && v <= 0x5A) || // A-Z
                     (v >= 0x61 && v <= 0x7A) || // a-z
                     v == 0x2E || v == 0x2D || v == 0x5F // . - _
            if !ok { return nil }
        }
        return trimmed
    }

    public var isValid: Bool {
        switch self {
        case .mouseClick, .media, .desktop, .browser, .window:
            return true
        case .keyboardShortcut(let keyCode, let modifiers):
            return keyCode <= 0x7F && modifiers.isValid
        case .launchApp(let bundleID):
            return Self.validatedBundleID(bundleID) != nil
        case .openURL(let raw):
            return Self.validatedURL(from: raw) != nil
        case .runShortcut(let name):
            return Self.validatedShortcutName(name) != nil
        case .typeText(let text):
            return Self.validatedTypeText(text) != nil
        }
    }

    public var isShortcutExecution: Bool {
        if case .runShortcut = self { return true }
        return false
    }

    /// Actions that invoke external executables, open web links, launch external apps, type arbitrary
    /// text, inject arbitrary keyboard shortcuts (e.g. ⌘⌫ "Move to Trash", ⌥⇧⌘⌫ "Empty Trash"),
    /// quit apps, close windows, or synthesize mouse clicks at the cursor (which can press any
    /// on-screen button, e.g. a permission prompt) must remain disabled until explicitly reviewed & confirmed when
    /// imported from an untrusted JSON profile.
    public var requiresImportConfirmation: Bool {
        switch self {
        case .runShortcut, .openURL, .launchApp, .typeText, .keyboardShortcut, .mouseClick:
            return true
        case .desktop(let desktopAction):
            return desktopAction == .quitFrontApp
        case .window(let windowAction):
            return windowAction == .close
        default:
            return false
        }
    }

    /// Unambiguous raw external target displayed in confirmation dialogs (anti-spoofing).
    public var confirmationTargetDescription: String? {
        switch self {
        case .runShortcut(let name):
            return "Apple Shortcuts: \"\(name)\""
        case .openURL(let raw):
            return "URL: \(raw)"
        case .launchApp(let bundleID):
            return "App Bundle ID: \(bundleID)"
        case .typeText(let text):
            return "Type Text: \"\(text)\""
        default:
            return nil
        }
    }
}
