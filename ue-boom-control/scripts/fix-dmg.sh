#!/bin/bash
# Repair quarantine metadata on the installed, locally verified app only.
set -euo pipefail
APP="${1:-$HOME/Applications/UE Boom Control.app}"
[[ -d "$APP" && ! -L "$APP" && "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist")" == local.ueboom.control ]] || { echo 'Expected UE Boom Control.app'; exit 1; }
/usr/bin/codesign --verify --strict "$APP"
/usr/bin/xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
open "$APP"
echo 'Verified app opened. No system-wide security settings changed.'
