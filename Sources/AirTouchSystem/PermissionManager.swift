import AppKit
import ApplicationServices
import Foundation

public enum PermissionManager {
    /// Checks whether macOS Accessibility permission is granted (the ONLY permission required in v1).
    public static func isAccessibilityGranted() -> Bool {
        AXIsProcessTrusted()
    }

    /// Prompts macOS to show the Accessibility permission dialog.
    @MainActor
    @discardableResult
    public static func requestAccessibilityPrompt() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: kCFBooleanTrue] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Opens System Settings directly to Privacy & Security -> Accessibility.
    @MainActor
    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
