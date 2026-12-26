# MacNetspeed Full (`v2.0.0`)

Phiên bản **Full (9 Tab Pro)** dành riêng cho **macOS (`arm64` Apple Silicon & `x86_64` Intel, macOS 13.0+)** — port đầy đủ kiến trúc từ **Win11Netspeed Full** lên native Swift / AppKit / IOKit:

- **9 Tab giám sát chuyên sâu**: `Mạng` · `CPU` (+ **Giữ sáng màn hình** `15p / 30p / 1g / 2g / 4g / ∞` bằng native `IOPMAssertion`) · `GPU` (`IOKit IOAccelerator` Utilization, Renderer/Tiler, VRAM) · `RAM` · `Ổ đĩa` (`IOBlockStorageDriver` Read/Write MB/s + dung lượng phân vùng APFS) · **`Nhiệt/Quạt`** (Apple SMC đọc RPM + đa vùng nhiệt CPU/GPU/SSD/RAM/Pin + **5 Preset nhanh** + **Thủ công** + **Tự động theo nhiệt độ** + tự động lưu cài đặt) · `Pin` (USB-C `SystemPowerIn` W/V/A, ETA) · `Kết nối` (TCP/UDP trực tiếp + `Copy IP`) · `Đã chặn` (Seatbelt Kernel IP/DNS Block + Mở ngoại tuyến).
- **Xuất log phiên CSV 1 chạm** (`↓` trên thanh header, tự lưu vào `~/Downloads`).
- **9 Giao diện · 11 Ngôn ngữ · Tự cập nhật xác minh SHA-256** (`macnetspeed-full-v*`).

## Cài đặt bản mới nhất & tự mở (macOS Terminal)

```bash
bash -c 'set -e; URL=$(curl -fsSL "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" | grep -oE "https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-full-[^\" ]+universal\.dmg" | head -n1); [ -n "$URL" ] || { echo "Khong tim thay ban MacNetspeed Full moi nhat"; exit 1; }; TMP=$(mktemp -d); trap "hdiutil detach \"$TMP/mnt\" -quiet 2>/dev/null || true; rm -rf \"$TMP\"" EXIT; curl -fsSL "$URL" -o "$TMP/MacNetspeedFull.dmg"; hdiutil attach "$TMP/MacNetspeedFull.dmg" -nobrowse -quiet -mountpoint "$TMP/mnt"; DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }; pkill -x MacNetspeedFull 2>/dev/null || true; rm -rf "$DEST/MacNetspeedFull.app"; ditto "$TMP/mnt/MacNetspeedFull.app" "$DEST/MacNetspeedFull.app"; xattr -dr com.apple.quarantine "$DEST/MacNetspeedFull.app" 2>/dev/null || true; open "$DEST/MacNetspeedFull.app"'
```
