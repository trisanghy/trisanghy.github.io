# Win11Netspeed Full (`v2.0.0`)

Phiên bản **Full** cao cấp dành riêng cho **Windows 11 (`x64` & `ARM64`)** — theo dõi tốc độ mạng trực tiếp trên thanh Taskbar Win 11 (22H2–25H2) kết hợp giám sát phần cứng chuyên sâu, biểu đồ Pro Spline mượt, FPS/Frametime an toàn Anti-Cheat và ghim từng tab thành HUD nổi Gaming Overlay.

> Cần bản gọn nhẹ chỉ theo dõi Mạng/CPU/RAM/Pin không cần quyền Admin? Xem nhánh [`tools/net-speed`](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed) (**Win11Netspeed Lite** & **MacNetspeed**).

---

## ⚡ Cài đặt & tự mở bản mới nhất (1 dòng PowerShell)

Mở **Windows Terminal / PowerShell** và dán lệnh sau để tự tải bản mới nhất đúng kiến trúc (`x64` hoặc `ARM64`), kiểm tra chữ ký `SHA256SUMS`, tạo shortcut Start Menu và khởi chạy ngay:

```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/net-speed-full/tools/net-speed-full/install.ps1 | iex
```

Hoặc chạy trực tiếp không cần script ngoài:

```powershell
$r=(irm "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=30"|Where-Object{$_.tag_name -like "win11netspeed-full-v*"}|Select-Object -First 1);$arch=if($env:PROCESSOR_ARCHITECTURE -eq "ARM64"){"win-arm64.exe"}else{"win-x64.exe"};$a=$r.assets|Where-Object{$_.name -like "*$arch"}|Select-Object -First 1;$d="$env:LOCALAPPDATA\Programs\Win11NetspeedFull";New-Item -ItemType Directory -Force $d|Out-Null;$p="$d\Win11NetspeedFull.exe";Stop-Process -Name Win11NetspeedFull -Force -EA 0;Start-Sleep -ms 400;Invoke-WebRequest $a.browser_download_url -OutFile $p;Start-Process $p -Verb RunAs
```

---

## ✨ Tính năng nổi bật trên bản Full v2.0.0

| Nhóm tính năng | Chi tiết |
|---|---|
| **Thanh Taskbar Win 11 Pro** | Cơ chế *Smart Taskbar Overlay Band* chống biến mất dưới lớp Acrylic của Win 11 24H2/25H2, tự ẩn khi chơi game/xem phim fullscreen, tùy chọn bật/tắt: **Mạng ↑/↓**, **CPU % + °C**, **GPU % + °C**, **RAM %**, **FPS**, **Quạt RPM** + **cảnh báo quá nhiệt đổi màu đỏ**. |
| **9 Tab giám sát chuyên sâu** | **Mạng** · **CPU** (Xung nhịp GHz, Nhiệt độ Package, Công suất W) · **GPU/FPS** (Load, VRAM, Core/Hotspot °C, FPS & 1% Low & Frametime ms) · **RAM** · **Ổ cứng** (Read/Write MB/s, SMART %, Nhiệt SSD, thanh dung lượng `C:`/`D:`) · **Nhiệt/Quạt** (Đa vùng CPU/GPU/VRM/SSD/Pin + RPM/PWM quạt) · **Pin** (W/V/A, Health, Cycle + chuyển nhanh **Power Plan**) · **Kết nối** (TCP/UDP trực tiếp, Copy IP, Ngắt kết nối) · **Đã chặn** (Windows Firewall WFP). |
| **Biểu đồ Pro Spline** | Đường cong **Catmull-Rom Cubic Bezier** mượt mà, hỗ trợ đa đường chồng nhau (VD: Tải xuống/lên, CPU %/°C, Read/Write), lưới tham chiếu, chỉ số Min/Avg/Peak và **di chuột (Hover) xem giá trị từng thời điểm**. |
| **Ghim từng Tab nổi & Gaming Overlay** | Bấm nút **`📌`** ở bất kỳ tab nào (hoặc bật nhiều tab cùng lúc trong Cài đặt) để tách thành thẻ HUD nổi độc lập; hỗ trợ **Chế độ Xuyên chuột (`WS_EX_TRANSPARENT`)**, chỉnh độ mờ `60%–100%` và phím tắt toàn cục **`Ctrl + Shift + O`**. |
| **FPS an toàn Anti-Cheat** | Đo FPS, 1% Low và Frametime (ms) trực tiếp từ **Windows DXGI ETW** (`advapi32.dll`), **không inject DLL** nên an toàn tuyệt đối với Vanguard, Easy Anti-Cheat, BattlEye. |
| **Quản lý ứng dụng & Mạng** | Đóng triệt để cây tiến trình (`✕`), chặn mạng hoàn toàn Inbound + Outbound bằng **Windows Firewall WFP** (chạy im lặng không hiện UAC lặp), bảo vệ tiến trình hệ thống Windows lõi, xuất log phiên **CSV** 1 chạm. |
| **9 Giao diện · 11 Ngôn ngữ · Tự cập nhật** | System, Light, Dark, AMOLED, Transparent, Midnight Blue, Emerald, Sunset Rose, Nord · 11 ngôn ngữ (mặc định Tiếng Việt) · Kiểm tra & tự cập nhật xác thực `SHA-256` từ release `win11netspeed-full-v*`. |

---

## So sánh nhanh: Win11Netspeed Lite vs Full

| Tính năng | Lite (`tools/net-speed`) | Full (`tools/net-speed-full`) |
|---|---|---|
| Thanh tốc độ mạng Taskbar Win 11 | ✅ | ✅ + CPU/GPU °C, FPS, Fan RPM, Cảnh báo quá nhiệt |
| Biểu đồ | Sparkline gọn nhẹ | **Pro Spline Bezier** đa đường + Hover Crosshair |
| Nhiệt độ đa vùng, Xung nhịp, Quạt, SMART SSD | — | ✅ (`LibreHardwareMonitorLib` + Win32) |
| FPS / 1% Low / Frametime (ETW DXGI) | — | ✅ (An toàn Anti-Cheat) |
| Ghim từng tab thành HUD nổi + Xuyên chuột | — | ✅ (`Ctrl + Shift + O`) |
| Xem & ngắt kết nối TCP/UDP trực tiếp | — | ✅ |
| Chuyển nhanh Power Plan & Xuất log CSV | — | ✅ |
| Quyền chạy | User thường (chỉ hỏi UAC khi chặn mạng) | Administrator (cần để đọc cảm biến nhiệt & ETW) |

---

## Build thủ công (Windows / Cross-compile .NET 8)

```bash
dotnet publish tools/net-speed-full/Win11NetspeedFull.csproj -c Release -r win-x64 --self-contained true
dotnet publish tools/net-speed-full/Win11NetspeedFull.csproj -c Release -r win-arm64 --self-contained true
```

Kiểm thử tự động trên Windows:
```powershell
Start-Process .\Win11NetspeedFull.exe -ArgumentList "--selftest", "--selftest-out", "selftest.log" -Wait -PassThru -NoNewWindow
```
