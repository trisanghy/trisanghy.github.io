<div align="center">

# MacNetspeed & Win11Netspeed Lite (`v1.5.x`)

**Ứng dụng đo tốc độ mạng, theo dõi CPU · RAM · Pin · Điều khiển Quạt · Giữ sáng màn hình & Chặn mạng từng ứng dụng siêu gọn nhẹ cho macOS & Windows 11**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![macOS](https://img.shields.io/badge/MacNetspeed-v1.5.1%20(1.25%20MB)-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-v1.5.1)
[![Windows 11](https://img.shields.io/badge/Win11Netspeed-v1.5.1%20(0.4%20MB%20Lite%20%7C%2068%20MB)-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/win11netspeed-v1.5.1)

**🌐 Ngôn ngữ / Languages:** **Tiếng Việt** · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ Cài đặt & cập nhật bản mới nhất (1 dòng lệnh)

### 🍎 macOS — `MacNetspeed v1.5.0` (Universal `Apple Silicon` & `Intel` · chỉ **1.25 MB**)
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/install.sh | bash
```

### 🪟 Windows 11 — `Win11Netspeed v1.5.1` (`x64` & `ARM64`)

**1. Bản Độc lập (~68 MB — chạy ngay không cần cài thêm gì):**
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

**2. Bản Siêu nhẹ (chỉ ~0.40 MB / 400 KB — dành cho máy đã cài sẵn [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0)):**
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

👉 Cần phiên bản **Full (9 Tab Pro: GPU/FPS, Ổ cứng, Kết nối TCP/UDP, Gaming Bar, Giới hạn sạc 80%)**?  
Xem [Win11Netspeed Full (`v2.2.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full/tools/net-speed-full) · [MacNetspeed Full (`v2.1.0`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-mac-full/tools/net-speed-mac-full).

---

## 📸 Ảnh chụp màn hình thực tế (Build CI HiDPI)

### 1. Thanh Taskbar Windows 11 (Bỏ viền · Tùy màu · Tùy cỡ chữ) & Tab Mạng
![Taskbar và Tab Mạng](./screenshots/01_taskbar_and_network_dark.png)

### 2. Tab CPU (Giữ sáng màn hình) · Tab RAM · Tab Pin (W/V/A + ETA)
![CPU, RAM và Pin](./screenshots/02_cpu_ram_battery_tabs.png)

### 3. Tab Quạt (5 Preset · Thủ công · Đường cong nhiệt) & Tab Đã chặn + Desktop Widget
![Tab Quạt](./screenshots/06_fan_control_tabs.png)
![Đã chặn và Desktop Widget](./screenshots/03_blocked_firewall_and_widget.png)

### 4. Cài đặt tập trung · Cập nhật SHA-256 · Bộ 9 Giao diện
![Cài đặt](./screenshots/04_settings_updater_credits.png)
![9 Giao diện](./screenshots/05_themes_showcase.png)

---

## ✨ Các chức năng nổi bật (Đồng bộ 100% giữa macOS & Windows 11)

- **Hiển thị tốc độ mạng trực tiếp trên Menu Bar (macOS) & Taskbar (Windows 11):**
  - Windows 11 hỗ trợ **Bỏ viền & khung nền hoàn toàn** (gỡ triệt để viền DWM xám), **Cỡ chữ (`9–14 pt`)**, **Màu sắc chữ** (Auto + 7 màu nhanh), tự ẩn khi chơi game/xem phim toàn màn hình, tương thích hoàn toàn Windows 11 22H2 / 23H2 / 24H2 / 25H2.
- **6 Tab gọn nhẹ, đủ dùng hằng ngày:**
  1. **`Mạng`**: Tốc độ tức thời & tổng lưu lượng theo từng ứng dụng, hỗ trợ `Mbps` / `MB/s`.
  2. **`CPU`**: Mức tải từng app + **Giữ sáng màn hình (`Keep Screen Awake`)** với 6 preset (`15p`, `30p`, `1g`, `2g`, `4g`, `∞`) kèm đồng hồ đếm ngược.
  3. **`RAM`**: Xếp hạng app ngốn bộ nhớ kèm đỉnh phiên.
  4. **`Pin`**: Công suất sạc/xả thực tế (USB-C `SystemPowerIn` trên Mac & `IOCTL_BATTERY_*` trên Win), W/V/A, sức khoẻ pin, chu kỳ, dự đoán thời gian đầy/dùng.
  5. **`Quạt`**: Điều khiển quạt **5 Preset** (`Hệ thống`, `Yên tĩnh`, `Cân bằng`, `Hiệu năng`, `Mát tối đa`), **Thủ công (slider)** & **Tự động theo nhiệt độ** (tự lưu cài đặt).
  6. **`Đã chặn`**: Chặn mạng từng ứng dụng cấp kernel (**Seatbelt IP/DNS** trên macOS & **Windows Firewall WFP** trên Windows 11) không làm crash app + nút tắt hẳn cây tiến trình (`✕`).
- **Tiện ích đi kèm:** Desktop Widget kính mờ nổi, 9 Giao diện đẹp, 11 Ngôn ngữ, phím `Esc` ẩn nhanh, Tự cập nhật xác thực **SHA-256**.

---

## 🏆 Lợi thế của bản Lite

- **Siêu nhẹ & không tốn tài nguyên:** **1.25 MB** trên macOS (Universal `arm64 + x86_64`) và chỉ **400 KB (`0.40 MB`)** trên Windows 11 bản Lite-Runtime.
- **Tập trung 6 tab thiết yếu:** Giao diện tối giản, dễ dùng ngay từ giây đầu, không rối mắt.
- **Chặn mạng cấp kernel an toàn:** Khác với proxy giả, chặn thật ở tầng hệ điều hành mà vẫn giữ kết nối nội bộ giúp ứng dụng mở ngoại tuyến ổn định.

---

## 📖 Hướng dẫn sử dụng nhanh

1. **Mở / Ẩn bảng giám sát:** Nhấp chuột trái vào thanh tốc độ trên Taskbar (Windows) hoặc Menu Bar (macOS). Bấm **`Esc`**, **`−`** hoặc **`×`** để ẩn gọn.
2. **Tùy biến Taskbar Windows 11:** Vào **`⚙ Cài đặt`** → bật **`Bỏ viền & khung nền`**, chọn **`Cỡ chữ`** và **`Màu sắc chữ`**.
3. **Bật Giữ sáng màn hình / Chỉnh Quạt:** Vào tab **`CPU`** (chọn `15p–∞`) hoặc tab **`Quạt`** (chọn 1 trong 5 Preset hoặc kéo thanh trượt).
4. **Chặn mạng ứng dụng:** Bấm **`⊘`** cạnh ứng dụng bất kỳ; bỏ chặn tại tab **`Đã chặn`**.

---

## 📜 Giấy phép — Mã nguồn mở không thương mại

Dự án được phát hành theo giấy phép **Mã nguồn mở không thương mại — [CC BY-NC-SA 4.0](./LICENSE)** bởi **trisanghy**:
- ✅ Miễn phí sử dụng, học tập, xem và sửa mã nguồn cho mục đích cá nhân / phi thương mại (có ghi nguồn `trisanghy`).
- ❌ Nghiêm cấm bán lại, đóng gói thương mại, kiếm tiền quảng cáo hoặc phân phối thương mại khi chưa được tác giả đồng ý bằng văn bản.
