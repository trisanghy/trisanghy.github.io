#!/bin/bash
# Compatibility entry point: install the latest verified CI build, not the source archive.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo 'Apple Silicon macOS required.' >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
repo=trisanghy/trisanghy.github.io
echo 'Lightweight update: latest verified CI DMG, no source archive or full artwork downloads.'
curl -fsSL --retry 3 "https://raw.githubusercontent.com/$repo/ue-boom-control/ue-boom-control/scripts/install.sh" -o "$work/install.sh"
/bin/bash "$work/install.sh"
