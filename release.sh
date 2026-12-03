#!/bin/sh
# Builds a universal, Developer ID signed and notarized dist zip.
#   DEV_ID="Developer ID Application: …" NOTARY_PROFILE=notarytool ./release.sh
set -e
cd "$(dirname "$0")"
: "${DEV_ID:?set DEV_ID}" "${NOTARY_PROFILE:=notarytool}"
WORK="$(mktemp -d)"   # outside iCloud, so no stray file attributes break signing
APP="$WORK/AirPods Saver.app"
mkdir -p "$APP/Contents/MacOS" dist
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos15.0" main.swift Panel.swift History.swift Models.swift -o "$WORK/$arch"
done
lipo -create "$WORK/arm64" "$WORK/x86_64" -output "$APP/Contents/MacOS/AirPodsSaver"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --timestamp --options runtime --sign "$DEV_ID" "$APP"
ditto -c -k --keepParent "$APP" "$WORK/submit.zip"
xcrun notarytool submit "$WORK/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
spctl -a -vv "$APP"
ditto -c -k --keepParent "$APP" dist/AirPodsSaver.zip
echo "Built dist/AirPodsSaver.zip"
