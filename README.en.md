<div align="center">

# Win11Netspeed Full (`v2.2.1`)

**Native Windows 11 Network Speed, Deep Hardware Telemetry, PWM Fan Control & Anti-Cheat-Safe Gaming Overlay (`x64` & `ARM64`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: Windows 11](https://img.shields.io/badge/Windows%2011-x64%20%7C%20ARM64-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Version](https://img.shields.io/badge/Latest-v2.2.1-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/win11netspeed-full-v2.2.1)

**🌐 Languages:** [Tiếng Việt](./README.md) · **English** · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ One-Line Install & Update (Windows 11 PowerShell)

> Automatically downloads the latest matching `x64` or `ARM64` release, verifies **SHA-256**, closes any running instance, installs cleanly, creates a Start Menu shortcut, and launches immediately.

### 1. Standalone Edition (~69 MB — Zero dependencies, run anywhere)
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

## Ảnh chụp màn hình thực tế (Windows 11 HiDPI)

### 1. Thanh Taskbar Pro & Tab Mạng (Ping · Wi-Fi · Biểu đồ 7 ngày)
![Taskbar Pro & Network](./tools/net-speed-full/screenshots/full_01_taskbar_pro_and_network.png)

### 2. CPU · GPU · FPS · Ổ đĩa (NVMe SMART & Read/Write)
![CPU, GPU, FPS & Disk](./tools/net-speed-full/screenshots/full_02_cpu_gpu_fps_disk.png)

### 3. Nhiệt độ · Quạt (SVG Gauge) · Pin & Kết nối TCP/UDP
![Thermal, Fan, Battery & Connections](./tools/net-speed-full/screenshots/full_03_thermal_fan_battery_sockets.png)

### 4. Ghim từng Tab nổi & Gaming Overlay 1 dòng (Xuyên chuột)
![Pinned Tabs & Gaming Overlay](./tools/net-speed-full/screenshots/full_04_pinned_tabs_gaming_overlay.png)

### 5. Cài đặt Pro · Cảnh báo & Tự cập nhật
![Pro Settings & Alerts](./tools/net-speed-full/screenshots/full_05_settings_full_pinned_alerts.png)

### 6. Bộ Giao diện (Dark · Light · Midnight · Nord · Rose)
![Themes Showcase](./tools/net-speed-full/screenshots/full_06_themes_full_showcase.png)


### 2. Lite-Runtime Edition (~2.2 MB — Requires [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0))
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

👉 All releases & `SHA256SUMS`: [GitHub Releases](https://github.com/trisanghy/trisanghy.github.io/releases) · Prefer 6-tab Lite? [Win11Netspeed Lite](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed/tools/net-speed) · On macOS? [MacNetspeed Full](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-mac-full/tools/net-speed-mac-full).

---

## 📸 Real CI Screenshots (HiDPI WPF)

![Taskbar Pro & Network Tab](./tools/net-speed-full/screenshots/full_01_taskbar_pro_and_network.png)
![CPU, GPU/FPS & Disk Tabs](./tools/net-speed-full/screenshots/full_02_cpu_gpu_fps_disk.png)
![Thermal/Fan, Battery & Sockets](./tools/net-speed-full/screenshots/full_03_thermal_fan_battery_sockets.png)
![Gaming Bar & Pinned Tab HUDs](./tools/net-speed-full/screenshots/full_04_pinned_tabs_gaming_overlay.png)
![5-Section Settings](./tools/net-speed-full/screenshots/full_05_settings_full_pinned_alerts.png)
![9 Themes Showcase](./tools/net-speed-full/screenshots/full_06_themes_full_showcase.png)

---

## ✨ Highlighted Features

- **Windows 11 Smart Taskbar Strip (22H2 / 23H2 / 24H2 / 25H2):**
  - Live `↑↓` network speed, **ICMP Ping (ms)**, **CPU %/°C**, **GPU %/°C**, **RAM %**, **FPS**, and **Fan RPM**.
  - **Borderless mode** (explicitly removes Windows 11 DWM gray border frame), customizable **Font Size (`9–14 pt`)**, and **Text Color Swatches** (Auto + 7 quick colors).
  - Auto-hides in fullscreen games/video and self-recovers after `explorer.exe` restarts.
- **9 Deep Monitoring & Control Tabs:**
  - **Network:** Per-app ETW traffic, smooth Pro Spline graphs, live Ping/Loss, 7-day history chart & monthly data quota.
  - **CPU:** Per-core load, clock, temp + **Keep Screen Awake** (`15m`, `30m`, `1h`, `2h`, `4h`, `∞`) with live countdown.
  - **GPU / FPS:** GPU load, VRAM, temp + **ETW DXGI FPS & 1% Low Frametime** (zero DLL injection — **100% Anti-Cheat safe**).
  - **RAM:** Top processes + 1-click safe **Trim RAM** (`EmptyWorkingSet`).
  - **Disk:** Read/Write MB/s, NVMe/SSD SMART health & temps, volume usage.
  - **Thermal / Fan:** SVG radial gauges + direct **PWM Fan Control** (`LibreHardwareMonitorLib`) with **5 Presets** (System · Silent · Balanced · Performance · Max Cool), manual slider, and auto-temperature curve (persisted, safely restores BIOS auto on exit).
  - **Battery:** Real Win32 `IOCTL_BATTERY_*` W/V/A, health, cycles, ETA + 1-click Windows Power Plan switcher.
  - **Connections:** Live TCP/UDP sockets, instant filter, 1-click **Close Socket** or **Firewall Block**.
  - **Blocked:** Kernel-level **Windows Filtering Platform (WFP)** per-app network blocker that keeps apps running offline without crashing.
- **Gaming Bar & Pop-Out Pinned HUDs:** Pin any tab as an independent floating card or enable the 1-line **Gaming Bar** with **Edge Snap** and **`Ctrl + Shift + O`** click-through toggle.
- **Zero-UAC Silent Admin Startup:** Optional Windows Task Scheduler startup + Auto-Game & Auto-Battery smart profiles + 1-click CSV export + 9 themes (with Win 11 Acrylic) + 11 languages + SHA-256 self-updater.

---

## 🏆 Key Advantages

| Feature | **Win11Netspeed Full** | TrafficMonitor | Task Manager | MSI Afterburner / RTSS |
|---|---|---|---|---|
| Win 11 24H2/25H2 Acrylic Taskbar Support | ✅ **Native overlay + DWM borderless** | ⚠️ Often hidden/misaligned | ❌ None | ❌ None |
| Kernel Per-App Firewall (WFP) & Socket Kill | ✅ **Built-in 1-click** | ❌ None | ❌ None | ❌ None |
| Anti-Cheat-Safe FPS / Frametime | ✅ **ETW DXGI (no DLL hook)** | ❌ None | ❌ None | ⚠️ DLL injection |
| PWM Fan Curves + Keep Screen Awake | ✅ **5 Presets + 6 Awake timers** | ❌ None | ❌ None | ⚠️ GPU fans only |
| Pure Vector SVG · 9 Themes · 11 Languages | ✅ **Crisp at any DPI, no Electron** | ⚠️ Legacy Win32 UI | ⚠️ Basic | ⚠️ Legacy skin |
| Lightweight Footprint | ✅ **2.2 MB Lite / 69 MB Standalone** | ✅ ~5 MB | — | ❌ Closed source |

---

## 📖 Quick Usage Guide

1. **Open / Hide Monitor:** Left-click the Taskbar speed strip (or tray icon). Press **`Esc`**, **`−`**, or **`×`** to hide cleanly while background monitoring continues.
2. **Customize Taskbar Strip:** Open **`⚙ Settings` → `Win 11 Taskbar`** to toggle **Borderless Strip**, adjust **Font Size (`9–14 pt`)**, and pick **Text Color**.
3. **Fan Control & Keep Awake:** Use **CPU → Keep Screen Awake** (`15m–∞`) and **Thermal/Fan → Presets / Manual / Auto-Temp Curve** (auto-saved).
4. **Gaming Bar & Pinned Cards:** Click **`Pin tab`** in the popup header or configure under **`Settings → Pinned & Gaming Bar`**. Press **`Ctrl + Shift + O`** anytime to toggle click-through mode.
5. **Uninstall:** Right-click tray icon → **Quit**, then delete `%LocalAppData%\Programs\Win11NetspeedFull` (settings live in `%AppData%\Win11NetspeedFull`).

---

## 📜 License — Non-Commercial Open Source

Released under **[CC BY-NC-SA 4.0 (Non-Commercial Open Source)](./LICENSE)** by **trisanghy**:
- ✅ Free to use, inspect, study, build, and modify for personal, educational, and non-commercial purposes (with attribution).
- ❌ Commercial redistribution, resale, ad-monetization, or paid bundling is strictly prohibited without written permission from the author.
