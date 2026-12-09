import AppKit
import Carbon.HIToolbox
import Darwin
import Foundation

/// Centralized macOS security context & target guard:
/// - Detects macOS Secure Event Input (password fields, sudo, Keychain, Touch ID)
/// - Protects critical macOS authentication/security UI processes from synthetic input, AX manipulation, or termination
/// - Validates external `.app` bundle launch targets against symlinks and world-writable tampering
public enum SecurityContextGuard {
    /// macOS security & authentication UI processes that must NEVER receive synthetic gestures or AX edits.
    public static let protectedSecurityBundleIDs: Set<String> = [
        "com.apple.securityagent",
        "com.apple.coreauthui",
        "com.apple.localauthentication.uiagent",
        "com.apple.loginwindow",
        "com.apple.screensaver.engine",
        "com.apple.authorizationhost",
        "com.apple.ctkahp",
        "com.apple.usernotificationcenter",
        // Credential stores & security settings: never inject input into or manipulate these
        "com.apple.keychainaccess",
        "com.apple.passwords",
        "com.apple.systempreferences",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc"
    ]

    /// Critical system processes (and AirTouch itself) that must never be terminated by `.quitFrontApp`.
    private static let nonTerminableBundleIDs: Set<String> = protectedSecurityBundleIDs.union([
        "com.apple.dock",
        "com.apple.windowserver",
        "com.apple.systemuiserver",
        "io.github.anilatasever.airtouch",
        "com.local.airtouch" // pre-2.0.2 bundle identifier
    ])

    /// Returns true while macOS Secure Event Input is enabled (password fields, sudo, Keychain, Touch ID prompts).
    public static func isSecureInputActive() -> Bool {
        IsSecureEventInputEnabled()
    }

    public static func isProtectedSecurityApp(_ bundleID: String?) -> Bool {
        guard let bid = bundleID?.lowercased(), !bid.isEmpty else { return false }
        return protectedSecurityBundleIDs.contains(bid)
    }

    /// Returns true if synthetic input / gesture actions must be suppressed in the current macOS context.
    public static func isBlockedContext(frontmostBundleID: String?) -> Bool {
        isSecureInputActive() || isProtectedSecurityApp(frontmostBundleID)
    }

    /// Returns true if AirTouch is allowed to manipulate windows or hide the given application.
    public static func canManipulateApplication(bundleID: String?, pid: pid_t) -> Bool {
        guard pid > 0, pid != getpid() else { return false }
        if isProtectedSecurityApp(bundleID) {
            return false
        }
        return true
    }

    /// Returns true if AirTouch is allowed to terminate the given application via `.quitFrontApp`.
    public static func canTerminateApplication(bundleID: String?, pid: pid_t) -> Bool {
        guard pid > 0, pid != getpid() else { return false }
        if let bid = bundleID?.lowercased() {
            if nonTerminableBundleIDs.contains(bid) {
                return false
            }
            if let ownID = Bundle.main.bundleIdentifier?.lowercased(), bid == ownID {
                return false
            }
        }
        return true
    }

    /// Validates an external `.app` launch target resolved by LaunchServices against self-recursion,
    /// protected security daemons, symlink redirection, world-writable temp roots, and bundle tampering.
    public static func isSafeLaunchTarget(bundleID: String, appURL: URL) -> Bool {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed == bundleID else {
            return false
        }
        let lowerID = bundleID.lowercased()
        if nonTerminableBundleIDs.contains(lowerID) {
            return false
        }
        if let ownID = Bundle.main.bundleIdentifier?.lowercased(), lowerID == ownID {
            return false
        }
        guard appURL.isFileURL, appURL.pathExtension.lowercased() == "app" else {
            return false
        }
        let standardizedPath = appURL.standardizedFileURL.path
        // Reject launching apps from shared world-writable temporary directories
        let forbiddenPrefixes = ["/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/"]
        if forbiddenPrefixes.contains(where: { standardizedPath.hasPrefix($0) }) {
            return false
        }
        var st = stat()
        guard lstat(appURL.path, &st) == 0 else {
            return false
        }
        // Must be a real bundle directory (not a symlink) and never world-writable
        guard (st.st_mode & S_IFMT) == S_IFDIR else {
            return false
        }
        guard (st.st_mode & 0o002) == 0 else {
            return false
        }
        return true
    }

    /// Verifies `/usr/bin/shortcuts` is an un-symlinked root-owned regular executable without group/world write bits.
    public static func isTrustedSystemBinary(atPath path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            return false
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return false
        }
        guard st.st_uid == 0 else {
            return false
        }
        guard (st.st_mode & 0o022) == 0 else {
            return false
        }
        guard (st.st_mode & 0o111) != 0 else {
            return false
        }
        return true
    }

    /// Returns a validated user-private macOS `/var/folders/...` temporary directory if available.
    public static func validatedUserPrivateTempDir() -> String? {
        guard let raw = ProcessInfo.processInfo.environment["TMPDIR"],
              raw.hasPrefix("/var/folders/"),
              !raw.contains("\0") else {
            return nil
        }
        var st = stat()
        guard lstat(raw, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFDIR,
              st.st_uid == geteuid(),
              (st.st_mode & 0o022) == 0 else {
            return nil
        }
        return raw
    }
}
