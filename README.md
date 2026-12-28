<div align="center">

# MacNetspeed & Win11Netspeed Lite (`v1.5.x`)

**Ứng dụng đo tốc độ mạng, theo dõi CPU · RAM (+ Dọn RAM) · Pin · Điều khiển Quạt (Helper SMC 1 lần) · Giữ sáng màn hình · Phím tắt toàn cục & Chặn mạng từng ứng dụng siêu gọn nhẹ cho macOS & Windows 11**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![macOS](https://img.shields.io/badge/MacNetspeed-Lite%20(1.28%20MB)-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Windows 11](https://img.shields.io/badge/Win11Netspeed-Lite%20(0.40%20MB%20%7C%2068%20MB)-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)

**🌐 Ngôn ngữ / Languages:** **Tiếng Việt** · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ Cài đặt & cập nhật bản mới nhất (1 dòng lệnh ngắn gọn)

> Tự động tải bản phát hành mới nhất, xác thực **SHA-256**, tự thoát bản cũ, cài đè bản mới và mở ngay ứng dụng.

### 🍎 macOS — `MacNetspeed Lite` (Universal `Apple Silicon` & `Intel` · chỉ **1.28 MB**)
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/install.sh | bash
```

### 🪟 Windows 11 — `Win11Netspeed Lite` (`x64` & `ARM64`)

- **Bản Độc lập (~68.4 MB — chạy ngay, không cần cài thêm gì):**
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```
- **Bản Siêu nhẹ (chỉ ~0.40 MB / 400 KB — cho máy đã có sẵn [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0)):**
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

| Nền tảng & Gói | Kiến trúc | Dung lượng | Ghi chú |
|---|---|---:|---|
| `MacNetspeed-*-universal.dmg` | Apple Silicon `arm64` + Intel `x86_64` | **1.28 MB** | 100% native Swift / AppKit / IOKit |
| `Win11Netspeed-*-win-x64.exe` / `arm64.exe` | Windows 11 x64 / ARM64 | **68.4 MB / 64.8 MB** | Nhúng sẵn .NET 8, tải về chạy ngay |
| `Win11Netspeed-*-win-x64-lite-runtime.exe` / `arm64` | Windows 11 x64 / ARM64 | **0.40 MB / 0.38 MB** | Siêu nhẹ, dùng chung .NET 8 Desktop Runtime |

👉 Tất cả bản phát hành & `SHA256SUMS`: [GitHub Releases](https://github.com/trisanghy/trisanghy.github.io/releases)  
👉 Cần phiên bản **Full (9 Tab Pro: GPU/FPS, Ổ cứng SMART, Kết nối TCP/UDP, Gaming Bar, Giới hạn sạc 80%)**?  
Xem [MacNetspeed Full](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-mac-full) · [Win11Netspeed Full](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full)

---

## 📸 Ảnh chụp màn hình thực tế (Build CI HiDPI)

### 1. Thanh Taskbar Windows 11 (Bỏ viền · Tùy màu · Tùy cỡ chữ) & Tab Mạng
![Taskbar và Tab Mạng](./tools/net-speed/screenshots/01_taskbar_and_network_dark.png)

### 2. Tab CPU (Giữ sáng màn hình) · Tab RAM (+ Dọn RAM) · Tab Pin (W/V/A + ETA)
![CPU, RAM và Pin](./tools/net-speed/screenshots/02_cpu_ram_battery_tabs.png)

### 3. Tab Quạt (5 Preset · Thủ công · Đường cong nhiệt) & Tab Đã chặn + Desktop Widget
![Tab Quạt](./tools/net-speed/screenshots/06_fan_control_tabs.png)
![Đã chặn và Desktop Widget](./tools/net-speed/screenshots/03_blocked_firewall_and_widget.png)

### 4. Cài đặt tập trung · Cập nhật SHA-256 · Bộ 9 Giao diện
![Cài đặt](./tools/net-speed/screenshots/04_settings_updater_credits.png)
![9 Giao diện](./tools/net-speed/screenshots/05_themes_showcase.png)

---

## ✨ Các chức năng nổi bật (Đồng bộ 100% giữa macOS & Windows 11)

- **Hiển thị tốc độ mạng trực tiếp trên Menu Bar (macOS) & Taskbar (Windows 11):**
  - Windows 11 hỗ trợ **Bỏ viền & khung nền hoàn toàn** (gỡ triệt để viền DWM xám trên Win 11 22H2–25H2), **Cỡ chữ (`9–14 pt`)**, **Màu sắc chữ** (Auto + 7 màu nhanh), tự ẩn khi chơi game / xem phim toàn màn hình.
  - Sửa lỗi đếm đôi lưu lượng VPN trên macOS (`utun` / `en0`).
- **6 Tab gọn nhẹ, đủ dùng hằng ngày:**
  1. **`Mạng`**: Tốc độ tức thời & tổng lưu lượng theo từng ứng dụng (`Mbps` / `MB/s`).
  2. **`CPU`**: Tải từng ứng dụng + **Giữ sáng màn hình (`Keep Screen Awake`)** với 6 preset (`15p`, `30p`, `1g`, `2g`, `4g`, `∞`) kèm đếm ngược trực tiếp.
  3. **`RAM`**: Xếp hạng app ngốn bộ nhớ kèm đỉnh phiên + **Dọn RAM 1 chạm** trên macOS.
  4. **`Pin`**: Công suất sạc/xả thực tế (USB-C `SystemPowerIn` trên Mac & `IOCTL_BATTERY_*` trên Win), W/V/A, sức khoẻ pin, chu kỳ, dự đoán thời gian đầy/dùng.
  5. **`Quạt`**: Đọc nhiệt độ Apple Silicon chính xác qua `IOHIDEventSystemClient` + **Helper SMC cài 1 lần duy nhất (`LaunchDaemon`) không hỏi lại mật khẩu** trên macOS; **5 Preset** (`Hệ thống`, `Yên tĩnh`, `Cân bằng`, `Hiệu năng`, `Mát tối đa`), **Thủ công (slider)** & **Tự động theo nhiệt độ** (tự lưu cài đặt).
  6. **`Đã chặn`**: Chặn mạng từng ứng dụng cấp kernel (**Seatbelt IP/DNS** trên macOS & **Windows Firewall WFP** trên Windows 11) không làm crash app + nút tắt hẳn cây tiến trình (`✕`).
- **Phím tắt toàn cục tùy chỉnh** (cho cả macOS & Windows 11), Desktop Widget kính mờ nổi, **9 Giao diện**, **11 Ngôn ngữ**, nhấn **`Esc`** ẩn nhanh, **Tự cập nhật xác thực SHA-256**.

---

## 🏆 Lợi thế vượt trội của bản Lite

| Tiêu chí | **MacNetspeed & Win11Netspeed Lite** | TrafficMonitor | Stats (macOS) |
|---|---|---|---|
| Dung lượng | ✅ **1.28 MB (Mac) · 0.40 MB Lite (Win)** | ~5 MB (chỉ Windows) | ~25 MB (chỉ macOS) |
| Tương thích Windows 11 24H2/25H2 | ✅ **100% (không chìm dưới Acrylic, bỏ viền DWM)** | ⚠️ Hay chìm/lệch | ❌ |
| Chặn mạng từng app cấp kernel | ✅ **Seatbelt (Mac) & WFP Firewall (Win)** | ❌ Không có | ❌ Không có |
| Quạt 5 Preset + Giữ sáng màn hình | ✅ **Tích hợp sẵn (SMC Helper 1 lần trên Mac)** | ❌ Không có | ❌ Chỉ đọc |
| Chi phí & Mã nguồn | ✅ **Miễn phí · Mã nguồn mở phi thương mại** | ✅ Miễn phí | ✅ Miễn phí |

---

## 📖 Hướng dẫn sử dụng nhanh

1. **Mở / Ẩn bảng giám sát:** Nhấp chuột trái vào thanh tốc độ trên Taskbar (Windows) hoặc Menu Bar (macOS). Nhấn **`Esc`**, **`−`** hoặc **`×`** để ẩn gọn (giám sát nền vẫn chạy).
2. **Tùy biến Taskbar Windows 11:** Vào **`⚙ Cài đặt`** → bật **`Bỏ viền & khung nền`**, chọn **`Cỡ chữ (9–14 pt)`** và **`Màu sắc chữ`**.
3. **Giữ sáng màn hình & Điều khiển Quạt:**
   - Vào tab **`CPU`** → bật **`Giữ sáng màn hình`** và chọn mốc `15p–∞`.
   - Vào tab **`Quạt`** → chọn 1 trong 5 Preset hoặc kéo thanh trượt thủ công / đường cong nhiệt độ (trên macOS bấm cài SMC Helper 1 lần duy nhất để không bị hỏi mật khẩu lại).
4. **Chặn mạng ứng dụng:** Bấm **`⊘`** cạnh ứng dụng bất kỳ; quản lý hoặc bỏ chặn tại tab **`Đã chặn`**.
5. **Gỡ cài đặt:**
   - **macOS:** Thoát app từ Menu Bar → kéo `/Applications/MacNetspeed.app` vào Thùng rác.
   - **Windows:** Chuột phải khay hệ thống → **Thoát** → xoá `%LocalAppData%\Programs\Win11Netspeed`.

---

## 📜 Giấy phép — Mã nguồn mở không thương mại

Dự án được phát hành theo giấy phép **Mã nguồn mở không thương mại — [CC BY-NC-SA 4.0](./LICENSE)** bởi **trisanghy**:
- ✅ **Được phép:** Tải về, sử dụng miễn phí, xem mã nguồn, học tập, nghiên cứu, tự biên dịch và chỉnh sửa cho mục đích **cá nhân / học tập / cộng đồng phi thương mại** (có ghi nguồn `trisanghy`).
- ❌ **Không được phép:** Bán lại, đóng gói vào phần mềm trả phí, gắn quảng cáo thu tiền, đưa lên cửa hàng ứng dụng thương mại hoặc phân phối thương mại khi chưa có sự đồng ý bằng văn bản của tác giả.

---

<div align="center">
Phát triển bởi <a href="https://trisanghy.github.io"><b>trisanghy</b></a> · Bộ công cụ: <i>MacNetspeed · Win11Netspeed · Open Media Player · Open IPTV Pro · Open Clipboard Pro · Keep Screen On & Schedule · UE BOOM Control</i>
</div>
