<div align="center">

# MacNetspeed & Win11Netspeed Lite (`v1.5.x`)

**초경량 네이티브 네트워크 속도 · CPU · RAM (+ 정리) · 배터리 · 팬 제어 (1회 인증 SMC 헬퍼) · 화면 꺼짐 방지 · 전역 단축키 · 커널 앱별 네트워크 차단 (macOS & Windows 11)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-비상업적%20오픈소스%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![macOS](https://img.shields.io/badge/MacNetspeed-Lite%20(1.28%20MB)-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Windows 11](https://img.shields.io/badge/Win11Netspeed-Lite%20(0.40%20MB%20%7C%2068%20MB)-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)

**🌐 언어 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · **한국어**

</div>

---

## ⚡ 원라인 설치 및 최신 업데이트

### 🍎 macOS — `MacNetspeed Lite` (Universal `Apple Silicon` & `Intel` · **1.28 MB**)
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/install.sh | bash
```

### 🪟 Windows 11 — `Win11Netspeed Lite` (`x64` & `ARM64`)
- **독립 실행형 (~68.4 MB):**
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```
- **초경량형 (~0.40 MB / 400 KB — .NET 8 Desktop Runtime 설치 PC용):**
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed/tools/net-speed/windows/install.ps1 | iex
```

---

## 📸 실제 스크린샷 (HiDPI CI)

![작업 표시줄과 네트워크](./tools/net-speed/screenshots/01_taskbar_and_network_dark.png)
![CPU, RAM 및 배터리](./tools/net-speed/screenshots/02_cpu_ram_battery_tabs.png)
![팬 제어](./tools/net-speed/screenshots/06_fan_control_tabs.png)
![차단 목록 및 위젯](./tools/net-speed/screenshots/03_blocked_firewall_and_widget.png)
![설정 화면](./tools/net-speed/screenshots/04_settings_updater_credits.png)
![9가지 테마](./tools/net-speed/screenshots/05_themes_showcase.png)

---

## ✨ 주요 기능

- **Windows 11 작업 표시줄(테두리 제거 · 글꼴 크기 `9–14 pt` · 글자 색상 선택)** 및 전체 화면 자동 숨김.
- **6개 핵심 탭**: `네트워크` · `CPU`(+ **화면 꺼짐 방지** `15분–∞`) · `RAM`(+ Mac 원클릭 정리) · `배터리`(W/V/A) · `팬`(Apple Silicon 정밀 온도 + 1회 인증 SMC 헬퍼 + 5 프리셋/수동/온도 곡선) · `차단`(macOS Seatbelt / Win11 WFP 커널 차단).
- **사용자 지정 전역 단축키 (macOS & Win11) · 데스크톱 위젯 · 9 테마 · 11 언어 · `Esc` 빠른 숨기기 · SHA-256 자동 업데이트**.

---

## 📜 라이선스 — 비상업적 오픈소스

**[CC BY-NC-SA 4.0 (비상업적 오픈소스)](./LICENSE)** — 제작: **trisanghy** (개인·학습·비상업적 용도 무료, 서면 동의 없는 상업적 이용 및 재판매 금지).
