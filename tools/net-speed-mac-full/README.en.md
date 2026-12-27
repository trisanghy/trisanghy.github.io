<div align="center">

# MacNetspeed Full (`v2.1.0`)

**Ultra-Lightweight Native macOS Network Monitor, Hardware Telemetry, Apple SMC Fan Control, 80% Charge Limiter & Floating HUD (`Apple Silicon` & `Intel`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.65%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.1.0)

**🌐 Languages:** [Tiếng Việt](./README.md) · **English** · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ One-Line Install & Update (macOS Terminal)

> Downloads the latest Universal `.dmg` (**only ~1.65 MB** for both `arm64` Apple Silicon & `x86_64` Intel), verifies **SHA-256**, stops any running instance, installs cleanly into `/Applications`, clears quarantine, and relaunches automatically:

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

👉 All releases: [GitHub Releases](https://github.com/trisanghy/trisanghy.github.io/releases) · 6-Tab Lite: [MacNetspeed Lite](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed/tools/net-speed) · Windows 11: [Win11Netspeed Full](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full/tools/net-speed-full).

---

## 📸 Real Retina (`2x`) CI Screenshots

![Network, CPU & Widget](./screenshots/01_network_cpu_widget_dark.png)
![GPU, RAM & Disk](./screenshots/02_gpu_ram_disk_pro.png)
![Thermal/Fan & Battery](./screenshots/03_fan_thermal_battery.png)
![Connections & Blocked](./screenshots/04_connections_and_blocked.png)
![Settings & Credits](./screenshots/05_settings_updater_credits.png)
![9 Themes Showcase](./screenshots/06_themes_showcase.png)

---

## ✨ Highlighted Features

- **Notch-Aware Native Menu Bar:** Live `↑↓` network speeds, CPU %, RAM %, Ping & thermals rendered crisply on Retina displays without colliding with MacBook notches.
- **9 Deep Monitoring & Control Tabs:**
  - **Network:** Per-app live traffic (`nettop`), smooth spline sparklines, Ping/Wi-Fi telemetry & 7-day data history.
  - **CPU:** P-Core / E-Core tracking + **Keep Screen Awake** via native `IOPMAssertion` (`15m`, `30m`, `1h`, `2h`, `4h`, `∞`) with live countdown.
  - **GPU:** Native `IOKit IOAccelerator` (Apple Silicon AGX & Intel/AMD) utilization, Renderer/Tiler pipelines, and Unified VRAM usage.
  - **RAM:** Top memory consumers + quick RAM trim.
  - **Disk:** Real-time Read/Write MB/s (`IOBlockStorageDriver`) + APFS & external volume capacities.
  - **Thermal / Fan:** SVG radial gauges, multi-zone Apple SMC thermals (`SoC`, `CPU`, `GPU`, `SSD`, `RAM`, `Battery`), and **Apple SMC Fan Control** (`flt ` & `fpe2`) with **5 Presets** (System · Silent · Balanced · Performance · Max Cool), manual slider, and auto-temperature curve.
  - **Battery:** Real USB-C adapter input (`SystemPowerIn` W/V/A), system draw (`SystemLoad`), health, cycles, ETA, and **80% SMC Charge Limiter**.
  - **Connections:** Live TCP/UDP sockets (`lsof`) + 1-click **Copy IP**.
  - **Blocked:** Kernel-level **Seatbelt IP + DNS (`mDNSResponder`)** per-app network isolation (loopback IPC stays open so apps run offline cleanly without crashing).
- **Floating Bar (`Cmd + Shift + O`) & Independent Pinned Tab HUDs** + 1-click CSV export + 5-Section Sidebar Settings + 9 halo-free frosted glass themes + 11 languages + SHA-256 self-updater.

---

## 🏆 Key Advantages

| Criterion | **MacNetspeed Full** | iStat Menus | Stats | Macs Fan Control |
|---|---|---|---|---|
| Universal App Size (`arm64` + `x86_64`) | ✅ **1.65 MB (Pure Swift/AppKit)** | ~45 MB | ~25 MB | ~35 MB |
| Kernel Per-App Network Blocker (Seatbelt) | ✅ **Built-in + Launch Offline** | ❌ None | ❌ None | ❌ None |
| SMC Fan Control + 80% Charge Limit + Awake | ✅ **All-in-one native app** | ⚠️ Partial | ❌ Read-only | ⚠️ Fans only |
| Floating Bar (`Cmd+Shift+O`) & Pinned HUDs | ✅ **Included** | ❌ None | ❌ None | ❌ None |
| License & Cost | ✅ **Free · Non-Commercial Open Source** | ❌ Paid (~$12) | ✅ Free | ⚠️ Pro paid |

---

## 📜 License — Non-Commercial Open Source

Released under **[CC BY-NC-SA 4.0 (Non-Commercial Open Source)](./LICENSE)** by **trisanghy**:
- ✅ Free to use, study, build, and customize for personal, educational, and non-commercial purposes (with attribution).
- ❌ No commercial resale, paid bundling, ad-monetization, or commercial redistribution without written permission from the author.
