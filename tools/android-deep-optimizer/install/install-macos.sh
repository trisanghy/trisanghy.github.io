#!/usr/bin/env bash
set -euo pipefail

REPO="trisanghy/trisanghy.github.io"
APP_NAME="Android Deep Optimizer.app"
ASSET_NAME="AndroidDeepOptimizer-macOS-arm64.zip"
TMP_DIR="$(mktemp -d)"

echo "Dang tai ban moi nhat cua Android Deep Optimizer cho macOS..."
TAG=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases" \
  | python3 -c "import sys,json; rels=json.load(sys.stdin); tags=[r['tag_name'] for r in rels if r['tag_name'].startswith('android-deep-optimizer-v')]; print(tags[0] if tags else 'android-deep-optimizer-v1.0.0')")

URL="https://github.com/${REPO}/releases/download/${TAG}/${ASSET_NAME}"
curl -fL "$URL" -o "${TMP_DIR}/${ASSET_NAME}"

echo "Dang giai nen vao /Applications/${APP_NAME}..."
rm -rf "/Applications/${APP_NAME}"
ditto -xk "${TMP_DIR}/${ASSET_NAME}" "/Applications/"
xattr -dr com.apple.quarantine "/Applications/${APP_NAME}" 2>/dev/null || true
rm -rf "${TMP_DIR}"

echo "Cai dat thanh cong (${TAG})! Dang mo ung dung..."
open "/Applications/${APP_NAME}"
