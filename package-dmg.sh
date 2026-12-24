#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="轻驭.app"
codesign --verify --strict --deep "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
stage=$(mktemp -d .build/dmg.XXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/disk"
ditto --norsrc --noextattr "$app" "$stage/disk/$app"
ln -s /Applications "$stage/disk/Applications"
hdiutil create -fs HFS+ -format UDZO -volname "轻驭 $version" -srcfolder "$stage/disk" "$stage/QingYu.dmg"
hdiutil verify "$stage/QingYu.dmg"
mv "$stage/QingYu.dmg" QingYu.dmg
shasum -a 256 QingYu.dmg > SHA256SUMS.txt
