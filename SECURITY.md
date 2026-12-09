# Security Policy

## Security Architecture & Guarantees

AirTouch requests macOS **Accessibility** permission so it can manage windows (`AXUIElement`) and trigger user-configured clicks and shortcuts. Because Accessibility is a high-privilege permission, AirTouch is engineered under a strict minimal-attack-surface model, enforced by automated checks that run in CI on every push (these are self-maintained checks, not a third-party audit):

- **100% Offline / Zero Network Access:** Zero network, web, or scripting frameworks (`CFNetwork`, `Network.framework`, `WebKit`, `JavaScriptCore`) are linked into the release binary (`otool -L`, `nm -u`), and the sources are scanned for indirect network paths that would not show up as a linked framework (`URLRequest`, `NSURLSession`, sockets, reachability/path monitors, web views, remote `contentsOf:` reads). There is deliberately **no update checker**. Verified in [`scripts/security_checks.sh`](scripts/security_checks.sh).
- **Zero Global Keyboard Tapping:** AirTouch never registers `CGEventType.keyDown`, `keyUp`, or `flagsChanged` global event taps. It cannot intercept or log your keystrokes.
- **macOS Secure Event Input Guard:** Whenever macOS enables Secure Event Input (password fields, 1Password, Keychain prompts, sudo), AirTouch automatically suspends gesture execution.
- **Protected Apps:** AirTouch never injects input into, moves, closes, or quits macOS authentication UI, the login window, Keychain Access, the Passwords app, System Settings, or common password managers (1Password, Bitwarden, KeePassXC). This is re-checked at execution time, not only when a gesture is recognized.
- **Zero Persistence of Sensitive Data:** No analytics, no telemetry, no clipboard reads (`NSPasteboard`), and no Keychain access (`SecItemCopyMatching`). Configuration is stored locally with strict `0600` permissions using TOCTOU-safe descriptor-relative I/O (`openat`/`renameat`/`O_CLOEXEC`).
- **Safe Profile Imports:** Imported JSON profile rules that invoke external apps, URLs, Apple Shortcuts, typed text, **keyboard shortcuts**, *Quit App*, or *Close Window* remain locked and disabled until explicitly reviewed and confirmed by the user (an imported profile cannot silently bind a gesture to e.g. ⌥⇧⌘⌫ "Empty Trash"). URL, bundle ID, shortcut name, and text validators reject control characters, BiDi spoofing (Trojan Source), and CLI flag injection.
- **Hardened C Multitouch Boundary:** The C bridge (`CMultitouchBridge.c`) is isolated, bounds-checked, compiled with `-Wall -Wextra -Werror -fstack-protector-strong`, analyzed with Clang Static Analyzer, and tested under ASan, UBSan, and TSan.
- **Hardened Runtime & Empty Entitlements:** Release builds strip debug symbols and unsafe `LC_RPATH` entries, ship with strictly empty entitlements, and enforce Hardened Runtime.

## Verifying a Build Yourself

Every release zip is built by GitHub Actions from the tagged source and published with a SHA-256 checksum. Releases after v2.0.2 also carry a signed [build-provenance attestation](https://docs.github.com/en/actions/security-for-github-actions/using-artifact-attestations):

```bash
shasum -a 256 -c AirTouch-<version>-macOS-universal.zip.sha256
gh attestation verify AirTouch-<version>-macOS-universal.zip --repo anilatasever/AirTouch
```

After running `./scripts/bundle.sh`, run the automated security verification suite:

```bash
./scripts/security_checks.sh
```

To run the full sanitizer test suite (AddressSanitizer, UndefinedBehaviorSanitizer, ThreadSanitizer):

```bash
./scripts/test.sh all
```

## Reporting a Vulnerability

If you discover a security vulnerability, please **do not** open a public GitHub issue with exploit details. Instead, use GitHub's **Private Vulnerability Reporting** ([Security → Report a vulnerability](https://github.com/anilatasever/AirTouch/security/advisories/new)) so it can be investigated and patched responsibly before disclosure.
