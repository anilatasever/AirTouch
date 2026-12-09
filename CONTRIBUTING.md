# Contributing to AirTouch

Thank you for your interest in contributing to **AirTouch**!

## Development Requirements

- macOS 14.0+ on Apple Silicon (or Intel with Swift 6)
- Xcode 16+ or Xcode Command Line Tools (`swift --version` ≥ 6.0)

## Local Setup & Workflow

```bash
git clone https://github.com/anilatasever/AirTouch.git
cd AirTouch

# Run standard test suite (warnings as errors)
./scripts/test.sh

# Run full sanitizer suite (ASan + UBSan + TSan)
./scripts/test.sh all

# Build hardened Release bundle
./scripts/bundle.sh

# Run all 22 binary & source security checks
./scripts/security_checks.sh
```

## Non-Negotiable Architecture & Security Invariants

Before opening a pull request, make sure your changes preserve all invariants enforced by [`scripts/security_checks.sh`](scripts/security_checks.sh):

1. **100% Offline:** Do not import or link `CFNetwork`, `Network`, `URLSession`, `WebKit`, or `JavaScriptCore`.
2. **Zero Keylogging:** Never register `keyDown`, `keyUp`, or `flagsChanged` masks on global `CGEventTap`.
3. **Zero Unsafe Logging / Clipboard / Keychain Reads:** Do not add `print`, `debugPrint`, `NSLog`, `os_log`, `NSPasteboard`, or `SecItemCopyMatching` in `Sources/`.
4. **Isolated C Boundary:** Keep all `dlopen`/`dlsym` and raw multitouch pointers strictly inside `CMultitouchBridge`.
5. **Bilingual Parity:** Any UI string added to `Sources/AirTouchApp/Resources/en.lproj/Localizable.strings` must have a matching key in `tr.lproj/Localizable.strings` (enforced by unit tests).
6. **Zero Warnings:** Code must compile cleanly under Swift 6 with `-warnings-as-errors` and pass Clang Static Analyzer on `CMultitouchBridge.c`.

## Continuous Integration

Every pull request runs the full test matrix (default, ASan + UBSan, TSan) and a universal release build followed by `scripts/security_checks.sh` on GitHub Actions (`.github/workflows/ci.yml`). Please make sure CI is green before requesting review.

## Licensing

By submitting a pull request, you agree that your contributions will be licensed under the project's **GNU General Public License v3.0 (GPL-3.0)**.
