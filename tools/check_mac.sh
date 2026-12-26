#!/bin/sh
# Quick check that the Mac app and the snapshot tool compile: builds all Swift sources of the app for macOS 14.0 and
# throws the result away. No signing, nothing is written to build/.
#
#   sh tools/check_mac.sh [arm64|x86_64]     default: arm64
#
# Needs Xcode or its Command Line Tools (see tools/env.sh). Temporary files go to /tmp and are removed at the end.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
require_mac_sdk
ARCH="${1:-arm64}"
WORK="$(mktemp -d /tmp/pocketbridge-check.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# tools/snapshots fills AppState with sample data, so a change in the app can break it. Looking at the types is enough.
# The output goes to a file, because an error in the app itself would be shown twice.
find "$ROOT/mac/Sources" "$ROOT/tools/snapshots" -name '*.swift' ! -name AppMain.swift -print0 | xargs -0 swiftc \
    -typecheck \
    -swift-version 5 \
    -parse-as-library \
    -target "$ARCH-apple-macos14.0" >"$WORK/snapshots.log" 2>&1 &
SNAPSHOTS=$!

find "$ROOT/mac/Sources" -name '*.swift' -print0 | xargs -0 swiftc \
    -swift-version 5 \
    -parse-as-library \
    -target "$ARCH-apple-macos14.0" \
    -o "$WORK/PocketBridge"
[ -f "$WORK/PocketBridge" ] || { echo "== STOP: no sources found"; exit 1; }
wait "$SNAPSHOTS" || { cat "$WORK/snapshots.log"; echo "== STOP: tools/snapshots does not compile"; exit 1; }
echo "== Mac build check ($ARCH): OK"
