#!/bin/sh
# Builds and signs the Mac app -> build/mac/PocketBridge.app
#
# - Universal binary (Apple silicon arm64 and Intel x86_64) for macOS 14.0 and later: compiling for that target
#   makes the compiler reject APIs that older systems do not have. Only one architecture, for a quicker build:
#   PB_ARCHS=arm64 sh mac/build_mac.sh
# - Version: the name comes from the file VERSION in the root folder, the build number from the phone app that
#   android/build_apk.sh built. That APK is bundled, so run build_apk.sh first.
# - Icon: brand/gen_assets.py -> AppIcon.icns. Languages: tools/l10n.py -> en, de and tr .lproj.
#   PB_SKIP_L10N_CHECK=1 builds in spite of translation errors (not for a release).
# - Signature: with a "Developer ID Application" certificate in the keychain, the app is signed with it and
#   notarized (notarytool profile: PocketBridgeNotary). Otherwise it is signed with a permanent local
#   (self-signed) identity. An app that is not notarized needs "Open Anyway" the first time it is opened.
#
# Needs Xcode or its Command Line Tools, python3 and rsvg-convert (see brand/gen_assets.py). Writes to
# build/mac/ and, once, the local identity to the login keychain (mac/setup_signing.sh). Temporary files go to
# /tmp and are removed at the end.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
require_mac_sdk
APP="$ROOT/build/mac/PocketBridge.app"
BIN="$APP/Contents/MacOS/PocketBridge"
ICONSET="$ROOT/build/mac/AppIcon.iconset"
APK="$ROOT/build/android/PocketBridge.apk"
APK_VERSION_FILE="$ROOT/build/android/PocketBridge.version"
ARCHS="${PB_ARCHS:-arm64 x86_64}"

# Build number: the version code of the bundled phone app, so that both apps of a release carry the same one.
if [ -f "$APK_VERSION_FILE" ]; then
    BUILD="$(cat "$APK_VERSION_FILE")"
else
    BUILD="$(new_version_code)"
fi

WORK="$(mktemp -d /tmp/pocketbridge-mac.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

rm -rf "$APP" # so that nothing from an earlier build stays in the app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "== Info.plist (version $VERSION, build $BUILD)"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" \
    "$ROOT/mac/Info.plist" > "$APP/Contents/Info.plist"

echo "== App icon (brand/gen_assets.py -> AppIcon.icns)"
python3 "$ROOT/brand/gen_assets.py" mac-iconset "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "== Languages (en / de / tr)"
require_translations
python3 "$ROOT/tools/l10n.py" build-mac "$APP/Contents/Resources"

echo "== Compiling Swift (target: macOS 14.0, architectures: $ARCHS)"
SLICES=""
for ARCH in $ARCHS; do
    OUT="$WORK/PocketBridge-$ARCH"
    find "$ROOT/mac/Sources" -name '*.swift' -print0 | xargs -0 swiftc \
        -swift-version 5 \
        -O \
        -parse-as-library \
        -target "$ARCH-apple-macos14.0" \
        -o "$OUT"
    SLICES="$SLICES $OUT"
done
# shellcheck disable=SC2086 # SLICES is split at its spaces on purpose
if [ "$(echo $ARCHS | wc -w)" -gt 1 ]; then
    lipo -create $SLICES -output "$BIN"
else
    cp $SLICES "$BIN"
fi
lipo -archs "$BIN" | sed 's/^/   architectures: /'

# Bundle the latest APK. The Mac app offers it to every phone that reports an older version code.
if [ -f "$APK" ] && [ -f "$APK_VERSION_FILE" ]; then
    cp "$APK" "$APP/Contents/Resources/PocketBridge.apk"
    cp "$APK_VERSION_FILE" "$APP/Contents/Resources/PocketBridge.version"
    echo "== Phone app bundled (versionCode $(cat "$APK_VERSION_FILE"))"
else
    echo "== Warning: no build/android/PocketBridge.apk; this Mac app cannot update the phone app"
fi

DEVELOPER_ID="$(security find-identity -v -p codesigning \
    | sed -n 's/^.*"\(Developer ID Application: .*\)"$/\1/p' | head -1)"
if [ -n "$DEVELOPER_ID" ]; then
    echo "== Signing with Developer ID: $DEVELOPER_ID"
    codesign --force --sign "$DEVELOPER_ID" --options runtime --timestamp "$APP"
    echo "== Notarizing (notarytool, profile: PocketBridgeNotary)"
    ditto -c -k --keepParent "$APP" "$WORK/PocketBridge.zip"
    if xcrun notarytool submit "$WORK/PocketBridge.zip" --keychain-profile "PocketBridgeNotary" --wait \
       && xcrun stapler staple "$APP"; then
        echo "   notarized"
    else
        echo "== Warning: NOT notarized; see the message above"
    fi
else
    # With a stable local identity, macOS remembers permissions (Bluetooth, keychain) across builds.
    SIGN_ID="PocketBridge Local Signing"
    sh "$ROOT/mac/setup_signing.sh" || true
    if SIGN_OUTPUT="$(codesign --force --sign "$SIGN_ID" "$APP" 2>&1)"; then
        echo "== Signed with the local identity ($SIGN_ID) — NOT notarized; see the setup guide on the website"
    else
        echo "== Warning: local identity not usable; ad-hoc signature (macOS asks for permissions after every build)"
        echo "   $SIGN_OUTPUT"
        codesign --force --sign - "$APP"
    fi
fi

echo "== Done: $APP"
