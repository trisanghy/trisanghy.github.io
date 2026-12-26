# NetSpeed (macOS Universal)

Ứng dụng hiển thị tốc độ mạng nhẹ, native Swift/AppKit trên thanh menu macOS — hỗ trợ **Universal (`Apple Silicon arm64` + `Intel x86_64`)**, yêu cầu **macOS 13.0+**.

## Cài đặt bản mới nhất trực tiếp & tự mở (macOS)

Mở **Terminal** và dán lệnh sau để tự động tải file `.dmg` mới nhất, cài vào `/Applications` (tự gỡ quarantine) và mở ứng dụng ngay lập tức:

```bash
bash -c 'set -e; URL=$(curl -fsSL "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" | grep -oE "https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/net-speed-[^\" ]+universal\.dmg" | head -n1); [ -n "$URL" ] || { echo "Khong tim thay ban NetSpeed moi nhat"; exit 1; }; TMP=$(mktemp -d); trap "hdiutil detach \"$TMP/mnt\" -quiet 2>/dev/null || true; rm -rf \"$TMP\"" EXIT; curl -fsSL "$URL" -o "$TMP/NetSpeed.dmg"; hdiutil attach "$TMP/NetSpeed.dmg" -nobrowse -quiet -mountpoint "$TMP/mnt"; DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }; pkill -x NetSpeed 2>/dev/null || true; rm -rf "$DEST/NetSpeed.app"; ditto "$TMP/mnt/NetSpeed.app" "$DEST/NetSpeed.app"; xattr -dr com.apple.quarantine "$DEST/NetSpeed.app" 2>/dev/null || true; open "$DEST/NetSpeed.app"'
```

Hoặc tải file `.dmg` thủ công tại [GitHub Releases (`net-speed-v1.0.0`)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/net-speed-v1.0.0).

## Tính năng

- Hiển thị tốc độ **Upload** và **Download** theo thời gian thực ngay trên menu bar macOS
- Bật / tắt riêng **Hiển thị Tốc độ Upload** và **Hiển thị Tốc độ Download**
- **Ẩn biểu tượng mũi tên** (`↑` / `↓`)
- **Ẩn đơn vị** (`Mbps` / `MB/s`)
- Chuyển đổi đơn vị **Mbps** / **MB/s**
- **Ứng dụng đang sử dụng mạng**: bấm hoặc di chuột vào để xem danh sách các ứng dụng đang dùng mạng theo thời gian thực, sắp xếp từ nhiều đến ít
- Đổi ngôn ngữ **Tiếng Việt** / **English**
- **Khởi động cùng máy** (`SMAppService`)
