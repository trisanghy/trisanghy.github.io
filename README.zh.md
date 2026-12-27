<div align="center">

# MacNetspeed Full (`v2.2.1`)

**超轻量 macOS 原生网速监控、硬件监测（`IOReport` · `NVMe SMART` · 蓝牙电量）、免重复输密 Apple SMC 风扇控制、80% 充电上限与悬浮 HUD（`Apple Silicon` & `Intel`）**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商业开源%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.76%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.2.1)

**🌐 语言 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · **简体中文** · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ 一行命令安装与自动更新（macOS 终端）

> 自动下载最新通用版 `.dmg`（**仅约 1.76 MB**，原生支持 Apple Silicon 与 Intel）、校验 **SHA-256**、关闭旧版、覆盖安装至 `/Applications` 并立即启动：

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

---

## 📸 实机截图（`v2.2.1` Retina `2x` CI）

![网络、CPU 与桌面组件](./tools/net-speed-mac-full/screenshots/01_network_cpu_widget_dark.png)
![GPU、RAM 与磁盘](./tools/net-speed-mac-full/screenshots/02_gpu_ram_disk_pro.png)
![温度风扇与电池](./tools/net-speed-mac-full/screenshots/03_fan_thermal_battery.png)
![连接与内核断网](./tools/net-speed-mac-full/screenshots/04_connections_and_blocked.png)
![五栏设置界面](./tools/net-speed-mac-full/screenshots/05_settings_updater_credits.png)
![9 套原生主题](./tools/net-speed-mac-full/screenshots/06_themes_showcase.png)

---

## ✨ 核心功能（`v2.2.1`）

- **一次性安装 SMC Root 后台助手（告别反复输密码）**：仅需授权 1 次安装 `LaunchDaemon` 助手，即可像 Macs Fan Control 一样无感实时控制 Apple Silicon M1–M6（`Ftst` 解锁 + 心跳保持）与 Intel 风扇，退出自动恢复系统自动。
- **刘海屏智能防遮挡菜单栏（Notch-Aware）**：支持显示 `↑↓` 网速、CPU、RAM、Ping、温度、GPU、风扇 RPM 与功率 W。
- **9 大专业面板**：`网络`（应用流量 + 7 天图表 + Wi-Fi 6GHz + Ping）· `CPU`（P/E 核心 + 原生 `IOPMAssertion` **屏幕常亮** `15分–∞`）· `GPU`（`IOAccelerator`）· `RAM`（内存压力 + 一键清理）· `磁盘`（NVMe SMART & APFS）· `温度/风扇`（3 圆形 SVG 仪表盘 + 5 预设/手动/温控曲线）· `电池`（USB-C 真实输入功率 W/V/A + 蓝牙配件电量 + **75%–90% SMC 充电上限** + 单次 100% 充满）· `连接`（TCP/UDP + Copy IP + 一键断网）· `已拦截`（**Seatbelt 内核 IP/DNS 断网** + 离线运行不崩溃）。
- **悬浮条 (`⌘ + ⇧ + O` 鼠标穿透) & 独立固定标签 HUD** · 导出 CSV · 9 套毛玻璃主题 · 11 种语言 · SHA-256 自动更新。

---

## 📖 快速使用指南

1. 点击菜单栏网速图标 → 打开主监控面板。
2. 进入 **`温度/风扇`** → 首次点击安装 **SMC Helper（仅 1 次）**，之后随时秒切 5 套预设或温控曲线。
3. 在 **`CPU`** 标签启用**屏幕常亮**；在 **`电池`** 标签开启 **80% 充电保护**。
4. 按 **`⌘ + ⇧ + O`** 随时切换悬浮条鼠标穿透模式。

---

## 📜 开源许可 — 非商业开源

遵循 **[CC BY-NC-SA 4.0（非商业开源协议）](./LICENSE)**（作者 **trisanghy**）：个人、学习、研究与非商业用途完全免费；未经书面许可禁止任何商业销售或收费再分发。
