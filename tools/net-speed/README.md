# MacNetspeed

**MacNetspeed** là ứng dụng hiển thị tốc độ mạng, theo dõi CPU/RAM, quản lý & chặn mạng ứng dụng siêu nhẹ, viết hoàn toàn bằng Swift/AppKit chạy native cho macOS (**Universal Binary: Apple Silicon `arm64` + Intel `x86_64`**, hỗ trợ **macOS 13.0+**).

## Cài đặt bản mới nhất & tự mở (macOS)

Mở **Terminal** và chạy lệnh sau để tự động tải bản `.dmg` mới nhất của **MacNetspeed**, cài vào `/Applications`, gỡ cảnh báo quarantine và mở ngay ứng dụng:

```bash
bash -c 'set -e; URL=$(curl -fsSL "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" | grep -oE "https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-[^\" ]+universal\.dmg" | head -n1); [ -n "$URL" ] || { echo "Khong tim thay ban MacNetspeed moi nhat"; exit 1; }; TMP=$(mktemp -d); trap "hdiutil detach \"$TMP/mnt\" -quiet 2>/dev/null || true; rm -rf \"$TMP\"" EXIT; curl -fsSL "$URL" -o "$TMP/MacNetspeed.dmg"; hdiutil attach "$TMP/MacNetspeed.dmg" -nobrowse -quiet -mountpoint "$TMP/mnt"; DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }; pkill -x MacNetspeed 2>/dev/null || true; pkill -x NetSpeed 2>/dev/null || true; rm -rf "$DEST/NetSpeed.app" "$DEST/MacNetspeed.app"; ditto "$TMP/mnt/MacNetspeed.app" "$DEST/MacNetspeed.app"; xattr -dr com.apple.quarantine "$DEST/MacNetspeed.app" 2>/dev/null || true; open "$DEST/MacNetspeed.app"'
```

Hoặc tải file `.dmg` thủ công tại [GitHub Releases (`macnetspeed-v1.2.0`)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-v1.2.0).

## Tính năng nổi bật

- **Thanh menu linh hoạt & đồng màu hệ thống**
  - Hiển thị tốc độ **Upload / Download** và tuỳ chọn hiển thị thêm **CPU / RAM** ngay trên thanh menu macOS.
  - Bật/tắt riêng Upload, Download, CPU, RAM; **Ẩn biểu tượng mũi tên**, **Ẩn đơn vị**, **Ẩn biểu tượng CPU/RAM**, **Ẩn dấu `%`**, chuyển nhanh **Mbps / MB/s**.
- **Popup Borderless kính mờ luôn nổi (không viền góc mờ) với 4 tab**
  - **Mạng · CPU · RAM**: đồ thị sparkline thời gian thực, thống kê tổng dung lượng & đỉnh `Peak`, danh sách ứng dụng sắp xếp từ nhiều đến ít.
  - **Nút `✕` tắt triệt để toàn bộ tiến trình ứng dụng** (kể cả app chạy ngầm/Electron như Zalo, Chrome) và tự động bảo vệ tiến trình hệ thống quan trọng (không thể tắt nhầm gây lỗi macOS).
  - **Nút `⊘` chặn mạng triệt để** từng ứng dụng (cách ly IP hoàn toàn qua Seatbelt Sandbox + bảo vệ khi mở lại) và **Tab `Đã chặn`** để bấm **`Bỏ chặn`** bất cứ lúc nào.
- **Widget Desktop live**
  - Hiển thị trực tiếp trên màn hình Desktop (hoặc ghim luôn nổi trên cùng), kéo thả tự do & lưu vị trí, theo dõi tốc độ mạng + sparkline + CPU/RAM theo thời gian thực.
- **Tất cả tuỳ chọn gọn gàng trong Cài đặt**
  - Chọn **thời gian lấy mẫu** (`0.5s` / `1s` / `2s` / `5s`).
  - Chọn **tính thống kê từ khi mở popup hoặc từ khi mở app** (có lưu log bền vững).
  - Chọn **thời gian tự động xoá log** (`1 giờ`, `6 giờ`, `12 giờ`, `1 ngày`, `3 ngày`, `1 tuần`, `30 ngày`, `Không tự xoá`) + nút **Xoá ngay**.
  - **11 ngôn ngữ phổ biến**: Tiếng Việt, English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Русский, Português.
  - **Khởi động cùng máy** native qua `SMAppService`.
