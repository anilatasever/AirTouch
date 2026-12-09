<p align="center">
  <img src="docs/icon.png" width="96" height="96" alt="AirTouch App Icon" />
</p>

<h1 align="center">AirTouch</h1>

<p align="center">
  <strong>Native macOS Multitouch Gesture Engine &amp; 34-Layout Window Manager</strong><br />
  Built with Swift 6, SwiftUI, and an allocation-free C multitouch bridge.<br />
  <strong>100% offline · Zero telemetry · Zero subscriptions · 3.4 MB · GPLv3</strong>
</p>

<p align="center">
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><img src="https://img.shields.io/github/v/release/anilatasever/AirTouch?label=release&color=4f8cff" alt="Latest Release" /></a>
  <a href="https://github.com/anilatasever/AirTouch/actions/workflows/ci.yml"><img src="https://github.com/anilatasever/AirTouch/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI: tests (ASan · UBSan · TSan) + hardening checks" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-111520?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/network-0%20bytes%20(offline)-22c55e" alt="Zero Network" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPLv3-blue.svg" alt="GPLv3 License" /></a>
</p>

<p align="center">
  <a href="https://anilatasever.github.io/AirTouch/"><strong>Website</strong></a> ·
  <a href="https://github.com/anilatasever/AirTouch/releases/latest"><strong>Download v2.0.3 Beta</strong></a> ·
  <a href="SECURITY.md"><strong>Security Model</strong></a> ·
  <a href="#installation"><strong>Install</strong></a> ·
  <a href="README.tr.md"><strong>Türkçe README</strong></a>
</p>

<p align="center">
  <img src="docs/screenshots/airtouch-demo.gif" width="840" alt="AirTouch live demo: Visual Rule Studio, Touch Visualizer with Palm Rejection, Trackpad Rules, and Window Manager" />
</p>

---

## Why AirTouch?

Mac power users often combine a multitouch utility with a separate window manager. **AirTouch** puts trackpad / Magic Mouse gestures and window tiling into one small (**3.4 MB**), fully offline, open-source native app.

There are great tools in this space already — here is how AirTouch relates to them:

| | **AirTouch** | Rectangle | Multitouch + Rectangle Pro | BetterTouchTool |
| :--- | :---: | :---: | :---: | :---: |
| Trackpad & Magic Mouse gestures | **✓** | — | ✓ | ✓ |
| Window snapping & Drag-to-Snap | **✓** | ✓ | ✓ | ✓ |
| Gestures + windows in one app | **✓** | — | — *(2 apps)* | ✓ |
| Open source | **✓ (GPLv3)** | ✓ (MIT) | — | — |
| Price | **Free** | Free | Paid | Paid |

