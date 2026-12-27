<div align="center">

# MacNetspeed Full (`v2.2.1`)

**Ultra-Lightweight Native macOS Network Monitor, Hardware Telemetry (`IOReport` · `NVMe SMART` · Bluetooth Battery), 1-Time Root Apple SMC Fan Control, 80% Charge Limiter & Floating HUD (`Apple Silicon` & `Intel`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.76%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.2.1)

**🌐 Languages:** [Tiếng Việt](./README.md) · **English** · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ One-Line Install & Update (macOS Terminal)

> Downloads the latest Universal `.dmg` (**only ~1.76 MB** for `arm64` Apple Silicon & `x86_64` Intel), verifies **SHA-256**, stops any running instance, installs into `/Applications`, strips quarantine, and launches immediately:

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

👉 All releases: [GitHub Releases](https://github.com/trisanghy/trisanghy.github.io/releases) · Other editions: [MacNetspeed Lite (`v1.5.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed) · [Win11Netspeed Full (`v2.2.1`)](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full)

---

## 📸 Real Retina (`2x`) CI Screenshots (`v2.2.1`)

![Network, CPU & Widget](./tools/net-speed-mac-full/screenshots/01_network_cpu_widget_dark.png)
![GPU, RAM & Disk](./tools/net-speed-mac-full/screenshots/02_gpu_ram_disk_pro.png)
![Thermal/Fan & Battery](./tools/net-speed-mac-full/screenshots/03_fan_thermal_battery.png)
![Connections & Blocked](./tools/net-speed-mac-full/screenshots/04_connections_and_blocked.png)
![5-Section Settings](./tools/net-speed-mac-full/screenshots/05_settings_updater_credits.png)
![9 Themes Showcase](./tools/net-speed-mac-full/screenshots/06_themes_showcase.png)

---

## ✨ Highlighted Features (`v2.2.1`)

- **1-Time Persistent Root Apple SMC Fan Helper (Zero Repeated Admin Prompts):** Install the background `LaunchDaemon` helper once for instant, silent fan speed control across Apple Silicon M1–M6 (`Ftst` unlock + keepalive) and Intel (`fpe2`), with 5 quick presets, manual slider, auto-temp curve, and safe Auto restore on quit.
- **Notch-Aware Auto-Compact Menu Bar:** Live `↑↓` speeds, CPU %/°C, RAM %, Ping ms, GPU %, Fan RPM & Power W rendered crisply on Retina displays.
- **9 Deep Monitoring & Control Tabs:**
  - **Network:** Per-app `nettop` traffic, Pro Spline chart with hover tooltip, ICMP Ping & Packet Loss, Wi-Fi CoreWLAN (RSSI / 6 GHz / Link Speed), 7-day chart & monthly quota, iPhone Hotspot warning.
  - **CPU:** Apple Silicon P-Core / E-Core split + **Keep Screen Awake** (`IOPMAssertion`, `15m / 30m / 1h / 2h / 4h / ∞`) with countdown.
  - **GPU:** `IOKit IOAccelerator` utilization, Renderer/Tiler pipelines & Unified VRAM.
  - **RAM:** Memory Pressure, Swap + 1-click **Trim RAM**.
  - **Disk:** Read/Write MB/s (`IOBlockStorageDriver`), **NVMe SMART % / TBW** & APFS volumes.
  - **Thermal / Fan:** 3 vector radial gauges (`CPU °C · GPU °C · RPM`) + multi-zone thermals + SMC fan controls.
  - **Battery:** Real USB-C `SystemPowerIn` W/V/A, `SystemLoad`, health, cycles, Bluetooth accessory batteries, **75%–90% SMC Charge Limiter (`CH0B/CH0C/BCLM`)**, 1-time 100% Top-Up & Low Power Mode switcher.
  - **Connections & Blocked:** Live TCP/UDP sockets (`lsof`), 1-click Copy IP, direct **Seatbelt Kernel IP/DNS Blocker** (loopback IPC stays open so apps run offline cleanly).
- **Floating Single-Line Bar (`⌘ + ⇧ + O`) & Pop-Out Pinned Tab HUDs** + Auto-Battery / Auto-Fullscreen profiles + 1-click CSV export + 5-Section Sidebar Settings + 9 frosted-glass themes + 11 languages + SHA-256 updater.

---

## 🏆 Key Advantages

| Criterion | **MacNetspeed Full** | iStat Menus | Stats | Macs Fan Control |
|---|---|---|---|---|
| Universal Size (`arm64` + `x86_64`) | ✅ **1.76 MB (Pure Swift/AppKit)** | ~45 MB | ~25 MB | ~35 MB |
| Kernel Per-App Blocker (Seatbelt IP/DNS) | ✅ **Built-in + Launch Offline** | ❌ None | ❌ None | ❌ None |
| 1-Time SMC Fan Helper + 80% Charge Limit + Awake | ✅ **All-in-one native app** | ⚠️ Partial | ❌ Read-only | ⚠️ Fans only |
| Floating Bar (`⌘⇧O`) & Pinned Tab HUDs | ✅ **Included** | ❌ None | ❌ None | ❌ None |
| Cost & Source | ✅ **Free · Non-Commercial Open Source** | ❌ Paid (~$12) | ✅ Free | ⚠️ Pro paid |

---

## 📖 Quick Usage Guide

1. **Open / Hide:** Click the speed readout in the **Menu Bar** → **Open Monitor**.
2. **Apple SMC Fan Control:** Open **Thermal/Fan** → click **Install SMC Helper (1-time)** once, then switch presets, manual speed, or auto-temp curves instantly without repeated password prompts.
3. **Keep Screen Awake & Charge Limiter:** Toggle **Keep Screen Awake** (`15m–∞`) in **CPU**, and **80% Charge Limiter** / **Top-Up 100%** in **Battery**.
4. **Floating Bar & Pinned Cards:** Click **`📌`** on any tab header, or press **`⌘ + ⇧ + O`** to toggle click-through mode.
5. **App Network Blocker:** Click **`⊘`** next to any app; manage or launch offline in **Blocked**.
6. **Uninstall:** Quit from Menu Bar → move `/Applications/MacNetspeedFull.app` to Trash.

---

## 📜 License — Non-Commercial Open Source

Released under **[CC BY-NC-SA 4.0 (Non-Commercial Open Source)](./LICENSE)** by **trisanghy**:
- ✅ Free to use, study, build, and modify for personal, educational, and non-commercial purposes (with attribution).
- ❌ Strictly no commercial resale, paid bundling, ad-monetization, or commercial redistribution without written permission from the author.
