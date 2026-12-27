<div align="center">

# MacNetspeed Full (`v2.2.1`)

**Bộ giám sát tốc độ mạng, phần cứng Apple Silicon/Intel (`IOReport` · `NVMe SMART` · Pin Bluetooth), Điều khiển Quạt Apple SMC 1 lần không hỏi lại mật khẩu, Giới hạn sạc 80% & Floating HUD native siêu nhẹ cho macOS (`arm64` & `x86_64`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.76%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.2.1)

**🌐 Ngôn ngữ / Languages:** **Tiếng Việt** · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ Cài đặt & cập nhật bản mới nhất (1 dòng Terminal)

> Mở **Terminal** trên macOS và dán lệnh ngắn gọn dưới đây — tự động tải bản Universal `.dmg` mới nhất (**chỉ ~1.76 MB** cho cả Apple Silicon & Intel), xác thực **SHA-256**, tự thoát bản cũ, cài đè vào `/Applications`, gỡ quarantine và mở ngay **MacNetspeed Full**:

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

| Gói phát hành | Kiến trúc | Dung lượng | Ghi chú |
|---|---|---:|---|
| `MacNetspeedFull-2.2.1-universal.dmg` | Apple Silicon `arm64` + Intel `x86_64` | **1.76 MB** | Universal Binary 100% native Swift / AppKit |
| `MacNetspeedFull-2.2.1-universal.zip` | Apple Silicon `arm64` + Intel `x86_64` | **1.33 MB** | Gói nén `.app` trực tiếp |

