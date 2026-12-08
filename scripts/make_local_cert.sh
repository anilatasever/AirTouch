#!/usr/bin/env bash
set -euo pipefail
umask 077

CERT_NAME="AirTouch Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Prevent duplicate ambiguous signing identities in Login Keychain
if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -Fq "\"$CERT_NAME\""; then
    echo "Signing identity '$CERT_NAME' already exists in Login Keychain. Nothing to do."
    exit 0
fi

echo "This script creates a local self-signed Code Signing certificate (RSA-3072 / SHA-256) named:"
echo "  '$CERT_NAME'"
echo "in your Login Keychain (non-extractable private key, NO silent auto-allow ACL)."
echo "SECURITY NOTE: Keychain will prompt for your approval whenever signing so no background"
echo "process can silently sign a Trojan binary to hijack AirTouch's Accessibility permission."
echo "When prompted during signing, click 'Allow' (NOT 'Always Allow')."
echo ""
read -r -p "Proceed and add certificate to Login Keychain? [y/N] " REPLY
if [[ ! "$REPLY" =~ ^[Yy]$ ]]; then
    echo "Aborted. scripts/bundle.sh will continue using ad-hoc ('-') signing."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
chmod 700 "$TMP_DIR"

cleanup() {
    for f in "$TMP_DIR/key.pem" "$TMP_DIR/identity.p12" "$TMP_DIR/pass.txt"; do
        if [[ -f "$f" ]]; then
            # Best-effort zero-overwrite before unlink
            dd if=/dev/zero of="$f" bs=4096 count=1 conv=notrunc 2>/dev/null || true
            rm -f "$f"
        fi
    done
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT INT TERM

# Generate per-run random ephemeral PKCS#12 password stored in a 0600 file
openssl rand -hex 32 > "$TMP_DIR/pass.txt"
chmod 600 "$TMP_DIR/pass.txt"

cat > "$TMP_DIR/cert.cfg" <<EOF
[ req ]
default_bits       = 3072
distinguished_name = req_dn
x509_extensions    = codesign_ext
prompt             = no

[ req_dn ]
CN = $CERT_NAME

[ codesign_ext ]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF

openssl req -x509 -newkey rsa:3072 -sha256 -nodes \
    -keyout "$TMP_DIR/key.pem" \
    -out "$TMP_DIR/cert.pem" \
    -days 3650 \
    -config "$TMP_DIR/cert.cfg"
chmod 600 "$TMP_DIR/key.pem"

openssl pkcs12 -export \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -out "$TMP_DIR/identity.p12" \
    -passout "file:$TMP_DIR/pass.txt"
chmod 600 "$TMP_DIR/identity.p12"

# Import via `security -i` stdin (keeps PKCS#12 passphrase out of process argv / ps aux).
# `-x` marks the imported private key non-extractable inside Keychain.
# Deliberately OMIT `-T /usr/bin/codesign` and `-A` so NO unauthorized local process can silently
# invoke `codesign` with this identity to hijack AirTouch's macOS Accessibility (TCC) grant!
PASS_VAL="$(cat "$TMP_DIR/pass.txt")"
IMPORT_OUT="$(security -i <<EOF 2>&1
import "$TMP_DIR/identity.p12" -k "$KEYCHAIN" -f pkcs12 -x -P "$PASS_VAL"
EOF
)"
unset PASS_VAL

if echo "$IMPORT_OUT" | grep -qiE "error|returned [1-9]"; then
    echo "ERROR: Keychain import failed:" >&2
    echo "$IMPORT_OUT" >&2
    exit 1
fi

security add-trusted-cert -p codeSign \
    -k "$KEYCHAIN" \
    "$TMP_DIR/cert.pem"

echo "Done! Next time you run ./scripts/bundle.sh, it will automatically sign with '$CERT_NAME'."
