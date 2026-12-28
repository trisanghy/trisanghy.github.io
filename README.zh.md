<div align="center">

# MacNetspeed & Win11Netspeed Lite (`v1.5.x`)

**超轻量原生网速监控、CPU · RAM（+ 内存清理）· 电池 · 风扇控制（免重复输密 SMC 助手）· 屏幕常亮 · 全局快捷键与内核级应用断网（macOS & Windows 11）**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商业开源%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![macOS](https://img.shields.io/badge/MacNetspeed-Lite%20(1.28%20MB)-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Windows 11](https://img.shields.io/badge/Win11Netspeed-Lite%20(0.40%20MB%20%7C%2068%20MB)-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)

**🌐 语言 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · **简体中文** · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ 一行命令安装与自动更新

### 🍎 macOS — `MacNetspeed Lite`（通用版 `Apple Silicon` & `Intel` · **1.28 MB**）
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/install.sh | bash
```

### 🪟 Windows 11 — `Win11Netspeed Lite`（`x64` & `ARM64`）
- **独立版（约 68.4 MB）：**
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```
- **超轻版（仅约 0.40 MB / 400 KB，适用于已安装 .NET 8 Desktop Runtime 的电脑）：**
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

---

## 📸 实机截图（HiDPI CI）

![任务栏与网络](./tools/net-speed/screenshots/01_taskbar_and_network_dark.png)
![CPU、RAM 与电池](./tools/net-speed/screenshots/02_cpu_ram_battery_tabs.png)
![风扇控制](./tools/net-speed/screenshots/06_fan_control_tabs.png)
![已拦截与桌面小组件](./tools/net-speed/screenshots/03_blocked_firewall_and_widget.png)
![设置界面](./tools/net-speed/screenshots/04_settings_updater_credits.png)
![9 套主题](./tools/net-speed/screenshots/05_themes_showcase.png)

---

## ✨ 核心功能

- **Win11 任务栏无边框 / 字号 (`9–14 pt`) / 颜色自定义**，全屏自动隐藏；macOS 修复 VPN 流量重复统计。
- **6 大高频标签**：`网络` · `CPU`（+ **屏幕常亮** `15分–∞`）· `RAM`（+ Mac 一键清理）· `电池`（真实 W/V/A）· `风扇`（Apple Silicon 精准测温 + 一次性 SMC 后台助手 + 5 预设/手动/温控曲线）· `已拦截`（macOS Seatbelt / Win11 WFP 内核断网）。
- **自定义全局快捷键（macOS & Win11）· 桌面小组件 · 9 套主题 · 11 种语言 · `Esc` 快捷隐藏 · SHA-256 自动更新**。

---

## 📜 开源许可 — 非商业开源

遵循 **[CC BY-NC-SA 4.0（非商业开源协议）](./LICENSE)**（作者 **trisanghy**）：个人、学习、非商业用途完全免费；严禁未经书面授权的商业销售与再分发。
