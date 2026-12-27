<div align="center">

# MacNetspeed Full (`v2.2.1`)

**超轻量级 macOS 原生网速监控、硬件监测、Apple SMC 风扇调速、80% 充电上限与悬浮 HUD（`Apple Silicon` & `Intel`）**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商业开源%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.65%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.2.1)

**🌐 语言 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · **简体中文** · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ 一行终端命令安装与自动更新（macOS）

> 自动下载最新通用版 `.dmg`（**仅约 1.65 MB**，同时支持 Apple Silicon 与 Intel）、校验 **SHA-256**、关闭旧版、覆盖安装至 `/Applications`、移除隔离属性并立即启动：

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

---

## 📸 实机截图（Retina `2x` CI 构建）

![网络、CPU 与桌面组件](./screenshots/01_network_cpu_widget_dark.png)
![GPU、RAM 与磁盘](./screenshots/02_gpu_ram_disk_pro.png)
![温度风扇与电池](./screenshots/03_fan_thermal_battery.png)
![连接与内核断网](./screenshots/04_connections_and_blocked.png)
![设置与更新](./screenshots/05_settings_updater_credits.png)
![9 套原生主题](./screenshots/06_themes_showcase.png)

---

## ✨ 核心功能

- **刘海屏防遮挡菜单栏（Notch-Aware）**：精准显示 `↑↓` 网速、CPU、RAM、Ping 与温度。
- **9 大专业面板**：`网络`（应用级流量 + 7 天图表）· `CPU`（P/E 核心 + 原生 `IOPMAssertion` **屏幕常亮** `15分–∞`）· `GPU`（`IOAccelerator` 渲染/瓦片/显存）· `RAM`（+ 内存清理）· `磁盘`（APFS 读写与分区）· `温度/风扇`（SVG 仪表盘 + **Apple SMC 风扇控制**：5 预设/手动/温控曲线）· `电池`（USB-C 真实输入功率 W/V/A + **80% 充电保护**）· `连接`（实时 TCP/UDP + 一键复制 IP）· `已拦截`（**Seatbelt 内核 IP/DNS 断网** + 离线启动不崩溃）。
- **悬浮条 (`Cmd + Shift + O`) & 独立固定标签 HUD**，1 键导出 CSV，5 栏设置，9 套原生毛玻璃主题，11 种语言，SHA-256 自动更新。

---

## 📜 开源许可 — 非商业开源

本项目遵循 **[CC BY-NC-SA 4.0（非商业开源协议）](./LICENSE)** 发布，作者 **trisanghy**：
- ✅ 个人、学习、研究及非商业用途完全免费，可自由查阅与修改源代码（保留署名）。
- ❌ 未经作者书面同意，禁止任何商业销售、收费打包或商业再分发。
