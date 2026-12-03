#!/bin/bash
set -euo pipefail
test "$(uname -s)" = Darwin && test "$(uname -m)" = arm64 || { echo "Requires Apple Silicon macOS."; exit 1; }
mode="${1:-try}"
[[ "$mode" == try || "$mode" == install ]] || exit 2
base="https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/experiment/open-media-player-demo/media-player-demo/previews"
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
if ! curl -fsSL --retry 2 "$base/mac-current.txt" -o "$d/current"; then
  echo "No verified libVLC macOS preview yet. Will not fall back to 0.1." >&2
  exit 1
fi
{ read -r sha; read -r version; read -r apphash; read -r vlchash; } < "$d/current"
[[ "$sha" =~ ^[0-9a-f]{40}$ && "$apphash" =~ ^[0-9a-f]{64}$ && "$vlchash" =~ ^[0-9a-f]{64}$ && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid preview manifest"; exit 1; }
[[ "$version" != 0.1.0 ]] || { echo "Old AVFoundation build rejected"; exit 1; }
echo "Downloading verified Open Media Player $version ($sha)"
curl -fL --retry 3 "$base/$sha/OpenMediaPlayer-mac-app.zip" -o "$d/app.zip"
printf '%s  %s\n' "$apphash" "$d/app.zip" | shasum -a 256 -c -
curl -fL --retry 3 "https://download.videolan.org/pub/cocoapods/prod/VLCKit-3.7.3-319ed2c0-79128878.tar.xz" -o "$d/vlc.tar.xz"
printf '%s  %s\n' "$vlchash" "$d/vlc.tar.xz" | shasum -a 256 -c -
ditto -x -k "$d/app.zip" "$d"
app="$d/Open Media Player.app"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")" = "$version"
mkdir -p "$d/vlc" "$app/Contents/Frameworks"
tar -xf "$d/vlc.tar.xz" -C "$d/vlc"
framework="$(find "$d/vlc" -type d -name VLCKit.framework -print -quit)"
test -n "$framework"
ditto "$framework" "$app/Contents/Frameworks/VLCKit.framework"
codesign --force --deep --sign - "$app/Contents/Frameworks/VLCKit.framework"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ "$mode" == install ]]; then
  mkdir -p "$HOME/Applications"
  dest="$HOME/Applications/Open Media Player.app"
  if [[ -e "$dest" ]]; then
    echo "Existing application at $dest; quit and move it aside before installing." >&2
    exit 1
  fi
  ditto "$app" "$dest"
  open "$dest"
else
  open -n -W "$app"
fi
