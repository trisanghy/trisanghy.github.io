#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/UE Boom Control.app"
BIN="$APP/Contents/MacOS/UEBoomControl"
DEST="${1:-$ROOT/screenshots}"
mkdir -p "$DEST"
# Do not capture an existing user's desktop or actual Bluetooth/media metadata.
for lang in en vi; do
  for page in main speaker device paired actions media schedule settings settings-advanced appearance; do
    out="$DEST/$page-$lang.png"
    rm -f "$out"
    "$BIN" --capture-ui --language "$lang" --page "$page" --output "$out" > "$DEST/capture-$page-$lang.log" 2>&1 &
    pid=$!
    for n in {1..60}; do
      if ! kill -0 "$pid" 2>/dev/null; then break; fi
      sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then kill "$pid"; wait "$pid" || true; echo "Screenshot timed out: $page-$lang"; cat "$DEST/capture-$page-$lang.log"; exit 1; fi
    wait "$pid" || { cat "$DEST/capture-$page-$lang.log"; exit 1; }
    [[ -s "$out" ]]; sips -g pixelWidth -g pixelHeight "$out"
    rm -f "$DEST/capture-$page-$lang.log"
  done
done
