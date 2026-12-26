# MacNetspeed

**MacNetspeed** là ứng dụng hiển thị tốc độ mạng và theo dõi tài nguyên siêu nhẹ, viết hoàn toàn bằng Swift/AppKit chạy native trên thanh menu macOS (**Universal Binary: Apple Silicon `arm64` + Intel `x86_64`**, hỗ trợ **macOS 13.0+**).

## Cài đặt bản mới nhất & tự mở (macOS)

Mở **Terminal** và chạy lệnh sau để tự động tải bản `.dmg` mới nhất của **MacNetspeed**, cài vào `/Applications`, gỡ cảnh báo quarantine và mở ứng dụng ngay lập tức:

```bash
bash -c 'set -e; URL=$(curl -fsSL "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" | grep -oE "https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-[^\" ]+universal\.dmg" | head -n1); [ -n "$URL" ] || { echo "Khong tim thay ban MacNetspeed moi nhat"; exit 1; }; TMP=$(mktemp -d); trap "hdiutil detach \"$TMP/mnt\" -quiet 2>/dev/null || true; rm -rf \"$TMP\"" EXIT; curl -fsSL "$URL" -o "$TMP/MacNetspeed.dmg"; hdiutil attach "$TMP/MacNetspeed.dmg" -nobrowse -quiet -mountpoint "$TMP/mnt"; DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }; pkill -x MacNetspeed 2>/dev/null || true; pkill -x NetSpeed 2>/dev/null || true; rm -rf "$DEST/NetSpeed.app" "$DEST/MacNetspeed.app"; ditto "$TMP/mnt/MacNetspeed.app" "$DEST/MacNetspeed.app"; xattr -dr com.apple.quarantine "$DEST/MacNetspeed.app" 2>/dev/null || true; open "$DEST/MacNetspeed.app"'
```

Hoặc tải file `.dmg` thủ công tại [GitHub Releases (`macnetspeed-v1.1.0`)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-v1.1.0).

## Tính năng nổi bật

- **Thanh menu tối giản & đồng màu hệ thống**
  - Hiển thị tốc độ **Upload** và **Download** theo thời gian thực, tự động đồng màu với thanh trạng thái Sáng/Tối của macOS.
  - Bật/tắt riêng **Upload** hoặc **Download**, **Ẩn biểu tượng mũi tên** (`↑`/`↓`), **Ẩn đơn vị**, chuyển nhanh **Mbps** / **MB/s**.
- **Popup theo dõi nổi luôn trên cùng (Borderless HUD) với 3 tab: Mạng · CPU · RAM**
  - Chỉ bắt đầu ghi nhận phiên theo dõi khi bạn bấm mở popup (và tự dừng khi bấm **nút `✕`** để tiết kiệm pin & CPU).
  - **Tab Mạng**: theo dõi tốc độ hiện tại và **tổng dung lượng mạng đã sử dụng kể từ lúc mở** (cả hệ thống lẫn từng ứng dụng, sắp xếp từ nhiều đến ít).
  - **Tab CPU & Tab RAM**: cơ chế theo dõi phiên tương tự — hiển thị mức sử dụng hiện tại + đỉnh cao nhất (`Peak`) của hệ thống và từng ứng dụng.
  - **Nút `✕` đóng nhanh cạnh từng ứng dụng** ở cả 3 tab (bấm để đóng nhẹ nhàng, giữ `⌥ Option` + bấm `✕` để buộc thoát) và nút **`↻`** đặt lại bộ đếm phiên.
  - Thiết kế **borderless kính mờ đồng màu** liền mạch, có thể kéo thả vị trí tự do và luôn nổi trên mọi không gian làm việc.
- **Đa ngôn ngữ (11 ngôn ngữ phổ biến nhất)**
  - Tiếng Việt, English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Русский, Português.
- **Khởi động cùng máy** native qua `SMAppService`.
