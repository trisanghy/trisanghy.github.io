<div align="center">

# MacNetspeed Full (`v2.2.1`)

**Ứng dụng giám sát tốc độ mạng, phần cứng Apple Silicon/Intel (IOReport · NVMe SMART · Pin Bluetooth), Điều khiển Quạt SMC 1 lần & Thanh nổi HUD siêu mượt cho macOS (`arm64` & `x86_64`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.85%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.2.1)

**🌐 Ngôn ngữ / Languages:** **Tiếng Việt** · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

Phiên bản **Full (9 Tab Pro)** dành riêng cho **macOS (`arm64` Apple Silicon & `x86_64` Intel, macOS 13.0+)** — chạy native 100% bằng Swift / AppKit / IOKit / CoreWLAN / Carbon:

- **Ghim từng Tab nổi (`📌`) & Thanh Overlay 1 dòng**: nổi xuyên mọi Space & ứng dụng Fullscreen, **Edge Snap** (tự hít cạnh màn hình) và **Xuyên chuột (`⌘ + ⇧ + O`)**.
- **Cài đặt Sidebar 5 mục chuẩn macOS System Settings**: thanh bên kính mờ `NSVisualEffectView` (`.sidebar`), 9 giao diện, 11 ngôn ngữ, tự cập nhật xác minh SHA-256 (`macnetspeed-full-v*`) & 5 app trisanghy.
- **Menu Bar thông minh chống chạm Tai thỏ (Notch-Aware Auto-Compact)**: hỗ trợ hiện thêm Ping ms, CPU °C, GPU %, Quạt RPM, Công suất W và đổi đỏ khi quá nhiệt.
- **9 Tab giám sát chuyên sâu**:
  - **Mạng**: Biểu đồ Pro Spline có **Hover xem giá trị**, **Ping & Packet Loss**, **Wi-Fi CoreWLAN (RSSI / 6 GHz / Link Speed)**, **Biểu đồ 7 ngày (`T2–CN`) + Định mức tháng**, **Cảnh báo iPhone Hotspot**, ô tìm nhanh.
  - **CPU**: **Giữ sáng màn hình (`IOPMAssertion` 6 preset)** + tách tải **P-Core / E-Core** trên Apple Silicon M1–M4.
  - **GPU**: `IOKit IOAccelerator` Utilization, Renderer / Tiler, VRAM.
  - **RAM**: **Áp lực bộ nhớ (Memory Pressure)** + Swap + nút **Dọn RAM 1 chạm**.
  - **Ổ đĩa**: Read/Write MB/s (`IOBlockStorageDriver`), **NVMe SMART % / TBW** & phân vùng APFS.
  - **Nhiệt/Quạt**: **3 Đồng hồ vòng cung Vector (CPU °C · GPU °C · RPM)** + **Apple SMC 5 Preset / Thủ công / Đường cong nhiệt độ** + đa vùng nhiệt.
  - **Pin**: **USB-C `SystemPowerIn` W/V/A**, **Giới hạn sạc Pin 75%–90% (Apple SMC `CH0B/CH0C/BCLM`)**, **Sạc đầy 100% 1 lần (Top-Up)** và **Chuyển nhanh Low Power Mode**.
  - **Kết nối**: Socket TCP/UDP trực tiếp (`lsof`), tìm kiếm nhanh, `Copy IP` & nút **Chặn Seatbelt trực tiếp**.
  - **Đã chặn**: Chặn mạng tầng kernel Seatbelt IP/DNS + Mở ngoại tuyến.
- **Tự động theo Ngữ cảnh**: *Auto-Battery* (giãn lấy mẫu + quạt Yên tĩnh khi rút sạc) & *Auto-Fullscreen* (tự bật thanh nổi 1 dòng khi vào game/video toàn màn hình) + **Xuất CSV 1 chạm**.

## Cài đặt bản mới nhất & tự mở (macOS Terminal)

