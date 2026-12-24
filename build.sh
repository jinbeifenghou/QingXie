#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/轻卸.app/Contents"
mkdir -p "$out/MacOS" "$out/Resources" .build/App.iconset
swiftc Icon.swift -o .build/icon
.build/icon
iconutil -c icns .build/App.iconset -o "$out/Resources/AppIcon.icns"
cp Info.plist "$out/"
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13.0" Sources/*.swift -o ".build/$arch"
done
lipo -create .build/arm64 .build/x86_64 -output "$out/MacOS/QingXie"
codesign --force --sign - "$out/.."
codesign --verify --strict "$out/.."
ditto -c -k --keepParent 轻卸.app 轻卸.zip
