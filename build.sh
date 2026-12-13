#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/NotchShelf.app"
binary="$app/Contents/MacOS/NotchShelf"
mkdir -p build/NotchShelf.iconset "$app/Contents/MacOS" "$app/Contents/Resources"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
xcrun swift Tools/Icon.swift build/NotchShelf.iconset
iconutil -c icns build/NotchShelf.iconset -o "$app/Contents/Resources/NotchShelf.icns"
for arch in arm64 x86_64
do
    xcrun swiftc -swift-version 5 -target "$arch-apple-macos14.0" -Osize -whole-module-optimization \
        -module-name NotchShelf Sources/*.swift -o "build/NotchShelf-$arch"
done
lipo -create build/NotchShelf-arm64 build/NotchShelf-x86_64 -output "$binary"
strip -x "$binary"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
lipo "$binary" -verify_arch arm64 x86_64
lipo -archs "$binary"
if [[ "${1:-}" == "--app" ]]; then exit 0; fi
stage="$(mktemp -d "$PWD/build/stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/NotchShelf.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -volname NotchShelf -format UDZO -fs HFS+ -srcfolder "$stage" build/NotchShelf.dmg
hdiutil verify build/NotchShelf.dmg
