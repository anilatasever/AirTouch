<p align="center">
  <img src="docs/icon.png" width="96" height="96" alt="AirTouch App Icon" />
</p>

<h1 align="center">AirTouch</h1>

<p align="center">
  <strong>Native macOS Multitouch Gesture Engine &amp; Window Manager</strong><br />
  Built with Swift 6, SwiftUI, and a zero-allocation C multitouch bridge.<br />
  <strong>100% offline · Zero telemetry · Zero subscriptions · 2.2 MB · GPLv3</strong>
</p>

<p align="center">
  <a href="https://anilatasever.github.io/AirTouch/"><strong>Website</strong></a> ·
  <a href="https://github.com/anilatasever/AirTouch/releases"><strong>Download Beta v2.0.0</strong></a> ·
  <a href="SECURITY.md"><strong>Security Audit</strong></a> ·
  <a href="#installation"><strong>Install</strong></a>
</p>

<p align="center">
  <img src="docs/screenshots/airtouch-demo.gif" width="840" alt="AirTouch live demo: Visual Rule Studio, Touch Visualizer with Palm Rejection, Trackpad Rules, and Window Manager" />
</p>

> **Türkçe Özet:** AirTouch; macOS Trackpad, Magic Mouse ve standart fare hareketlerini güçlü aksiyonlara ve 34 farklı pencere yerleşimine bağlayan, tamamen çevrimdışı çalışan, Swift 6 + SwiftUI tabanlı yerli ve açık kaynak (GPLv3) bir macOS uygulamasıdır. Arayüzü hem **İngilizce** hem **Türkçe** destekler.

---

## Screenshots

| Trackpad Rules | Visual Rule Studio (Live Gesture Animations) |
| :---: | :---: |
| <img src="docs/screenshots/trackpad-rules.png" alt="Trackpad gesture rules list" /> | <img src="docs/screenshots/rule-studio.png" alt="Visual Rule Studio with live gesture preview and modifier keys" /> |
| **Window Management (34 Snap Layouts)** | **Live Touch Studio &amp; Palm Rejection** |
| <img src="docs/screenshots/window-manager.png" alt="Window Management layouts and Drag-to-Snap" /> | <img src="docs/screenshots/touch-visualizer.png" alt="Live Touch Visualizer showing fingertips and rejected palm" /> |

---

## Why AirTouch?

Power users often end up buying and running two separate utilities (a multitouch gesture app + a window manager) or wrestling with cluttered legacy UIs. AirTouch unifies both into one lightweight, modern, security-audited native macOS app:

- **Built-in Trackpad Gestures (2–5 Fingers):** Taps, physical clicks, tip-taps (`1+1`, `2+1`, `3+1`), swipes, pinches, rotations, holds, and interactive Trackpad corner taps & clicks.
- **Magic Mouse & Standard Mouse:** Middle tap/click, multi-finger taps/clicks, tip-taps, 2- and 3-finger swipes, extra mouse buttons (`B3–B5`), and modifier clicks (`fn`, `⌃`, `⌥`, `⌘`).
- **Full Window Management:** 34 snap layouts (halves, quarters, thirds, two-thirds, sixths, maximize, center, resize, multi-display movement, 20-step undo), **Drag-to-Snap** with translucent glass preview, repeated snap cycling, customizable window gaps, and global keyboard hotkeys.
- **Rich Actions:** Mouse clicks, keyboard shortcuts (visual Apple keycap recorder), media & brightness controls, Mission Control / Exposé / Spaces, browser tab & navigation controls, launch apps, open URLs, run Apple Shortcuts, and safe Unicode text snippets.
- **Visual Rule Studio:** Two-column visual editor with **live 60fps hover gesture animations**, interactive corner picker, and per-rule modifier keys.
- **Smart Ergonomics:** Configurable **Palm Rejection**, live **Touch Visualizer**, haptic feedback (Light / Medium / Strong), optional HUD overlay, full-screen auto-pause, per-app exclusions, and automatic **macOS System Trackpad Conflict Detection**.
- **Portable Profiles:** Export/import JSON rule profiles with security review gates for external actions.
- **Bilingual UI:** Full native **English** and **Turkish** (`en.lproj` / `tr.lproj`) localization.

