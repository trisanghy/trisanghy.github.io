<div align="center">

# MacNetspeed & Win11Netspeed Lite (`v1.5.x`)

**Ultra-Lightweight Native Network Speed, CPU · RAM · Battery · Fan Control · Keep Screen Awake & Kernel Per-App Network Blocker for macOS & Windows 11**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![macOS](https://img.shields.io/badge/MacNetspeed-v1.5.1%20(1.25%20MB)-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-v1.5.1)
[![Windows 11](https://img.shields.io/badge/Win11Netspeed-v1.5.1%20(0.4%20MB%20Lite%20%7C%2068%20MB)-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/win11netspeed-v1.5.1)

**🌐 Languages:** [Tiếng Việt](./README.md) · **English** · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ One-Line Install & Update

### 🍎 macOS — `MacNetspeed v1.5.0` (Universal `Apple Silicon` & `Intel` · **1.25 MB**)
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/install.sh | bash
```

### 🪟 Windows 11 — `Win11Netspeed v1.5.1` (`x64` & `ARM64`)

**1. Standalone (~68 MB — Zero dependencies):**
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

**2. Lite-Runtime (**~0.40 MB / 400 KB** — Requires [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0)):**
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

👉 Need the **9-Tab Full Pro Edition**? See [Win11Netspeed Full (`v2.2.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full/tools/net-speed-full) · [MacNetspeed Full (`v2.1.0`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-mac-full/tools/net-speed-mac-full).

---

## 📸 Real CI Screenshots (HiDPI)

![Taskbar & Network](./screenshots/01_taskbar_and_network_dark.png)
![CPU, RAM & Battery](./screenshots/02_cpu_ram_battery_tabs.png)
![Fan Control](./screenshots/06_fan_control_tabs.png)
![Blocked & Widget](./screenshots/03_blocked_firewall_and_widget.png)
![Settings](./screenshots/04_settings_updater_credits.png)
![9 Themes](./screenshots/05_themes_showcase.png)

---

## ✨ Highlighted Features

- **Native Menu Bar (macOS) & Smart Taskbar Strip (Windows 11 22H2–25H2):** Borderless mode (removes Win11 DWM gray border), Font Size (`9–14 pt`), Text Color presets, auto-hide in fullscreen.
- **6 Focused Tabs:**
  - **Network:** Live per-app speeds & session totals (`Mbps` / `MB/s`).
  - **CPU:** Per-app CPU load + **Keep Screen Awake** (`15m`, `30m`, `1h`, `2h`, `4h`, `∞`) with countdown.
  - **RAM:** Live & peak memory consumers.
  - **Battery:** Real W/V/A charging power, health, cycles & ETA.
  - **Fan:** 5 Quick Presets (System · Silent · Balanced · Performance · Max Cool), manual slider, auto-temperature curve (auto-saved).
  - **Blocked:** Kernel-level per-app network isolation (**Seatbelt IP/DNS** on macOS, **Windows Firewall WFP** on Windows 11) + force-close process tree (`✕`).
- **Desktop Widget, 9 Themes, 11 Languages, `Esc` Quick Hide, SHA-256 Verified Auto-Updater.**

---

## 📜 License — Non-Commercial Open Source

Released under **[CC BY-NC-SA 4.0 (Non-Commercial Open Source)](./LICENSE)** by **trisanghy**:
- ✅ Free for personal, educational, research, and non-commercial use & modification (with attribution).
- ❌ Strictly no commercial resale, paid bundling, or commercial redistribution without written consent.
