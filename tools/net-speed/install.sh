#!/usr/bin/env bash
set -euo pipefail

echo "Fetching latest MacNetspeed Lite release..."
REL_JSON="$(curl -fsSL -H "User-Agent: MacNetspeed-Installer" "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100")"
URL="$(printf '%s' "$REL_JSON" | grep -oE 'https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-v[^" ]+universal\.dmg' | head -n1)"
SHA_URL="$(printf '%s' "$REL_JSON" | grep -oE 'https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-v[^" ]+/SHA256SUMS' | head -n1 || true)"

if [ -z "$URL" ]; then
  echo "Error: Could not find latest MacNetspeed DMG release." >&2
  exit 1
fi

DMG_NAME="$(basename "$URL")"
TMP="$(mktemp -d)"
cleanup() {
  hdiutil detach "$TMP/mnt" -quiet 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

echo "Downloading $DMG_NAME..."
curl -fsSL "$URL" -o "$TMP/$DMG_NAME"

if [ -n "$SHA_URL" ]; then
  EXPECTED="$(curl -fsSL "$SHA_URL" | grep -F "$DMG_NAME" | awk '{print $1}' | head -n1 || true)"
  if [ -n "$EXPECTED" ]; then
    ACTUAL="$(shasum -a 256 "$TMP/$DMG_NAME" | awk '{print $1}')"
    if [ "$ACTUAL" != "$EXPECTED" ]; then
      echo "Error: SHA-256 verification failed! Expected $EXPECTED, got $ACTUAL." >&2
      exit 1
    fi
    echo "SHA-256 verified OK."
  fi
fi

hdiutil attach "$TMP/$DMG_NAME" -nobrowse -quiet -mountpoint "$TMP/mnt"
DEST="/Applications"
[ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }

pkill -x MacNetspeed 2>/dev/null || true
pkill -x NetSpeed 2>/dev/null || true
sleep 0.3
rm -rf "$DEST/NetSpeed.app" "$DEST/MacNetspeed.app"
ditto "$TMP/mnt/MacNetspeed.app" "$DEST/MacNetspeed.app"
xattr -dr com.apple.quarantine "$DEST/MacNetspeed.app" 2>/dev/null || true

echo "Installed to $DEST/MacNetspeed.app. Launching..."
open "$DEST/MacNetspeed.app"
