#!/bin/bash
# Install the most recent verified DMG committed on the project branch.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo 'This CI DMG supports Apple Silicon macOS only.' >&2; exit 1; }
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 13 )) || { echo 'macOS 13 or newer required.' >&2; exit 1; }
REPO=trisanghy/trisanghy.github.io
work="$(mktemp -d)"; mount="$work/mount"; mkdir "$mount"
DEST="$HOME/Applications/UE Boom Control.app"
BACKUP=""; STAGED=""; mounted=0; installed=0
cleanup() {
  local rc=$?
  if (( rc != 0 && installed == 1 )); then
    # Stop only the app we installed, and restore the previous version if available.
    /usr/bin/osascript -e 'if application id "local.ueboom.control" is running then tell application id "local.ueboom.control" to quit' >/dev/null 2>&1 || true
    sleep 1
    if ! pgrep -x UEBoomControl >/dev/null; then
      rm -rf "$DEST"
      if [[ -n "$BACKUP" && -d "$BACKUP" ]]; then mv "$BACKUP" "$DEST"; open "$DEST" || true; fi
    else
      echo "New app still running; previous version kept at $BACKUP" >&2
    fi
  fi
  (( mounted == 0 )) || hdiutil detach "$mount" >/dev/null 2>&1 || true
  [[ -z "$STAGED" ]] || rm -rf "$STAGED"
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
DMG=UE-Boom-Control-arm64.dmg
if [[ "${1:-}" == --local-dist ]]; then
  [[ $# -eq 2 && -d "$2" ]] || { echo 'Usage: install.sh --local-dist DIR'; exit 1; }
  TAG=local-build
  cp "$2/$DMG" "$2/SHA256SUMS.txt" "$work/"
else
  # Resolve branch HEAD once; DMG and checksum must come from the same commit.
  curl -fsSL --retry 3 "https://api.github.com/repos/$REPO/commits/ue-boom-control" -o "$work/head.json"
  TAG="$(/usr/bin/plutil -extract sha raw -o - "$work/head.json")"
  [[ "$TAG" =~ ^[0-9a-f]{40}$ ]] || { echo 'Invalid branch commit'; exit 1; }
  BASE="https://raw.githubusercontent.com/$REPO/$TAG/ue-boom-control/releases/latest"
  echo "Downloading branch DMG from $TAG"
  curl -fsSL --retry 3 "$BASE/BUILD.md" -o "$work/BUILD.md"
  cat "$work/BUILD.md"
  SOURCE_SHA="$(awk '/^Source commit: / {print $3; exit}' "$work/BUILD.md")"
  [[ "$SOURCE_SHA" =~ ^[0-9a-f]{40}$ ]] || { echo 'Invalid DMG source provenance' >&2; exit 1; }
  echo "Verified build source: $SOURCE_SHA (branch snapshot: $TAG)"
  # Optional exact source requirement for testing a newly requested fix.
  if [[ -n "${UE_BOOM_EXPECT_SOURCE:-}" && "$SOURCE_SHA" != "$UE_BOOM_EXPECT_SOURCE" ]]; then
    echo "Requested build $UE_BOOM_EXPECT_SOURCE is not published at this snapshot; existing app left unchanged." >&2
    exit 1
  fi
  curl -fL --retry 3 --max-filesize 15000000 "$BASE/$DMG" -o "$work/$DMG"
  curl -fsSL --retry 3 "$BASE/SHA256SUMS.txt" -o "$work/SHA256SUMS.txt"
fi
dmg_bytes="$(stat -f %z "$work/$DMG")"
[[ "$dmg_bytes" -le 15000000 ]] || { echo "DMG exceeds 15 MB budget: $dmg_bytes bytes" >&2; exit 1; }
echo "DMG: $dmg_bytes bytes"
expected="$(awk -v name="$DMG" '$2 == name {print $1}' "$work/SHA256SUMS.txt")"
[[ "$expected" =~ ^[a-fA-F0-9]{64}$ ]] || { echo 'Invalid SHA-256 manifest'; exit 1; }
printf '%s  %s\n' "$expected" "$work/$DMG" | shasum -a 256 -c -
hdiutil verify "$work/$DMG"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$work/$DMG" >/dev/null
mounted=1
SRC="$mount/UE Boom Control.app"
[[ -d "$SRC" && "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$SRC/Contents/Info.plist")" == local.ueboom.control ]]
/usr/bin/codesign --verify --strict "$SRC"
app_bytes="$(find "$SRC" -type f -exec stat -f %z {} + | awk '{n+=$1} END {printf "%.0f\n", n}')"
[[ "$app_bytes" -le 15000000 ]] || { echo "App exceeds 15 MB budget: $app_bytes bytes" >&2; exit 1; }
echo "App: $app_bytes bytes"
mkdir -p "$HOME/Applications"
[[ ! -L "$DEST" ]] || { echo 'Refusing to replace symlink'; exit 1; }
STAGED="$(mktemp -d "$HOME/Applications/.ue-stage.XXXXXX")"
ditto "$SRC" "$STAGED/UE Boom Control.app"
/usr/bin/codesign --verify --strict "$STAGED/UE Boom Control.app"
# Targeted removal only for this verified user-requested ad-hoc signed app; never disable Gatekeeper globally.
/usr/bin/xattr -dr com.apple.quarantine "$STAGED/UE Boom Control.app" 2>/dev/null || true
if [[ -e "$DEST" ]]; then
  [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$DEST/Contents/Info.plist")" == local.ueboom.control ]] || { echo 'Different application at destination'; exit 1; }
  /usr/bin/osascript -e 'if application id "local.ueboom.control" is running then tell application id "local.ueboom.control" to quit' >/dev/null 2>&1 || true
  for i in {1..10}; do pgrep -x UEBoomControl >/dev/null || break; sleep 1; done
  if pgrep -x UEBoomControl >/dev/null; then echo 'Quit the running UE Boom Control first.'; exit 1; fi
  BACKUP="$HOME/Applications/UE Boom Control.backup-$(date +%Y%m%d-%H%M%S)-$$.app"
  mv "$DEST" "$BACKUP"
fi
installed=1
mv "$STAGED/UE Boom Control.app" "$DEST"
open "$DEST"
sleep 5
/usr/bin/codesign --verify --strict "$DEST"
pgrep -x UEBoomControl >/dev/null || { echo 'New app did not remain open.'; exit 1; }
installed=0
# Clean only this project's backups after a launch check; preferences stay intact.
for old in "$HOME/Applications"/"UE Boom Control.backup-"*.app; do
  [[ -d "$old" && ! -L "$old" ]] || continue
  [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$old/Contents/Info.plist" 2>/dev/null || true)" == local.ueboom.control ]] || continue
  rm -rf "$old"
done
echo "Installed and opened $DEST (source: ${SOURCE_SHA:-local-build})."
