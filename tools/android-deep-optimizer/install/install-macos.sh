#!/usr/bin/env bash
set -euo pipefail

REPO="trisanghy/trisanghy.github.io"
BRANCH="tools/android-deep-optimizer"
APP_NAME="Android Deep Optimizer.app"
DMG_ASSET="AndroidDeepOptimizer-macOS-arm64.dmg"
ZIP_ASSET="AndroidDeepOptimizer-macOS-arm64.zip"
TMP_DIR="$(mktemp -d)"

echo "Dang tim ban moi nhat cua Android Deep Optimizer cho macOS..."
VER=$(curl -fsSL -H "Cache-Control: no-cache" \
  "https://raw.githubusercontent.com/${REPO}/${BRANCH}/tools/android-deep-optimizer/VERSION" | tr -d '[:space:]' || true)

if [[ -n "$VER" ]]; then
  TAG="android-deep-optimizer-v${VER}"
else
  TAG=$(curl -fsSL "https://api.github.com/repos/${REPO}/releases?per_page=100" \
    | python3 -c "import sys,json,re; rels=json.load(sys.stdin); tags=[r['tag_name'] for r in rels if r['tag_name'].startswith('android-deep-optimizer-v')]; tags.sort(key=lambda t: [int(x) for x in re.findall(r'\d+', t)], reverse=True); print(tags[0] if tags else 'android-deep-optimizer-v1.1.0.4')")
fi

pkill -f "Android Deep Optimizer" 2>/dev/null || true

DMG_URL="https://github.com/${REPO}/releases/download/${TAG}/${DMG_ASSET}"
if curl -fL "$DMG_URL" -o "${TMP_DIR}/${DMG_ASSET}"; then
  echo "Dang cai dat tu DMG vao /Applications/${APP_NAME}..."
  MNT_DIR="${TMP_DIR}/mnt"
  mkdir -p "$MNT_DIR"
  hdiutil attach "${TMP_DIR}/${DMG_ASSET}" -nobrowse -quiet -mountpoint "$MNT_DIR"
  rm -rf "/Applications/${APP_NAME}"
  ditto "${MNT_DIR}/${APP_NAME}" "/Applications/${APP_NAME}"
  hdiutil detach "$MNT_DIR" -quiet || true
else
  ZIP_URL="https://github.com/${REPO}/releases/download/${TAG}/${ZIP_ASSET}"
  curl -fL "$ZIP_URL" -o "${TMP_DIR}/${ZIP_ASSET}"
  echo "Dang giai nen ZIP vao /Applications/${APP_NAME}..."
  rm -rf "/Applications/${APP_NAME}"
  ditto -xk "${TMP_DIR}/${ZIP_ASSET}" "/Applications/"
fi

xattr -cr "/Applications/${APP_NAME}" 2>/dev/null || true
rm -rf "${TMP_DIR}"

echo "Cai dat thanh cong (${TAG})! Dang mo ung dung..."
open "/Applications/${APP_NAME}"
