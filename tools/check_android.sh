#!/bin/sh
# Quick check that the phone app compiles: generates the translated texts and R.java, then compiles all Java
# sources, with the class for tools/phone_shots.sh, and throws the result away. No APK, no signing, nothing is
# written to build/.
#
#   sh tools/check_android.sh
#
# Needs python3, the Android SDK and a JDK (see tools/env.sh). Temporary files go to /tmp and are removed at
# the end.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
require_jdk
require_build_tools
require_platform
SRC="$ROOT/android/app/src/main"

WORK="$(mktemp -d /tmp/pocketbridge-check.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

python3 "$ROOT/tools/l10n.py" build-android "$WORK/res" >/dev/null
"$BUILD_TOOLS/aapt2" compile --dir "$SRC/res" -o "$WORK/res.zip"
"$BUILD_TOOLS/aapt2" compile --dir "$WORK/res" -o "$WORK/resgen.zip"
"$BUILD_TOOLS/aapt2" link -o "$WORK/base.apk" -I "$ANDROID_JAR" \
    --manifest "$SRC/AndroidManifest.xml" --java "$WORK/gen" \
    --min-sdk-version 29 --target-sdk-version 35 "$WORK/res.zip" "$WORK/resgen.zip"
find "$SRC/java" "$ROOT/tools/phone-shots" -name '*.java' -exec "$JAVA_HOME/bin/javac" \
    --release 17 -encoding UTF-8 -classpath "$ANDROID_JAR" -d "$WORK/classes" \
    "$WORK/gen/com/ardademir/pocketbridge/R.java" {} +
echo "== Android build check: OK"
