#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/AirTouch.app"
BIN_PATH="$APP_BUNDLE/Contents/MacOS/AirTouch"

FAILURES=0

pass() { echo "[PASS] $1"; }
fail() { echo "[FAIL] $1" >&2; FAILURES=$((FAILURES + 1)); }

echo "=== AirTouch Deep Security & Hardening Verification ==="

if [[ ! -f "$BIN_PATH" ]]; then
    fail "Release bundle binary missing ($BIN_PATH). Run ./scripts/bundle.sh first."
    exit 1
fi

# 1. Mach-O PIE & ARM64 check (every architecture slice must be PIE; universal binaries allowed)
HEADER_ROWS="$(otool -arch all -hv "$BIN_PATH" | grep -E "MH_MAGIC" || true)"
ARCHS="$(lipo -archs "$BIN_PATH" 2>/dev/null || echo unknown)"
if [[ -n "$HEADER_ROWS" ]] \
    && echo "$HEADER_ROWS" | grep -q "ARM64" \
    && ! echo "$HEADER_ROWS" | grep -vq "PIE"; then
    pass "Mach-O binary ($ARCHS) contains ARM64 and every slice has PIE enabled"
else
    fail "Mach-O binary ($ARCHS) missing ARM64 slice or PIE flag on a slice"
fi

# 2. LC_RPATH hygiene (space-safe; no @loader_path, @executable_path, or CLT build-machine paths)
BAD_RPATHS="$(otool -l "$BIN_PATH" | awk '/cmd LC_RPATH/{getline; getline; sub(/^[ \t]*path /, ""); sub(/ \(offset [0-9]+\)$/, ""); print}' | grep -v '^/usr/lib/swift$' || true)"
if [[ -n "$BAD_RPATHS" ]]; then
    fail "Unexpected LC_RPATH entries present (rpath hijack surface): $BAD_RPATHS"
else
    pass "No unsafe LC_RPATH entries (@loader_path / build paths stripped)"
fi

# 3. Zero network, web, or scripting frameworks linked
LINKED="$(otool -L "$BIN_PATH")"
if echo "$LINKED" | grep -qiE "CFNetwork|Network\.framework|libnetwork|WebKit|JavaScriptCore"; then
    fail "Unexpected network/web framework linked in binary!"
    echo "$LINKED" | grep -iE "CFNetwork|Network\.framework|libnetwork|WebKit|JavaScriptCore"
else
    pass "Zero network/web frameworks linked (otool -L)"
fi

# 4. Zero forbidden shell, process, or raw socket C symbols in undefined imports
SYMS="$(nm -u "$BIN_PATH")"
if echo "$SYMS" | grep -qE "(^| )_(system|popen|execl|execv|execvp|execve|posix_spawn|posix_spawnp|fork|vfork|socket|connect|getaddrinfo)$"; then
    fail "Forbidden raw process/shell/socket C symbol imported!"
    echo "$SYMS" | grep -E "(^| )_(system|popen|execl|execv|execvp|execve|posix_spawn|posix_spawnp|fork|vfork|socket|connect|getaddrinfo)$"
else
    pass "No forbidden C shell/process/socket symbols imported"
fi

# 5. Zero forbidden shell, AppleScript, network, IPC listener, pasteboard, HID-open, or logging APIs in Sources/
FORBIDDEN_PATTERN="((^|[^A-Za-z0-9_])/bin/(sh|zsh|bash)\b|NSTask|NSAppleScript|URLSession|NWConnection|CFStreamCreatePair|IOHIDManagerOpen|NSPasteboard|CFMessagePortCreateLocal|NSXPCListener|NSDistributedNotificationCenter|\b(print|debugPrint|NSLog|os_log)\s*\(|dlopen\([^k])"
# Indirect network paths that do not show up in `otool -L` (Foundation loads CFNetwork lazily):
# URL loading APIs, sockets, reachability/path monitors, web views, and remote `contentsOf:` reads.
FORBIDDEN_PATTERN="${FORBIDDEN_PATTERN}|URLRequest|NSURLConnection|NSURLSession|CFSocket|CFHost|SCNetworkReachability|NWPathMonitor|NWListener|NWBrowser|WKWebView|SFSafariViewController|contentsOf: *URL\(string"
if grep -rnE "$FORBIDDEN_PATTERN" "$ROOT_DIR/Sources" >/dev/null 2>&1; then
    fail "Forbidden shell/network/IPC/pasteboard/AppleScript/HID-open/logging pattern found in Sources/"
    grep -rnE "$FORBIDDEN_PATTERN" "$ROOT_DIR/Sources"
