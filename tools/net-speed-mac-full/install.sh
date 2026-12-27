#!/usr/bin/env bash
set -euo pipefail

echo "Fetching latest MacNetspeed Full release..."
REL_JSON="$(curl -fsSL -H "User-Agent: MacNetspeedFull-Installer" "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100")"
URL="$(printf '%s' "$REL_JSON" | grep -oE 'https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-full-[^" ]+universal\.dmg' | head -n1)"
SHA_URL="$(printf '%s' "$REL_JSON" | grep -oE 'https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-full-[^" ]+/SHA256SUMS' | head -n1 || true)"

if [ -z "$URL" ]; then
  echo "Error: Could not find latest MacNetspeed Full DMG release." >&2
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

pkill -x MacNetspeedFull 2>/dev/null || true
sleep 0.3
rm -rf "$DEST/MacNetspeedFull.app"
ditto "$TMP/mnt/MacNetspeedFull.app" "$DEST/MacNetspeedFull.app"
xattr -dr com.apple.quarantine "$DEST/MacNetspeedFull.app" 2>/dev/null || true

echo "Installed to $DEST/MacNetspeedFull.app. Launching..."
open "$DEST/MacNetspeedFull.app"
