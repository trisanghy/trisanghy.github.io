<div align="center">

# Win11Netspeed Full (`v2.2.1`)

**Windows 11 네이티브 네트워크 속도 · 하드웨어 모니터링 · PWM 팬 제어 · 안티치트 안전 게이밍 오버레이 (`x64` & `ARM64`)**

[![License: CC BY-NC-SA 4.0](https://img.shields.io/badge/License-비상업적%20오픈소스%20(CC%20BY--NC--SA%204.0)-orange.svg)](./LICENSE)
[![Platform: Windows 11](https://img.shields.io/badge/Windows%2011-x64%20%7C%20ARM64-0078D4.svg)](https://github.com/trisanghy/trisanghy.github.io/releases)
[![Version](https://img.shields.io/badge/Latest-v2.2.1-10B981.svg)](https://github.com/trisanghy/trisanghy.github.io/releases/tag/win11netspeed-full-v2.2.1)

**🌐 언어 / Languages:** [Tiếng Việt](./README.md) · [English](./README.en.md) · [简体中文](./README.zh.md) · [日本語](./README.ja.md) · **한국어**

</div>

---

## ⚡ 원라인 설치 및 최신 업데이트 (Windows 11 PowerShell)

> 최신 `x64` / `ARM64` 빌드를 자동 다운로드하고 **SHA-256** 검증 후 기존 프로세스를 종료·덮어쓰기 설치 및 즉시 실행합니다.

### 1. 독립 실행형 (~69 MB — 별도 런타임 설치 불필요)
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


### 2. 초경량형 (~2.2 MB — [.NET 8 Desktop Runtime](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) 설치 PC용)
```powershell
$env:NETSPEED_LITE="1"; irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

---

## 📸 실제 스크린샷 (HiDPI CI 빌드)

![작업 표시줄 및 네트워크](./tools/net-speed-full/screenshots/full_01_taskbar_pro_and_network.png)
![CPU, GPU FPS 및 디스크](./tools/net-speed-full/screenshots/full_02_cpu_gpu_fps_disk.png)
![온도/팬, 배터리 및 연결](./tools/net-speed-full/screenshots/full_03_thermal_fan_battery_sockets.png)
![게이밍 바 및 고정 HUD](./tools/net-speed-full/screenshots/full_04_pinned_tabs_gaming_overlay.png)
![설정 화면](./tools/net-speed-full/screenshots/full_05_settings_full_pinned_alerts.png)
![9가지 테마](./tools/net-speed-full/screenshots/full_06_themes_full_showcase.png)

---

## ✨ 주요 기능

- **Windows 11 24H2/25H2 스마트 작업 표시줄 스트립**: 실시간 `↑↓` 속도, **Ping(ms)**, CPU/GPU 온도, RAM, FPS, 팬 RPM 표시. **테두리 완전 제거(Win11 DWM 프레임 차단)**, **글꼴 크기(`9–14 pt`)**, **글자 색상 프리셋** 지원.
- **9개 전문 모니터링 및 제어 탭**:
  - **네트워크**: ETW 앱별 트래픽, Ping/손실률, 7일 사용량 그래프, 월간 데이터 한도.
  - **CPU**: 코어 부하/온도 + **화면 꺼짐 방지 (`15분 / 30분 / 1시간 / 2시간 / 4시간 / ∞`)**.
  - **GPU / FPS**: DLL 인젝션 없는 **ETW DXGI FPS & 1% Low** (안티치트 100% 안전).
  - **RAM**: 메모리 점유 앱 목록 + **원클릭 RAM 정리**.
  - **디스크**: NVMe/SSD 읽기·쓰기 속도 및 SMART 온도·수명.
  - **온도 / 팬**: SVG 게이지 + **PWM 팬 제어** (5가지 프리셋, 수동, 온도 곡선 자동 제어, 종료 시 BIOS 자동 복원).
  - **배터리**: 실시간 충·방전 W/V/A, 수명, 사이클, 전원 관리 옵션 전환.
  - **연결 & 차단**: 실시간 TCP/UDP 소켓 종료 및 **Windows 방화벽(WFP)** 앱별 네트워크 차단.
- **1줄 게이밍 바 & 탭 고정 오버레이**: 화면 가장자리 자석(`Edge Snap`) 및 **`Ctrl + Shift + O`** 클릭 통과 전환.
- **UAC 없는 자동 시작**, CSV 내보내기, 9가지 테마, 11개 언어, SHA-256 자동 업데이트.

---

## 📜 라이선스 — 비상업적 오픈소스

**[CC BY-NC-SA 4.0 (비상업적 오픈소스)](./LICENSE)** 라이선스로 공개됩니다 (제작: **trisanghy**):
- ✅ 개인·학습·연구·비상업적 목적의 무료 사용, 소스 열람 및 수정 가능 (출처 표기 필수).
- ❌ 저작자의 서면 동의 없는 상업적 이용, 재판매, 유료 번들링 및 광고 수익화는 금지됩니다.
