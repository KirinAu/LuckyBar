#!/bin/bash
# Builds build/MacOSBarPlugin.app. Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/MacOSBarPlugin.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/MacOSBarPlugin" "$APP/Contents/MacOS/"
cp Support/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
