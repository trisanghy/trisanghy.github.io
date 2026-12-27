<div align="center">

# MacNetspeed Full (`v2.1.0`)

**超軽量 macOS ネイティブ通信速度・ハードウェア監視・Apple SMC ファン制御・80% 充電上限・フローティング HUD (`Apple Silicon` & `Intel`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商用オープンソース%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.65%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.1.0)

**🌐 言語 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · **日本語** · [한국어](./README.ko.md)

</div>

---

## ⚡ ワンラインインストール＆アップデート（macOS ターミナル）

> 最新の Universal `.dmg`（**わずか約 1.65 MB**）を自動取得し、**SHA-256** 検証後に `/Applications` へ上書きインストール＆即時起動します：

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

---

## 📸 スクリーンショット（Retina `2x` CI）

![ネットワーク・CPU・ウィジェット](./screenshots/01_network_cpu_widget_dark.png)
![GPU・RAM・ディスク](./screenshots/02_gpu_ram_disk_pro.png)
![温度ファン・バッテリー](./screenshots/03_fan_thermal_battery.png)
![接続・ブロック](./screenshots/04_connections_and_blocked.png)
![設定画面](./screenshots/05_settings_updater_credits.png)
![9種類のテーマ](./screenshots/06_themes_showcase.png)

---

## ✨ 主な機能

- **ノッチ対応メニューバー（Notch-Aware）**：Retina 精細表示で通信速度・CPU・RAM・Ping・温度を表示。
- **9 つの専門タブ**：`ネットワーク` · `CPU`（P/E コア ＋ `IOPMAssertion` **スリープ防止** `15分–∞`）· `GPU`（`IOAccelerator`）· `RAM`（＋メモリ解放）· `ディスク`（APFS 読み書き）· `温度/ファン`（SVG ゲージ ＋ **Apple SMC ファン制御** 5 プリセット/手動/温度カーブ）· `バッテリー`（USB-C 実測 W/V/A ＋ **80% 充電上限 SMC**）· `接続`（TCP/UDP ＋ Copy IP）· `ブロック`（**Seatbelt カーネル IP/DNS 遮断** ＋ オフライン起動）。
- **フローティングバー (`Cmd + Shift + O`) & タブ固定 HUD**、CSV 出力、9 テーマ、11 言語、SHA-256 自動更新。

---

## 📜 ライセンス — 非商用オープンソース

**[CC BY-NC-SA 4.0（非商用オープンソース）](./LICENSE)** — 作者：**trisanghy**
- ✅ 個人・学習・研究・非商用利用およびソース閲覧・改変は無料です（クレジット必須）。
- ❌ 作者の書面許可なく商用利用・再販・有料バンドルすることは禁止されています。
