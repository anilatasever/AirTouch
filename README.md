<p align="center">
  <img src="docs/icon.png" width="96" height="96" alt="AirTouch App Icon" />
</p>

<h1 align="center">AirTouch</h1>

<p align="center">
  <strong>Native macOS Multitouch Gesture Engine &amp; 34-Layout Window Manager</strong><br />
  Built with Swift 6, SwiftUI, and a zero-allocation lock-free C multitouch bridge.<br />
  <strong>100% offline · Zero telemetry · Zero subscriptions · 2.2 MB · GPLv3</strong>
</p>

<p align="center">
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><img src="https://img.shields.io/github/v/release/anilatasever/AirTouch?label=release&color=4f8cff" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/tests-78%20passing%20(ASan%20%C2%B7%20UBSan%20%C2%B7%20TSan)-22c55e" alt="78 Sanitizer Tests Passing" />
  <a href="SECURITY.md"><img src="https://img.shields.io/badge/security%20audit-22%2F22%20passed-22c55e" alt="22 Security Checks Passed" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-111520?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/network-0%20bytes%20(offline)-22c55e" alt="Zero Network" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPLv3-blue.svg" alt="GPLv3 License" /></a>
</p>

<p align="center">
  <a href="https://anilatasever.github.io/AirTouch/"><strong>Website</strong></a> ·
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><strong>Download v2.0.1 Beta</strong></a> ·
  <a href="SECURITY.md"><strong>Security Audit</strong></a> ·
  <a href="#installation"><strong>Install</strong></a> ·
  <a href="README.tr.md"><strong>Türkçe README</strong></a>
</p>

<p align="center">
  <img src="docs/screenshots/airtouch-demo.gif" width="840" alt="AirTouch live demo: Visual Rule Studio, Touch Visualizer with Palm Rejection, Trackpad Rules, and Window Manager" />
</p>

---

## Why AirTouch?

Mac power users often end up paying for two separate closed-source tools (a multitouch utility + a window manager) or wrestling with complex legacy interfaces. **AirTouch** combines both into one fast, modern, independently auditable **2.2 MB** native macOS app:

| Feature | **AirTouch** | Multitouch + Rectangle Pro | BetterTouchTool |
| :--- | :---: | :---: | :---: |
| Trackpad (2–5F), Tip-Tap & Corner Gestures | **✓** | ✓ | ✓ |
| Magic Mouse & Mouse Buttons (`B3–B5`) | **✓** | ✓ | ✓ |
| Built-in 34 Window Layouts + Drag-to-Snap | **✓** | ✓ *(2 separate apps)* | ✓ |
| One-Click Conflict-Free Workflow Presets | **✓** | — | — |
| Live 60fps Gesture Animations & Touch Studio | **✓** | — | — |
| Open Source & Auditable (GPLv3) | **✓** | — | — |
| Zero Network Frameworks Linked (`otool -L` verified) | **✓** | — | — |
| Price | **Free (GPLv3)** | ~$30 combined | $12–$24 |

---

## Screenshots

| Trackpad Rules | Visual Rule Studio (Live 60fps Animations) |
| :---: | :---: |
| <img src="docs/screenshots/trackpad-rules.png" alt="Trackpad gesture rules list" /> | <img src="docs/screenshots/rule-studio.png" alt="Visual Rule Studio with live gesture preview and modifier keys" /> |
| **Window Management (34 Snap Layouts)** | **Live Touch Studio &amp; Palm Rejection** |
| <img src="docs/screenshots/window-manager.png" alt="Window Management layouts and Drag-to-Snap" /> | <img src="docs/screenshots/touch-visualizer.png" alt="Live Touch Visualizer showing fingertips and rejected palm" /> |

<details>
<summary><strong>View General &amp; Security Live Telemetry Dashboard (Presets + Zero-Network Verification)</strong></summary>
<br />
<p align="center">
  <img src="docs/screenshots/security-status.png" width="760" alt="General and Security dashboard showing Workflow Presets and Zero Network Isolation" />
</p>
</details>

---

## Key Features

