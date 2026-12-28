#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
ARCH="${1:-amd64}"
OUT="dist/XiaoxinKbdLight-windows-${ARCH}.exe"
mkdir -p dist

echo "Running unit tests..."
go test -v ./...

echo "Building ${OUT}..."
CGO_ENABLED=0 GOOS=windows GOARCH="${ARCH}" go build -trimpath -ldflags="-H=windowsgui -s -w" -o "${OUT}" .
ls -lh "${OUT}"
