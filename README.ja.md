<div align="center">

# Win11Netspeed Full (`v2.2.1`)

**Windows 11 ネイティブ通信速度・ハードウェア監視・PWM ファン制御・アンチチート対応ゲーミングオーバーレイ (`x64` & `ARM64`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商用オープンソース%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: Windows 11](https://img.shields.io/badge/Windows%2011-x64%20%7C%20ARM64-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Version](https://img.shields.io/badge/Latest-v2.2.1-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/win11netspeed-full-v2.2.1)

**🌐 言語 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · **日本語** · [한국어](./README.ko.md)

</div>

---

## ⚡ ワンラインインストール＆アップデート（Windows 11 PowerShell）

> 最新の `x64` / `ARM64` ビルドを自動取得し、**SHA-256** 検証後に旧バージョンを終了して上書きインストール＆自動起動します。

### 1. スタンドアロン版（約 69 MB — 追加ランタイム不要）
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


### 2. 超軽量版（約 2.2 MB — [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) 導入済み環境向け）
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

---

## 📸 スクリーンショット（HiDPI CI ビルド）

![タスクバー表示とネットワーク](./tools/net-speed-full/screenshots/full_01_taskbar_pro_and_network.png)
![CPU・GPU FPS・ディスク](./tools/net-speed-full/screenshots/full_02_cpu_gpu_fps_disk.png)
![温度ファン・バッテリー・接続](./tools/net-speed-full/screenshots/full_03_thermal_fan_battery_sockets.png)
![ゲーミングバーと固定HUD](./tools/net-speed-full/screenshots/full_04_pinned_tabs_gaming_overlay.png)
![設定画面](./tools/net-speed-full/screenshots/full_05_settings_full_pinned_alerts.png)
![9種類のテーマ](./tools/net-speed-full/screenshots/full_06_themes_full_showcase.png)

---

## ✨ 主な機能

- **Windows 11 24H2/25H2 完全対応タスクバーストリップ**：`↑↓` 速度・**Ping (ms)**・CPU/GPU 温度・RAM・FPS・ファン RPM を表示。**枠線なし（DWM 枠完全除去）**・**フォントサイズ (`9–14 pt`)**・**文字色プリセット**を自由に変更可能。
- **9 つの詳細監視＆制御タブ**：
  - **ネットワーク**：ETW アプリ別通信量、Ping/パケットロス、7日間グラフ、月間データ上限。
  - **CPU**：コア負荷・温度 ＋ **画面スリープ防止**（`15分 / 30分 / 1時間 / 2時間 / 4時間 / ∞`）。
  - **GPU / FPS**：DLL インジェクション不要の **ETW DXGI FPS / 1% Low**（アンチチート完全安全）。
  - **RAM**：メモリ上位プロセス表示 ＋ **ワンクリック RAM 最適化**。
  - **ディスク**：読み書き MB/s・NVMe SMART 健康状態と温度。
  - **温度 / ファン**：SVG ゲージ ＋ **PWM ファン制御**（5 プリセット・手動・温度カーブ自動制御、終了時に BIOS 自動へ安全復帰）。
  - **バッテリー**：実測 W/V/A・劣化度・サイクル数・電源プラン切替。
  - **接続 & ブロック**：TCP/UDP ソケット監視・即時切断・**Windows ファイアウォール (WFP)** によるアプリ別通信遮断。
- **1 行ゲーミングバー & タブ固定 HUD**：画面端スナップ (`Edge Snap`) と **`Ctrl + Shift + O`** クリックスルー切替に対応。
- **UAC なし自動起動**、CSV 出力、9 テーマ、11 言語、SHA-256 自動更新。

---

## 📖 クイックガイド

1. タスクバーの速度表示をクリックでパネル開閉（**`Esc`** / **`−`** / **`×`** でトレイ格納）。
2. **`⚙ 設定` → `Win 11 タスクバー`** から枠線非表示・文字サイズ・文字色を即時変更。
3. **`Ctrl + Shift + O`** でゲーム中のクリックスルーを即座に切替可能。

---

## 📜 ライセンス — 非商用オープンソース

本ソフトウェアは **[CC BY-NC-SA 4.0（非商用オープンソース）](./LICENSE)** の下で公開されています（作者：**trisanghy**）。
- ✅ 個人利用・学習・研究・非商用目的での利用、ソース閲覧・改変は自由です（クレジット表記必須）。
- ❌ 作者の書面許可なく商用利用・再販・有料バンドル・広告収益化することは禁止されています。
