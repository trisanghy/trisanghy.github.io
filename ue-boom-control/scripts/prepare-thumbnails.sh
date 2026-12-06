#!/bin/bash
# Generate the catalog only when it is absent or its approved revision changes.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
base="$ROOT/assets/approved/v1"
dest="$base/thumbnails"
revision="$(sed -nE 's/^[[:space:]]*static let revision = "([a-f0-9]{40})".*/\1/p' "$ROOT/Sources/Main.swift")"
[[ "$revision" =~ ^[a-f0-9]{40}$ ]]
ids=(night lagoon ultraviolet heather-gray forest sunset azure-blue berry-pink cotton-white graphite unicorn tropical avocado peach lagoon-waves love graffiti monochrome-art geo-pacific camo)
valid() {
  [[ -f "$dest/REVISION" && "$(cat "$dest/REVISION")" == "$revision" && -f "$dest/SHA256SUMS.txt" ]] || return 1
  for id in "${ids[@]}"; do [[ -s "$dest/$id.png" ]] || return 1; done
  (cd "$dest"; shasum -a 256 -c SHA256SUMS.txt >/dev/null) || return 1
}
if valid; then echo 'Using checked-in thumbnails; no full artwork needed.'; exit 0; fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
for id in "${ids[@]}"; do
  [[ -s "$base/full/$id.png" ]] || { echo "Thumbnail catalog missing or stale; source PNG required: $id" >&2; exit 1; }
  /usr/bin/sips -s format png -Z 256 "$base/full/$id.png" --out "$work/$id.png" >/dev/null
  /usr/bin/sips -g hasAlpha "$work/$id.png" | grep -Eq 'hasAlpha: yes'
done
printf '%s\n' "$revision" > "$work/REVISION"
(cd "$work"; shasum -a 256 *.png > SHA256SUMS.txt)
mkdir -p "$dest"
cp "$work/"*.png "$work/REVISION" "$work/SHA256SUMS.txt" "$dest/"
valid
echo "Thumbnail catalog: $(find "$dest" -name '*.png' -type f -exec stat -f %z {} + | awk '{n+=$1} END{print n}') bytes"
