#!/bin/bash
set -euo pipefail
[[ "$(uname -s)" == Darwin ]] || { echo 'macOS required'; exit 1; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
mkdir -p "$DIST"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/UE Boom Control.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$ROOT/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$ROOT/Resources/"{SpeakerArt.png,AppIcon.icns} "$app/Contents/Resources/"
# Bundle only small preview images; full images are fetched separately by selection.
art="$ROOT/assets/approved/v1/full"
thumbs="$app/Contents/Resources/Approved Thumbnails"
mkdir -p "$thumbs"
for id in night lagoon ultraviolet heather-gray forest sunset azure-blue berry-pink cotton-white graphite unicorn tropical avocado peach lagoon-waves love graffiti monochrome-art geo-pacific camo; do
  test -s "$art/$id.png" || { echo "Missing approved PNG: $id" >&2; exit 1; }
  # Regenerate directly from the current original; preserve alpha and aspect ratio.
  /usr/bin/sips -s format png -Z 256 "$art/$id.png" --out "$thumbs/$id.png" >/dev/null
  test -s "$thumbs/$id.png"
  /usr/bin/sips -g hasAlpha "$thumbs/$id.png" | grep -Eq 'hasAlpha: yes'
  echo "Regenerated thumbnail: $id"
done
for lang in en vi; do
  mkdir -p "$app/Contents/Resources/$lang.lproj"
  cp "$ROOT/Resources/$lang.lproj/InfoPlist.strings" "$app/Contents/Resources/$lang.lproj/"
done
# Official pinned Homebrew bottles; no Homebrew installation. Preserve the tested
# macOS 26+ helper and a Sequoia-compatible helper in the same ARM64 DMG.
major="$(sw_vers -productVersion | cut -d. -f1)"
arch="$(uname -m)"
fetch_media() {
  local hash="$1" folder="$2" token media_bin media_root
  token="$(curl -fsSL --retry 3 'https://ghcr.io/token?service=ghcr.io&scope=repository:homebrew/core/media-control:pull' | /usr/bin/plutil -extract token raw -o - -)"
  curl -fL --retry 3 --connect-timeout 20 -H "Authorization: Bearer $token" "https://ghcr.io/v2/homebrew/core/media-control/blobs/sha256:$hash" -o "$work/$folder.tar.gz"
  printf '%s  %s\n' "$hash" "$work/$folder.tar.gz" | shasum -a 256 -c -
  mkdir "$work/$folder"
  tar -xzf "$work/$folder.tar.gz" -C "$work/$folder"
  media_bin="$(find "$work/$folder" -path '*/bin/media-control' -type f -print | head -n 1)"
  test -x "$media_bin"
  media_root="$(dirname "$(dirname "$media_bin")")"
  ditto "$media_root" "$app/Contents/Resources/$folder"
  # Keep all upstream notices and dependencies shipped inside the bottle.
  test -x "$app/Contents/Resources/$folder/bin/media-control"
}
if [[ "$arch" == arm64 && "$major" -ge 15 ]]; then
  fetch_media 6d4157ae2d89e89e2e911a215b672b46d17e28ff38ee443f86c1def353af8e52 MediaControl
  fetch_media f89184ccb3585b3558fda4f14d35a31041917cfc6fd7d83ba1f9431114c6ca64 MediaControl26
  probe=MediaControl
  if (( major >= 26 )); then probe=MediaControl26; fi
  "$app/Contents/Resources/$probe/bin/media-control" get -h
else
  echo 'Bluetooth-only local build; media helper requires Apple Silicon and macOS 15+.'
fi
xcrun --sdk macosx swiftc --version
xcrun --sdk macosx --show-sdk-version
echo "Typechecking with macOS SDK…"
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library -typecheck -target "$(uname -m)-apple-macos13.0" "$ROOT/Sources/Main.swift" -framework SwiftUI -framework CoreBluetooth -framework AppKit -framework Combine -framework IOBluetooth -framework CoreAudio -framework AudioToolbox -framework CoreGraphics -framework ApplicationServices -framework ServiceManagement
echo "Building UE Boom Control for $(uname -m)…"
xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library -O -target "$(uname -m)-apple-macos13.0" "$ROOT/Sources/Main.swift" -framework SwiftUI -framework CoreBluetooth -framework AppKit -framework Combine -framework IOBluetooth -framework CoreAudio -framework AudioToolbox -framework CoreGraphics -framework ApplicationServices -framework ServiceManagement -o "$app/Contents/MacOS/UEBoomControl"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
# Decimal 15 MB budget for the installed application, not the external artwork cache.
app_bytes="$(find "$app" -type f -exec stat -f %z {} + | awk '{n+=$1} END {printf "%.0f\n", n}')"
echo "Installed app payload: $app_bytes bytes (maximum 15000000)"
[[ "$app_bytes" -le 15000000 ]] || { echo 'App exceeds 15 MB budget.' >&2; exit 1; }

if [[ "$(uname -m)" == arm64 && "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ]]; then
  test -x "$app/Contents/Resources/MediaControl/bin/media-control"
fi
if [[ -e "$DIST/UE Boom Control.app" ]]; then rm -rf "$DIST/UE Boom Control.app"; fi
mv "$app" "$DIST/UE Boom Control.app"
mkdir "$work/dmg"
ditto "$DIST/UE Boom Control.app" "$work/dmg/UE Boom Control.app"
ln -s /Applications "$work/dmg/Applications"
DMG="$DIST/UE-Boom-Control-$(uname -m).dmg"
rm -f "$DMG"
hdiutil create -volname 'UE Boom Control' -srcfolder "$work/dmg" -format UDZO -ov "$DMG"
hdiutil verify "$DMG"
dmg_bytes="$(stat -f %z "$DMG")"
echo "DMG: $dmg_bytes bytes (maximum 15000000)"
[[ "$dmg_bytes" -le 15000000 ]] || { echo 'DMG exceeds 15 MB budget.' >&2; exit 1; }
(cd "$DIST"; shasum -a 256 "$(basename "$DMG")" > SHA256SUMS.txt)
echo "Built $DMG"
