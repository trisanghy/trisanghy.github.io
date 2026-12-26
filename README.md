# Win11Netspeed Full (`tools/net-speed-full`)

Nhánh mã nguồn chính thức của **Win11Netspeed Full v2.0.0** — ứng dụng hiển thị tốc độ mạng trên thanh Taskbar Windows 11 kết hợp giám sát phần cứng toàn diện (Nhiệt độ đa vùng, Xung nhịp, GPU/VRAM, FPS/Frametime ETW an toàn Anti-Cheat, Ổ cứng NVMe/SMART, Quạt RPM, Kết nối TCP/UDP, Ghim từng tab nổi Gaming Overlay, Biểu đồ Pro Spline).

👉 Xem hướng dẫn chi tiết tại [`tools/net-speed-full/README.md`](tools/net-speed-full/README.md).

## ⚡ Cài đặt & tự mở bản mới nhất (PowerShell)

```powershell
$r=(irm "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=30"|Where-Object{$_.tag_name -like "win11netspeed-full-v*"}|Select-Object -First 1);$arch=if($env:PROCESSOR_ARCHITECTURE -eq "ARM64"){"win-arm64.exe"}else{"win-x64.exe"};$a=$r.assets|Where-Object{$_.name -like "*$arch"}|Select-Object -First 1;$d="$env:LOCALAPPDATA\Programs\Win11NetspeedFull";New-Item -ItemType Directory -Force $d|Out-Null;$p="$d\Win11NetspeedFull.exe";Stop-Process -Name Win11NetspeedFull -Force -EA 0;Start-Sleep -ms 400;Invoke-WebRequest $a.browser_download_url -OutFile $p;Start-Process $p -Verb RunAs
```

## Các phiên bản khác
- **Win11Netspeed Lite** & **MacNetspeed**: nhánh [`tools/net-speed`](https://github.com/trisanghy/trisanghy.github.io/tree/tools/net-speed)
- Phát triển bởi **trisanghy** — [Website](https://trisanghy.github.io) · [GitHub](https://github.com/trisanghy)
