#!/bin/sh
# Creates the release signing key of the phone app, once -> android/signing/
#
# This key signs every APK that is ever published. If it is lost, updates can no longer be installed over the
# app on people's phones, because the signatures differ. Do not forget to back it up.
#
# - An existing key is never touched or overwritten.
# - The password is random and is only written to release.properties (readable by the owner only, 0600).
# - android/signing/ is in .gitignore and must never enter the repository.
#
# Needs openssl and a JDK (see tools/env.sh).
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
SIGNING="$ROOT/android/signing"
KEYSTORE="$SIGNING/release.keystore"
PROPERTIES="$SIGNING/release.properties"
ALIAS="pocketbridge"

if [ -f "$KEYSTORE" ] || [ -f "$PROPERTIES" ]; then
    echo "== STOP: there already is a release key in $SIGNING. Nothing was overwritten."
    exit 0
fi
require_jdk

umask 077
mkdir -p "$SIGNING"
# Letters and digits only, so that neither the properties file nor the shell needs any escaping.
PASSWORD="$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | cut -c1-32)"
[ ${#PASSWORD} -ge 24 ] || { echo "== ERROR: could not generate a password"; exit 1; }

PB_PASSWORD="$PASSWORD" "$JAVA_HOME/bin/keytool" -genkeypair -v \
    -keystore "$KEYSTORE" \
    -storepass:env PB_PASSWORD \
    -keypass:env PB_PASSWORD \
    -alias "$ALIAS" \
    -keyalg RSA \
    -keysize 4096 \
    -sigalg SHA384withRSA \
    -validity 10000 \
    -dname "CN=PocketBridge, O=PocketBridge, OU=Android" >/dev/null 2>&1 \
    || { echo "== ERROR: keytool could not create the key"; exit 1; }
printf 'storePassword=%s\nkeyAlias=%s\nkeyPassword=%s\n' "$PASSWORD" "$ALIAS" "$PASSWORD" > "$PROPERTIES"
unset PASSWORD PB_PASSWORD

echo "== Release key created:"
echo "   $KEYSTORE"
echo "   $PROPERTIES"
echo "== Back them up: without these two files no future update can be published."
