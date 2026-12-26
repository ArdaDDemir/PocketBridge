# Shared by the build, check and test scripts: the version of the apps, where the SDKs and the JDK are, and checks
# that stop a script early with a message that says what is missing. Not a script of its own:
#
#     ROOT="$(cd "$(dirname "$0")/.." && pwd)"
#     . "$ROOT/tools/env.sh"
#     require_jdk
#
# The default folders are the ones Android Studio uses. Set ANDROID_HOME or JAVA_HOME to use others.
#
# shellcheck shell=sh disable=SC2034 # the variables are for the scripts that source this file

# Version name of both apps.
VERSION="$(sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$ROOT/VERSION")"

# Version code for a build that starts now: the minutes since 2026-01-01 UTC, so it always grows.
new_version_code() {
    echo $(( ( $(date -u +%s) - 1767225600 ) / 60 ))
}

: "${ANDROID_HOME:=$HOME/Library/Android/sdk}"
: "${JAVA_HOME:=/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
# d8 and apksigner start plain "java". On a Mac that is a stub, which finds the JDK through JAVA_HOME.
export JAVA_HOME

BUILD_TOOLS="$ANDROID_HOME/build-tools/36.0.0" # aapt2, d8, zipalign, apksigner
ANDROID_JAR="$ANDROID_HOME/platforms/android-35/android.jar"

require_jdk() {
    require_file "$JAVA_HOME/bin/javac" \
        "Install Android Studio, or set JAVA_HOME to a JDK (17 or newer)."
}

require_build_tools() {
    require_file "$BUILD_TOOLS/aapt2" \
        "Install the Android SDK package \"build-tools;36.0.0\", or set ANDROID_HOME."
}

require_platform() {
    require_file "$ANDROID_JAR" \
        "Install the Android SDK package \"platforms;android-35\", or set ANDROID_HOME."
}

# For everything with SwiftUI. In the SDK of macOS 27, @State is a macro, and the plugin for it only comes with Xcode.
# The Command Line Tools also contain the SDK of macOS 26, which works without it.
require_mac_sdk() {
    developer_folder="$(xcode-select -p)"
    [ "${developer_folder##*/}" = "CommandLineTools" ] || return 0
    export SDKROOT="$developer_folder/SDKs/MacOSX26.sdk"
    require_file "$SDKROOT/SDKSettings.json" "Install Xcode 26 or later."
}

# require_file <file> <how to get it>
require_file() {
    [ -f "$1" ] && return
    echo "== STOP: $1 is missing. $2" >&2
    exit 1
}

# A build with incomplete translations stops here. PB_SKIP_L10N_CHECK=1 lets it pass during development.
require_translations() {
    python3 "$ROOT/tools/l10n.py" check && return
    if [ "${PB_SKIP_L10N_CHECK:-0}" != "1" ]; then
        echo "== STOP: the translation check has to pass (see the errors above)"
        exit 1
    fi
    echo "   WARNING: translation errors ignored because of PB_SKIP_L10N_CHECK=1 (NOT FIT FOR RELEASE)"
}
