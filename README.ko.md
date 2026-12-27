<div align="center">

# MacNetspeed Full (`v2.2.1`)

**초경량 macOS 네이티브 네트워크 속도 · 하드웨어 모니터링 (`IOReport` · `NVMe SMART` · Bluetooth 배터리) · 1회 인증 Apple SMC 팬 제어 · 80% 충전 제한 · 플로팅 HUD (`Apple Silicon` & `Intel`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-비상업적%20오픈소스%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.76%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.2.1)

**🌐 언어 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · **한국어**

</div>

---

## ⚡ 원라인 설치 및 업데이트 (macOS 터미널)

> 최신 Universal `.dmg` (**단 ~1.76 MB**)를 자동 다운로드 · **SHA-256** 검증 · `/Applications` 덮어쓰기 설치 후 즉시 실행합니다:

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

---

## 📸 실제 스크린샷 (`v2.2.1` Retina `2x` CI)

![네트워크, CPU 및 위젯](./tools/net-speed-mac-full/screenshots/01_network_cpu_widget_dark.png)
![GPU, RAM 및 디스크](./tools/net-speed-mac-full/screenshots/02_gpu_ram_disk_pro.png)
![온도/팬 및 배터리](./tools/net-speed-mac-full/screenshots/03_fan_thermal_battery.png)
![연결 및 차단](./tools/net-speed-mac-full/screenshots/04_connections_and_blocked.png)
![설정 화면](./tools/net-speed-mac-full/screenshots/05_settings_updater_credits.png)
![9가지 테마](./tools/net-speed-mac-full/screenshots/06_themes_showcase.png)

---

## ✨ 주요 기능 (`v2.2.1`)

- **1회 인증 상주 Apple SMC 팬 헬퍼 (반복 비밀번호 입력 없음)**: 최초 1회 `LaunchDaemon` 헬퍼만 설치하면 Apple Silicon M1–M6(`Ftst` 잠금 해제 + 킵얼라이브) 및 Intel 팬을 즉시 제어하며 종료 시 자동으로 복원합니다.
- **노치 대응 메뉴 막대 (Notch-Aware)**: 속도 · CPU · RAM · Ping · 온도 · GPU · 팬 RPM · 소비전력 W 표시.
- **9개 전문 탭**: `네트워크`(앱별 트래픽 + 7일 그래프 + Wi-Fi/Ping) · `CPU`(P/E 코어 + `IOPMAssertion` **화면 꺼짐 방지** `15분–∞`) · `GPU`(`IOAccelerator`) · `RAM`(메모리 압박 + 정리) · `디스크`(NVMe SMART & APFS) · `온도/팬`(벡터 게이지 3종 + 5 프리셋) · `배터리`(USB-C 실측 W/V/A + Bluetooth 배터리 + **75%–90% SMC 충전 제한**) · `연결`(TCP/UDP + Copy IP + 즉시 차단) · `차단`(**Seatbelt 커널 IP/DNS 차단** + 오프라인 실행).
- **플로팅 바 (`⌘ + ⇧ + O`) & 탭 고정 HUD**, CSV 내보내기, 9 테마, 11 언어, SHA-256 자동 업데이트.

---

## 📖 빠른 사용 가이드

1. 메뉴 막대의 속도 표시를 클릭하여 모니터 창을 엽니다.
2. **`온도/팬`** 탭에서 최초 1회 SMC 헬퍼를 설치하면 이후 암호 입력 없이 5가지 프리셋·온도 곡선을 즉시 적용할 수 있습니다.
3. **`⌘ + ⇧ + O`** 로 플로팅 바 클릭 통과 모드를 즉시 전환합니다.

---

## 📜 라이선스 — 비상업적 오픈소스

**[CC BY-NC-SA 4.0 (비상업적 오픈소스)](./LICENSE)** — 제작: **trisanghy** (개인·학습·비상업적 용도 무료, 서면 허가 없는 상업적 이용 및 재판매 금지).
