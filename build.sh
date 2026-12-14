#!/bin/bash
# Builds build/LuckyBar.app. Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/LuckyBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R Support/AppIcon.icns Support/*.lproj "$APP/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/LuckyBar" "$APP/Contents/MacOS/"
cp Support/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
