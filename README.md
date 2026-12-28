<div align="center">

# Win11Netspeed Full (`v2.2.3`)

**Bộ giám sát tốc độ mạng, phần cứng chuyên sâu, điều khiển quạt PWM & Gaming Overlay native siêu mượt cho Windows 11 (`x64` & `ARM64`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: Windows 11](https://img.shields.io/badge/Windows%2011-x64%20%7C%20ARM64-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Version](https://img.shields.io/badge/Latest-v2.2.3-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/win11netspeed-full-v2.2.3)

**🌐 Ngôn ngữ / Languages:** **Tiếng Việt** · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ Cài đặt & cập nhật bản mới nhất (1 dòng PowerShell)

> Mở **PowerShell** trên Windows 11 và dán 1 trong 3 lệnh ngắn gọn dưới đây — tự động tải đúng bản mới nhất (`x64` hoặc `ARM64`), xác thực **SHA-256**, tự thoát bản cũ, ghi đè bản mới, tạo shortcut Start Menu và mở ngay ứng dụng.

### 1. Bản .NET 8 Lite-Runtime thông minh (Mặc định — ~2.2 MB, tự tải .NET 8 Desktop Runtime nếu máy chưa có)
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

### 2. Bản .NET Framework 4.8 siêu nhẹ (~1.2 MB — 1 file chạy ngay trên mọi Windows 11, không tải .NET)
```powershell
$env:NETSPEED_MODE="net48"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

### 3. Bản .NET 8.0 Standalone offline (~64 MB — nhúng trọn bộ .NET 8.0, chạy không cần mạng)
```powershell
$env:NETSPEED_MODE="standalone"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

| Gói phát hành | Kiến trúc | Dung lượng | Phù hợp cho |
|---|---|---:|---|
| `Win11Netspeed-Full-2.2.3-win-net48.exe` | x64 & ARM64 (AnyCPU) | **~1.2 MB** | Dùng sẵn .NET Framework 4.8 tích hợp trong Windows 11, 1 file chạy ngay không cần tải thêm |
| `Win11Netspeed-Full-2.2.3-win-x64-lite-runtime.exe` / `arm64` | x64 / ARM64 | **~2.2 MB / ~2.0 MB** | Siêu nhẹ trên .NET 8 (`install.ps1` tự cài [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) nếu máy chưa có, tự fallback sang `.NET 4.8` nếu lỗi) |
| `Win11Netspeed-Full-2.2.3-win-x64.exe` / `arm64.exe` | x64 / ARM64 | **~64 MB / ~60 MB** | Mọi máy Windows 11 chạy offline hoàn toàn (nhúng sẵn .NET 8.0) |

👉 Tất cả phiên bản & `SHA256SUMS`: [GitHub Releases](https://github.com/trisanghy/trisanghy.github.io/releases)  
👉 Phiên bản khác: [Win11Netspeed Lite (`v1.5.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed) · [MacNetspeed Full (`v2.2.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-mac-full) · [MacNetspeed Lite (`v1.5.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed)

---

## 📸 Ảnh chụp màn hình thực tế (`v2.2.3` Windows 11 HiDPI CI)

### 1. Thanh Taskbar Windows 11 (Bỏ viền · Tùy màu · Tùy cỡ chữ) & Tab Mạng + Ping + Biểu đồ 7 ngày
![Taskbar Pro và Tab Mạng](./tools/net-speed-full/screenshots/full_01_taskbar_pro_and_network.png)

### 2. Tab CPU (Giữ sáng màn hình) · Tab GPU / FPS (ETW an toàn Anti-Cheat) · Tab Ổ cứng (SMART & NVMe)
![CPU, GPU FPS và Ổ cứng](./tools/net-speed-full/screenshots/full_02_cpu_gpu_fps_disk.png)

### 3. Tab Nhiệt/Quạt (SVG Gauge + Điều khiển quạt PWM) · Tab Pin · Tab Kết nối (Chặn Firewall trực tiếp)
![Nhiệt Quạt, Pin và Kết nối](./tools/net-speed-full/screenshots/full_03_thermal_fan_battery_sockets.png)

### 4. Thanh Gaming Bar 1 dòng (Edge Snap + Xuyên chuột `Ctrl+Shift+O`) & Ghim từng Tab nổi
![Gaming Bar và Thẻ Ghim nổi](./tools/net-speed-full/screenshots/full_04_pinned_tabs_gaming_overlay.png)

### 5. Cài đặt Sidebar 5 mục · Tùy biến Taskbar · Cập nhật SHA-256 & 9 Giao diện
![Cài đặt Sidebar 5 mục](./tools/net-speed-full/screenshots/full_05_settings_full_pinned_alerts.png)
![9 Giao diện](./tools/net-speed-full/screenshots/full_06_themes_full_showcase.png)

---

## ✨ Các chức năng nổi bật (`v2.2.1`)

- **Thanh tốc độ trên Taskbar Windows 11 thế hệ mới:**
  - Hiển thị tốc độ `↑↓`, **Ping (ms)**, **CPU % / °C**, **GPU % / °C**, **RAM %**, **FPS**, **Quạt RPM**.
  - Tùy chỉnh **Bỏ viền & khung nền hoàn toàn** (loại bỏ triệt để viền xám DWM của Windows 11), **Cỡ chữ (`9–14 pt`)** và **Màu sắc chữ** (Auto + 7 màu chọn nhanh).
  - Hỗ trợ 3 vị trí (`Cạnh khay phải`, `Góc trái`, `Kéo tự do`), tự ẩn khi chơi game / xem phim toàn màn hình, tự phục hồi sau khi restart `explorer.exe`.
- **9 Tab giám sát & điều khiển chuyên sâu:**
  1. **`Mạng`**: Lưu lượng từng app (ETW Kernel), biểu đồ Pro Spline mượt, **Ping & % mất gói**, biểu đồ **7 ngày gần nhất (T2–CN)** và hạn mức Data tháng.
  2. **`CPU`**: Tải từng nhân, xung nhịp, nhiệt độ + **Giữ sáng màn hình (`Keep Screen Awake`)** 6 preset (`15p`, `30p`, `1g`, `2g`, `4g`, `∞`) kèm đếm ngược trực tiếp.
  3. **`GPU / FPS`**: Tải GPU, VRAM, nhiệt độ + **FPS & 1% Low Frametime** đo bằng Windows ETW DXGI (không tiêm DLL — **an toàn tuyệt đối với Anti-Cheat**).
  4. **`RAM`**: Theo dõi chi tiết tiến trình + nút **Dọn RAM 1 chạm** an toàn (`EmptyWorkingSet`).
  5. **`Ổ cứng`**: Tốc độ Đọc/Ghi MB/s, nhiệt độ & sức khoẻ NVMe/SSD SMART, dung lượng từng phân vùng.
  6. **`Nhiệt/Quạt`**: Đồng hồ vòng cung SVG + **Điều khiển Quạt PWM** trực tiếp qua `LibreHardwareMonitorLib` với **5 Preset** (`Hệ thống`, `Yên tĩnh`, `Cân bằng`, `Hiệu năng`, `Mát tối đa`), thanh trượt **Thủ công** và **Đường cong tự động theo nhiệt độ** (tự lưu & tự trả mặc định BIOS khi thoát).
  7. **`Pin`**: Công suất sạc/xả thực tế (W/V/A), độ chai pin, số chu kỳ, ETA + chuyển nhanh **Power Plan** Windows.
  8. **`Kết nối`**: Danh sách socket TCP/UDP thời gian thực, tìm kiếm theo App/PID/IP, **Ngắt kết nối** hoặc **Chặn Firewall 1 chạm** ngay trên từng dòng.
  9. **`Đã chặn`**: Chặn mạng từng ứng dụng cấp kernel bằng **Windows Firewall (WFP)** không làm crash app; bỏ chặn tức thì.
- **Gaming Overlay & Ghim Tab độc lập:** Nút **`Ghim tab`** tách bất kỳ tab nào thành cửa sổ mini nổi độc lập, hoặc bật **Thanh Gaming Bar 1 dòng** có **Edge Snap** và **Xuyên chuột (`Ctrl + Shift + O`)**.
- **Tự động hoá thông minh & Tiện ích:** **Khởi động cùng Windows quyền Admin không hiện UAC** (Task Scheduler), *Auto-Game Profile*, *Auto-Battery Profile*, **Tìm kiếm nhanh**, **Xuất log CSV 1 chạm**, **9 Giao diện** (kính mờ Acrylic Windows 11), **11 Ngôn ngữ**, **Tự cập nhật SHA-256**.

---

## 🏆 Lợi thế vượt trội so với các công cụ truyền thống

| Tiêu chí | **Win11Netspeed Full** | TrafficMonitor | Task Manager | MSI Afterburner / RTSS |
|---|---|---|---|---|
| Tương thích Taskbar Windows 11 24H2/25H2 | ✅ **100% (Overlay không chìm dưới Acrylic, bỏ viền DWM)** | ⚠️ Hay chìm/lệch trên 24H2 | ❌ Không có trên Taskbar | ❌ Không có trên Taskbar |
| Chặn mạng từng app (WFP) + Ngắt socket TCP | ✅ **Tích hợp sẵn 1 chạm** | ❌ Không có | ❌ Không có | ❌ Không có |
| Đo FPS & Frametime an toàn Anti-Cheat | ✅ **ETW DXGI (không inject DLL)** | ❌ Không có | ❌ Không có | ⚠️ Inject DLL (một số game chặn) |
| Điều khiển Quạt PWM + Giữ sáng màn hình | ✅ **5 Preset · Đường cong nhiệt · 6 Preset giữ sáng** | ❌ Không có | ❌ Không có | ⚠️ Chỉ quạt GPU |
| 100% Vector SVG · 9 Theme · 11 Ngôn ngữ | ✅ **Sắc nét mọi DPI, không Electron** | ⚠️ Giao diện Win32 cũ | ⚠️ Chỉ 2 theme | ⚠️ Giao diện cổ điển |
| Gói siêu nhẹ & Mã nguồn mở | ✅ **2.19 MB (Lite-Runtime) / 69.5 MB (Standalone)** | ✅ ~5 MB | — | ❌ Đóng nguồn |

---

## 📖 Hướng dẫn sử dụng nhanh

1. **Mở / Ẩn bảng giám sát:** Nhấp chuột trái vào thanh tốc độ trên **Taskbar** (hoặc biểu tượng khay hệ thống). Nhấn **`Esc`**, **`−`** hoặc **`×`** để ẩn gọn xuống khay (giám sát nền vẫn chạy).
2. **Tùy biến giao diện thanh Taskbar:** Bấm **`⚙ Cài đặt` → `Taskbar Win 11`**:
   - Bật/tắt **`Bỏ viền & khung nền trên Taskbar`** để ẩn viền hoàn toàn.
   - Chọn **`Cỡ chữ trên Taskbar`** (`9–14 pt`) và bấm trực tiếp các chấm tròn **`Màu sắc chữ Taskbar`**.
3. **Điều khiển Quạt & Giữ sáng màn hình:**
   - Vào tab **`CPU`** → bật công tắc **`Giữ sáng màn hình`** và chọn `15p / 30p / 1g / 2g / 4g / ∞`.
   - Vào tab **`Nhiệt/Quạt`** → chọn nhanh 1 trong 5 Preset hoặc chuyển sang **`Thủ công`** / **`Theo nhiệt độ`** (cài đặt tự động lưu).
4. **Gaming Bar & Ghim thẻ nổi:** Bấm **`Ghim tab`** trên tiêu đề hoặc vào **`Cài đặt` → `Ghim & Gaming Bar`**; nhấn **`Ctrl + Shift + O`** để bật/tắt nhanh chế độ **Xuyên chuột** khi chơi game.
5. **Chặn mạng ứng dụng:** Bấm **`⊘`** cạnh ứng dụng ở tab `Mạng` / `CPU` / `RAM` / `Kết nối`; quản lý & bỏ chặn tại tab **`Đã chặn`**.
6. **Gỡ cài đặt:** Nhấp chuột phải vào biểu tượng khay → **Thoát**, sau đó xoá `%LocalAppData%\Programs\Win11NetspeedFull` (cấu hình lưu tại `%AppData%\Win11NetspeedFull`).

---

## 📜 Giấy phép — Mã nguồn mở không thương mại

Dự án được phát hành dưới giấy phép **Mã nguồn mở không thương mại — [CC BY-NC-SA 4.0](./LICENSE)** bởi **trisanghy**:
- ✅ **Được phép:** Tải về, sử dụng miễn phí, xem mã nguồn, học tập, nghiên cứu, tự biên dịch và chỉnh sửa cho mục đích **cá nhân / học tập / cộng đồng phi thương mại** (có ghi nguồn `trisanghy`).
- ❌ **Không được phép:** Bán lại, đóng gói vào phần mềm trả phí, gắn quảng cáo thu tiền, đưa lên cửa hàng ứng dụng thương mại hoặc phân phối thương mại khi chưa có sự đồng ý bằng văn bản của tác giả.

---

<div align="center">
Phát triển bởi <a href="https://trisanghy.github.io"><b>trisanghy</b></a> · Bộ công cụ: <i>Win11Netspeed · MacNetspeed · Open Media Player · Open IPTV Pro · Open Clipboard Pro · Keep Screen On & Schedule · UE BOOM Control</i>
</div>
