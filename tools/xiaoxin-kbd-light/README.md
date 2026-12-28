# Đèn Bàn Phím Xiaoxin (`XiaoxinKbdLight`)

Ứng dụng Windows siêu nhẹ (~2.5 MB, 1 file `.exe` duy nhất, không cần cài `.NET` hay chạy nền tốn RAM) giúp **điều khiển và lên lịch đèn bàn phím Lenovo Xiaoxin 14 Pro** (cùng các dòng Lenovo IdeaPad / ThinkBook dùng driver `\\.\EnergyDrv`, có hỗ trợ dự phòng `\\.\IBMPmDrv` cho ThinkPad).

## Điểm nổi bật so với bản cũ

- **Giao diện hiện đại, rõ ràng, dễ thao tác**: Hỗ trợ **Per-Monitor V2 HiDPI** (hiển thị sắc nét ở 150% / 175% / 200% trên màn hình 2.8K của Xiaoxin 14 Pro — không còn vỡ khung, chồng chữ hay mất nút). Tự động theo chế độ **Tối / Sáng** của Windows và có nút chuyển nhanh.
- **Siêu nhẹ & không chạy ngầm**: 1 file thực thi native viết bằng Go + Win32/GDI+, **0 MB RAM chạy nền** vì mọi lịch đều giao trực tiếp cho **Windows Task Scheduler**.
- **Điều khiển trực tiếp qua `\\.\EnergyDrv` IOCTL (`0x83102144`)**:
  - Hỗ trợ 4 mức: **Tắt (Off)**, **Thấp (Low)**, **Cao (High)** và **Tự động (Auto)** (tự động phát hiện khả năng hỗ trợ từ driver).
  - Đọc và cập nhật trạng thái đèn thực tế ngay cả khi bạn bấm `Fn + Space`.
- **Quản lý trực tiếp Windows Task Scheduler & sửa được các Task sẵn có**:
  - Tự phát hiện các lịch đèn bàn phím đã tạo trước đó (kể cả lịch cũ như `AutoKbdLight` nhiều khung giờ hay `KbdLight_*`), đồng thời có nút **Tất cả Task** để xem và sửa bất kỳ Task gốc nào trong Task Scheduler.
  - Trình sửa lịch rộng rãi ngay trong cửa sổ chính: chỉnh giờ (`HH:mm`), mức đèn, lặp hằng ngày hoặc chọn từng ngày trong tuần (`T2–CN`), thêm/xóa nhiều khung giờ trên cùng 1 Task.
  - Khi sửa lịch cũ, có thể **giữ nguyên lệnh gốc** hoặc **chuyển sang `XiaoxinKbdLight.exe`** để chạy nhanh tức thì, không chớp cửa sổ PowerShell.
  - Tự bỏ chặn chạy khi dùng pin (`DisallowStartIfOnBatteries = false`) và tự chạy bù khi mở máy (`StartWhenAvailable = true`).
- **Tự đồng bộ thông minh (`KbdLight_AutoSync`)**:
  - Tự động áp dụng mức đèn đúng theo khung giờ gần nhất (hỗ trợ lịch qua nửa đêm) khi **Đăng nhập**, **Mở khóa màn hình**, hoặc **Đánh thức máy** (cả S3 Sleep `EventID=1` và Modern Standby `EventID=507` trên Xiaoxin 14 Pro).

## Cài đặt nhanh (Windows PowerShell)

Mở **PowerShell** (hoặc **Windows Terminal**) và dán 1 dòng lệnh:

```powershell
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/xiaoxin-kbd-light/tools/xiaoxin-kbd-light/install.ps1 | iex
```

Lệnh sẽ tự tải đúng bản `amd64` / `arm64`, kiểm tra mã băm SHA-256, cài vào `%LOCALAPPDATA%\Programs\XiaoxinKbdLight\XiaoxinKbdLight.exe`, tạo shortcut trên **Desktop** và **Start Menu** (kèm icon) rồi mở ứng dụng ngay.

## Sử dụng nhanh

### 1. Giao diện trực quan
Chạy trực tiếp `XiaoxinKbdLight.exe` (nên đặt ở thư mục cố định, ví dụ `C:\Tools\XiaoxinKbdLight\XiaoxinKbdLight.exe`, để Task Scheduler gọi ổn định).

- **Điều khiển nhanh**: Bấm trực tiếp các nút `Tắt (Off)`, `Thấp (Low)`, `Cao (High)`, `Tự động (Auto)`.
- **Thêm lịch mới**: Bấm `+ Thêm lịch` → chọn nhanh giờ mẫu (`06:00 Tắt`, `18:00 Thấp`, `21:00 Cao`, `23:00 Tắt`) hoặc tự chọn giờ/ngày → bấm `Lưu vào Task Scheduler`.
- **Sửa lịch sẵn có (như `AutoKbdLight` hoặc `KbdLight_*`)**: Nhấp đúp vào lịch hoặc chọn rồi bấm `Sửa lịch`. Nếu lịch cũ có nhiều khung giờ, bấm từng thẻ `#1`, `#2`... để chỉnh sửa trực tiếp.
- **Tự đồng bộ**: Bấm `Bật AutoSync` ở thẻ dưới cùng để tự cài/bật task `KbdLight_AutoSync`.

> **Lưu ý về quyền Admin**: Điều khiển đèn qua `\\.\EnergyDrv` thường không cần quyền Admin, nhưng khi sửa/xóa các Task Scheduler cũ được tạo bằng quyền Quản trị viên, hãy bấm nút **Bật quyền Admin** ở góc trên phải.

### 2. Dòng lệnh (CLI — dùng cho Task Scheduler hoặc script)

```powershell
XiaoxinKbdLight.exe --set off     # Tắt đèn bàn phím
XiaoxinKbdLight.exe --set low     # Bật mức Thấp
XiaoxinKbdLight.exe --set high    # Bật mức Cao
XiaoxinKbdLight.exe --set auto    # Chế độ Tự động (nếu phần cứng hỗ trợ)
XiaoxinKbdLight.exe --sync        # Đồng bộ mức đèn theo lịch Task Scheduler hiện tại
XiaoxinKbdLight.exe --status      # Xem trạng thái driver EnergyDrv hiện tại
XiaoxinKbdLight.exe --list        # Liệt kê các lịch đèn bàn phím trong Task Scheduler
```

## Tự build từ mã nguồn

Yêu cầu: Go 1.23+ (không cần thư viện bên ngoài).

**Trên Windows (PowerShell):**
```powershell
.\build.ps1 -Arch amd64
```

**Trên Linux / macOS (cross-compile sang Windows):**
```bash
./build.sh amd64
```

File thực thi sẽ nằm trong `dist/XiaoxinKbdLight-windows-amd64.exe`.

## Tham khảo kỹ thuật

Giao thức `\\.\EnergyDrv` IOCTL (`0x83102144`) và `\\.\IBMPmDrv` được đối chiếu theo các dự án mã nguồn mở cộng đồng Lenovo (như `wpresident/glim-lenovo-keyboard-backlight`, `SaltwaterC/KeyboardBacklightForLenovo`, `SagaciousFish/lenovo-ctl` và tài liệu `gonwan.com`).
