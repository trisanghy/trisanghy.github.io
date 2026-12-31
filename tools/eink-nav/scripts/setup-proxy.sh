#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# E-Ink Nav — 1-Command Cloudflare Worker Proxy & App Token Installer
# Repo: https://github.com/trisanghy/trisanghy.github.io (branch: tools/eink-nav)
# Free tier: Cloudflare Workers (100,000 req/day) + Google Maps Essentials (10,000/mo)
# ==============================================================================

echo ""
echo "=========================================================="
echo "  E-Ink Nav Proxy Installer (Cloudflare Worker + Token)"
echo "=========================================================="
echo ""

if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
  echo "Loi: Chua cai Node.js (can Node 18+). Cai tai: https://nodejs.org"
  exit 1
fi

WORK_DIR="${HOME}/.eink-nav-proxy-setup"
REPO_TAR="https://codeload.github.com/trisanghy/trisanghy.github.io/tar.gz/refs/heads/tools/eink-nav"

echo "[1/5] Dang tai module Cloudflare Worker tu GitHub..."
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
curl -fsSL "$REPO_TAR" | tar -xz -C "$WORK_DIR" --strip-components=1

WORKER_DIR="$WORK_DIR/tools/eink-nav/worker"
if [ ! -d "$WORKER_DIR" ]; then
  echo "Loi: Khong tim thay thu muc worker trong ma nguon."
  exit 1
fi
cd "$WORKER_DIR"

echo "[2/5] Dang cai dat dependencies (wrangler)..."
npm install --no-audit --no-fund

echo ""
echo "[3/5] Dang nhap tai khoan Cloudflare (mien phi)..."
npx wrangler whoami >/dev/null 2>&1 || npx wrangler login

echo ""
echo "[4/5] Cau hinh Google Maps API Key & X-App-Token"
echo "  -> Can bat 'Places API (New)' va 'Routes API' tren Google Cloud Console."
read -r -p "Dan Google Maps API Key cua ban: " GMAPS_KEY
if [ -z "$GMAPS_KEY" ]; then
  echo "Loi: Khong duoc de trong Google Maps API Key."
  exit 1
fi

DEFAULT_TOKEN="eink-$(openssl rand -hex 8 2>/dev/null || date +%s)"
read -r -p "Nhap X-App-Token tuy chon (Enter de dung [$DEFAULT_TOKEN]): " APP_TOKEN
APP_TOKEN="${APP_TOKEN:-$DEFAULT_TOKEN}"

printf "%s" "$GMAPS_KEY" | npx wrangler secret put GOOGLE_MAPS_API_KEY
printf "%s" "$APP_TOKEN" | npx wrangler secret put APP_TOKEN

echo ""
echo "[5/5] Dang deploy Worker len Cloudflare..."
DEPLOY_OUT="$(npx wrangler deploy 2>&1)"
echo "$DEPLOY_OUT"

WORKER_URL="$(printf "%s" "$DEPLOY_OUT" | grep -Eo 'https://[a-zA-Z0-9._-]+\.workers\.dev' | head -n 1 || true)"

echo ""
echo "=========================================================="
echo "  HOAN TAT! Dan 2 thong so nay vao app E-Ink Nav (Cai dat -> Nang cao):"
echo "  URL Proxy   : ${WORKER_URL:-https://eink-nav-proxy.<subdomain>.workers.dev}"
echo "  X-App-Token : $APP_TOKEN"
echo "=========================================================="
echo ""
