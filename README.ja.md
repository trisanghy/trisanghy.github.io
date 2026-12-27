<div align="center">

# MacNetspeed Full (`v2.2.1`)

**超軽量 macOS ネイティブ通信速度・ハードウェア監視（`IOReport` · `NVMe SMART` · Bluetooth 電池）・1 回認証 Apple SMC ファン制御・80% 充電上限・フローティング HUD (`Apple Silicon` & `Intel`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-非商用オープンソース%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.76%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.2.1)

**🌐 言語 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · **日本語** · [한국어](./README.ko.md)

</div>

---

## ⚡ ワンラインインストール＆アップデート（macOS ターミナル）

> 最新の Universal `.dmg`（**わずか約 1.76 MB**）を自動ダウンロード・**SHA-256** 検証し、`/Applications` へ上書きインストール＆即時起動します：

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

---

## 📸 スクリーンショット（`v2.2.1` Retina `2x` CI）

![ネットワーク・CPU・ウィジェット](./tools/net-speed-mac-full/screenshots/01_network_cpu_widget_dark.png)
![GPU・RAM・ディスク](./tools/net-speed-mac-full/screenshots/02_gpu_ram_disk_pro.png)
![温度ファン・バッテリー](./tools/net-speed-mac-full/screenshots/03_fan_thermal_battery.png)
![接続・ブロック](./tools/net-speed-mac-full/screenshots/04_connections_and_blocked.png)
![設定画面](./tools/net-speed-mac-full/screenshots/05_settings_updater_credits.png)
![9種類のテーマ](./tools/net-speed-mac-full/screenshots/06_themes_showcase.png)

---

## ✨ 主な機能（`v2.2.1`）

- **1 回認証の常駐 Apple SMC ファンヘルパー（パスワード再入力不要）**：初回のみ `LaunchDaemon` を導入すれば、Apple Silicon M1–M6（`Ftst` ロック解除＋キープアライブ）および Intel で即座にファン速度・温度カーブを制御し、終了時に自動へ安全復帰。
- **ノッチ対応メニューバー（Notch-Aware）**：速度・CPU・RAM・Ping・温度・GPU・ファン RPM・消費電力 W を表示。
- **9 つの専門タブ**：`ネットワーク`（アプリ別＋7日間グラフ＋Wi-Fi/Ping）· `CPU`（P/E コア＋`IOPMAssertion` **スリープ防止** `15分–∞`）· `GPU`（`IOAccelerator`）· `RAM`（メモリプレッシャー＋解放）· `ディスク`（NVMe SMART & APFS）· `温度/ファン`（3 連ベクターゲージ＋5 プリセット）· `バッテリー`（USB-C 実測 W/V/A＋Bluetooth 電池＋**75%–90% 充電上限 SMC**）· `接続`（TCP/UDP＋Copy IP＋直接遮断）· `ブロック`（**Seatbelt カーネル IP/DNS 遮断**＋オフライン起動）。
- **フローティングバー (`⌘ + ⇧ + O`) & タブ固定 HUD**・CSV 出力・9 テーマ・11 言語・SHA-256 自動更新。

---

## 📖 クイックガイド

1. メニューバーの速度表示をクリックでパネル開閉。
2. **`温度/ファン`** タブで初回のみ SMC ヘルパーをインストールすれば、以降はパスワード不要で 5 プリセット・温度カーブを制御可能。
3. **`⌘ + ⇧ + O`** でフローティングバーのクリックスルーを即時切替。

---

## 📜 ライセンス — 非商用オープンソース

**[CC BY-NC-SA 4.0（非商用オープンソース）](./LICENSE)** — 作者：**trisanghy**（個人・学習・非商用利用は無料、書面許可なき商用利用・再販は禁止）。