If you only need keyboard-driven window snapping, [Rectangle](https://github.com/rxhanson/Rectangle) is excellent. AirTouch is for people who want **gestures and window management together**, without network access or subscriptions.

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

- **Binary Size:** ~3.4 MB compressed universal (Apple Silicon + Intel) Swift 6 native bundle (zero Electron, zero third-party runtime dependencies).
- **Throughput Benchmark (`MultitouchParityAndBenchmarkTests`):** Processes **20,000 touch frames + 50,000 O(1) rule lookups** across 200 active rules in **~0.23 seconds** (~11 microseconds per frame including C ABI validation, palm filtering, gesture state machine, and rule matching).
- **Zero Idle UI Overhead:** Settings & 60fps Touch Visualizer views are fully deallocated when the settings window closes.

---

## Auditable Security & Privacy

Because macOS gesture and window tools require **Accessibility** permission, AirTouch is designed for independent verification rather than blind trust. Every push runs **83 tests under ASan, UBSan, and TSan** plus **22 automated binary & source hardening checks** (`./scripts/security_checks.sh`) on [GitHub Actions](https://github.com/anilatasever/AirTouch/actions/workflows/ci.yml), and release zips are built by CI from tagged source.

> These are automated, self-maintained checks — **not** a third-party security audit. Independent reviews are very welcome; see [`SECURITY.md`](SECURITY.md).

- **Zero network frameworks linked:** Verified via `otool -L` and `nm -u` (no `CFNetwork`, `Network.framework`, `WebKit`, or raw sockets).
- **Zero keystroke logging:** Never registers global keyboard `CGEventTap` masks (`keyDown`/`keyUp`/`flagsChanged`).
- **macOS Secure Event Input Guard:** Automatically suspends execution inside password fields, password managers, Keychain prompts, and `sudo`.
- **Safe External Launch & Profile Imports:** Rejects symlinked, world-writable, or `/tmp` `.app` targets; imported JSON profiles lock external actions until manually reviewed; TOCTOU-safe `0600` config storage (`openat`/`renameat`/`O_CLOEXEC`).

<details>
<summary><strong>See all 22 automated checks verified by <code>./scripts/security_checks.sh</code></strong></summary>

```text
[PASS] Mach-O binary contains ARM64 and every slice has PIE enabled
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
- **Apple Silicon or Intel** Mac: pre-built releases from v2.0.2 on are **universal**, built and verified by GitHub Actions from the tagged source. You can also build from source with Swift 6 / Xcode Command Line Tools (`AIRTOUCH_UNIVERSAL=1 ./scripts/bundle.sh` for a universal build).
- **Accessibility permission** (`System Settings → Privacy & Security → Accessibility`)

---

## Known Limitations

- **Private Apple framework:** Raw touch data comes from Apple's private `MultitouchSupport.framework` (the same approach used by every third-party multitouch utility). Apple does not document it, so a future macOS update could break gesture input until AirTouch is updated. Window management uses only public Accessibility APIs.
- **Supported:** macOS 14 Sonoma or later. If gestures stop working after a macOS update, please [open an issue](https://github.com/anilatasever/AirTouch/issues/new/choose) with your macOS version.
- **Unsigned beta:** Until Developer ID notarization is funded, macOS Gatekeeper will warn on first launch (see below).
- **No update checks, ever:** AirTouch never connects to the internet, so it cannot tell you about new versions. Watch the repository's *Releases* (GitHub → Watch → Custom → Releases) to be notified of new versions.
- **Upgrading from v2.0.1 or earlier:** the bundle identifier changed, so macOS asks for Accessibility permission once more. Your settings are kept.

---

## Installation

### Option 1: Download Pre-Built Beta Release (Fastest)

1. Download the latest `AirTouch-v2.0.3-macOS-universal.zip` (Apple Silicon + Intel) from [**GitHub Releases**](https://github.com/anilatasever/AirTouch/releases/latest).
2. **Recommended — verify the download** (also grab the matching `.sha256` file from the release):
   ```bash
   shasum -a 256 -c AirTouch-v2.0.3-macOS-universal.zip.sha256
   # Releases after v2.0.2 also carry a signed GitHub build-provenance attestation:
   gh attestation verify AirTouch-*-macOS-universal.zip --repo anilatasever/AirTouch
   ```
   The attestation proves the zip was built by this repository's public GitHub Actions workflow from the tagged source, not on someone's laptop.
3. Unzip and move `AirTouch.app` into `/Applications`.
4. **First Launch (Unsigned Indie Beta Notice):**
   AirTouch is currently an **unsigned open-source beta** while community support funds the annual Apple Developer Program ($99/yr) for Developer ID Notarization. Open it once using either method:
   - **System Settings:** Try opening `AirTouch.app` → open **System Settings → Privacy & Security** → scroll down and click **Open Anyway**.
   - **Terminal:**
     ```bash
     xattr -dr com.apple.quarantine /Applications/AirTouch.app
     ```
5. Grant **Accessibility** permission when prompted inside AirTouch's onboarding screen.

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
# Standard test suite (83 tests across 8 suites, warnings treated as errors)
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
- **[Sponsor the project](https://github.com/sponsors/anilatasever)** to help fund notarization.
- Share feedback, bug reports, or gesture ideas in [Issues](https://github.com/anilatasever/AirTouch/issues) or [Discussions](https://github.com/anilatasever/AirTouch/discussions).
- Our first community milestone is funding **Apple Developer Notarization ($99/year)** so everyone can install AirTouch with zero Gatekeeper warnings and automatic updates.

---

## License

AirTouch is licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see [`LICENSE`](LICENSE) for details.

You are free to use, study, share, and modify AirTouch under the terms of GPLv3. Proprietary / closed-source redistribution is not permitted.
