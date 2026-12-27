<div align="center">

# MacNetspeed Full (`v2.1.0`)

**Bộ giám sát tốc độ mạng, phần cứng chuyên sâu, điều khiển quạt Apple SMC, giới hạn sạc 80% & Floating HUD native siêu nhẹ cho macOS (`Apple Silicon` & `Intel`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.65%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.1.0)

**🌐 Ngôn ngữ / Languages:** **Tiếng Việt** · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ Cài đặt & cập nhật bản mới nhất (1 dòng Terminal)

> Mở **Terminal** trên macOS và dán lệnh sau — tự động tải bản Universal `.dmg` mới nhất (**chỉ ~1.65 MB** cho cả Apple Silicon & Intel), xác thực **SHA-256**, tự thoát bản cũ, cài đè vào `/Applications`, gỡ quarantine và mở ngay **MacNetspeed Full**:

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

👉 Xem tất cả phiên bản & `SHA256SUMS` tại [GitHub Releases](https://github.com/trisanghy/trisanghy.github.io/releases).  
👉 Cần bản gọn 6 tab? Xem [MacNetspeed Lite](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed/tools/net-speed) · Dùng Windows 11? Xem [Win11Netspeed Full](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full/tools/net-speed-full).

---

## 📸 Ảnh chụp màn hình thực tế (Retina `2x` CI)

### 1. Tab Mạng · Tab CPU (P/E-Core + Giữ sáng màn hình) · Menu Bar (Notch-Aware) & Desktop Widget
![Mạng, CPU và Widget](./screenshots/01_network_cpu_widget_dark.png)

### 2. Tab GPU (`IOAccelerator` Renderer/Tiler/VRAM) · Tab RAM (+ Dọn RAM) · Tab Ổ đĩa (`APFS / NVMe`)
![GPU, RAM và Ổ đĩa](./screenshots/02_gpu_ram_disk_pro.png)

### 3. Tab Nhiệt/Quạt (`Apple SMC` + 5 Preset + SVG Gauges) · Tab Pin (USB-C W/V/A + Giới hạn sạc 80%)
![Nhiệt Quạt và Pin](./screenshots/03_fan_thermal_battery.png)

### 4. Tab Kết nối (TCP/UDP Live + Copy IP) · Tab Đã chặn (`Seatbelt Kernel IP/DNS` + Mở ngoại tuyến)
![Kết nối và Đã chặn](./screenshots/04_connections_and_blocked.png)

### 5. Cài đặt Sidebar 5 mục · Tự cập nhật SHA-256 · Bộ 9 Giao diện kính mờ native
![Cài đặt](./screenshots/05_settings_updater_credits.png)
![9 Giao diện](./screenshots/06_themes_showcase.png)

---

## ✨ Các chức năng nổi bật

- **Thanh Menu Bar thông minh chống tràn Tai thỏ (Notch-Aware):**
  - Hiển thị tốc độ `↑↓`, **CPU %**, **RAM %**, **Ping**, **Nhiệt độ**, gọn gàng bằng đồ hoạ vector Retina sắc nét, tự thích nghi với màn hình MacBook có Notch.
- **9 Tab giám sát & điều khiển chuyên sâu:**
  1. **`Mạng`**: Lưu lượng thời gian thực theo từng ứng dụng (`nettop`), biểu đồ đường cong mượt, **Ping / Wi-Fi RSSI**, biểu đồ **7 ngày gần nhất** và tổng lưu lượng phiên.
  2. **`CPU`**: Theo dõi tải nhân P-Core / E-Core + **Giữ sáng màn hình (`Keep Screen Awake`)** bằng native `IOPMAssertion` với 6 preset (`15p`, `30p`, `1g`, `2g`, `4g`, `∞`) kèm đồng hồ đếm ngược.
  3. **`GPU`**: Đọc trực tiếp từ `IOKit IOAccelerator` (hỗ trợ cả Apple Silicon AGX & Intel/AMD): % tải GPU, Renderer/Tiler pipeline, VRAM Unified Memory.
  4. **`RAM`**: Xếp hạng tiến trình ngốn RAM + nút **Dọn RAM nhanh**.
  5. **`Ổ đĩa`**: Tốc độ Đọc/Ghi MB/s qua `IOBlockStorageDriver` + dung lượng các phân vùng APFS / ổ cứng gắn ngoài.
  6. **`Nhiệt/Quạt`**: Đồng hồ vòng cung SVG + đa vùng nhiệt (`SoC`, `CPU`, `GPU`, `SSD`, `RAM`, `Vỏ máy`, `Pin`) + **Điều khiển Quạt Apple SMC** (hỗ trợ cả `flt ` Apple Silicon & `fpe2` Intel) với **5 Preset nhanh** (`Hệ thống`, `Yên tĩnh`, `Cân bằng`, `Hiệu năng`, `Mát tối đa`), thanh trượt **Thủ công** và **Đường cong tự động theo nhiệt độ** (tự lưu cài đặt).
  7. **`Pin`**: Đo công suất sạc USB-C thực tế (`SystemPowerIn` W/V/A khớp cáp đo điện), mức tiêu thụ toàn máy (`SystemLoad`), độ chai pin, chu kỳ, ETA + **Giới hạn sạc 80% SMC** bảo vệ tuổi thọ pin.
  8. **`Kết nối`**: Danh sách socket TCP/UDP trực tiếp (`lsof`) + nút **`Copy IP`** 1 chạm.
  9. **`Đã chặn`**: Chặn mạng từng ứng dụng cấp kernel bằng **Seatbelt IP + DNS (`mDNSResponder`)** (giữ loopback IPC nội bộ nên app không crash) + nút **Mở ngoại tuyến** + giám sát tự động 0 B/s.
- **Thanh Floating Bar (`Cmd + Shift + O`) & Ghim từng Tab nổi độc lập:**
  - Tách bất kỳ tab nào thành HUD nổi kính mờ hoặc bật thanh ngang 1 dòng gọn nhẹ xuyên chuột.
- **Tiện ích hoàn chỉnh:** Xuất log phiên **CSV 1 chạm** (`~/Downloads`), **Cài đặt Sidebar 5 mục**, **9 Giao diện** kính mờ `NSVisualEffectView` không viền vuông góc, **11 Ngôn ngữ**, **Tự cập nhật xác thực SHA-256**.

---

## 🏆 Lợi thế vượt trội so với các app macOS khác

| Tiêu chí | **MacNetspeed Full** | iStat Menus | Stats | Macs Fan Control |
|---|---|---|---|---|
| Dung lượng cài đặt (Universal `arm64 + x86_64`) | ✅ **1.65 MB (Swift/AppKit 100% native)** | ~45 MB | ~25 MB | ~35 MB |
| Chặn mạng từng app cấp kernel (Seatbelt IP/DNS) | ✅ **Tích hợp sẵn + Mở ngoại tuyến** | ❌ Không có | ❌ Không có | ❌ Không có |
| Điều khiển quạt SMC + Giới hạn sạc 80% + Giữ sáng | ✅ **Tất cả trong 1 app duy nhất** | ⚠️ Không giới hạn sạc / giữ sáng | ❌ Chỉ đọc cảm biến | ⚠️ Chỉ điều khiển quạt |
| Thanh Floating Bar (`Cmd+Shift+O`) & Ghim Tab | ✅ **Có sẵn** | ❌ Không có | ❌ Không có | ❌ Không có |
| Chi phí & Mã nguồn | ✅ **Miễn phí · Mã nguồn mở phi thương mại** | ❌ Trả phí (~$12) | ✅ Miễn phí | ⚠️ Bản Pro trả phí |

---

## 📖 Hướng dẫn sử dụng nhanh

1. **Mở bảng điều khiển:** Nhấp vào biểu tượng tốc độ trên **Menu Bar** → chọn **Mở bảng giám sát**.
2. **Điều khiển Quạt Apple SMC:** Vào tab **`Nhiệt/Quạt`**, chọn nhanh 1 trong 5 Preset hoặc chế độ **Thủ công / Theo nhiệt độ**, sau đó bấm **`Áp dụng SMC (Admin)`** (macOS yêu cầu quyền quản trị khi ghi khóa AppleSMC).
3. **Giữ sáng màn hình:** Vào tab **`CPU`** → bật công tắc **`Giữ sáng màn hình`** và chọn mốc `15p / 30p / 1g / 2g / 4g / ∞`.
4. **Thanh nổi & Ghim Tab:** Nhấn **`Cmd + Shift + O`** để bật/tắt chế độ xuyên chuột trên Floating Bar, hoặc bấm nút ghim trên từng tab.
5. **Chặn mạng ứng dụng:** Bấm biểu tượng **`⊘`** cạnh ứng dụng ở tab `Mạng` / `CPU` / `RAM`; quản lý hoặc mở ngoại tuyến tại tab **`Đã chặn`**.
6. **Gỡ cài đặt:** Thoát app từ Menu Bar → kéo `/Applications/MacNetspeedFull.app` vào Thùng rác.

---

## 📜 Giấy phép — Mã nguồn mở không thương mại

Dự án được phát hành theo giấy phép **Mã nguồn mở không thương mại — [CC BY-NC-SA 4.0](./LICENSE)** bởi **trisanghy**:
- ✅ Miễn phí sử dụng, học tập, xem và sửa mã nguồn cho mục đích cá nhân / phi thương mại (có ghi nguồn `trisanghy`).
- ❌ Nghiêm cấm bán lại, đóng gói thương mại, kiếm tiền quảng cáo hoặc phân phối thương mại khi chưa được tác giả đồng ý bằng văn bản.
