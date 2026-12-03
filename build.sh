#!/bin/sh
# Builds "AirPods Saver.app" into ~/Applications
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/AirPods Saver.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift Panel.swift History.swift Models.swift -o "$APP/Contents/MacOS/AirPodsSaver"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
