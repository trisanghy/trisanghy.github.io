# MacNetspeed

**MacNetspeed** là ứng dụng hiển thị tốc độ mạng, theo dõi CPU / RAM / Pin, quản lý & chặn mạng ứng dụng siêu nhẹ, viết hoàn toàn bằng Swift/AppKit chạy native cho macOS (**Universal Binary: Apple Silicon `arm64` + Intel `x86_64`**, hỗ trợ **macOS 13.0+**).

## Cài đặt bản mới nhất & tự mở (macOS)

Mở **Terminal** và chạy lệnh sau để tự động tải bản `.dmg` mới nhất của **MacNetspeed**, cài vào `/Applications`, gỡ cảnh báo quarantine và mở ngay ứng dụng:

```bash
bash -c 'set -e; URL=$(curl -fsSL "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" | grep -oE "https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-[^\" ]+universal\.dmg" | head -n1); [ -n "$URL" ] || { echo "Khong tim thay ban MacNetspeed moi nhat"; exit 1; }; TMP=$(mktemp -d); trap "hdiutil detach \"$TMP/mnt\" -quiet 2>/dev/null || true; rm -rf \"$TMP\"" EXIT; curl -fsSL "$URL" -o "$TMP/MacNetspeed.dmg"; hdiutil attach "$TMP/MacNetspeed.dmg" -nobrowse -quiet -mountpoint "$TMP/mnt"; DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }; pkill -x MacNetspeed 2>/dev/null || true; pkill -x NetSpeed 2>/dev/null || true; rm -rf "$DEST/NetSpeed.app" "$DEST/MacNetspeed.app"; ditto "$TMP/mnt/MacNetspeed.app" "$DEST/MacNetspeed.app"; xattr -dr com.apple.quarantine "$DEST/MacNetspeed.app" 2>/dev/null || true; open "$DEST/MacNetspeed.app"'
```

Hoặc tải file `.dmg` thủ công tại [GitHub Releases (`macnetspeed-v1.3.1`)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-v1.3.1).

## Tính năng nổi bật

- **Thanh menu linh hoạt & đồng màu hệ thống**
  - Hiển thị tốc độ **Upload / Download** và tuỳ chọn hiển thị thêm **CPU / RAM** ngay trên thanh menu macOS.
  - Bật/tắt riêng từng mục, **Ẩn biểu tượng mũi tên**, **Ẩn đơn vị**, **Ẩn biểu tượng CPU/RAM**, **Ẩn dấu `%`**, chuyển nhanh **Mbps / MB/s**.
- **Popup Borderless luôn nổi (không viền góc mờ) với 5 tab: Mạng · CPU · RAM · Pin · Đã chặn**
  - **Mạng · CPU · RAM**: đồ thị sparkline thời gian thực, thống kê tổng dung lượng & đỉnh `Peak`, danh sách ứng dụng sắp xếp từ nhiều đến ít.
  - **Tab Pin (`IOKit AppleSmartBattery`)**:
    - *Khi dùng pin*: **biểu đồ pin**, công suất xả (`-W`), **dự đoán thời gian sử dụng còn lại**, sức khoẻ pin, chu kỳ & nhiệt độ.
    - *Khi cắm sạc*: **biểu đồ công suất sạc (`+W`)** kèm đường `%` pin, công suất củ sạc, **dự đoán thời gian sạc đầy & giờ đạt 100%**.
    - Danh sách **ứng dụng tiêu thụ pin** ngay bên dưới.
  - **Nút `−` (Ẩn popup)** cạnh nút **`✕` (Đóng)**: ẩn gọn popup xuống thanh menu nhưng vẫn giữ phiên theo dõi tiếp tục chạy.
  - **Nút `✕` tắt triệt để toàn bộ tiến trình ứng dụng** (kể cả app chạy ngầm/Electron như Zalo, Chrome) và bảo vệ tiến trình hệ thống macOS quan trọng.
  - **Nút `⊘` chặn mạng triệt để** từng ứng dụng (cách ly IP qua Seatbelt Sandbox + canh chặn khi mở lại) và **Tab `Đã chặn`** để bấm **`Bỏ chặn`** bất cứ lúc nào.
- **Widget Desktop trực tiếp**
  - Hiển thị trên Desktop (hoặc ghim luôn nổi trên cùng), kéo thả & tự lưu vị trí, theo dõi tốc độ mạng + sparkline + CPU + RAM + Pin/Công suất sạc.
- **9 Giao diện (Theme) & Cài đặt tập trung**
  - **Theme**: Theo hệ thống, Sáng, Tối, **AMOLED**, **Trong suốt**, **Midnight Blue**, **Nord Frost**, **Emerald Night**, **Rose Quartz**.
  - **Thời gian lấy mẫu** (`0.5s` / `1s` / `2s` / `5s`), **mốc tính thống kê** (từ khi mở popup hoặc khi mở app), **tự động xoá log** (`1 giờ` → `30 ngày` / không tự xoá) + nút **Xoá ngay**.
  - **11 ngôn ngữ phổ biến**: Tiếng Việt, English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Русский, Português.
  - **Khởi động cùng máy** native qua `SMAppService`.
