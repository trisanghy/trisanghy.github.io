<div align="center">

# MacNetspeed & Win11Netspeed Lite (`v1.5.x`)

**Ultra-Lightweight Native Network Speed, CPU · RAM (+ Trim) · Battery · Fan Control (1-Time SMC Helper) · Keep Screen Awake · Global Hotkeys & Kernel Per-App Network Blocker for macOS & Windows 11**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-Non--Commercial%20Open%20Source%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![macOS](https://img.shields.io/badge/MacNetspeed-Lite%20(1.28%20MB)-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Windows 11](https://img.shields.io/badge/Win11Netspeed-Lite%20(0.40%20MB%20%7C%2068%20MB)-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)

**🌐 Languages:** [Tiếng Việt](./README.md) · **English** · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ One-Line Install & Update

### 🍎 macOS — `MacNetspeed Lite` (Universal `Apple Silicon` & `Intel` · **1.28 MB**)
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/install.sh | bash
```

### 🪟 Windows 11 — `Win11Netspeed Lite` (`x64` & `ARM64`)
- **Standalone (~68.4 MB — Zero dependencies):**
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```
- **Lite-Runtime (~0.40 MB / 400 KB — Requires [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0)):**
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

👉 Need the **9-Tab Full Pro Edition**? See [MacNetspeed Full](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-mac-full) · [Win11Netspeed Full](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed-full)

---

## 📸 Real CI Screenshots (HiDPI)

![Taskbar & Network](./tools/net-speed/screenshots/01_taskbar_and_network_dark.png)
![CPU, RAM & Battery](./tools/net-speed/screenshots/02_cpu_ram_battery_tabs.png)
![Fan Control](./tools/net-speed/screenshots/06_fan_control_tabs.png)
![Blocked & Widget](./tools/net-speed/screenshots/03_blocked_firewall_and_widget.png)
![Settings](./tools/net-speed/screenshots/04_settings_updater_credits.png)
![9 Themes](./tools/net-speed/screenshots/05_themes_showcase.png)

---

## ✨ Highlighted Features

- **Native Menu Bar (macOS) & Smart Taskbar Strip (Windows 11 22H2–25H2):** Borderless mode (removes Win11 DWM gray border), Font Size (`9–14 pt`), Text Color swatches, auto-hide in fullscreen, VPN double-count fix on macOS.
- **6 Focused Daily Tabs:** `Network` · `CPU` (+ **Keep Screen Awake** `15m–∞`) · `RAM` (+ 1-click Mac RAM Trim) · `Battery` (real W/V/A, health, cycles, ETA) · `Fan` (Apple Silicon `IOHIDEventSystemClient` temps + 1-time persistent root SMC helper + 5 presets / manual / auto-temp curve) · `Blocked` (**Seatbelt IP/DNS** on macOS & **Windows Firewall WFP** on Windows 11 + force-close process tree).
- **Customizable Global Hotkeys (macOS & Windows 11), Desktop Widget, 9 Themes, 11 Languages, `Esc` Quick Hide, SHA-256 Auto-Updater.**

---

## 📖 Quick Usage Guide

1. Click the Taskbar (Windows) or Menu Bar (macOS) speed strip to open; press **`Esc`**, **`−`**, or **`×`** to hide.
2. On Windows 11, open **`⚙ Settings`** to toggle **Borderless Taskbar**, **Font Size (`9–14 pt`)**, and **Text Color**.
3. Use **CPU → Keep Screen Awake** (`15m–∞`) and **Fan → Presets / Manual / Auto-Temp Curve** (install the 1-time SMC helper on macOS to avoid repeated password prompts).
4. Click **`⊘`** next to any app to block network access; manage in **Blocked**.

---

## 📜 License — Non-Commercial Open Source

Released under **[CC BY-NC-SA 4.0 (Non-Commercial Open Source)](./LICENSE)** by **trisanghy**:
- ✅ Free for personal, educational, research, and non-commercial use & modification (with attribution).
- ❌ Strictly no commercial resale, paid bundling, or commercial redistribution without written permission.
