#!/bin/bash
# Sign Fladder.app with a Developer ID, wrap it in a DMG, notarize and staple it.
# Usage: sign-notarize-macos.sh <Fladder.app> <out.dmg>
# Env: SIGN_IDENTITY, NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER_ID
set -euo pipefail
SRC_APP=$1 OUT_DMG=$2
ENT="$(cd "$(dirname "$0")/../.." && pwd)/macos/Runner/Release.entitlements"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

mkdir "$WORK/root"
ditto "$SRC_APP" "$WORK/root/Fladder.app"
APP="$WORK/root/Fladder.app"

sign() { codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$@"; }

# Inside-out: loose Mach-O files in the frameworks (mdk.framework ships extra dylibs next to its
# binary), then the frameworks, then the app with its entitlements.
find "$APP/Contents/Frameworks" -type f | while read -r f; do
  file "$f" | grep -q "Mach-O" || continue
  fw=$(echo "$f" | sed -E 's#.*/([^/]+)\.framework/.*#\1#')
  [ "$(basename "$f")" = "$fw" ] && continue
  sign "$f"
done
for fw in "$APP"/Contents/Frameworks/*.framework; do sign "$fw"; done
codesign --force --options runtime --timestamp --entitlements "$ENT" --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"

ln -s /Applications "$WORK/root/Applications"
rm -f "$OUT_DMG"
hdiutil create -quiet -volname "Fladder" -srcfolder "$WORK/root" -ov -format UDZO "$OUT_DMG"
codesign --timestamp --sign "$SIGN_IDENTITY" "$OUT_DMG"

xcrun notarytool submit "$OUT_DMG" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --wait
xcrun stapler staple "$OUT_DMG"
spctl -a -t open --context context:primary-signature -vv "$OUT_DMG"
