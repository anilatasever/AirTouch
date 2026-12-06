#!/usr/bin/env bash
set -euo pipefail
umask 077

CERT_NAME="AirTouch Local Signing"

echo "This script creates a local self-signed Code Signing certificate named:"
echo "  '$CERT_NAME'"
echo "in your Login Keychain so macOS Accessibility permissions persist across rebuilds."
echo ""
read -r -p "Proceed and add certificate to Login Keychain? [y/N] " REPLY
if [[ ! "$REPLY" =~ ^[Yy]$ ]]; then
    echo "Aborted. scripts/bundle.sh will continue using ad-hoc ('-') signing."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Generate per-run random ephemeral PKCS#12 password stored in a 0600 file
openssl rand -hex 32 > "$TMP_DIR/pass.txt"

cat > "$TMP_DIR/cert.cfg" <<EOF
[ req ]
default_bits       = 2048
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

openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$TMP_DIR/key.pem" \
    -out "$TMP_DIR/cert.pem" \
    -days 3650 \
    -config "$TMP_DIR/cert.cfg"

openssl pkcs12 -export \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -out "$TMP_DIR/identity.p12" \
    -passout "file:$TMP_DIR/pass.txt"

PASS_VAL="$(cat "$TMP_DIR/pass.txt")"
security import "$TMP_DIR/identity.p12" \
    -k "$HOME/Library/Keychains/login.keychain-db" \
    -P "$PASS_VAL" \
    -T /usr/bin/codesign
unset PASS_VAL

security add-trusted-cert -p codeSign \
    -k "$HOME/Library/Keychains/login.keychain-db" \
    "$TMP_DIR/cert.pem"

echo "Done! Next time you run ./scripts/bundle.sh, it will automatically sign with '$CERT_NAME'."
