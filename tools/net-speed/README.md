# MacNetspeed

**MacNetspeed** là ứng dụng hiển thị tốc độ mạng siêu nhẹ, viết hoàn toàn bằng Swift/AppKit chạy native trên thanh menu macOS (**Universal Binary: Apple Silicon `arm64` + Intel `x86_64`**, hỗ trợ **macOS 13.0+**).

## Cài đặt bản mới nhất & tự mở (macOS)

Mở **Terminal** và chạy lệnh sau để tự động tải bản `.dmg` mới nhất của **MacNetspeed**, cài vào `/Applications`, gỡ cảnh báo quarantine và mở ứng dụng ngay lập tức:

```bash
bash -c 'set -e; URL=$(curl -fsSL "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" | grep -oE "https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-[^\" ]+universal\.dmg" | head -n1); [ -n "$URL" ] || { echo "Khong tim thay ban MacNetspeed moi nhat"; exit 1; }; TMP=$(mktemp -d); trap "hdiutil detach \"$TMP/mnt\" -quiet 2>/dev/null || true; rm -rf \"$TMP\"" EXIT; curl -fsSL "$URL" -o "$TMP/MacNetspeed.dmg"; hdiutil attach "$TMP/MacNetspeed.dmg" -nobrowse -quiet -mountpoint "$TMP/mnt"; DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }; pkill -x MacNetspeed 2>/dev/null || true; pkill -x NetSpeed 2>/dev/null || true; rm -rf "$DEST/NetSpeed.app" "$DEST/MacNetspeed.app"; ditto "$TMP/mnt/MacNetspeed.app" "$DEST/MacNetspeed.app"; xattr -dr com.apple.quarantine "$DEST/MacNetspeed.app" 2>/dev/null || true; open "$DEST/MacNetspeed.app"'
```

Hoặc tải file `.dmg` thủ công tại [GitHub Releases (`macnetspeed-v1.0.1`)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-v1.0.1).

## Tính năng nổi bật

- **Hiển thị tốc độ mạng gọn gàng trên thanh menu**
  - Theo dõi tốc độ **Upload** và **Download** theo thời gian thực.
  - Bật/tắt độc lập từng dòng **Upload** hoặc **Download**.
  - Tuỳ chọn **Ẩn biểu tượng mũi tên** (`↑` / `↓`) và **Ẩn đơn vị** (`Mbps` / `MB/s`) cho giao diện tối giản.
  - Chuyển nhanh giữa **Mbps** và **MB/s**.
- **Quản lý ứng dụng đang dùng mạng**
  - Mục **Ứng dụng đang sử dụng mạng** liệt kê trực tiếp các ứng dụng đang phát sinh lưu lượng, sắp xếp từ nhiều đến ít kèm tốc độ tải xuống/tải lên theo thời gian thực.
  - Có **nút `✕` ngay cạnh từng ứng dụng** để đóng nhanh trực tiếp từ menu (giữ phím `⌥ Option` khi bấm `✕` để buộc thoát ngay).
- **Nhẹ và thân thiện với macOS**
  - Chạy nền trên menu bar (không chiếm Dock), hỗ trợ cả chế độ Sáng/Tối.
  - Chuyển đổi giao diện **Tiếng Việt / English**.
  - Hỗ trợ **Khởi động cùng máy** native qua `SMAppService`.