👉 Tất cả bản phát hành & `SHA256SUMS`: [GitHub Releases](https://github.com/trisanghy/trisanghy.github.io/releases)  
👉 Phiên bản khác: [MacNetspeed Lite (`v1.5.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed) · [Win11Netspeed Full (`v2.2.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full) · [Win11Netspeed Lite (`v1.5.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed)

---

## 📸 Ảnh chụp màn hình thực tế (`v2.2.1` Retina `2x` CI)

### 1. Tab Mạng (Ping · Wi-Fi · Biểu đồ 7 ngày) · Tab CPU (P/E-Core · Giữ sáng màn hình) · Menu Bar & Widget
![Mạng, CPU và Widget](./tools/net-speed-mac-full/screenshots/01_network_cpu_widget_dark.png)

### 2. Tab GPU (`IOAccelerator` Renderer/Tiler/VRAM) · Tab RAM (Memory Pressure + Dọn RAM) · Tab Ổ đĩa (`NVMe SMART / APFS`)
![GPU, RAM và Ổ đĩa](./tools/net-speed-mac-full/screenshots/02_gpu_ram_disk_pro.png)

### 3. Tab Nhiệt/Quạt (`Apple SMC` Helper 1 lần · 5 Preset · 3 Đồng hồ vòng cung) · Tab Pin (`USB-C W/V/A` · Giới hạn sạc 80%)
![Nhiệt Quạt và Pin](./tools/net-speed-mac-full/screenshots/03_fan_thermal_battery.png)

### 4. Tab Kết nối (TCP/UDP Live · Copy IP · Chặn trực tiếp) · Tab Đã chặn (`Seatbelt Kernel IP/DNS` + Mở ngoại tuyến)
![Kết nối và Đã chặn](./tools/net-speed-mac-full/screenshots/04_connections_and_blocked.png)

### 5. Cài đặt Sidebar 5 mục chuẩn macOS · Tự cập nhật SHA-256 · Bộ 9 Giao diện kính mờ
![Cài đặt Sidebar 5 mục](./tools/net-speed-mac-full/screenshots/05_settings_updater_credits.png)
![9 Giao diện](./tools/net-speed-mac-full/screenshots/06_themes_showcase.png)

---

## ✨ Các chức năng nổi bật (`v2.2.1`)

- **Điều khiển Quạt Apple SMC mượt như Macs Fan Control (Helper nền cài 1 lần — KHÔNG hỏi lại mật khẩu):**
  - Cấp quyền quản trị **1 lần duy nhất** để cài `LaunchDaemon` root helper nền → tự động giữ tốc độ quạt Apple Silicon M1–M6 (`Ftst` unlock + keepalive) và Intel (`fpe2`), tự trả lại Auto khi thoát app.
  - **5 Preset nhanh** (`Hệ thống`, `Yên tĩnh`, `Cân bằng`, `Hiệu năng`, `Mát tối đa`), thanh trượt **Thủ công** và **Đường cong tự động theo nhiệt độ** (tự lưu cài đặt).
- **Menu Bar thông minh chống chạm Tai thỏ (Notch-Aware Auto-Compact):**
  - Hiển thị tốc độ `↑↓`, **CPU % / °C**, **RAM %**, **Ping ms**, **GPU %**, **Quạt RPM**, **Công suất W**; tự thu gọn khi gặp Notch MacBook và đổi màu đỏ khi quá nhiệt.
- **9 Tab giám sát & điều khiển chuyên sâu:**
  1. **`Mạng`**: Lưu lượng từng app (`nettop`), biểu đồ Pro Spline có **Hover xem giá trị**, **Ping & % mất gói**, **Wi-Fi CoreWLAN (RSSI / 6 GHz / Link Speed)**, **Biểu đồ 7 ngày (`T2–CN`) + Định mức tháng**, cảnh báo iPhone Hotspot, tìm nhanh.
  2. **`CPU`**: Tách tải **P-Core / E-Core** Apple Silicon (`IOReport`) + **Giữ sáng màn hình (`IOPMAssertion`)** 6 preset (`15p`, `30p`, `1g`, `2g`, `4g`, `∞`) kèm đếm ngược.
  3. **`GPU`**: `IOKit IOAccelerator` Utilization, Renderer / Tiler pipeline, Unified VRAM.
  4. **`RAM`**: **Áp lực bộ nhớ (Memory Pressure)**, Swap + nút **Dọn RAM 1 chạm**.
  5. **`Ổ đĩa`**: Tốc độ Đọc/Ghi MB/s (`IOBlockStorageDriver`), **NVMe SMART % / TBW** & dung lượng phân vùng APFS / ổ rời.
  6. **`Nhiệt/Quạt`**: **3 Đồng hồ vòng cung Vector (CPU °C · GPU °C · RPM)** + đa vùng nhiệt (`SoC`, `GPU`, `SSD`, `RAM`, `Vỏ máy`, `Pin`) + điều khiển quạt Apple SMC.
  7. **`Pin`**: Công suất sạc **USB-C `SystemPowerIn` (W/V/A)** khớp cáp đo điện, mức tiêu thụ toàn máy (`SystemLoad`), độ chai pin, chu kỳ, **Pin phụ kiện Bluetooth**, **Giới hạn sạc 75%–90% (Apple SMC `CH0B/CH0C/BCLM`)**, **Sạc đầy 100% 1 lần (Top-Up)** và **Chuyển nhanh Low Power Mode**.
  8. **`Kết nối`**: Danh sách socket TCP/UDP thời gian thực (`lsof`), tìm kiếm nhanh, `Copy IP` & **Chặn Seatbelt trực tiếp**.
  9. **`Đã chặn`**: Chặn mạng từng ứng dụng cấp kernel bằng **Seatbelt IP + DNS (`mDNSResponder`)** (giữ loopback nội bộ nên không crash app) + **Mở ngoại tuyến**.
- **Ghim từng Tab nổi (`📌`) & Thanh Floating Bar 1 dòng (`⌘ + ⇧ + O`):**
  - Nổi xuyên mọi Space & ứng dụng Fullscreen, **Edge Snap** (tự hít cạnh màn hình), phím tắt **`⌘ + ⇧ + O`** bật/tắt xuyên chuột.
- **Tự động theo Ngữ cảnh & Tiện ích:** *Auto-Battery* (giãn lấy mẫu + quạt Yên tĩnh khi rút sạc), *Auto-Fullscreen*, **Xuất CSV 1 chạm** (`~/Downloads`), **Cài đặt Sidebar 5 mục**, **9 Giao diện kính mờ**, **11 Ngôn ngữ**, **Tự cập nhật SHA-256**.

---

## 🏆 Lợi thế vượt trội so với các app macOS phổ biến

| Tiêu chí | **MacNetspeed Full** | iStat Menus | Stats | Macs Fan Control |
|---|---|---|---|---|
| Dung lượng Universal (`arm64` + `x86_64`) | ✅ **1.76 MB (100% Swift/AppKit native)** | ~45 MB | ~25 MB | ~35 MB |
| Chặn mạng từng app cấp kernel (Seatbelt IP/DNS) | ✅ **Tích hợp sẵn + Mở ngoại tuyến** | ❌ Không có | ❌ Không có | ❌ Không có |
| Quạt SMC (helper 1 lần) + Giới hạn sạc 80% + Giữ sáng | ✅ **Tất cả trong 1 app duy nhất** | ⚠️ Không có giới hạn sạc / giữ sáng | ❌ Chỉ đọc | ⚠️ Chỉ điều khiển quạt |
| Floating Bar (`⌘⇧O`) + Ghim từng Tab nổi | ✅ **Có sẵn, xuyên chuột** | ❌ Không có | ❌ Không có | ❌ Không có |
| Chi phí & Mã nguồn | ✅ **Miễn phí · Mã nguồn mở phi thương mại** | ❌ Trả phí (~$12) | ✅ Miễn phí | ⚠️ Bản Pro trả phí |

---

## 📖 Hướng dẫn sử dụng nhanh

1. **Mở / Ẩn bảng điều khiển:** Nhấp vào thanh tốc độ trên **Menu Bar** → chọn **Mở bảng giám sát** (nhấn `−` hoặc `×` để ẩn gọn xuống Menu Bar, giám sát nền vẫn chạy).
2. **Điều khiển Quạt Apple SMC (chỉ nhập mật khẩu 1 lần duy nhất):**
   - Vào tab **`Nhiệt/Quạt`** → chọn 1 trong **5 Preset** hoặc **Thủ công / Theo nhiệt độ** → bấm **`Cài Helper SMC (1 lần)`** và nhập mật khẩu macOS một lần duy nhất. Từ sau đó mọi thay đổi tốc độ quạt & đường cong nhiệt đều chạy tức thì không hỏi lại mật khẩu.
3. **Giữ sáng màn hình:** Vào tab **`CPU`** → bật công tắc **`Giữ sáng màn hình`** → chọn `15p / 30p / 1g / 2g / 4g / ∞`.
4. **Giới hạn sạc Pin 80%:** Vào tab **`Pin`** → bật **Giới hạn sạc (`75%–90%`)** hoặc bấm **Top-Up 100%** khi cần sạc đầy mang đi xa.
5. **Ghim Tab & Thanh Floating Bar:** Bấm biểu tượng **`📌`** trên tiêu đề để tách tab thành thẻ nổi, hoặc bấm **`⌘ + ⇧ + O`** để bật/tắt nhanh chế độ xuyên chuột.
6. **Chặn mạng ứng dụng:** Bấm **`⊘`** cạnh ứng dụng ở tab `Mạng` / `CPU` / `RAM` / `Kết nối`; quản lý hoặc mở ngoại tuyến trong tab **`Đã chặn`**.
7. **Gỡ cài đặt:** Thoát app từ Menu Bar → kéo `/Applications/MacNetspeedFull.app` vào Thùng rác (nếu có cài SMC Helper, bấm gỡ helper ngay trong tab `Nhiệt/Quạt` trước khi xoá app).

---

## 📜 Giấy phép — Mã nguồn mở không thương mại

Dự án được phát hành dưới giấy phép **Mã nguồn mở không thương mại — [CC BY-NC-SA 4.0](./LICENSE)** bởi **trisanghy**:
- ✅ **Được phép:** Tải về, sử dụng miễn phí, xem mã nguồn, học tập, nghiên cứu, tự biên dịch và chỉnh sửa cho mục đích **cá nhân / học tập / cộng đồng phi thương mại** (có ghi nguồn `trisanghy`).
- ❌ **Không được phép:** Bán lại, đóng gói vào phần mềm trả phí, gắn quảng cáo thu tiền, đưa lên App Store thương mại hoặc phân phối thương mại khi chưa có sự đồng ý bằng văn bản của tác giả.

---

<div align="center">
Phát triển bởi <a href="https://trisanghy.github.io"><b>trisanghy</b></a> · Bộ công cụ: <i>MacNetspeed · Win11Netspeed · Open Media Player · Open IPTV Pro · Open Clipboard Pro · Keep Screen On & Schedule · UE BOOM Control</i>
</div>