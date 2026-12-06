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
}

public enum MediaAction: String, Codable, Sendable, CaseIterable, Hashable {
    case volumeUp
    case volumeDown
    case mute
    case brightnessUp
    case brightnessDown
    case playPause
    case nextTrack
    case previousTrack
}

public enum DesktopAction: String, Codable, Sendable, CaseIterable, Hashable {
    case missionControl
    case appExpose
    case showDesktop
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
    case maximize
    case almostMaximize
    case center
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

    /// Validates an HTTP/HTTPS URL strictly. Rejects file:, javascript:, data:, custom schemes,
    /// control characters, backslashes (RFC3986 vs WHATWG parser differential), invalid ports,
    /// and embedded user/password credentials (phishing/confusion protection).
    public static func validatedURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2048 else { return nil }
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if v < 0x21 || v == 0x7F || v == 0x5C || v == 0xFEFF ||
               (v >= 0x200E && v <= 0x200F) ||
               (v >= 0x202A && v <= 0x202E) ||
               (v >= 0x2066 && v <= 0x2069) {
                return nil
            }
        }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host,
              !host.isEmpty else {
            return nil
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

    /// Validates user-visible labels (rule names, shortcut names) against control chars and Unicode BiDi spoofing.
    public static func validatedDisplayLabel(_ raw: String, maxLength: Int) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return nil }
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if v < 0x20 || v == 0x7F || v == 0xFEFF ||
               (v >= 0x200E && v <= 0x200F) ||
               (v >= 0x202A && v <= 0x202E) ||
               (v >= 0x2066 && v <= 0x2069) {
                return nil
            }
        }
        return trimmed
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
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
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
        }
    }

    public var isShortcutExecution: Bool {
        if case .runShortcut = self { return true }
        return false
    }
}
