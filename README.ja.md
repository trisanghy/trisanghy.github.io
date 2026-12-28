<div align="center">

# MacNetspeed & Win11Netspeed Lite (`v1.5.x`)

**超軽量ネイティブ通信速度・CPU · RAM（＋解放）・バッテリー・ファン制御（1 回認証 SMC ヘルパー）・画面スリープ防止・グローバルホットキー・アプリ別通信遮断（macOS & Windows 11）**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商用オープンソース%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![macOS](https://img.shields.io/badge/MacNetspeed-Lite%20(1.28%20MB)-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Windows 11](https://img.shields.io/badge/Win11Netspeed-Lite%20(0.40%20MB%20%7C%2068%20MB)-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)

**🌐 言語 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · **日本語** · [한국어](./README.ko.md)

</div>

---

## ⚡ ワンラインインストール＆アップデート

### 🍎 macOS — `MacNetspeed Lite`（Universal `Apple Silicon` & `Intel` · **1.28 MB**）
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/install.sh | bash
```

### 🪟 Windows 11 — `Win11Netspeed Lite`（`x64` & `ARM64`）
- **スタンドアロン版（約 68.4 MB）：**
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```
- **超軽量版（わずか約 0.40 MB / 400 KB — .NET 8 Desktop Runtime 導入済み環境向け）：**
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

---

## 📸 スクリーンショット（HiDPI CI）

![タスクバーとネットワーク](./tools/net-speed/screenshots/01_taskbar_and_network_dark.png)
![CPU・RAM・バッテリー](./tools/net-speed/screenshots/02_cpu_ram_battery_tabs.png)
![ファン制御](./tools/net-speed/screenshots/06_fan_control_tabs.png)
![ブロックとウィジェット](./tools/net-speed/screenshots/03_blocked_firewall_and_widget.png)
![設定画面](./tools/net-speed/screenshots/04_settings_updater_credits.png)
![9種類のテーマ](./tools/net-speed/screenshots/05_themes_showcase.png)

---

## ✨ 主な機能

- **Win11 タスクバー（枠線非表示・文字サイズ `9–14 pt`・文字色切替）** ＋ フルスクリーン自動非表示。
- **6 つの必須タブ**：`ネットワーク` · `CPU`（＋**スリープ防止** `15分–∞`）· `RAM`（＋Mac メモリ解放）· `バッテリー`（W/V/A）· `ファン`（Apple Silicon 温度高精度読み取り＋1 回認証 SMC ヘルパー＋5 プリセット/手動/温度カーブ）· `ブロック`（macOS Seatbelt / Win11 WFP カーネル遮断）。
- **カスタムグローバルホットキー（macOS & Win11）・ウィジェット・9 テーマ・11 言語・`Esc` 非表示・SHA-256 自動更新**。

---

## 📜 ライセンス — 非商用オープンソース

**[CC BY-NC-SA 4.0（非商用オープンソース）](./LICENSE)** — 作者：**trisanghy**（個人・学習・非商用利用は無料、書面許可なき商用利用・再販は禁止）。
