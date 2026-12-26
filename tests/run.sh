#!/bin/sh
# Compiles and runs the tests. They need no phone and no Bluetooth, and use the source files of both apps as
# they are.
#
#   sh tests/run.sh                  all suites
#   sh tests/run.sh otp interop      only these
#
# The suites, each in a folder of the same name:
#   otp                which one-time code the Mac finds in a message, and which numbers it leaves alone
#   interop            the Swift classes of the Mac app against the Java classes of the phone app: handshake,
#                      pinned identities, encryption, files over Wi-Fi
#   app-state          what the Mac app does with a phone: connecting, files, messages, contacts, notifications,
#                      photos, mirroring, and what is left when the phone is gone. The phone is part of the test
#   sms-frame-budget   how the phone shrinks a long list of messages until it fits into one frame
# (tests/bench is a measurement, not a test, and has a script of its own.)
#
# Needs swiftc (Xcode or its Command Line Tools); interop and sms-frame-budget also need a JDK, and interop the
# Android SDK (see tools/env.sh). sms-frame-budget needs the real org.json classes, because the Android SDK only
# has stubs of them: JSON_JAR=/path/to/json.jar (org.json:json on Maven Central), or else the newest jar in the
# Gradle cache. Without a jar the suite is skipped.
#
# Prints one line per suite, and the whole output of a suite that failed. Works in a temporary folder in /tmp,
# which is removed at the end. Exit code: 0 = nothing failed, 1 = a suite failed, 2 = unknown suite.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"

ALL_SUITES="otp interop app-state sms-frame-budget"
TESTS="$ROOT/tests"
MAC="$ROOT/mac/Sources"
PHONE="$ROOT/android/app/src/main/java/com/ardademir/pocketbridge"
SKIPPED=77 # exit code of a suite that cannot run on this computer
# Each suite runs in a folder of its own, where a relative path would lead nowhere.
if [ -n "${JSON_JAR:-}" ]; then
    require_file "$JSON_JAR" "JSON_JAR has to be the path of the org.json classes (org.json:json on Maven Central)."
    JSON_JAR="$(realpath "$JSON_JAR")"
fi

# The suites. The last line each of them prints is its result in one sentence.

run_otp() {
    swiftc -swift-version 5 "$MAC/Services/OtpExtractor.swift" "$TESTS/otp/main.swift" -o otp
    ./otp
}

run_interop() {
    require_jdk
    require_platform
    "$JAVA_HOME/bin/javac" -encoding UTF-8 -classpath "$ANDROID_JAR" -d classes \
        "$TESTS/support/android/util/Base64.java" \
        "$PHONE/link/E2EECrypto.java" \
        "$PHONE/link/IdentityStore.java" \
        "$PHONE/link/WifiTransfer.java" \
        "$TESTS/interop/JavaPeer.java"
    swiftc -swift-version 5 \
        "$MAC/Link/E2EECrypto.swift" \
        "$MAC/Link/IdentityStore.swift" \
        "$MAC/Link/WifiTransfer.swift" \
        "$TESTS/interop/main.swift" \
        -o interop
    ./interop "$JAVA_HOME/bin/java" classes .
}

# The whole Mac app without its main program. The sandbox and the home folder keep it away from the user's data; the
# name of the program is also the name of its settings, so it must not be that of the app. The target is that of
# mac/build_mac.sh. With -whole-module-optimization, compiling takes seconds instead of most of a minute.
run_app_state() {
    require_mac_sdk
    # In quotes, because the path of the repository may contain spaces.
    find "$MAC" "$TESTS/app-state" -name '*.swift' ! -name AppMain.swift | sed 's/.*/"&"/' >sources.txt
    swiftc -swift-version 5 -whole-module-optimization -target "$(uname -m)-apple-macos14.0" \
        "$TESTS/support/PhoneCrypto.swift" @sources.txt -o pocketbridge-app-state-tests
    mkdir home
    folder="$(pwd -P)" # without symbolic links such as /tmp, because the sandbox looks at the real path
    CFFIXED_USER_HOME="$folder/home" sandbox-exec -D FOLDER="$folder" -f "$TESTS/app-state/sandbox.sb" \
        ./pocketbridge-app-state-tests
}

run_sms_frame_budget() {
    json_jar="${JSON_JAR:-$(newest_json_jar_in_gradle_cache)}"
    if [ ! -f "$json_jar" ]; then
        echo "no org.json jar; run with JSON_JAR=/path/to/json.jar"
        exit "$SKIPPED"
    fi
    require_jdk
    "$JAVA_HOME/bin/javac" -encoding UTF-8 -classpath "$json_jar" -d classes \
        "$PHONE/features/SmsFrameBudget.java" \
        "$TESTS/sms-frame-budget/SmsFrameBudgetTest.java"
    "$JAVA_HOME/bin/java" -classpath "$json_jar:classes" com.ardademir.pocketbridge.features.SmsFrameBudgetTest
}

newest_json_jar_in_gradle_cache() {
    # The digit before the ending leaves out json-<version>-sources.jar.
    find "$HOME/.gradle/caches/modules-2" -path "*org.json/json/*" -name "json-*[0-9].jar" 2>/dev/null | sort | tail -1
}

# contains <list> <word>
contains() {
    case " $1 " in
        *" $2 "*) return 0 ;;
        *) return 1 ;;
    esac
}

# For Ctrl-C, which the suites ignore because they run in the background: ends the compiler or the test that each
# of them is waiting for, and with it the suite. Their folder can only be removed after that, because a compiler
# that is still running would create it again.
stop_suites() {
    for job in $JOBS; do
        pkill -P "${job#*:}" || true
    done
    wait
}

for suite in "$@"; do
    contains "$ALL_SUITES" "$suite" || { echo "Unknown suite: \"$suite\". There are: $ALL_SUITES" >&2; exit 2; }
done
REQUESTED="${*:-$ALL_SUITES}"

JOBS="" # "suite:process id" of every suite that was started
WORK="$(mktemp -d /tmp/pocketbridge-tests.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
trap 'stop_suites; exit 130' HUP INT TERM

# All suites at once, each with its output in a file.
for suite in $ALL_SUITES; do
    contains "$REQUESTED" "$suite" || continue
    mkdir "$WORK/$suite"
    (
        cd "$WORK/$suite"
        "run_$(echo "$suite" | tr - _)" # sms-frame-budget -> run_sms_frame_budget
    ) >"$WORK/$suite.log" 2>&1 &
    JOBS="$JOBS $suite:$!"
done

passed=0
skipped=0
failed=0
for job in $JOBS; do
    suite="${job%:*}"
    status=0
    wait "${job#*:}" || status=$?
    log="$WORK/$suite.log"
    case $status in
        0)
            passed=$((passed + 1))
            echo "PASSED   $suite: $(tail -1 "$log")"
            ;;
        "$SKIPPED")
            skipped=$((skipped + 1))
            echo "SKIPPED  $suite: $(tail -1 "$log")"
            ;;
        *)
            failed=$((failed + 1))
            echo "FAILED   $suite (exit code $status):"
            sed 's/^/         /' "$log"
            ;;
    esac
done
echo "== $passed passed, $skipped skipped, $failed failed"
[ "$failed" -eq 0 ]
