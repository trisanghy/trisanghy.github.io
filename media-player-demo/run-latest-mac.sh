#!/bin/bash
set -euo pipefail
test "$(uname -s)" = Darwin && test "$(uname -m)" = arm64 || { echo "Requires Apple Silicon macOS."; exit 1; }
mode="${1:-try}"
[[ "$mode" == try || "$mode" == install ]] || exit 2
base="https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/experiment/open-media-player-demo/media-player-demo/previews"
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
# Explicit try mode prefers the latest archived Mac local-test build, even
# when the graphics smoke test is red. Installation remains verified-only.
local_test=false
local_base="https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/experiment/open-media-player-demo/media-player-demo/previews-local"
if [[ "$mode" == try ]]; then
  if ! curl -fsSL --retry 2 "$local_base/mac-local-current.txt" -o "$d/current" 2>/dev/null; then
    # Known archived 0.7 local-test package; never fall back to the 0.1 demo.
    sha=d764f549655b99cb4d356d1c695a4da1557a318d
    version=0.7.0
    curl -fsSL --retry 3 "$local_base/$sha/APP-SHA256.txt" -o "$d/apphash"
    curl -fsSL --retry 3 "$local_base/$sha/VLCKIT-ARCHIVE-SHA256.txt" -o "$d/vlchash"
    printf '%s\n%s\n%s\n%s\n' "$sha" "$version" "$(cat "$d/apphash")" "$(cat "$d/vlchash")" > "$d/current"
  fi
  base="$local_base"
  local_test=true
else
  if ! curl -fsSL --retry 2 "$base/mac-current.txt" -o "$d/current" 2>/dev/null; then
    echo "No verified libVLC macOS preview yet. Use try for the unverified local-test build." >&2
    exit 1
  fi
fi
{ read -r sha; read -r version; read -r apphash; read -r vlchash; } < "$d/current"
[[ "$sha" =~ ^[0-9a-f]{40}$ && "$apphash" =~ ^[0-9a-f]{64}$ && "$vlchash" =~ ^[0-9a-f]{64}$ && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid preview manifest"; exit 1; }
[[ "$version" != 0.1.0 ]] || { echo "Old AVFoundation build rejected"; exit 1; }
if [[ "$local_test" == true ]]; then
  curl -fsSL --retry 3 "$base/$sha/source-sha.txt" -o "$d/source-sha"
  test "$(cat "$d/source-sha")" = "$sha"
  curl -fsSL --retry 3 "$base/$sha/MAC-PLAYBACK-TEST-STATUS.txt" -o "$d/test-status"
  echo "Downloading Open Media Player $version ($sha); playback test: $(cat "$d/test-status"). Local test only."
else
  echo "Downloading verified Open Media Player $version ($sha)"
fi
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
