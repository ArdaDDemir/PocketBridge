#!/bin/sh
# Measures how long the Mac needs for one message from the phone: outer JSON, AES-GCM, inner JSON, Base64. It
# runs the real E2EESession, FrameCodec and WireMessage code, compiled with optimization.
#
#   sh tests/bench/receive_path.sh
#
# This work happens on the main thread, on purpose. The benchmark is here to decide by measurement, not by guess,
# whether that is still right. Result of 8 December 2026 on the development Mac: about 0.5 ms on average for a
# 32 KB chunk of a file (slowest: about 2.3 ms), and 2 to 3 ms for the answer with a large list, which comes only
# once. Bluetooth delivers a few chunks per second, so this cannot block the interface. Measure again if
# transfers become faster, for example if frames also travel over Wi-Fi.
#
# Needs swiftc. Writes only to a temporary folder in /tmp, which is removed at the end.
set -eu

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MAC="$ROOT/mac/Sources"
WORK="$(mktemp -d /tmp/pocketbridge-bench.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

swiftc -swift-version 5 -O \
    "$MAC/App/Localization.swift" \
    "$MAC/Link/E2EECrypto.swift" \
    "$MAC"/Models/*.swift \
    "$MAC/Link/FrameCodec.swift" \
    "$MAC/Link/ProtocolConstants.swift" \
    "$MAC/Link/WireMessage.swift" \
    "$MAC/Link/WireMessage+Factories.swift" \
    "$ROOT/tests/support/PhoneCrypto.swift" \
    "$ROOT/tests/bench/main.swift" \
    -o "$WORK/bench"
"$WORK/bench"
