# Changelog

All notable changes to **AirTouch** are documented in this file.

## [Unreleased]

### Security
- **The on-disk settings file is now authenticated.** Every save also writes `config.json.hmac`, an HMAC-SHA256 of the exact bytes written, keyed by a random per-install secret stored in the login Keychain (generic password `io.github.anilatasever.airtouch.config-integrity`). If the MAC is missing or wrong at launch, the config goes through the same lock as an imported profile: rules that click, type, send keyboard shortcuts, open URLs, launch apps, run Shortcuts, quit apps, or close windows are disabled until confirmed, `launchAtLogin` / `windowHotkeysEnabled` / per-rule `overrideSystemConflict` are reset, and the user is told. Previously any same-user process without Accessibility permission could write enabled *Type Text* / *Open URL* / *Launch App* rules into `config.json` and have AirTouch run them with its Accessibility grant on the next launch.
- **Upgrading from 2.0.3 or earlier:** existing configs have no MAC yet, so on the first launch the rules above are switched off once (none are deleted; this includes the default middle-click rules) and can be turned back on with *Confirm & Enable*. The locked config is then saved and signed, so this happens only once.
- Imported profiles: *Mouse Click* rules are now locked until confirmed, and the per-rule `overrideSystemConflict` flag is reset on import and merge.
- `security_checks.sh`: Keychain APIs remain forbidden in `Sources/` except in `ConfigIntegrity.swift`, which may only read/add its single fixed generic-password item.

## [2.0.3] — 2026-12-09

### Security
- **Imported profiles can no longer silently bind destructive input.** Imported rules that send **keyboard shortcuts**, *Quit App*, or *Close Window* are now locked until confirmed, like Shortcuts / Open URL / Launch App / Type Text already were (e.g. a shared profile could previously map a 3-finger tap to ⌥⇧⌘⌫ "Empty Trash").
- **More protected apps:** Keychain Access, Passwords, System Settings, 1Password, Bitwarden, and KeePassXC are now treated like macOS authentication UI: no injected input, window manipulation, or quitting.
- The protected-app check is repeated at execution time, closing a window where focus could move to a protected app between gesture recognition and action execution.
- `security_checks.sh` now also scans sources for indirect network paths not visible in `otool -L` (`URLRequest`, `NSURLSession`, sockets, reachability, web views, remote `contentsOf:` reads).
- Release builds publish a signed **build-provenance attestation** (`gh attestation verify`); CI checkouts no longer persist the GitHub token; Dependabot keeps workflow actions updated.
- Landing page: strict Content-Security-Policy (no external resources, no network requests) and `no-referrer`.
- First-launch instructions now remove only the quarantine flag (`xattr -dr com.apple.quarantine`) instead of all extended attributes, and README documents checksum + provenance verification.

### Removed
- Homebrew cask template (`packaging/homebrew/`): AirTouch is distributed only via GitHub Releases.

## [2.0.2] — 2026-12-09

### Added
- **GitHub Actions CI** (`.github/workflows/ci.yml`): test matrix (default, ASan + UBSan, TSan) plus a hardened universal release build and `security_checks.sh` on every push and pull request; README badges now reflect real CI status.
- **CI-built releases** (`.github/workflows/release.yml`): publishing a GitHub release builds, verifies, and attaches the release zip + SHA-256 from GitHub's macOS runners.
- **Universal (Apple Silicon + Intel) builds** via `AIRTOUCH_UNIVERSAL=1` in `scripts/bundle.sh` / `scripts/package_release.sh`.
- **Homebrew cask** template (`packaging/homebrew/airtouch.rb`) and GitHub Sponsors `FUNDING.yml`.
- README **Known Limitations** section (private `MultitouchSupport.framework` dependency, unsigned beta).

### Fixed
- **No more silent settings loss:** if `config.json` cannot be decoded or validated (corruption, a newer/older schema, or a single invalid rule), the original file is now moved aside to `config.broken-<timestamp>-<id>.json` with its bytes untouched and the user is told where it is. If the file cannot be read *safely* (symlink, foreign owner, I/O error) AirTouch uses defaults in memory only and never writes to disk for that session. Previously defaults were loaded silently and the user's rules were overwritten on the next settings change.
- Recovered/default profiles now use the user's language instead of always Turkish.
- **Gesture input recovers automatically** after the multitouch bridge trips its ABI sanity guard (bounded: 3 attempts at 2 s / 5 s / 15 s, then it stays stopped so a genuine incompatibility never loops).
- Closed a theoretical shutdown race in `CMultitouchBridge.c` (status / in-flight handshake now uses `seq_cst`).
- *Type Text* no longer splits emoji or combining characters across synthetic key events.
- *Launch App*, *Open URL* and *Type Text* are now rate-limited per action type, so one no longer silently blocks another.
- `MultitouchSession.updateConfig` reports validation failures instead of silently dropping the change.

### Changed
- Bundle identifier changed from `com.local.airtouch` to `io.github.anilatasever.airtouch` ahead of notarization. **macOS will ask for Accessibility permission again once** after updating; the old entry in *Privacy & Security → Accessibility* can be removed.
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