else
    pass "Zero forbidden shell, IPC, pasteboard, AppleScript, network, HID-open, or logging calls in Sources/"
fi

# 5b. Keychain access is confined to the config-integrity key (ConfigIntegrity.swift), one generic-password
#     item with a fixed service name. Everything else in Sources/ stays Keychain-free.
KEYCHAIN_PATTERN="SecItem(CopyMatching|Add|Update|Delete)|SecKeychain[A-Za-z]*\\(|SecAccess[A-Za-z]*\\(|kSecClass(InternetPassword|Certificate|Key|Identity)\\b"
INTEGRITY_FILE="$ROOT_DIR/Sources/AirTouchCore/ConfigIntegrity.swift"
KEYCHAIN_OUTSIDE="$(grep -rnE "$KEYCHAIN_PATTERN" "$ROOT_DIR/Sources" | grep -v "^$INTEGRITY_FILE:" || true)"
if [[ -n "$KEYCHAIN_OUTSIDE" ]]; then
    fail "Keychain API used outside ConfigIntegrity.swift"
    echo "$KEYCHAIN_OUTSIDE"
elif [[ -f "$INTEGRITY_FILE" ]] && \
     grep -qE "SecItem(Update|Delete)|SecKeychain|SecAccess|kSecClass(InternetPassword|Certificate|Key|Identity)\b|kSecMatchLimitAll" "$INTEGRITY_FILE"; then
    fail "ConfigIntegrity.swift uses Keychain APIs beyond read/add of its own generic-password item"
elif [[ -f "$INTEGRITY_FILE" ]] && \
     [[ "$(grep -c "kSecClass as String: kSecClassGenericPassword" "$INTEGRITY_FILE")" -eq 1 ]] && \
     grep -q 'static let service = "io.github.anilatasever.airtouch.config-integrity"' "$INTEGRITY_FILE"; then
    pass "Keychain use confined to one fixed generic-password item (config integrity key)"
else
    fail "ConfigIntegrity.swift missing or not pinned to its fixed generic-password item"
fi

# 6. Zero global keyboard CGEventTap masks (both fully-qualified and shorthand in ClickTap.swift)
if grep -rnE "CGEventType\.(keyDown|keyUp|flagsChanged)" "$ROOT_DIR/Sources" >/dev/null 2>&1 || \
   grep -nE "\.(keyDown|keyUp|flagsChanged)\b" "$ROOT_DIR/Sources/AirTouchSystem/ClickTap.swift" >/dev/null 2>&1; then
    fail "Global keyboard CGEventTap mask detected!"
else
    pass "Zero global keyboard CGEventTap masks in Sources/ and ClickTap.swift"
fi

# 7. Verify Process() only launches /usr/bin/shortcuts with "--" and read-only "/" cwd (never /tmp)
PROC_LINES="$(grep -rn "Process()" "$ROOT_DIR/Sources" || true)"
PROC_COUNT="$(echo "$PROC_LINES" | sed '/^$/d' | wc -l | tr -d ' ')"
if [[ "$PROC_COUNT" -le 1 ]]; then
    if [[ "$PROC_COUNT" -eq 0 ]] || grep -rn '"/usr/bin/shortcuts"' "$ROOT_DIR/Sources" >/dev/null 2>&1; then
        if [[ "$PROC_COUNT" -eq 0 ]] || grep -rn '"run", "--"' "$ROOT_DIR/Sources" >/dev/null 2>&1; then
            if grep -rn 'currentDirectoryURL.*"/tmp"' "$ROOT_DIR/Sources" >/dev/null 2>&1; then
                fail "Process() uses world-writable /tmp as working directory!"
            else
                pass "Process() strictly restricted to /usr/bin/shortcuts with '--' separator and non-/tmp cwd ($PROC_COUNT site)"
            fi
        else
            fail "Process() invocation missing '--' option separator!"
        fi
    else
        fail "Process() does not use fixed /usr/bin/shortcuts path!"
    fi