```bash
bash -c 'set -e; URL=$(curl -fsSL "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" | grep -oE "https://github\.com/trisanghy/trisanghy\.github\.io/releases/download/macnetspeed-full-[^\" ]+universal\.dmg" | head -n1); [ -n "$URL" ] || { echo "Khong tim thay ban MacNetspeed Full moi nhat"; exit 1; }; TMP=$(mktemp -d); trap "hdiutil detach \"$TMP/mnt\" -quiet 2>/dev/null || true; rm -rf \"$TMP\"" EXIT; curl -fsSL "$URL" -o "$TMP/MacNetspeedFull.dmg"; hdiutil attach "$TMP/MacNetspeedFull.dmg" -nobrowse -quiet -mountpoint "$TMP/mnt"; DEST="/Applications"; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }; pkill -x MacNetspeedFull 2>/dev/null || true; rm -rf "$DEST/MacNetspeedFull.app"; ditto "$TMP/mnt/MacNetspeedFull.app" "$DEST/MacNetspeedFull.app"; xattr -dr com.apple.quarantine "$DEST/MacNetspeedFull.app" 2>/dev/null || true; open "$DEST/MacNetspeedFull.app"'
```

## Ảnh chụp màn hình thực tế (macOS Retina)

### 1. Mạng (ICMP · VPN · Wi-Fi 6E) · CPU (IOReport W & GHz) · Menu Bar Sparkline & Thanh nổi
![Network, CPU IOReport & Menu Bar Sparkline](./screenshots/01_network_cpu_widget_dark.png)

### 2. GPU (IOAccelerator) · RAM (Áp lực & Dọn RAM) · Ổ đĩa (NVMe SMART COM & Top I/O)
![GPU, RAM & Disk NVMe SMART](./screenshots/02_gpu_ram_disk_pro.png)

### 3. Quạt Apple SMC (M1–M6 + Helper 1 lần) · Pin 80% & Pin Thiết bị Bluetooth
![Fan Control SMC & Battery + Bluetooth](./screenshots/03_fan_thermal_battery.png)

### 4. Kết nối TCP/UDP (Tìm nhanh · Copy IP · Chặn trực tiếp) & Đã chặn Seatbelt
![Connections & Blocked Seatbelt](./screenshots/04_connections_and_blocked.png)

### 5. Cài đặt Sidebar 5 mục chuẩn macOS System Settings
![macOS System Settings Sidebar](./screenshots/05_settings_updater_credits.png)

### 6. Bộ 9 Giao diện (Light · Midnight · Nord · Rose)
![Themes Showcase](./screenshots/06_themes_showcase.png)


### Mới ở v2.2.1 (P0 + P1 Hardware & Telemetry Engine)
- **Apple SMC Pro (M1–M6)**: Cache `keyInfoCache` giảm 50% syscall, tự phát hiện `F0md`/`F0Md`, mở khóa `Ftst = 1` + retry an toàn cho quạt Apple Silicon & tính trung bình cảm biến nhiệt CPU/GPU M1–M6.
- **Apple IOReport (Không cần Root)**: Tách công suất thực **CPU / GPU / ANE / RAM / PCI (W)** và xung nhịp thực **P-Core / E-Core (GHz)** từ `pmgr voltage-states`.
- **NVMe SMART COM & Top App Ổ đĩa**: Đọc trực tiếp `IONVMeSMARTInterface` (Sức khỏe %, °C, TBW, Đọc TB, Giờ chạy) + Top App đọc/ghi ổ đĩa bằng `proc_pid_rusage(RUSAGE_INFO_V4)` không gọi CLI.
- **Zero-Fork ICMP Ping + Chống đếm trùng VPN + Wi-Fi Pro**: Socket BSD `SOCK_DGRAM` + `IPPROTO_ICMP` (+ HTTP HEAD fallback), lọc `utun/tun/tap/ppp/ipsec/wg`, hiển thị **VPN ON · Wi-Fi 6E/7 · 160 MHz · WPA3 · Public IP**.
- **Pin Thiết bị Bluetooth**: AirPods (L/R/Case), Magic Mouse/Keyboard/Trackpad, loa UE BOOM ngay trong Tab Pin.
- **Cảnh báo Thermal Throttling (`pmset -g therm`), Thông báo macOS thông minh (cooldown 5 phút) & Biểu đồ Mini-Sparkline trên Menu Bar**.