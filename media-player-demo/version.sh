#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base=c9d1d9c225570f5b744fbbc8657d92eb60926539
ref="${1:-HEAD}"
git merge-base --is-ancestor "$base" "$ref" || { echo "Version history missing 0.9.0 anchor" >&2; exit 1; }
cd "$(git rev-parse --show-toplevel)"
patch="$(git rev-list --first-parent --full-history --count "$base..$ref" -- media-player-demo .github/workflows/open-media-player-demo.yml ':(exclude)media-player-demo/previews/**' ':(exclude)media-player-demo/previews-local/**' ':(exclude)media-player-demo/dist/**')"
[[ "$patch" =~ ^[0-9]+$ ]]
printf '0.9.%s\n' "$patch"