else
    fail "Unexpected number of Process() sites ($PROC_COUNT)"
    echo "$PROC_LINES"
fi

# 8. Verify TOCTOU-safe descriptor I/O (O_CLOEXEC, openat, renameat) & Secure Event Input guard
if grep -q "O_CLOEXEC" "$ROOT_DIR/Sources/AirTouchCore/ConfigStore.swift" && \
   grep -q "openat(" "$ROOT_DIR/Sources/AirTouchCore/ConfigStore.swift" && \
   grep -q "renameat(" "$ROOT_DIR/Sources/AirTouchCore/ConfigStore.swift"; then
    pass "ConfigStore uses descriptor-relative openat/renameat with O_CLOEXEC"
else
    fail "ConfigStore missing openat/renameat/O_CLOEXEC TOCTOU hardening!"
fi

if grep -rn "IsSecureEventInputEnabled" "$ROOT_DIR/Sources/AirTouchSystem" >/dev/null 2>&1; then
    pass "macOS Secure Event Input guard (IsSecureEventInputEnabled) active in AirTouchSystem"
else
    fail "Missing macOS Secure Event Input guard!"
fi

if grep -rnE "AXUIElementSetMessagingTimeout\s*\(\s*systemWide" "$ROOT_DIR/Sources" >/dev/null 2>&1; then
    fail "AXUIElementSetMessagingTimeout applied to systemWide (mutates global AX timeout)!"
else
    pass "AXUIElementSetMessagingTimeout is strictly per-element (never overrides systemWide)"
fi

if grep -v '^[[:space:]]*#' "$ROOT_DIR/scripts/make_local_cert.sh" | grep -nE "(-T[[:space:]]+/usr/bin/codesign|[[:space:]]-A([[:space:]]|$))" >/dev/null 2>&1; then
    fail "make_local_cert.sh grants silent Keychain ACL (-T /usr/bin/codesign or -A)!"
else
    if grep -v '^[[:space:]]*#' "$ROOT_DIR/scripts/make_local_cert.sh" | grep -qE "import .* -x "; then
        pass "make_local_cert.sh enforces non-extractable (-x) key with NO silent Keychain signing ACL"
    else
        fail "make_local_cert.sh missing non-extractable (-x) private key flag!"
    fi
fi

# 9. Verify single unsafe C bridge boundary
UNSAFE_SWIFT="$(grep -rnE "dlopen|dlsym|UnsafeMutablePointer|UnsafeRawPointer" "$ROOT_DIR/Sources/AirTouchCore" "$ROOT_DIR/Sources/AirTouchApp" 2>/dev/null || true)"
if [[ -n "$UNSAFE_SWIFT" ]]; then
    fail "Raw pointer/dlopen found outside CMultitouchBridge/AirTouchSystem!"
    echo "$UNSAFE_SWIFT"
else
    pass "No dlopen/dlsym/raw pointers in AirTouchCore or AirTouchApp"
fi

# 10. Clang Static Analyzer + pedantic warnings + stack protector on CMultitouchBridge.c
SDK_PATH="$(xcrun --show-sdk-path)"
CSA_TMP="$(mktemp -t airtouch_csa.XXXXXX)"
ANALYZE_OUT="$(clang --analyze -Xanalyzer -analyzer-output=text \
    -Wall -Wextra -Wconversion -Wshadow -Wformat=2 -Wstrict-prototypes -Wundef \
    -fstack-protector-strong \
    -isysroot "$SDK_PATH" \
    -I"$ROOT_DIR/Sources/CMultitouchBridge/include" \
    "$ROOT_DIR/Sources/CMultitouchBridge/CMultitouchBridge.c" \
    -o "$CSA_TMP" 2>&1 || true)"
rm -f "$CSA_TMP"
if [[ -n "$ANALYZE_OUT" ]]; then
    fail "Clang Static Analyzer reported findings on CMultitouchBridge.c:"
    echo "$ANALYZE_OUT"
