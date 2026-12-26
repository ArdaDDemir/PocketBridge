#!/bin/sh
# Draws the interface of the Mac app with sample data into PNG files: every tab, the menu bar popover and
# the call card in light and dark, and the tabs before the first connection. English, German and Turkish.
#
#   sh tools/mac_snapshots.sh [output folder]     default: /tmp/pocketbridge-snapshots-<time>
#
# The pictures end up in <output folder>/<language>/. Compare them with pictures from before a change to
# see what it did to the interface. This takes a few minutes, needs no phone and shows no window. It leaves
# Bluetooth, the clipboard, the keychain and the data of an installed PocketBridge alone. The code that draws
# is in tools/snapshots/.
#
#   PB_FLAWS=1                           also show a failed and an unfinished transfer and a missing permission
#   PB_TARGET=x86_64-apple-macos14.0     build for another target, for example to check it under Rosetta
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/env.sh
. "$ROOT/tools/env.sh"
require_mac_sdk
OUT="${1:-/tmp/pocketbridge-snapshots-$(date +%Y%m%d-%H%M%S)}"
# An app bundle and not just a program, because NSLocalizedString looks for the translations in the lproj
# folders of the main bundle.
APP="$ROOT/build/mac/PocketBridgeSnapshots.app"
BIN="$APP/Contents/MacOS/PocketBridgeSnapshots"
mkdir -p "$OUT" "$APP/Contents/MacOS" "$APP/Contents/Resources"

# All sources of the app except AppMain.swift: here the program starts in SnapshotMain.swift.
find "$ROOT/mac/Sources" "$ROOT/tools/snapshots" -name '*.swift' ! -name AppMain.swift -print0 | xargs -0 swiftc \
    -swift-version 5 \
    -parse-as-library \
    ${PB_TARGET:+-target "$PB_TARGET"} \
    -o "$BIN"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>PocketBridgeSnapshots</string>
    <key>CFBundleIdentifier</key><string>com.ardademir.pocketbridge.snapshots</string>
    <key>CFBundleName</key><string>PocketBridgeSnapshots</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>de</string><string>tr</string></array>
    <key>LSUIElement</key><true/>
</dict></plist>
EOF
python3 "$ROOT/tools/l10n.py" build-mac "$APP/Contents/Resources" >/dev/null

# -AppleLanguages sets the language of the interface, -AppleLocale the format of dates and numbers, and
# --sample the language of the sample data (names, messages, companies).
for pair in "en:en_US" "de:de_DE" "tr:tr_TR"; do
    LANG_CODE="${pair%%:*}"
    "$BIN" -AppleLanguages "($LANG_CODE)" -AppleLocale "${pair#*:}" --sample "$LANG_CODE" ${PB_FLAWS:+--flaws} \
        --out "$OUT/$LANG_CODE"
done
echo "== Folder: $OUT"
