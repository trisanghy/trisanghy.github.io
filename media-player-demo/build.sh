#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
test "$(uname -s)" = Darwin
test "$(uname -m)" = arm64
mkdir -p dist
APP="$PWD/dist/Open Media Player.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Official fixed-version VideoLAN binary; checksum recorded for audit, not a publisher signature.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
URL='https://download.videolan.org/pub/cocoapods/prod/VLCKit-3.7.3-319ed2c0-79128878.tar.xz'
curl --proto '=https' -fL --retry 3 "$URL" -o "$WORK/vlckit.tar.xz"
test "$(stat -f %z "$WORK/vlckit.tar.xz")" = 88186488
shasum -a 256 "$WORK/vlckit.tar.xz" | awk '{print $1}' > dist/VLCKIT-ARCHIVE-SHA256.txt
tar -xf "$WORK/vlckit.tar.xz" -C "$WORK"
FRAMEWORK="$(find "$WORK" -type d -name VLCKit.framework -print -quit)"
test -n "$FRAMEWORK"
mkdir -p "$APP/Contents/Frameworks"
ditto "$FRAMEWORK" "$APP/Contents/Frameworks/VLCKit.framework"
lipo -verify_arch arm64 "$APP/Contents/Frameworks/VLCKit.framework/VLCKit"
xcrun swiftc -swift-version 5 -O -parse-as-library -F "$APP/Contents/Frameworks" -framework VLCKit -Xlinker -rpath -Xlinker @executable_path/../Frameworks OpenMediaPlayer.swift -o "$APP/Contents/MacOS/OpenMediaPlayer"
cp THIRD_PARTY.md "$APP/Contents/Resources/"
cp dist/VLCKIT-ARCHIVE-SHA256.txt "$APP/Contents/Resources/"
otool -L "$APP/Contents/MacOS/OpenMediaPlayer" | grep VLCKit
codesign --force --deep --sign - "$APP/Contents/Frameworks/VLCKit.framework"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Open Media Player</string>
<key>CFBundleExecutable</key><string>OpenMediaPlayer</string>
<key>CFBundleIdentifier</key><string>org.openprojects.mediaplayer.preview</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
file "$APP/Contents/MacOS/OpenMediaPlayer" | grep arm64
hdiutil create -ov -format UDZO -volname "Open Media Player Preview" -srcfolder "$APP" dist/OpenMediaPlayer-mac-arm64.dmg
(cd dist && shasum -a 256 OpenMediaPlayer-mac-arm64.dmg > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
