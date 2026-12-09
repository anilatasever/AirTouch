#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$ROOT_DIR/build/AirTouch.app"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT_DIR/Support/Info.plist")"
if [[ "${AIRTOUCH_UNIVERSAL:-0}" == "1" ]]; then
    ARCH="universal"
else
    ARCH="$(uname -m)"
fi
ARCHIVE_NAME="AirTouch-v${VERSION}-macOS-${ARCH}.zip"
ARCHIVE_PATH="$DIST_DIR/$ARCHIVE_NAME"
CHECKSUM_PATH="${ARCHIVE_PATH}.sha256"

# Default to reproducible ad-hoc signing for unsigned public beta builds unless
# AIRTOUCH_SIGN_IDENTITY is explicitly set (e.g. "Developer ID Application: ...").
export AIRTOUCH_SIGN_IDENTITY="${AIRTOUCH_SIGN_IDENTITY:--}"

echo "=== Packaging AirTouch v${VERSION} (${ARCH}) ==="
echo "Signing identity: $AIRTOUCH_SIGN_IDENTITY"

"$ROOT_DIR/scripts/bundle.sh"
"$ROOT_DIR/scripts/security_checks.sh"

mkdir -p "$DIST_DIR"
rm -f "$ARCHIVE_PATH" "$CHECKSUM_PATH"

echo "Creating zip archive (preserving macOS bundle metadata)..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ARCHIVE_PATH"

(cd "$DIST_DIR" && shasum -a 256 "$ARCHIVE_NAME" > "$(basename "$CHECKSUM_PATH")")

echo ""
echo "Release artifact ready:"
echo "  Archive:  $ARCHIVE_PATH"
echo "  SHA-256:  $(cat "$CHECKSUM_PATH")"
