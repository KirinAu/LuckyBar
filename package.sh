#!/bin/bash
# Builds build/LuckyBar-<version>.dmg with the app and a shortcut to Applications.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)
DMG="build/LuckyBar-$VERSION.dmg"
STAGE=$(mktemp -d)
chmod 755 "$STAGE" # mktemp makes it private, and the disk image keeps that
trap 'rm -rf "$STAGE"' EXIT
cp -R build/LuckyBar.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname LuckyBar -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
echo "Packaged $DMG"