- **Built-in Trackpad Gestures (2–5 Fingers):** Taps, physical clicks, Tip-Taps (`1+1`, `2+1`, `3+1`), swipes, pinches, rotations, holds, and 4 interactive Trackpad corner zones.
- **Magic Mouse & Standard Mouse:** Middle tap/click, multi-finger taps/clicks, Tip-Taps, 2- and 3-finger swipes, extra mouse buttons (`B3–B5`), and modifier clicks (`fn`, `⌃`, `⌥`, `⌘`).
- **34 Window Snap Layouts:** Halves, quarters, thirds, two-thirds, sixths, maximize, center, resize, multi-display movement, 20-step per-window undo, **Drag-to-Snap** translucent glass preview, repeat action cycling, customizable gaps, and global Carbon hotkeys.
- **One-Click Workflow Presets:** Instantly merge curated, macOS-conflict-free packs (*Browser Power User*, *Window Tiling Pro*, *Developer & Productivity*, *Media & Desk Controls*) without overwriting your existing rules.
- **60+ Built-in Actions:** Mouse clicks, keyboard shortcuts (visual Apple keycap recorder), media & brightness, Mission Control / Exposé / Spaces, browser tab controls, app launcher, URLs, Apple Shortcuts, and safe Unicode text snippets.
- **Smart Ergonomics:** Configurable **Palm & Typing Guard**, live **Touch Visualizer**, haptic feedback (Light / Medium / Strong), optional HUD overlay, full-screen auto-pause, per-app exclusions, and automatic **macOS System Trackpad Conflict Detection**.
- **Bilingual Native UI:** Full **English** and **Turkish** localization (`en.lproj` / `tr.lproj`).

---

## Architecture & Performance

AirTouch separates real-time HID touch handling from SwiftUI completely so background usage stays negligible:

```mermaid
flowchart LR
    HW["Apple Trackpad / Magic Mouse"] --> MT["MultitouchSupport.framework"]
    MT --> C["CMultitouchBridge.c\n(Zero-alloc HID callback,\nlock-free seqlock snapshot)"]
    C --> PF["PalmFilter & TypingGuard\n(FixedTouchBuffer — 0 allocs)"]
    PF --> GE["GestureEngine\n(2–5F, TipTap, Corners, Pinch/Rotate)"]
    GE --> RM["RuleMatcher\n(O(1) Indexed Lookup +\nConflict & Secure Input Guard)"]
    RM --> AX["ActionExecutor\n(AXWindowManager / EventPoster /\nCoreDock / Shortcuts)"]
```

- **Binary Size:** ~2.2 MB compressed universal-ready Swift 6 native bundle (zero Electron, zero third-party runtime dependencies).
- **Throughput Benchmark (`MultitouchParityAndBenchmarkTests`):** Processes **20,000 touch frames + 50,000 O(1) rule lookups** across 200 active rules in **~0.23 seconds** (~11 microseconds per frame including C ABI validation, palm filtering, gesture state machine, and rule matching).
- **Zero Idle UI Overhead:** Settings & 60fps Touch Visualizer views are fully deallocated when the settings window closes.

---

## Auditable Security & Privacy

Because macOS gesture and window tools require **Accessibility** permission, AirTouch is designed for independent verification rather than blind trust. Every release is verified with **78 tests under ASan, UBSan, and TSan** plus an automated **22-check binary & source security audit** (`./scripts/security_checks.sh`):

- **Zero network frameworks linked:** Verified via `otool -L` and `nm -u` (no `CFNetwork`, `Network.framework`, `WebKit`, or raw sockets).
- **Zero keystroke logging:** Never registers global keyboard `CGEventTap` masks (`keyDown`/`keyUp`/`flagsChanged`).
- **macOS Secure Event Input Guard:** Automatically suspends execution inside password fields, password managers, Keychain prompts, and `sudo`.
- **Safe External Launch & Profile Imports:** Rejects symlinked, world-writable, or `/tmp` `.app` targets; imported JSON profiles lock external actions until manually reviewed; TOCTOU-safe `0600` config storage (`openat`/`renameat`/`O_CLOEXEC`).

<details>
<summary><strong>See all 22 automated checks verified by <code>./scripts/security_checks.sh</code></strong></summary>

