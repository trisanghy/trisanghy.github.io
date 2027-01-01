# Android Deep Optimizer (macOS & Windows)

Ứng dụng desktop đa nền tảng (**macOS `.app`** và **Windows `.exe`**), chạy ẩn hoàn toàn mọi tiến trình ADB/tải file ở nền (không bật cửa sổ Terminal/CMD), giao diện tiếng Việt Dark Mode + Glassmorphism.

## Tính năng chính
- **Tự động nhận diện thiết bị USB & tìm kiếm ADB**: Hỗ trợ đa thiết bị, tự tải Google Platform-Tools (ADB) nếu máy chưa cài.
- **Chống brick / chống bootloop bắt buộc**: Đọc Role mặc định (`HOME`, `DIALER`, `SMS`, `BROWSER`, `IME`), giữ 100% app người dùng, giữ SMS duy nhất (OTP), giữ Knox/WebView/CH Play, chặn cứng `com.miui.securitycenter`.
- **Tối ưu sâu 1 chạm + Chế độ máy người già**: Tự gợi ý bật khi `font_scale >= 1.3` hoặc `easy_mode`; gỡ 2 lượt + khóa cứng fallback cho gói bị OS khóa; bật AdGuard Private DNS; tắt RAM Plus, hiệu ứng `0.5x`, tần số quét theo phần cứng, biên dịch `speed-profile`.
- **Bộ YouTube không quảng cáo (`vanced.to`) + Local Cache**: Tự khớp CPU ABI, cấu hình miễn tối ưu pin cho MicroG và mở mặc định link YouTube cho ReVanced.
- **Quét tiến trình lượt 2, Sao lưu & Khôi phục 1 chạm, Chuông báo hoàn tất** (`Alarm.m4r` trên macOS / âm báo trên Windows).

## Lệnh cài đặt 1 dòng

### macOS (Apple Silicon)
```bash
curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/android-deep-optimizer/tools/android-deep-optimizer/install/install-macos.sh | bash
```

### Windows (PowerShell)
```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/android-deep-optimizer/tools/android-deep-optimizer/install/install-windows.ps1 | iex
```
