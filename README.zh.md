<div align="center">

# Win11Netspeed Full (`v2.2.1`)

**专为 Windows 11 打造的原生网速监控、深度硬件监测、PWM 风扇调速与防作弊安全游戏悬浮条（`x64` & `ARM64`）**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商业开源%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: Windows 11](https://img.shields.io/badge/Windows%2011-x64%20%7C%20ARM64-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Version](https://img.shields.io/badge/Latest-v2.2.1-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/win11netspeed-full-v2.2.1)

**🌐 语言 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · **简体中文** · [日本語](./README.ja.md) · [한국어](./README.ko.md)

</div>

---

## ⚡ 一键安装与自动更新（Windows 11 PowerShell）

> 自动识别 `x64` / `ARM64` 架构、下载最新版本、校验 **SHA-256**、自动关闭旧版本并覆盖安装后立即启动。

### 1. 独立完整版（约 69 MB — 开箱即用，无需额外安装 .NET）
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


### 2. 超轻量版（仅约 2.2 MB — 适用于已安装 [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) 的电脑）
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

---

## 📸 实机截图（HiDPI CI 构建）

![任务栏网速与网络标签](./tools/net-speed-full/screenshots/full_01_taskbar_pro_and_network.png)
![CPU、GPU FPS 与磁盘](./tools/net-speed-full/screenshots/full_02_cpu_gpu_fps_disk.png)
![温度风扇、电池与连接](./tools/net-speed-full/screenshots/full_03_thermal_fan_battery_sockets.png)
![游戏单行悬浮条与固定卡片](./tools/net-speed-full/screenshots/full_04_pinned_tabs_gaming_overlay.png)
![五栏设置界面](./tools/net-speed-full/screenshots/full_05_settings_full_pinned_alerts.png)
![9 套主题预览](./tools/net-speed-full/screenshots/full_06_themes_full_showcase.png)

---

## ✨ 核心亮点

- **Windows 11 24H2/25H2 智能任务栏条**：实时显示 `↑↓` 网速、**Ping (ms)**、**CPU/GPU 温度与占用**、**RAM**、**FPS** 与 **风扇 RPM**；支持**无边框隐藏外框**（彻底去除 Win11 DWM 灰边）、**自定义字号 (`9–14 pt`)** 及 **多色文字切换**，全屏自动隐藏。
- **9 大专业监测与控制面板**：
  - **网络**：ETW 进程级流量、Ping 延迟与丢包率、7 天流量柱状图与月度流量配额。
  - **CPU**：核心频率与温度 + **屏幕常亮 (`Keep Screen Awake`)**（`15分 / 30分 / 1小时 / 2小时 / 4小时 / ∞` 倒计时）。
  - **GPU / FPS**：基于 Windows ETW DXGI 统计 FPS 与 1% Low，**不注入 DLL，完全兼容反作弊系统**。
  - **RAM**：进程内存排行 + **一键安全清理内存** (`EmptyWorkingSet`)。
  - **磁盘**：实时读写速度、NVMe SMART 温度与健康度。
  - **温度 / 风扇**：SVG 圆形仪表盘 + 直接 PWM 风扇控制（5 套预设、手动滑块、温控曲线，自动保存并在退出时恢复 BIOS 默认）。
  - **电池**：真实 `IOCTL_BATTERY_*` 充放电功率（W/V/A）、健康度、循环次数与电源计划快速切换。
  - **连接 & 已拦截**：实时查看 TCP/UDP 连接、一键断开连接或通过 **Windows 防火墙 (WFP)** 内核级断网而不导致程序崩溃。
- **单行游戏悬浮条 & 独立固定卡片**：支持边缘磁吸 (`Edge Snap`) 与 **`Ctrl + Shift + O`** 一键鼠标穿透。
- **无 UAC 静默自启**：通过任务计划程序实现管理员权限免弹窗开机自启；支持 9 套主题、11 种语言、CSV 导出与 SHA-256 自动更新。

---

## 🏆 对比优势

- **完美适配 Win11 亚克力任务栏**：不会像传统 `SetParent` 工具在 Win11 24H2/25H2 下沉底隐形或出现灰色双边框。
- **纯原生 WPF + 100% 矢量 SVG**：无 Electron 内存开销，超轻版仅 **2.2 MB**，高分屏绝对清晰。
- **反作弊零风险**：ETW DXGI 帧率统计不钩子、不注入游戏进程。

---

## 📖 快速使用指南

1. 左键点击任务栏网速条打开主面板，按 **`Esc`**、**`−`** 或 **`×`** 隐藏至托盘（后台继续监测）。
2. 进入 **`⚙ 设置` → `Win 11 任务栏`** 可开启**无边框**、调节**字号**与**文字颜色**。
3. 在 **`CPU`** 标签启用**屏幕常亮**；在 **`温度/风扇`** 标签切换预设或温控曲线。
4. 按 **`Ctrl + Shift + O`** 随时切换悬浮条鼠标穿透模式。

---

## 📜 开源许可 — 非商业开源

本项目遵循 **[CC BY-NC-SA 4.0（非商业开源协议）](./LICENSE)** 发布，作者 **trisanghy**：
- ✅ 允许免费用于个人、学习、研究与非商业用途，并可查看与修改源代码（须保留署名）。
- ❌ 未经作者书面授权，严禁用于任何商业销售、收费打包、广告变现或闭源商业分发。
