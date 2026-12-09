# Changelog

All notable changes to **AirTouch** are documented in this file.

## [Unreleased]

### Added
- **GitHub Actions CI** (`.github/workflows/ci.yml`): test matrix (default, ASan + UBSan, TSan) plus a hardened universal release build and `security_checks.sh` on every push and pull request; README badges now reflect real CI status.
- **CI-built releases** (`.github/workflows/release.yml`): pushing a `v*` tag builds, verifies, and uploads the release zip + SHA-256 from GitHub's macOS runners.
- **Universal (Apple Silicon + Intel) builds** via `AIRTOUCH_UNIVERSAL=1` in `scripts/bundle.sh` / `scripts/package_release.sh`.
- **Homebrew cask** template (`packaging/homebrew/airtouch.rb`) and GitHub Sponsors `FUNDING.yml`.
- README **Known Limitations** section (private `MultitouchSupport.framework` dependency, unsigned beta).

### Changed
- `security_checks.sh` check #1 now accepts universal binaries and requires PIE on every architecture slice.
- Default localization / development region changed from Turkish to English, so users with other system languages get English instead of Turkish.
- Reworded "security audit" to "automated hardening checks" and made the comparison table fairer (added Rectangle).
- Documented the concurrency invariants behind each `@unchecked Sendable` / `nonisolated(unsafe)` declaration.
- Removed the dual-licensing note, which conflicted with GPLv3-only contributions.

## [2.0.1] — 2026-12-09

### Added
- **One-Click Workflow Presets** (`AirTouchPreset`): 4 macOS-conflict-free preset packs (*Browser Power User*, *Window Tiling Pro*, *Developer & Productivity*, *Media & Desk Controls*) accessible from the Trackpad rules menu and General → Profiles.
- **Automated Release Packager** (`scripts/package_release.sh`) producing verified `.zip` + `.sha256` bundles.
- **Full Turkish Documentation** (`README.tr.md`), contributor guidelines (`CONTRIBUTING.md`), and structured GitHub Issue/PR templates.
- **Bilingual GitHub Pages Landing Page** (`docs/index.html`) with Retina screenshot gallery, lightbox viewer, and 1280×640 OpenGraph social preview card (`docs/social-preview.png`).

### Fixed
- Fixed status pill overlay in **Live Touch Studio** (`TouchVisualizerView`) overlapping the `Top-Left` corner zone label by centering status badges cleanly along the top edge.
- Fixed text truncation on `Bottom-Left Quarter` and `Bottom-Right Quarter` buttons in **Window Management** (`WindowSettingsView`).
- Cleaned up Window Management screen title branding across English and Turkish localizations.

### Security
- Hardened `SecurityContextGuard.isSafeLaunchTarget` to reject `.app` launch targets located inside shared world-writable temporary directories (`/tmp`, `/private/tmp`, `/var/tmp`) and bundle IDs with surrounding whitespace.
- Added automated unit tests covering `/tmp` bundle rejection and all 4 workflow preset security/conflict invariants.

## [2.0.0] — 2026-12-09

### Added
- Initial public open-source release under **GNU GPL v3.0**.
- Native Swift 6 + SwiftUI architecture with lock-free C multitouch bridge (`CMultitouchBridge.c`).
- Full 2–5 finger Trackpad gestures, interactive corner zones, Magic Mouse gestures, mouse buttons (`B3–B5`), and modifier clicks.
- 34 Window Management snap layouts, Drag-to-Snap translucent preview, repeat cycling, multi-monitor support, 20-step undo, and global Carbon hotkeys.
- Visual two-column Rule Studio with live 60fps hover gesture animations and Apple keycap shortcut recorder.
- Live Touch Visualizer with configurable Palm & Typing Guard and macOS System Trackpad Conflict Detection.
- 22-check automated security & binary hardening verification (`scripts/security_checks.sh`) and 77 tests across 8 suites.
