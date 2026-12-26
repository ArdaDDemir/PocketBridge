#!/bin/sh
# Packs the finished builds for a release -> build/release/
#
#   PocketBridge-<version>-macOS.dmg      the Mac app, next to a shortcut to the Applications folder
#   PocketBridge-<version>-android.apk    the phone app
#   SHA256SUMS.txt                        checksums of these two files
#   manifest.json                         version, sizes, checksums and requirements; site/build.py reads it
#
# Run android/build_apk.sh and mac/build_mac.sh first, in this order. Stops if the two apps do not belong
# together, if one of them is a development build or has no lasting signature, or if the translation check fails.
# Needs python3, the Android SDK build tools and a JDK (see tools/env.sh). Everything is put together in /tmp and
# moved to build/release/ when it is complete. Files of other versions stay there.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
RELEASE="$ROOT/build/release"
APP="$ROOT/build/mac/PocketBridge.app"
APK="$ROOT/build/android/PocketBridge.apk"
APK_VERSION_FILE="$ROOT/build/android/PocketBridge.version"

stop() {
    echo "== STOP: $1" >&2
    exit 1
}

[ -d "$APP" ] || stop "$APP is missing. Run sh mac/build_mac.sh first."
[ -f "$APK" ] || stop "$APK is missing. Run sh android/build_apk.sh first."
# Not require_translations: a release cannot skip this check.
python3 "$ROOT/tools/l10n.py" check >/dev/null \
    || stop "the translation check has to pass (python3 tools/l10n.py check)"
require_jdk
require_build_tools

APP_VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
[ "$APP_VERSION" = "$VERSION" ] \
    || stop "the Mac app is version $APP_VERSION, but the file VERSION says $VERSION. Build both apps again."
APK_VERSION="$("$BUILD_TOOLS/aapt2" dump badging "$APK" | sed -n "s/^package: .* versionName='\([^']*\)'.*/\1/p")"
[ "$APK_VERSION" = "$VERSION" ] \
    || stop "the phone app is version $APK_VERSION, but the file VERSION says $VERSION. Build both apps again."
cmp -s "$APK" "$APP/Contents/Resources/PocketBridge.apk" \
    || stop "the Mac app does not contain this phone app. Run sh mac/build_mac.sh again."
ARCHS="$(lipo -archs "$APP/Contents/MacOS/PocketBridge")"
case "$ARCHS" in
    *arm64*x86_64* | *x86_64*arm64*) ;;
    *) stop "the Mac app runs only on $ARCHS. Build it without PB_ARCHS." ;;
esac
codesign --verify --deep --strict "$APP" \
    || stop "the signature of the Mac app is not valid. Run sh mac/build_mac.sh again."
APP_SIGNATURE="$(codesign -dvv "$APP" 2>&1)"
# After an update with such a signature, macOS would ask everybody again for the permissions and the keychain.
case "$APP_SIGNATURE" in
    *"Signature=adhoc"*) stop "the Mac app has only an ad-hoc signature. See the warning of mac/build_mac.sh." ;;
esac
APK_SIGNER="$("$BUILD_TOOLS/apksigner" verify --print-certs "$APK" 2>/dev/null)" \
    || stop "the signature of the phone app is not valid."
case "$APK_SIGNER" in
    *"CN=PocketBridge Debug"*) stop "the phone app is signed with the debug key. Build it with the release key." ;;
esac

STAGE="$(mktemp -d /tmp/pocketbridge-release.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
trap 'exit 130' HUP INT TERM # hdiutil catches Ctrl-C, so without this line the script would go on after it
mkdir "$STAGE/dmg"

DMG_NAME="PocketBridge-$VERSION-macOS.dmg"
APK_NAME="PocketBridge-$VERSION-android.apk"

echo "== Creating the DMG ($DMG_NAME)"
ditto "$APP" "$STAGE/dmg/PocketBridge.app"
ln -s /Applications "$STAGE/dmg/Applications"
# What hdiutil prints is only of interest when it fails.
HDIUTIL_OUTPUT="$(hdiutil create -volname "PocketBridge" -srcfolder "$STAGE/dmg" -format UDZO \
    "$STAGE/$DMG_NAME" 2>&1)" || stop "hdiutil could not create the DMG: $HDIUTIL_OUTPUT"

echo "== Copying the APK ($APK_NAME)"
cp "$APK" "$STAGE/$APK_NAME"

echo "== SHA-256 checksums"
(cd "$STAGE" && shasum -a 256 "$DMG_NAME" "$APK_NAME" > SHA256SUMS.txt)
cat "$STAGE/SHA256SUMS.txt"

APK_CERT="$(echo "$APK_SIGNER" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')"
NOTARIZED="false"
case "$APP_SIGNATURE" in
    *"Authority=Developer ID Application"*)
        if xcrun stapler validate "$APP" >/dev/null 2>&1; then NOTARIZED="true"; fi ;;
esac

python3 - "$STAGE" "$VERSION" "$APK_VERSION_FILE" "$DMG_NAME" "$APK_NAME" "$APK_CERT" "$NOTARIZED" <<'PY'
import datetime, hashlib, json, os, sys

folder, version, build_file, dmg, apk, certificate, notarized = sys.argv[1:8]

def describe(name):
    path = os.path.join(folder, name)
    digest = hashlib.sha256()
    with open(path, "rb") as file:
        for chunk in iter(lambda: file.read(1 << 20), b""):
            digest.update(chunk)
    return {"file": name, "size": os.path.getsize(path), "sha256": digest.hexdigest()}

build = int(open(build_file).read().strip())
manifest = {
    "product": "PocketBridge",
    "version": version,
    "build": build,
    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"),
    "mac": dict(describe(dmg), min_os="14.0", arch="universal", notarized=(notarized == "true")),
    "android": dict(describe(apk), min_sdk=29, version_code=build, signer_cert_sha256=certificate),
}
with open(os.path.join(folder, "manifest.json"), "w", encoding="utf-8") as file:
    json.dump(manifest, file, indent=2, ensure_ascii=False)
    file.write("\n")
PY

mkdir -p "$RELEASE"
mv "$STAGE/$DMG_NAME" "$STAGE/$APK_NAME" "$STAGE/SHA256SUMS.txt" "$RELEASE"
mv "$STAGE/manifest.json" "$RELEASE" # last, because it names the files that site/build.py publishes
echo "== Done: $RELEASE"
