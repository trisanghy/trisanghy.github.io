#!/bin/bash
# Always build the latest branch source; fetch only build inputs.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo 'Apple Silicon macOS required.' >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git clone --depth 1 --filter=blob:none --no-checkout --single-branch --branch ue-boom-control https://github.com/trisanghy/trisanghy.github.io.git "$work/source"
cd "$work/source"
paths=(/ue-boom-control/Sources/ /ue-boom-control/Resources/ /ue-boom-control/scripts/ /ue-boom-control/assets/approved/v1/thumbnails/)
if ! git cat-file -e HEAD:ue-boom-control/assets/approved/v1/thumbnails/REVISION 2>/dev/null; then
  echo 'First-time catalog bootstrap: downloading approved originals once.'
  paths+=(/ue-boom-control/assets/approved/v1/full/)
fi
git sparse-checkout set --no-cone "${paths[@]}"
git checkout --force ue-boom-control
# If the approved source revision changed, fetch originals for regeneration.
src_revision="$(sed -nE 's/^[[:space:]]*static let revision = "([a-f0-9]{40})".*/\1/p' ue-boom-control/Sources/Main.swift)"
catalog_revision="$(cat ue-boom-control/assets/approved/v1/thumbnails/REVISION 2>/dev/null || true)"
if [[ "$catalog_revision" != "$src_revision" && ! -d ue-boom-control/assets/approved/v1/full ]]; then
  git sparse-checkout set --no-cone "${paths[@]}" /ue-boom-control/assets/approved/v1/full/
fi
echo "Source: $(git rev-parse HEAD)"
cd ue-boom-control
/bin/bash scripts/build.sh
/bin/bash scripts/install.sh --local-dist "$PWD/dist"
