#!/bin/bash
# Build the current branch in an isolated temp directory and install the verified DMG.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo 'Apple Silicon macOS required.' >&2; exit 1; }
xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 || { echo 'Install Apple Command Line Tools: xcode-select --install' >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
repo=trisanghy/trisanghy.github.io
curl -fsSL --retry 3 "https://api.github.com/repos/$repo/commits/ue-boom-control" -o "$work/head.json"
sha="$(/usr/bin/plutil -extract sha raw -o - "$work/head.json")"
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo 'Invalid branch commit' >&2; exit 1; }
echo "Building source commit $sha"
curl -fL --retry 3 "https://codeload.github.com/$repo/tar.gz/$sha" -o "$work/source.tar.gz"
mkdir "$work/src"
tar -xzf "$work/source.tar.gz" -C "$work/src" --strip-components 1
project="$work/src/ue-boom-control"
test -f "$project/Sources/Main.swift"
bash "$project/scripts/build.sh"
bash "$project/scripts/install.sh" --local-dist "$project/dist"
echo 'Build, install and launch complete. Temporary sources, DMG and build files will be removed.'
