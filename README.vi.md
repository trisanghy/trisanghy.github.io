# UE Boom Control cho macOS

[English — ngôn ngữ chính](README.md) · **Tiếng Việt**

Ứng dụng SwiftUI native điều khiển loa Ultimate Ears BOOM 3 đã ghép đôi với Mac, không cần điện thoại sau khi thiết lập BLE. Dự án được phát triển trên nhánh `ue-boom-control`, không thay đổi nhánh `main` của website.

[CI](https://github.com/trisanghy/trisanghy.github.io/actions) · [Tệp DMG trên nhánh](https://github.com/trisanghy/trisanghy.github.io/tree/ue-boom-control/ue-boom-control/releases/latest) · [Mã nguồn](ue-boom-control/Sources/Main.swift) · [Giao thức chi tiết](ue-boom-control/docs/PROTOCOL.vi.md)

<!-- UE_BUILD_BEGIN -->
**Đang chờ bản CI đầu tiên thành công.**
<!-- UE_BUILD_END -->

[Tải DMG ARM64](https://github.com/trisanghy/trisanghy.github.io/raw/refs/heads/ue-boom-control/ue-boom-control/releases/latest/UE-Boom-Control-arm64.dmg) · [SHA-256](ue-boom-control/releases/latest/SHA256SUMS.txt) · [Thông tin bản build](ue-boom-control/releases/latest/BUILD.md)

Các link sẽ hoạt động sau khi CI thành công. Không tạo GitHub Release chung của repo.

## Cài nhanh một lệnh

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL --retry 3 https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/install.sh -o "$f"; /bin/bash "$f"'
```

Tải đúng DMG ARM64 của bản CI mới nhất của dự án, kiểm tra SHA-256, xác minh ảnh đĩa/chữ ký, cài vào `~/Applications`, mở app và dọn bản sao lưu sau kiểm tra tiến trình. Không cần sudo, Homebrew hoặc Xcode để cài. Cấu hình và lịch được giữ. Nếu chưa có release CI, script dừng mà không thay thế app cũ.

## Fix lỗi mở app từ DMG — một lệnh

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/fix-dmg.sh -o "$f"; /bin/bash "$f"'
```

Chỉ dùng cho app lấy từ repo của bạn. Lệnh kiểm tra định danh/chữ ký rồi xóa thuộc tính quarantine của đúng ứng dụng, không tắt Gatekeeper toàn hệ thống. App ký ad-hoc, chưa notarize; chữ ký ad-hoc không chứng minh danh tính nhà phát hành.

## Tương thích

| Thành phần | Phạm vi |
|---|---|
| DMG CI | Mac Apple Silicon, mục tiêu macOS 13 trở lên |
| Media đầy đủ | Apple Silicon macOS 15+, helper media-control 0.9.1 cho 15 và 26+ |
| macOS 13–14 | Mục tiêu hỗ trợ Bluetooth/âm lượng, không bật helper media; chưa thử phần cứng |
| Intel | Có thể nghiên cứu build mã nguồn, chưa có DMG CI Intel |
| Loa | Đã thử trên một BOOM 3; chưa đảm bảo các đời loa/firmware khác |

Bản trước 0.4.24 đã được xác nhận điều khiển âm lượng trực tiếp và media trên Mac/loa thật. Phần đa ngôn ngữ và đóng gói 0.4.25 mới là preview; CI không kiểm thử loa vật lý.

## Chức năng

- **Kết nối:** ghép đôi loa trong Bluetooth macOS, chọn loa trong app, xác minh BLE ở bánh răng. Lấy hoặc nhập MAC Bluetooth của Mac đã ghép đôi; có thể cần Bluetooth Standby để bật loa từ xa.
- **Nguồn và pin:** nút nguồn hoặc bấm hình loa. Phân biệt đã gửi lệnh và trạng thái kết nối. Đọc pin BLE định kỳ khoảng 10 phút hoặc yêu cầu loa đọc pin bằng giọng nói.
- **Âm lượng loa:** thanh trái dùng RFCOMM `8D/8E/8F`, thang thực nghiệm 0–31. Đọc trước, ghi, chờ ACK, đọc lại. Dấu +/− tăng/giảm một nấc, mute và khôi phục mức trước đó, hiệu ứng giới hạn. Không khẳng định mọi firmware có giới hạn giống nhau.
- **Âm lượng Mac:** thanh phải theo đầu ra hệ thống hiện tại, đồng bộ Control Center. Khi phát qua BOOM, hai thanh có thể thay đổi cùng nhau do AVRCP Absolute Volume.
- **Media:** bài trước, phát/tạm dừng, bài sau qua media-control; tên bài, ca sĩ, timeline, tua nếu trình phát hỗ trợ. Không tự mở Apple Music hoặc giả lập phím. Cập nhật thông tin khoảng 2 giây.
- **Âm báo:** gửi lệnh bật/tắt RFCOMM; sau bật 2 giây phát thử trên cùng kênh. Chưa xác minh lệnh đọc lại trạng thái âm báo.
- **Lịch tự động:** một lần, ngày tùy chọn, hằng ngày, thứ 2–6. Hẹn bật/tắt, play/pause, tăng/giảm/đặt âm lượng riêng loa hoặc Mac, mute/unmute. Giữ app mở và Mac thức; bỏ qua lượt quá 5 phút. Lịch media chỉ chạy khi loa đã chọn là đầu ra mặc định.
- **Cài đặt:** xác minh BLE, hủy tác vụ, sao chép log, kiểm tra media, chọn English hoặc Tiếng Việt; mặc định English. Một số thông báo chẩn đoán cũ vẫn có thể xuất hiện tiếng Việt hoặc theo ngôn ngữ hệ thống.

Chưa có lệnh giành quyền phát, chỉnh EQ và cập nhật firmware đã xác minh. Không cần quyền Trợ năng cho media-control; cần quyền Bluetooth. Không chia sẻ log gốc chứa MAC hoặc thông tin cá nhân.

## Ảnh chụp giao diện

Ảnh chụp do CI render từ app thật, với dữ liệu minh họa được ghi nhãn (không phải loa thật). Xem [mã nguồn tạo ảnh](ue-boom-control/scripts/capture.sh) và [commit ảnh](ue-boom-control/screenshots/BUILD.md).

| Chức năng | Giao diện tiếng Việt |
|---|---|
| Toàn cảnh | ![Toàn cảnh](ue-boom-control/screenshots/main-vi.png) |
| Loa và nguồn | ![Loa và nguồn](ue-boom-control/screenshots/speaker-vi.png) |
| Thông tin | ![Thông tin](ue-boom-control/screenshots/device-vi.png) |
| Ghép đôi | ![Ghép đôi](ue-boom-control/screenshots/paired-vi.png) |
| Tác vụ nhanh | ![Tác vụ nhanh](ue-boom-control/screenshots/actions-vi.png) |
| Media và âm lượng | ![Media và âm lượng](ue-boom-control/screenshots/media-vi.png) |
| Lịch tự động | ![Lịch tự động](ue-boom-control/screenshots/schedule-vi.png) |
| Cài đặt | ![Cài đặt](ue-boom-control/screenshots/settings-vi.png) |

## Build và phát hành

```bash
git clone --branch ue-boom-control --single-branch https://github.com/trisanghy/trisanghy.github.io.git ue-boom-source && cd ue-boom-source/ue-boom-control && bash scripts/build.sh
```

Cần Apple Command Line Tools hoặc Xcode để tự build. CI chạy bộ kiểm thử Swift độc lập, typecheck, build, ký ad-hoc, kiểm tra DMG, tạo ảnh cả hai ngôn ngữ, commit DMG, SHA-256, ảnh, thông tin build và README song ngữ lên đúng nhánh. Không tạo GitHub Release hoặc tag, không sửa main, không force-push.

## Giao thức kỹ thuật và ghi nhận

Đọc [tài liệu đầy đủ tiếng Anh](ue-boom-control/docs/PROTOCOL.en.md) và [bản tiếng Việt](ue-boom-control/docs/PROTOCOL.vi.md). Nghiên cứu và triển khai bởi [trisanghy](https://github.com/trisanghy), tham khảo countableSet/ue-boom-re và skilo-sh/Reversing-UE-Boom; media-control của ungive sử dụng BSD-3-Clause. Đây là tiện ích độc lập, không liên kết với Logitech hoặc Ultimate Ears. Chưa tự đặt giấy phép mới cho phần mã nguồn của tác giả.