else
    pass "Clang Static Analyzer + pedantic C warnings: 0 findings on CMultitouchBridge.c"
fi

# 11. Verify code signature, Hardened Runtime, strictly empty entitlements, and bundle permissions
if codesign --verify --deep --strict "$APP_BUNDLE" >/dev/null 2>&1; then
    pass "codesign --verify --deep --strict passed"
else
    fail "codesign verification failed"
fi

SIGN_INFO="$(codesign -dvvv --entitlements - "$APP_BUNDLE" 2>&1 || true)"
if echo "$SIGN_INFO" | grep -qE "flags=0x[0-9a-f]+\([^)]*runtime[^)]*\)"; then
    pass "Hardened Runtime flag enabled"
else
    fail "Hardened Runtime flag missing in signature"
fi

if echo "$SIGN_INFO" | grep -q "^\[Dict\]$" && ! echo "$SIGN_INFO" | grep -q "\[Key\]"; then
    pass "Entitlements are strictly empty"
else
    fail "Unexpected non-empty entitlements in signature"
fi

WRITABLE_BUNDLE="$(find "$APP_BUNDLE" -perm +0022 2>/dev/null || true)"
if [[ -n "$WRITABLE_BUNDLE" ]]; then
    fail "Group/world-writable files found inside AirTouch.app bundle!"
    echo "$WRITABLE_BUNDLE"
else
    pass "Zero group/world-writable files in AirTouch.app bundle"
fi

# 12. Verify Info.plist has no URL schemes, AppleScript, or unexpected privacy usage keys, and AppIcon is bundled
if grep -qE "CFBundleURLTypes|NSAppleScriptEnabled|NSCameraUsageDescription|NSMicrophoneUsageDescription|NSAppleEventsUsageDescription" "$APP_BUNDLE/Contents/Info.plist"; then
    fail "Unexpected external entry point or unneeded usage key in Info.plist"
else
    pass "Info.plist has no URL schemes, AppleScript, or unneeded privacy entry points"
fi

if [[ -f "$APP_BUNDLE/Contents/Resources/AppIcon.icns" ]] && grep -q "<string>AppIcon</string>" "$APP_BUNDLE/Contents/Info.plist"; then
    pass "Custom AppIcon.icns bundled and referenced in Info.plist"
else
    fail "Missing AppIcon.icns or CFBundleIconFile entry in Info.plist"
fi

if strings "$BIN_PATH" | grep -q "/Users/"; then
    fail "Local filesystem user path leaked in Release binary!"
else
    pass "Zero local user filesystem paths leaked in Release binary"
fi

# 12. If config exists, verify 0600 permissions
CONFIG_PATH="$HOME/Library/Application Support/AirTouch/config.json"
if [[ -f "$CONFIG_PATH" ]]; then
    PERMS="$(stat -f '%Lp' "$CONFIG_PATH")"
    if [[ "$PERMS" == "600" ]]; then
        pass "config.json permissions are strictly 0600"
    else
        fail "config.json permissions are $PERMS (expected 600)"
    fi
else
    pass "config.json not yet created (will be enforced to 0600 on save)"
fi

# 13. If AirTouch is currently running, check lsof -i is empty
PIDS="$(pgrep -x AirTouch 2>/dev/null || true)"
if [[ -n "$PIDS" ]]; then
    for PID in $PIDS; do
        NET_OPEN="$(lsof -nP -i -a -p "$PID" 2>/dev/null || true)"
        if [[ -n "$NET_OPEN" ]]; then
            fail "Running AirTouch (PID $PID) has open network sockets!"
            echo "$NET_OPEN"
        else
            pass "Running AirTouch (PID $PID) has zero network sockets (lsof -i)"
        fi
    done
else
    pass "AirTouch not currently running (run lsof -i check during manual test)"
fi

echo "=================================================="
if [[ "$FAILURES" -eq 0 ]]; then
    echo "ALL SECURITY CHECKS PASSED."
    exit 0
else
    echo "$FAILURES SECURITY CHECK(S) FAILED." >&2
    exit 1
fi
