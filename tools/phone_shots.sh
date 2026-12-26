#!/bin/sh
# Takes the screenshots of the phone app for the website and the README: its main screen with a connected Mac,
# in light and dark, in English, German and Turkish.
#
#   sh tools/phone_shots.sh
#
# The pictures end up in site/src/assets: phone-main-<language>.png (light) and phone-dark-<language>.png.
# tools/site_shots.py and tools/readme_images.py use them.
#
# Before you start it, run an Android emulator with Android 13 or later and a screen of 1080x2400 (Pixel 7).
#
# There is no Mac that an emulator could connect to. So this script builds a copy of the app with one more
# class, tools/phone-shots/ConnectedPhone.java, which shows a made-up state. The copy replaces PocketBridge on
# the emulator, and it is removed again at the end. A real phone is left alone.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
OUT="$ROOT/site/src/assets"
PKG=com.ardademir.pocketbridge

ADB="$ANDROID_HOME/platform-tools/adb"
require_file "$ADB" "Install the Android SDK package \"platform-tools\", or set ANDROID_HOME."
EMULATOR="$("$ADB" devices | sed -n 's/^\(emulator-[0-9]*\)[[:space:]]*device$/\1/p' | head -1)"
if [ -z "$EMULATOR" ]; then
    echo "== STOP: no Android emulator is running" >&2
    exit 1
fi

on_emulator() {
    "$ADB" -s "$EMULATOR" "$@"
}

# The demo mode of Android shows a made-up status bar: status_bar <command> [-e <name> <value>]...
status_bar() {
    on_emulator shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null
}

NIGHT_MODE="$(on_emulator shell cmd uimode night | sed 's/^Night mode: //')" # to be set again at the end
WORK="$(mktemp -d /tmp/pocketbridge-shots.XXXXXX)"
clean_up() {
    rm -rf "$WORK"
    status_bar exit
    on_emulator shell settings delete global sysui_demo_allowed >/dev/null
    on_emulator shell cmd uimode night "$NIGHT_MODE" >/dev/null
    on_emulator uninstall "$PKG" >/dev/null 2>&1 || true
}
trap clean_up EXIT

echo "== Building the app with the made-up state"
# Without android/signing, so that the build uses a debug key.
mkdir "$WORK/android"
cp -R "$ROOT/android/app" "$ROOT/android/strings" "$ROOT/android/build_apk.sh" "$WORK/android/"
cp -R "$ROOT/mac" "$ROOT/tools" "$ROOT/VERSION" "$WORK/" # the build also checks the texts of the Mac app
MAIN="$WORK/android/app/src/main"
cp "$ROOT/tools/phone-shots/ConnectedPhone.java" "$MAIN/java/com/ardademir/pocketbridge/common/"
ENTRY="<instrumentation android:name=\".common.ConnectedPhone\" android:targetPackage=\"$PKG\" />"
sed "s|</manifest>|$ENTRY</manifest>|" "$ROOT/android/app/src/main/AndroidManifest.xml" > "$MAIN/AndroidManifest.xml"
sh "$WORK/android/build_apk.sh" > "$WORK/build.log" 2>&1 || {
    cat "$WORK/build.log" >&2
    exit 1
}

echo "== Preparing $EMULATOR"
on_emulator uninstall "$PKG" >/dev/null 2>&1 || true # one with another signature could not be replaced
on_emulator install "$WORK/build/android/PocketBridge.apk" >/dev/null
on_emulator shell dumpsys deviceidle whitelist "+$PKG" >/dev/null # as the app recommends: no battery optimization
on_emulator shell settings put global sysui_demo_allowed 1
status_bar enter
status_bar clock -e hhmm 1200
status_bar battery -e level 78 -e plugged false # the same level as in the pictures of the Mac app
status_bar network -e wifi show -e level 4 -e fully true
status_bar notifications -e visible false

take_screenshots() { # <yes or no: dark appearance> <name of the pictures>
    on_emulator shell cmd uimode night "$1" >/dev/null
    for LANG_CODE in en de tr; do
        on_emulator shell am force-stop "$PKG"
        on_emulator shell cmd locale set-app-locales "$PKG" --locales "$LANG_CODE"
        on_emulator shell am instrument "$PKG/.common.ConnectedPhone" >/dev/null
        sleep 3 # until the screen is open and drawn
        on_emulator exec-out screencap -p > "$OUT/$2-$LANG_CODE.png"
        echo "   $2-$LANG_CODE.png"
    done
}

echo "== Screenshots -> $OUT"
take_screenshots no phone-main
take_screenshots yes phone-dark
