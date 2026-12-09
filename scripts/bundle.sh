#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AirTouch"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "[1/5] Building $APP_NAME (release, warnings-as-errors)..."
cd "$ROOT_DIR"
SANDBOX_ARGS=()
if [[ "${AIRTOUCH_DISABLE_SANDBOX:-0}" == "1" ]]; then
    SANDBOX_ARGS+=(--disable-sandbox)
fi
# AIRTOUCH_UNIVERSAL=1 builds a universal (arm64 + x86_64) binary so Intel Macs are supported.
ARCH_ARGS=()
if [[ "${AIRTOUCH_UNIVERSAL:-0}" == "1" ]]; then
    ARCH_ARGS+=(--arch arm64 --arch x86_64)
    echo "      Universal build: arm64 + x86_64"
fi
swift build -c release ${SANDBOX_ARGS[@]+"${SANDBOX_ARGS[@]}"} ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} -Xswiftc -warnings-as-errors

BIN_DIR="$(swift build -c release ${SANDBOX_ARGS[@]+"${SANDBOX_ARGS[@]}"} ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "ERROR: Compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "[2/5] Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod 755 "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Support/Info.plist" "$CONTENTS_DIR/Info.plist"
if [[ -f "$ROOT_DIR/Support/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Support/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

# Strip local/debug symbols to reduce attack surface and remove internal symbol names
strip -x "$MACOS_DIR/$APP_NAME"

# Strip unneeded LC_RPATH entries safely (quote-safe even for paths with spaces).
# `sort -u` because universal binaries list each slice's RPATHs separately, while a single
# `install_name_tool -delete_rpath` call removes the entry from every slice at once.
while IFS= read -r RPATH; do
    if [[ -n "$RPATH" && "$RPATH" != "/usr/lib/swift" ]]; then
        install_name_tool -delete_rpath "$RPATH" "$MACOS_DIR/$APP_NAME"
    fi
done < <(otool -l "$MACOS_DIR/$APP_NAME" | awk '/cmd LC_RPATH/{getline; getline; sub(/^[ \t]*path /, ""); sub(/ \(offset [0-9]+\)$/, ""); print}' | sort -u)

# Copy localization resources directly into Contents/Resources for standard macOS lookup
cp -R "$ROOT_DIR/Sources/AirTouchApp/Resources/tr.lproj" "$RESOURCES_DIR/"
cp -R "$ROOT_DIR/Sources/AirTouchApp/Resources/en.lproj" "$RESOURCES_DIR/"

# Also copy SwiftPM resource bundle if generated
SPM_BUNDLE="$BIN_DIR/${APP_NAME}_${APP_NAME}App.bundle"
if [[ -d "$SPM_BUNDLE" ]]; then
    cp -R "$SPM_BUNDLE" "$RESOURCES_DIR/"
fi

# Ensure no group/world-writable files exist anywhere inside the app bundle
chmod -R go-w "$APP_BUNDLE"

echo "[3/5] Selecting code signing identity..."
SIGN_IDENTITY="${AIRTOUCH_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    CERT_MATCH_COUNT="$(security find-identity -v -p codesigning 2>/dev/null | grep -c '"AirTouch Local Signing"' || true)"
    if [[ "$CERT_MATCH_COUNT" -eq 1 ]]; then
        SIGN_IDENTITY="AirTouch Local Signing"
    else
        SIGN_IDENTITY="-"
    fi
fi
echo "      Using signing identity: $SIGN_IDENTITY"

echo "[4/5] Signing inside-out with Hardened Runtime and empty entitlements..."
if [[ -d "$RESOURCES_DIR/${APP_NAME}_${APP_NAME}App.bundle" ]]; then
    codesign \
        --force \
        --sign "$SIGN_IDENTITY" \
        "$RESOURCES_DIR/${APP_NAME}_${APP_NAME}App.bundle"
fi
codesign \
    --force \
    --options runtime \
    --entitlements "$ROOT_DIR/Support/AirTouch.entitlements" \
    --sign "$SIGN_IDENTITY" \
    "$APP_BUNDLE"

echo "[5/5] Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
codesign -dvvv --entitlements - "$APP_BUNDLE" 2>&1 | grep -E "Identifier=|Flags=|Authority=|TeamIdentifier=|Signature=" || true

echo "Done: $APP_BUNDLE"
