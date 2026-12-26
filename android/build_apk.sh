#!/bin/sh
# Builds and signs the phone app -> build/android/PocketBridge.apk
#
# Uses only python3 and the command line tools of the Android SDK and the JDK (see tools/env.sh): aapt2, javac,
# d8, zipalign and apksigner. No Gradle, no downloads. Writes only to build/android/; temporary files go to
# /tmp and are removed at the end.
#
# - Version name: the file VERSION in the root folder, which the Mac build reads as well.
# - Version code: minutes since 2026-01-01 UTC, so it always grows. It is also written to
#   build/android/PocketBridge.version; the Mac app compares it to decide whether the phone needs an update.
# - Signature: android/signing/release.keystore if it exists (android/create_release_key.sh creates it).
#   Otherwise a debug key in build/android/, for development builds that must not be published.
# - PB_SKIP_L10N_CHECK=1 builds in spite of translation errors (not for a release).
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
require_jdk
require_build_tools
require_platform

SRC="$ROOT/android/app/src/main"
OUT="$ROOT/build/android"
VERSION_CODE="$(new_version_code)"

FINAL_APK="$OUT/PocketBridge.apk"
mkdir -p "$OUT"

WORK="$(mktemp -d /tmp/pocketbridge-apk.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
TEXTS="$WORK/res-gen" # the translated texts as Android resources
RES_ZIP="$WORK/res.zip"
TEXTS_ZIP="$WORK/res-gen.zip"
GEN="$WORK/gen" # R.java
CLASSES="$WORK/classes"
UNALIGNED="$WORK/unaligned.apk"
ALIGNED="$WORK/aligned.apk"
mkdir -p "$GEN" "$CLASSES" "$WORK/dex"

echo "== Languages (en / de / tr): android/strings/parts/*.json -> values*/strings.xml"
require_translations
python3 "$ROOT/tools/l10n.py" build-android "$TEXTS"

echo "== 1/5 Compiling resources (aapt2)"
"$BUILD_TOOLS/aapt2" compile --dir "$SRC/res" -o "$RES_ZIP"
"$BUILD_TOOLS/aapt2" compile --dir "$TEXTS" -o "$TEXTS_ZIP"
"$BUILD_TOOLS/aapt2" link \
    -o "$UNALIGNED" \
    -I "$ANDROID_JAR" \
    --manifest "$SRC/AndroidManifest.xml" \
    --java "$GEN" \
    --min-sdk-version 29 \
    --target-sdk-version 35 \
    --version-code "$VERSION_CODE" \
    --version-name "$VERSION" \
    --replace-version \
    "$RES_ZIP" \
    "$TEXTS_ZIP"

echo "== 2/5 Compiling Java sources (javac --release 17)"
find "$SRC/java" -name '*.java' -exec "$JAVA_HOME/bin/javac" \
    --release 17 \
    -encoding UTF-8 \
    -classpath "$ANDROID_JAR" \
    -d "$CLASSES" \
    "$GEN/com/ardademir/pocketbridge/R.java" \
    {} +

echo "== 3/5 Converting classes to DEX (d8)"
find "$CLASSES" -name '*.class' -exec "$BUILD_TOOLS/d8" \
    --min-api 29 \
    --lib "$ANDROID_JAR" \
    --output "$WORK/dex" \
    {} +

echo "== 4/5 Adding classes.dex to the APK and aligning it (zip + zipalign)"
(cd "$WORK/dex" && zip -q -u "$UNALIGNED" classes.dex)
"$BUILD_TOOLS/zipalign" -p 4 "$UNALIGNED" "$ALIGNED"

echo "== 5/5 Signing the APK (apksigner)"
RELEASE_KEYSTORE="$ROOT/android/signing/release.keystore"
RELEASE_PROPERTIES="$ROOT/android/signing/release.properties"
if [ -f "$RELEASE_KEYSTORE" ] && [ -f "$RELEASE_PROPERTIES" ]; then
    KEYSTORE="$RELEASE_KEYSTORE"
    ALIAS="$(grep '^keyAlias=' "$RELEASE_PROPERTIES" | cut -d= -f2-)"
    PB_STORE_PASS="$(grep '^storePassword=' "$RELEASE_PROPERTIES" | cut -d= -f2-)"
    PB_KEY_PASS="$(grep '^keyPassword=' "$RELEASE_PROPERTIES" | cut -d= -f2-)"
    export PB_STORE_PASS PB_KEY_PASS
    SIGN_MODE="RELEASE key (android/signing/release.keystore)"
else
    KEYSTORE="$OUT/debug-pocketbridge.keystore"
    ALIAS="pocketbridgedebug"
    if [ ! -f "$KEYSTORE" ]; then
        echo "   Creating a development key -> $KEYSTORE"
        "$JAVA_HOME/bin/keytool" -genkeypair \
            -keystore "$KEYSTORE" \
            -storepass android \
            -keypass android \
            -alias "$ALIAS" \
            -keyalg RSA \
            -keysize 2048 \
            -validity 10000 \
            -dname "CN=PocketBridge Debug,OU=Local,O=Local,C=TR" >/dev/null 2>&1
    fi
    PB_STORE_PASS="android"
    PB_KEY_PASS="android"
    export PB_STORE_PASS PB_KEY_PASS
    SIGN_MODE="DEVELOPMENT (debug) key — DO NOT PUBLISH"
fi

"$BUILD_TOOLS/apksigner" sign \
    --ks "$KEYSTORE" \
    --ks-key-alias "$ALIAS" \
    --ks-pass env:PB_STORE_PASS \
    --key-pass env:PB_KEY_PASS \
    --v1-signing-enabled true \
    --v2-signing-enabled true \
    --v3-signing-enabled true \
    --v4-signing-enabled false \
    --out "$FINAL_APK" \
    "$ALIGNED"
unset PB_STORE_PASS PB_KEY_PASS

# Shows the certificate. If the signature is not valid, grep finds nothing and the script ends here.
"$BUILD_TOOLS/apksigner" verify --print-certs "$FINAL_APK" 2>/dev/null | grep -E "^Signer #1 certificate (DN|SHA-256)"
# mac/build_mac.sh reads this file: the Mac app carries the APK and offers it to the phone as an update.
echo "$VERSION_CODE" > "$OUT/PocketBridge.version"
echo "== Signature: $SIGN_MODE"
echo "== Done: $FINAL_APK (version $VERSION, versionCode $VERSION_CODE)"
