#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${1:-default}"

PLUGIN_ARGS=()
CLT_TESTING_PLUGINS="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
if [[ -d "$CLT_TESTING_PLUGINS" ]]; then
    PLUGIN_ARGS+=(-Xswiftc -plugin-path -Xswiftc "$CLT_TESTING_PLUGINS")
fi

SANDBOX_ARGS=()
if [[ "${AIRTOUCH_DISABLE_SANDBOX:-0}" == "1" ]]; then
    SANDBOX_ARGS+=(--disable-sandbox)
fi

run_suite() {
    local label="$1"
    shift
    echo "=== Running Swift tests ($label) ==="
    swift test --package-path "$ROOT_DIR" \
        ${SANDBOX_ARGS[@]+"${SANDBOX_ARGS[@]}"} \
        -Xswiftc -warnings-as-errors \
        ${PLUGIN_ARGS[@]+"${PLUGIN_ARGS[@]}"} \
        "$@"
}

case "$MODE" in
    default)
        run_suite "default"
        ;;
    asan)
        run_suite "ASan + UBSan" --sanitize address --sanitize undefined
        ;;
    tsan)
        run_suite "TSan" --sanitize thread
        ;;
    all)
        run_suite "ASan + UBSan" --sanitize address --sanitize undefined
        run_suite "TSan" --sanitize thread
        ;;
    *)
        echo "Usage: $0 [default|asan|tsan|all]" >&2
        exit 2
        ;;
esac
