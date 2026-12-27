<div align="center">

# MacNetspeed Full (`v2.1.0`)

**초경량 macOS 네이티브 네트워크 속도 · 하드웨어 모니터링 · Apple SMC 팬 제어 · 80% 충전 제한 · 플로팅 HUD (`Apple Silicon` & `Intel`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-비상업적%20오픈소스%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/macOS%2013%2B-Apple%20Silicon%20%7C%20Intel-000000.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Size](https://img.shields.io/badge/Universal%20DMG-1.65%20MB-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/macnetspeed-full-v2.1.0)

**🌐 언어 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · **한국어**

</div>

---

## ⚡ 원라인 설치 및 업데이트 (macOS 터미널)

> 최신 Universal `.dmg` (**단 ~1.65 MB**, Apple Silicon + Intel 통합)를 자동 다운로드·**SHA-256** 검증·`/Applications` 덮어쓰기 설치 및 즉시 실행합니다:

```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-mac-full/tools/net-speed-mac-full/install.sh | bash
```

---

## 📸 실제 스크린샷 (Retina `2x` CI)

![네트워크, CPU 및 위젯](./screenshots/01_network_cpu_widget_dark.png)
![GPU, RAM 및 디스크](./screenshots/02_gpu_ram_disk_pro.png)
![온도/팬 및 배터리](./screenshots/03_fan_thermal_battery.png)
![연결 및 차단](./screenshots/04_connections_and_blocked.png)
![설정 화면](./screenshots/05_settings_updater_credits.png)
![9가지 테마](./screenshots/06_themes_showcase.png)

---

## ✨ 주요 기능

- **노치 대응 메뉴 막대 (Notch-Aware)**: Retina 벡터 렌더링으로 속도·CPU·RAM·Ping·온도 표시.
- **9개 전문 탭**: `네트워크` · `CPU`(P/E 코어 + `IOPMAssertion` **화면 꺼짐 방지** `15분–∞`) · `GPU`(`IOAccelerator`) · `RAM`(+ 메모리 정리) · `디스크`(APFS 속도/용량) · `온도/팬`(SVG 게이지 + **Apple SMC 팬 제어** 5 프리셋/수동/온도 곡선) · `배터리`(USB-C 실측 W/V/A + **80% 충전 제한 SMC**) · `연결`(TCP/UDP + Copy IP) · `차단`(**Seatbelt 커널 IP/DNS 차단** + 오프라인 실행).
- **플로팅 바 (`Cmd + Shift + O`) & 탭 고정 HUD**, CSV 내보내기, 9 테마, 11 언어, SHA-256 자동 업데이트.

---

## 📜 라이선스 — 비상업적 오픈소스

**[CC BY-NC-SA 4.0 (비상업적 오픈소스)](./LICENSE)** — 제작: **trisanghy**
- ✅ 개인·학습·연구·비상업적 용도의 무료 사용, 소스 열람 및 수정 가능 (출처 표기 필수).
- ❌ 저작자의 서면 허가 없는 상업적 이용, 재판매 및 유료 번들링은 금지됩니다.