```text
[PASS] Mach-O binary is thin ARM64 with PIE enabled
[PASS] No unsafe LC_RPATH entries (@loader_path / build paths stripped)
[PASS] Zero network/web frameworks linked (otool -L)
[PASS] No forbidden C shell/process/socket symbols imported
[PASS] Zero forbidden shell, IPC, pasteboard, Keychain, AppleScript, network, HID-open, or logging calls in Sources/
[PASS] Zero global keyboard CGEventTap masks in Sources/ and ClickTap.swift
[PASS] Process() strictly restricted to /usr/bin/shortcuts with '--' separator and non-/tmp cwd (1 site)
[PASS] ConfigStore uses descriptor-relative openat/renameat with O_CLOEXEC
[PASS] macOS Secure Event Input guard (IsSecureEventInputEnabled) active in AirTouchSystem
[PASS] AXUIElementSetMessagingTimeout is strictly per-element (never overrides systemWide)
[PASS] make_local_cert.sh enforces non-extractable (-x) key with NO silent Keychain signing ACL
[PASS] No dlopen/dlsym/raw pointers in AirTouchCore or AirTouchApp
[PASS] Clang Static Analyzer + pedantic C warnings: 0 findings on CMultitouchBridge.c
[PASS] codesign --verify --deep --strict passed
[PASS] Hardened Runtime flag enabled
[PASS] Entitlements are strictly empty
[PASS] Zero group/world-writable files in AirTouch.app bundle
[PASS] Info.plist has no URL schemes, AppleScript, or unneeded privacy entry points
[PASS] Custom AppIcon.icns bundled and referenced in Info.plist
[PASS] Zero local user filesystem paths leaked in Release binary
[PASS] config.json permissions strictly enforced to 0600
[PASS] Running AirTouch has zero open network sockets (lsof -i)
```

</details>

See [`SECURITY.md`](SECURITY.md) for the complete security architecture and vulnerability reporting policy.

---

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Apple Silicon (`arm64`)** for pre-built releases (or build from source with Swift 6 / Xcode Command Line Tools)
- **Accessibility permission** (`System Settings → Privacy & Security → Accessibility`)

---

## Installation

### Option 1: Download Pre-Built Beta Release (Fastest)

1. Download the latest `AirTouch-v2.0.1-macOS-arm64.zip` from [**GitHub Releases**](https://github.com/anilatasever/AirTouch/releases/latest).
2. Unzip and move `AirTouch.app` into `/Applications`.
3. **First Launch (Unsigned Indie Beta Notice):**
   AirTouch is currently an **unsigned open-source beta** while community support funds the annual Apple Developer Program ($99/yr) for Developer ID Notarization. Open it once using either method:
   - **System Settings:** Try opening `AirTouch.app` → open **System Settings → Privacy & Security** → scroll down and click **Open Anyway**.
   - **Terminal:**
     ```bash
     xattr -cr /Applications/AirTouch.app
     ```
4. Grant **Accessibility** permission when prompted inside AirTouch's onboarding screen.

### Option 2: Build & Verify from Source (Developers)

Requires Xcode 16+ or Xcode Command Line Tools with Swift 6:

```bash
git clone https://github.com/anilatasever/AirTouch.git
cd AirTouch

# Optional: create a local self-signed certificate so macOS preserves Accessibility permission across rebuilds
./scripts/make_local_cert.sh

# Build hardened release bundle at build/AirTouch.app
./scripts/bundle.sh

# Verify all 22 security & binary hardening invariants
./scripts/security_checks.sh

# Install and launch
cp -R build/AirTouch.app /Applications/
open /Applications/AirTouch.app
```

---

## Development & Testing

```bash
# Standard test suite (78 tests across 8 suites, warnings treated as errors)
./scripts/test.sh

# AddressSanitizer + UndefinedBehaviorSanitizer
./scripts/test.sh asan

# ThreadSanitizer
./scripts/test.sh tsan

# Full sanitizer matrix (ASan + UBSan + TSan)
./scripts/test.sh all

# Build release zip + SHA-256 checksum in dist/
./scripts/package_release.sh
```

See [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`CHANGELOG.md`](CHANGELOG.md) for contribution rules and release history.

---

## Support Development

If AirTouch saves you time every day:
- **Star this repository** so more Mac users can discover an offline, open-source alternative.
- Share feedback, bug reports, or gesture ideas in [Issues](https://github.com/anilatasever/AirTouch/issues) or [Discussions](https://github.com/anilatasever/AirTouch/discussions).
- Our first community milestone is funding **Apple Developer Notarization ($99/year)** so everyone can install AirTouch with zero Gatekeeper warnings and automatic updates.

---

## License

AirTouch is licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see [`LICENSE`](LICENSE) for details.

You are free to use, study, share, and modify AirTouch under the terms of GPLv3. Proprietary / closed-source redistribution is not permitted. For commercial or dual-licensing inquiries, please contact the maintainer.