---

## Security & Privacy First

Because gesture and window tools require macOS **Accessibility** permission, AirTouch is built to be independently auditable rather than asking for blind trust:

- **Zero network access:** No `CFNetwork`, `Network.framework`, `WebKit`, or sockets linked into the binary.
- **Zero keystroke logging:** Never installs global keyboard `CGEventTap` masks (`keyDown`/`keyUp`/`flagsChanged`).
- **Secure Input Guard:** Automatically pauses whenever macOS activates Secure Event Input (password prompts, password managers, `sudo`).
- **Verified every build:** Run `./scripts/security_checks.sh` to verify all 22 binary & source invariants (Mach-O PIE, RPATH hygiene, zero network symbols, Clang Static Analyzer, Hardened Runtime, empty entitlements, and `0600` config permissions).

See [`SECURITY.md`](SECURITY.md) for the complete threat model and verification steps.

---

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Apple Silicon (`arm64`)** (for pre-built releases; or build from source with Swift 6 / Xcode Command Line Tools)
- **Accessibility permission** (`System Settings → Privacy & Security → Accessibility`)

---

## Installation

### Option 1: Download Pre-Built Beta Release (Fastest)

1. Download the latest `AirTouch-v2.0.0-macOS-arm64.zip` from the [**Releases**](https://github.com/anilatasever/AirTouch/releases) page.
2. Unzip and move `AirTouch.app` into `/Applications`.
3. **First Launch (Unsigned Indie Beta Notice):**
   AirTouch is currently an **unsigned open-source beta** while Early Supporters help fund the annual Apple Developer Program ($99/yr) for Developer ID Notarization. Because of macOS Gatekeeper, open it once using either method:
   - **System Settings:** Try opening `AirTouch.app` → open **System Settings → Privacy & Security** → scroll down and click **Open Anyway**.
   - **Terminal:**
     ```bash
     xattr -cr /Applications/AirTouch.app
     ```
4. Grant **Accessibility** permission when prompted inside AirTouch's onboarding screen.

### Option 2: Build from Source (Recommended for Developers)

Requires Xcode 16+ or Xcode Command Line Tools with Swift 6:

```bash
git clone https://github.com/anilatasever/AirTouch.git
cd AirTouch

# Optional: create a local self-signed certificate so macOS preserves Accessibility permission across rebuilds
./scripts/make_local_cert.sh

# Build hardened release bundle at build/AirTouch.app
./scripts/bundle.sh

# Optional: verify all 22 security & binary hardening invariants
./scripts/security_checks.sh

# Install to /Applications
cp -R build/AirTouch.app /Applications/
open /Applications/AirTouch.app
```

---

## Development & Testing

```bash
# Standard test suite (77 tests across 8 suites, warnings treated as errors)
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

---

## Support Development & Apple Notarization

AirTouch is independently built and maintained as free, open-source software under **GPLv3**.

If AirTouch saves you time every day, consider starring the repo or supporting development — our first community milestone is funding **Apple Developer Notarization ($99/year)** so everyone can install AirTouch with zero Gatekeeper warnings and automatic updates:

- **Star this repo** and share feedback in [Issues](https://github.com/anilatasever/AirTouch/issues) or [Discussions](https://github.com/anilatasever/AirTouch/discussions)!

---

## License

AirTouch is licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see [`LICENSE`](LICENSE) for details.

You are free to use, study, share, and modify AirTouch under the terms of GPLv3. Proprietary / closed-source redistribution is not permitted. For commercial or dual-licensing inquiries, please contact the maintainer.
