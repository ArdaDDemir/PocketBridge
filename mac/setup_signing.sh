#!/bin/sh
# Creates (once) a local, self-signed code-signing identity in the login keychain.
#
# Why: ad-hoc signatures change with every build, so macOS treats each build as a new app and
# asks again for Keychain access and the Bluetooth permission. A stable identity keeps them.
# The certificate is only valid on this Mac and is trusted by nothing else.
#
# mac/build_mac.sh calls this script. It needs only tools that come with macOS and writes only to the login
# keychain; temporary files are removed at the end.
#
# Remove: security delete-identity -c "PocketBridge Local Signing"
set -e
NAME="PocketBridge Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "== Signing identity already exists: $NAME"
    exit 0
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF

# One-off transport password for the PKCS#12 file; the key then lives only in the keychain.
PASS=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" 2>/dev/null
/usr/bin/openssl pkcs12 -export -out "$TMP/id.p12" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$NAME" -passout "pass:$PASS" 2>/dev/null
# -T names codesign as the program that may use the key. macOS still asks once: the key also has a "partition list"
# of signers whose programs may use it, and adding Apple to that list takes the password of the keychain.
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "== Signing identity created: $NAME"
echo "   When codesign uses it for the first time, macOS asks for the password of your Mac. Click \"Always Allow\"."
