# Win11Netspeed Full (`v2.2.0`)

Phiên bản **Full** cao cấp dành riêng cho **Windows 11 (`x64` & `ARM64`)** — theo dõi tốc độ mạng trực tiếp trên thanh Taskbar Win 11 (22H2–25H2) kết hợp giám sát phần cứng chuyên sâu, biểu đồ Pro Spline mượt, FPS/Frametime an toàn Anti-Cheat, điều khiển quạt PWM trực tiếp, giữ sáng màn hình, Gaming Bar 1 dòng và cài đặt Sidebar 5 mục chuẩn Windows 11.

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

## ✨ Tính năng nổi bật trên bản Full v2.2.0

| Nhóm tính năng | Chi tiết |
|---|---|
| **Thanh Taskbar Win 11 Pro + Ping** | Cơ chế *Smart Taskbar Overlay Band* chống biến mất dưới lớp Acrylic của Win 11 24H2/25H2, tự ẩn khi chơi game/xem phim fullscreen, tùy chọn bật/tắt: **Mạng ↑/↓**, **Ping ms**, **CPU % + °C**, **GPU % + °C**, **RAM %**, **FPS**, **Quạt RPM** + **cảnh báo quá nhiệt đổi màu đỏ**. |
| **Thanh Gaming Overlay 1 dòng + Ghim từng Tab (`📌`)** | Dải HUD ngang siêu gọn (`FPS · CPU · GPU · RAM · ↑↓ · Ping`) tự hít cạnh màn hình (**Edge Snap**) hoặc ghim nhiều tab độc lập; hỗ trợ **Xuyên chuột (`WS_EX_TRANSPARENT`)** & phím tắt toàn cục **`Ctrl + Shift + O`**. |
| **9 Tab giám sát + Điều khiển Quạt PWM & Giữ sáng** | **Mạng** (Ping/Loss + Biểu đồ lưu lượng 7 ngày T2–CN + Định mức tháng) · **CPU** (Giữ sáng màn hình 6 preset + Xung nhịp/Nhiệt/W) · **GPU/FPS** (VRAM / Hotspot / DXGI ETW an toàn Anti-Cheat) · **RAM** (Nút **Dọn RAM 1 chạm** an toàn) · **Ổ cứng** (Read/Write, SMART %, phân vùng) · **Nhiệt/Quạt** (**Đồng hồ vòng cung SVG** + điều khiển **Quạt PWM LHM** 5 preset / thủ công / đường cong nhiệt) · **Pin** (W/V/A + Power Plan) · **Kết nối TCP/UDP** (Copy IP · **Chặn Firewall trực tiếp** · Ngắt) · **Đã chặn** (WFP Firewall). |
| **Cài đặt Sidebar 5 mục & Khởi động Không UAC** | Bố cục 2 cột chuẩn Windows 11, kính mờ Acrylic thật (`DWMWA_SYSTEMBACKDROP_TYPE`), 100% Vector SVG, thanh cuộn viên thuốc ẩn, ô tìm kiếm nhanh trong Popup, tự chạy quyền Admin không hiện UAC qua **Task Scheduler** + **Auto-Game / Auto-Battery**. |
| **9 Giao diện · 11 Ngôn ngữ · Tự cập nhật** | System, Light, Dark, AMOLED, Transparent, Midnight Blue, Emerald, Sunset Rose, Nord · 11 ngôn ngữ (mặc định Tiếng Việt) · Xuất CSV · Tự cập nhật xác thực `SHA-256` từ release `win11netspeed-full-v*`. |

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
