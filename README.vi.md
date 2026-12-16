# UE Boom Control cho macOS

[English — ngôn ngữ chính](README.md) · **Tiếng Việt**

Ứng dụng SwiftUI native điều khiển loa Ultimate Ears BOOM 3 đã ghép đôi với Mac, không cần điện thoại sau khi thiết lập BLE. Dự án được phát triển trên nhánh `ue-boom-control`, không thay đổi nhánh `main` của website.

[CI](https://github.com/trisanghy/trisanghy.github.io/actions) · [Tệp DMG trên nhánh](https://github.com/trisanghy/trisanghy.github.io/tree/ue-boom-control/ue-boom-control/releases/latest) · [Mã nguồn](ue-boom-control/Sources/Main.swift) · [Giao thức chi tiết](ue-boom-control/docs/PROTOCOL.vi.md)

<!-- UE_BUILD_BEGIN -->
**Bản CI thành công mới nhất trên nhánh: 0.4.45** · [CI](https://github.com/trisanghy/trisanghy.github.io/actions/runs/49735700587) · Source `4b0ca52062e7`

*UI capture intentionally omitted in fast CI. / CI nhanh không chụp ảnh giao diện.*
<!-- UE_BUILD_END -->

[Tải DMG ARM64](https://github.com/trisanghy/trisanghy.github.io/raw/refs/heads/ue-boom-control/ue-boom-control/releases/latest/UE-Boom-Control-arm64.dmg) · [SHA-256](ue-boom-control/releases/latest/SHA256SUMS.txt) · [Thông tin bản build](ue-boom-control/releases/latest/BUILD.md)

Các link sẽ hoạt động sau khi CI thành công. Không tạo GitHub Release chung của repo.

## 0.4.42 — Tùy chọn ẩn biểu tượng Dock

Bật Ẩn biểu tượng Dock để app chạy với chính sách accessory của macOS, độc lập biểu tượng thanh menu. Có thể bật cùng Khởi động cùng hệ thống và Ẩn khi khởi động. Mở lại cửa sổ đang ẩn từ Finder hoặc Spotlight; app đã cài vẫn tìm kiếm được. Mặc định tắt, tự lưu lựa chọn; không xóa biểu tượng đã ghim thủ công trên Dock.

## 0.4.41 — Cài đặt gọn và tùy chọn biểu tượng thanh menu

Bluetooth và Chẩn đoán & quyền được gộp dưới Cài đặt nâng cao, mặc định thu gọn khi mở lại Cài đặt. Công tắc Hiện biểu tượng trên thanh menu tự lưu, không ẩn Dock và không tắt app.

## 0.4.40 — Phím cách phát/tạm dừng

Nhấn Space để phát hoặc tạm dừng nhạc khi ứng dụng có tiêu điểm. Giữ phím không đảo trạng thái liên tục; không can thiệp khi nhập văn bản, mở Cài đặt hoặc Lịch tự động.

## 0.4.39 — Build mã nguồn gọn và lưu sẵn thumbnail

Build dùng lại 20 thumbnail PNG trong suốt (256 px) lưu trong nhánh, chỉ tạo lại khi thiếu hoặc đổi revision ảnh đã duyệt. CI công bố catalog cùng DMG đã kiểm chứng. Ảnh gốc vẫn ở ngoài app. Lệnh build mới dùng shallow partial clone và sparse checkout; lần khởi tạo catalog có thể phải tải ảnh gốc một lần. Sửa kiểm thử phím âm lượng cũ.

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL --retry 3 https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/build-latest-local.sh -o "$f"; /bin/bash "$f"'
```

## 0.4.38 — Phím tắt âm lượng loa

Phím mũi tên lên/xuống chỉnh trực tiếp âm lượng loa đang kết nối theo từng nấc, thay vì âm lượng Mac; giữ phím để chỉnh liên tục. Chỉ hoạt động khi app có tiêu điểm, không can thiệp lúc nhập văn bản, mở Cài đặt hoặc Lịch tự động. Giữ nguyên phím trái/phải.

## 0.4.37 — Chọn kích thước ảnh loa

Cài đặt có năm mức 100%, 125%, 135%, 150%, 170%, tự lưu và áp dụng ngay. Mặc định giữ 100%. Ảnh giữ nguyên tỷ lệ và vùng bấm tăng/giảm âm lượng đi theo ảnh. Trên 125%, cửa sổ tăng chiều cao để tránh đè lên tên loa, pin và nút điều khiển.

## 0.4.36 — Giới thiệu và phiên bản đang chạy

Cài đặt hiển thị phiên bản và số build thực tế của ứng dụng đang chạy, kèm liên kết GitHub và trang chủ của nhà phát triển trong mục Giới thiệu.

## 0.4.35 — Lịch phát và tạm dừng riêng

Thêm hành động Phát và Tạm dừng riêng vào Lịch tự động, giữ nguyên hành động Phát / tạm dừng và các lịch cũ. Lệnh chỉ thực hiện khi loa đã chọn là đầu ra mặc định và bộ điều khiển media tương thích.

## 0.4.34 — Sửa âm lượng khi loa đã kết nối trước khi mở app

Thanh âm lượng Mac ưu tiên CoreAudio HAL với đầu ra Bluetooth, dùng Standard Additions dự phòng. Khi loa UE đã chọn trùng đầu ra mặc định, thao tác chỉnh mức âm lượng Mac đồng thời gửi mức tương ứng qua RFCOMM trực tiếp, đọc lại âm lượng firmware. Hủy lệnh chờ nếu đổi đầu ra hoặc loa. Hai mức âm lượng được đồng bộ khi chỉnh Mac trên đúng loa này; đầu ra khác vẫn điều khiển riêng. Không tự ngắt kết nối hay khởi động lại loa. Cần kiểm chứng trên loa thật.

## 0.4.33 — Tạm dừng nhạc khi tắt loa

Khi yêu cầu tắt loa đang kết nối, ứng dụng gửi lệnh Pause riêng đến phiên phát media macOS trước khi ngắt loa; không dùng Play/Pause đảo trạng thái. Nếu bộ điều khiển media không khả dụng hoặc phản hồi chậm, loa vẫn tắt sau tối đa 1,5 giây chờ. Khả năng điều khiển phụ thuộc trình phát và bộ điều khiển tương thích.

## 0.4.32 — Tùy chọn khởi động

Tác vụ nhanh có **Khởi động cùng hệ thống** (Login Items của macOS qua ServiceManagement) và **Ẩn khi khởi động**. Mặc định tắt cả hai; có biểu tượng thanh menu để mở lại cửa sổ hoặc thoát. macOS có thể yêu cầu cho phép trong Cài đặt hệ thống. Tiếng Anh và Tropical là mặc định khi chưa lưu tùy chọn; giữ ngôn ngữ, ảnh loa và lịch đã lưu. Chỉ tải DMG sau khi CI xác minh thành công.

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

## Cập nhật nhẹ và mở app — một lệnh

```bash
/bin/bash -c 'set -e; f=$(mktemp); trap "rm -f \"$f\"" EXIT; curl -fsSL --retry 3 https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/ue-boom-control/ue-boom-control/scripts/build-install.sh -o "$f"; /bin/bash "$f"'
```

Lệnh cũ nay tải DMG CI đã kiểm chứng mới nhất thay vì tải toàn bộ kho mã nguồn. Giới hạn cứng 15.000.000 byte cho DMG và dung lượng file trong app; ảnh gốc nằm ngoài app, chỉ đóng gói thumbnail. Giữ cấu hình, lịch và cơ chế khôi phục khi lỗi. Terminal in commit mã nguồn thực tế của bản cài; nếu CI đang chạy, bản DMG có thể chưa chứa commit mới nhất. Nhà phát triển vẫn có thể chạy `bash ue-boom-control/scripts/build.sh` từ bản checkout cục bộ.

## Ảnh sản phẩm và trạng thái nguồn — 0.4.30

Danh sách gồm đúng 20 mẫu PNG minh họa đã duyệt, với thumbnail trong suốt có sẵn trong app. Khi mở app, đọc ảnh gốc đang chọn trên ổ đĩa, chỉ tải nếu thiếu hoặc hỏng. Khi đổi mẫu, hủy lượt tải trước, lưu thành công ảnh gốc mới rồi xóa ảnh gốc cũ. Nếu tải thất bại, giữ file cũ và hiển thị thumbnail của mẫu đang chọn. Không tạo lại thumbnail lúc chạy app. Ảnh nhập riêng được bảo toàn. Nền bốn mẫu Love, Sunset Red, Berry Pink và Ultraviolet Purple giảm độ bão hòa 25% so với gốc.

| Phiên bản | Nguồn ảnh |
|---|---|
| night | [Product image](https://images.thdstatic.com/productImages/12cb3c03-a9e2-44e8-b69f-1170eaf50020/svn/black-logitech-portable-audio-video-984-001348-64_1000.jpg) |
| lagoon | [Product image](https://assets.mydeal.com.au/49555/ultimate-ears-boom-3-lagoon-blue-984-001554-portable-bluetooth-speaker-battery-life-15-hour-15339586_00.jpg?v=Bg9ZTFcXqLoVTRV) |
| sunset | [Product image](https://www.therange.co.uk/media/3/4/1746546977_11_5408.jpg) |
| ultraviolet | [Product image](https://www.bigw.com.au/medias/sys_master/images/images/hdd/h0d/133236405370910.jpg) |
| forest | [Product image](https://cdn11.bigcommerce.com/s-q8jsr/images/stencil/2000x2000/products/1152/7300/Boom_3_Green_1__23261.1542635906.jpg?c=2) |
| peach | [Product image](https://tm-prd-cdn.themarket.co.nz/resizer/view?b=productimages&h=1080&key=85491783f865cf66325c5dde39db9011&w=1080) |
| cloud | [Product image](https://images.kabum.com.br/produtos/fotos/magalu/473985/xlarge/CAIXA-DE-SOM-BLUETOOTH-U_1763581908.jpg) |
| storm | [Product image](https://www.bigw.com.au/medias/sys_master/images/images/hc3/hd3/135053156253726.jpg) |
| jungle-grey | [Product image](https://cdn.cs.1worldsync.com/61/a2/61a2e093-80ed-458a-a2bb-d081247805a7.jpg) |
| moon | [Product image](https://cdn.mos.cms.futurecdn.net/Fu3zozA27yiF3HTYxeT4En-1000-80.jpg) |
| dusk | [Product image](https://cdn.officestationery.co.uk/products/EXR8LO984001624-454317-500/ue-boom-3-wireless-speaker-dusk.jpg) |
| unicorn | [Product image](https://homeandliving.net.au/cdn/shop/products/ultimate-ears-boom-3-portable-bluetooth-speaker-46388032897325.jpg?v=1708748200) |
| raincloud | [Product image](https://i5.walmartimages.com/asr/63fa9903-5372-4419-bcd3-36bc60a84463.ad3dd92f441168fdcebfae65a1b76213.jpeg?odnBg=FFFFFF&odnHeight=612&odnWidth=612) |

## Sửa tương thích build — 0.4.29

Khắc phục lỗi build trên macOS 27.2 dùng Command Line Tools (Swift 6.4.2): chuyển trạng thái màu/ảnh sang ObservableObject, Published và StateObject thay cho macro State thiếu plugin. Giữ nguyên cấu hình, ảnh, màu và cơ chế thử lại âm lượng. CI macOS 15 không thay thế kiểm thử SDK mới.

## Phiên bản màu loa và xác nhận âm lượng — 0.4.28

Cài đặt có 20 mẫu BOOM 3: Night Black, Lagoon Blue, Sunset Red, Ultraviolet Purple, Forest Green, Seashell Peach, Denim, Cloud, Storm, Jungle Grey, Moon, Dusk, Unicorn, Raincloud, Jungle Bell, NY Kitty, Frozen Kingdom, Marble Marvel, Blue Dreams, Berry Fun. Hình dựng vải loa sắc nét theo độ phân giải màn hình, màu tham khảo, không phải ảnh chính hãng hoặc bản sao chính xác họa tiết myBOOM. Cho nhập ảnh thật (tối đa 25 MB) của bất kỳ bản đặt riêng nào, lưu cục bộ theo từng loa. Với ảnh riêng, nút +/- hiển thị riêng để không lệch vị trí bấm. Không đổi mức hỗ trợ giao thức của các đời UE khác.

Nếu loa đọc lại mức âm lượng khác đích, gửi lại đúng giá trị tuyệt đối tối đa 3 lần. Nếu mất ACK, đọc lại trước khi thử ghi; nếu không còn phản hồi sau khi thử đọc lại, dừng và báo chưa xác nhận. Không lặp vô hạn hoặc tăng/giảm cộng dồn ngoài ý muốn. Bấm +/- nhanh có thể gộp thành đích mới khi đang đọc nền.

Nguồn: [Logitech ra mắt BOOM 3](https://news.logitech.com/press-releases/news-details/2018/Introducing-Ultimate-Ears-BOOM-3-and-MEGABOOM-3-Packed-With-New-Features/default.aspx), [myBOOM Studio](https://news.logitech.com/press-releases/news-details/2019/Personalize-Your-Ultimate-Ears-Speaker-with-myBOOM-Studio/default.aspx), [các phiên bản RTINGS](https://www.rtings.com/speaker/reviews/ultimate-ears/boom-3), [bản độc quyền](https://www.imore.com/what-colors-does-ultimate-ears-boom-3-come). Không đóng gói ảnh sản phẩm bên thứ ba trong thay đổi này.

## Tối ưu độ ổn định 0.4.27

Đọc nền không đổi chữ nút nguồn hoặc làm nháy thanh âm lượng. Khi kéo, giữ mức đang chọn và gửi yêu cầu cuối theo thứ tự; đọc lỗi giữ mức xác nhận gần nhất và ghi rõ trong chẩn đoán. Lệnh nguồn ưu tiên hơn đọc RFCOMM nền, không cắt ngang lệnh ghi. Làm mới kết nối mỗi giây, đọc volume loa mục tiêu 3 giây, thử kết nối Classic sớm hơn. Không suy đoán tắt loa chỉ vì Mac mất kết nối. Tốc độ thực tế phụ thuộc firmware và Bluetooth.

## Giao diện 0.4.26

Khung loa lớn hơn, pin nhỏ ở góc trên trái (bấm để đọc lại), tên loa căn giữa và nút nguồn giữ nguyên. Gộp danh sách ghép đôi vào thông tin thiết bị; bấm trạng thái Classic khi chưa kết nối để kết nối thủ công. Thanh tiêu đề đồng màu nền gốc, icon đầu trang dùng icon app. Không đổi màu, chức năng Bluetooth, âm lượng hay media. Ảnh và DMG trên README là bản CI thành công gần nhất, có thể chưa bằng phiên bản mã nguồn mới nhất.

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
- **Nguồn và pin:** nút nguồn hoặc bấm thân hình loa ngoài vùng dấu +/− để bật/tắt. Phân biệt đã gửi lệnh và trạng thái kết nối. Đọc pin BLE định kỳ khoảng 10 phút hoặc yêu cầu loa đọc pin bằng giọng nói.
- **Âm lượng loa:** thanh trái dùng RFCOMM `8D/8E/8F`, thang thực nghiệm 0–31. Đọc trước, ghi, chờ ACK, đọc lại. Bấm trực tiếp dấu +/− trên hình loa để tăng/giảm một nấc mà không bật/tắt nguồn; hỗ trợ mute và khôi phục mức trước đó, hiệu ứng giới hạn. Không khẳng định mọi firmware có giới hạn giống nhau.
- **Âm lượng Mac:** thanh phải theo đầu ra hệ thống hiện tại, đồng bộ Control Center. Khi phát qua BOOM, hai thanh có thể thay đổi cùng nhau do AVRCP Absolute Volume.
- **Media:** bài trước, phát/tạm dừng, bài sau qua media-control; tên bài, ca sĩ, timeline, tua nếu trình phát hỗ trợ. Không tự mở Apple Music hoặc giả lập phím. Cập nhật thông tin khoảng 2 giây.
- **Âm báo:** gửi lệnh bật/tắt RFCOMM; sau bật 2 giây phát thử trên cùng kênh. Chưa xác minh lệnh đọc lại trạng thái âm báo.
- **Lịch tự động:** một lần, ngày tùy chọn, hằng ngày, thứ 2–6. Hẹn bật/tắt, play/pause, tăng/giảm/đặt âm lượng riêng loa hoặc Mac, mute/unmute. Giữ app mở và Mac thức; bỏ qua lượt quá 5 phút. Lịch media chỉ chạy khi loa đã chọn là đầu ra mặc định.
- **Cài đặt:** xác minh BLE, hủy tác vụ, sao chép log, kiểm tra media, chọn English hoặc Tiếng Việt; mặc định English. Một số thông báo chẩn đoán cũ vẫn có thể xuất hiện tiếng Việt hoặc theo ngôn ngữ hệ thống.

Chưa có lệnh giành quyền phát, chỉnh EQ và cập nhật firmware đã xác minh. Không cần quyền Trợ năng cho media-control; cần quyền Bluetooth. Không chia sẻ log gốc chứa MAC hoặc thông tin cá nhân.

## Ảnh chụp giao diện

Ảnh chụp do CI render từ app thật, với dữ liệu minh họa được ghi nhãn (không phải loa thật). Xem [mã nguồn tạo ảnh](ue-boom-control/scripts/capture.sh) và [commit ảnh](ue-boom-control/screenshots/BUILD.md).

**Hình loa có thể tương tác trực tiếp:** Bấm vào thân hình loa (ngoài vùng dấu +/−) để bật hoặc tắt loa, tương tự nút nguồn. Bấm trực tiếp dấu **+** trên hình để tăng âm lượng một nấc phần cứng, hoặc dấu **−** để giảm một nấc. Hai vùng này điều khiển âm lượng loa qua RFCOMM, chờ ACK và đọc lại mức thực tế, không kích hoạt bật/tắt nguồn. Không cần kéo thanh âm lượng.

<!-- UE_GALLERY_BEGIN -->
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
| Bộ sưu tập màu loa | ![Bộ sưu tập màu loa](ue-boom-control/screenshots/appearance-vi.png) |
<!-- UE_GALLERY_END -->

## Build và phát hành

```bash
git clone --branch ue-boom-control --single-branch https://github.com/trisanghy/trisanghy.github.io.git ue-boom-source && cd ue-boom-source/ue-boom-control && bash scripts/build.sh
```

Cần Apple Command Line Tools hoặc Xcode để tự build. CI chạy bộ kiểm thử Swift độc lập, typecheck, build, ký ad-hoc, kiểm tra DMG, tạo ảnh cả hai ngôn ngữ; commit DMG đã kiểm tra và SHA-256 độc lập với lỗi chụp ảnh, chỉ đưa đủ bộ ảnh lên khi chụp thành công; cập nhật thông tin build và README song ngữ lên đúng nhánh. Không tạo GitHub Release hoặc tag, không sửa main, không force-push.

## Toàn bộ giao thức Bluetooth dịch ngược và cách triển khai

**Nghiên cứu BOOM 3 bởi [trisanghy](https://github.com/trisanghy).** Công bố bảng mã đầy đủ trực tiếp trên README. [Tài liệu độc lập EN](ue-boom-control/docs/PROTOCOL.en.md) · [VI](ue-boom-control/docs/PROTOCOL.vi.md).

### Bảng đối chiếu từng nút với giao thức và mã lệnh

| Nút / điều khiển | Cơ chế | Lệnh / hành động |
|---|---|---|
| Nguồn / hình loa / bật cưỡng bức | BLE đã xác minh, theo dõi kết nối Classic | UUID nguồn; MAC host đã ghép đôi + `01` |
| Tắt loa | BLE ưu tiên, Classic dự phòng nếu đã kết nối | MAC host + `02`; dự phòng `02 01 B6` |
| Phần trăm pin / cập nhật | BLE Battery Service | Đọc `2A19`, 1 byte; khác lệnh đọc pin bằng giọng |
| Loa đọc mức pin | RFCOMM | `02 01 6B` |
| Dấu + / − trên hình loa | RFCOMM đọc–ghi–đọc lại | `8E → 8F → 8D → ACK → 8E/8F`; tăng/giảm một nấc, giới hạn 0–31 |
| Thanh âm lượng trái | RFCOMM trực tiếp | Đổi % thành nấc; gửi `8D` và đọc lại |
| Mute / unmute bên trái | RFCOMM | Đặt nấc 0 / khôi phục nấc khác 0 đã xác nhận của loa đó |
| Thanh âm lượng phải | Standard Additions + CoreAudio | `set volume output volume N`; theo đầu ra mặc định, không tự đổi đầu ra |
| Mute / unmute bên phải | Standard Additions / CoreAudio | `set volume with output muted` / `set volume without output muted`; kiểm tra lại |
| Bài trước / Play-Pause / bài sau | media-control điều khiển trình phát Mac | `previous-track`, `toggle-play-pause`, `next-track`; không phải opcode của loa |
| Tên bài, ca sĩ, timeline, trạng thái | JSON media-control | `get --micros --no-artwork`; ngoại suy chỉ lúc đang phát |
| Kéo timeline | media-control | `seek SECONDS`; xác minh bài, thời lượng và điều kiện tua |
| Bật âm báo | RFCOMM cùng phiên | `03 01 65 01`, đợi 2 giây, `04 01 6C 60 C0`; chỉ xác nhận đã gửi |
| Tắt âm báo | RFCOMM | `03 01 65 00`; chưa có đọc lại trạng thái |
| Chọn loa / Kết nối / Tự kết nối | IOBluetooth, CoreAudio đối chiếu định danh | Kết nối Classic; dò SDP và mở RFCOMM khi có lệnh |
| Lấy MAC từ Mac / nhập MAC | Xác định controller Bluetooth host | MAC là tham số lệnh nguồn BLE, không phải lệnh độc lập |
| Chọn BLE / hiện mọi BLE / xác minh / bỏ liên kết | CoreBluetooth scan, xác minh đặc tính, lưu ánh xạ Classic–BLE | Gợi ý UUID `61FE`, `FE9F`, `180F`; xác minh đặc tính nguồn ghi được; bỏ liên kết là xóa ánh xạ cục bộ |
| Lịch nguồn / âm lượng loa / mute | Bộ hẹn giờ cục bộ gọi BLE/RFCOMM tương ứng | Không có opcode hẹn giờ riêng; app phải mở |
| Lịch âm lượng Mac / mute / play-pause | Bộ hẹn giờ cục bộ gọi CoreAudio hoặc helper | Media chỉ chạy khi loa đã chọn là đầu ra hiện tại |
| Thêm/sửa/xóa/bật lịch, lặp ngày, hẹn nhanh | Lưu cấu hình cục bộ | Không phát gói Bluetooth cho đến giờ chạy |
| Cài đặt, ngôn ngữ, sao chép log, hủy, kiểm tra helper, mở Bluetooth macOS | UI/API macOS | Không phải lệnh gửi trực tiếp đến loa |

### Cấu trúc frame và phân lớp giao thức

Byte đầu đếm số byte tiếp theo, không tính chính nó. Với request thông thường, byte 1 là nhóm lệnh, byte 2 là opcode, sau đó là tham số. Đây là cấu trúc quan sát được, chưa phải đặc tả đầy đủ của Logitech. ACK 6 byte có dạng `05 00 00 GG OO SS`: nhóm `GG`, opcode `OO`, trạng thái `SS`; phản hồi thành công đã kiểm chứng của volume là `05 00 00 01 8D 00`. Trạng thái 0 không tự chứng minh thiết bị đã thực thi. Readback có opcode riêng, ví dụ `8F` cho `8E`. `LL` là độ dài thay đổi, dữ liệu trong dấu ngoặc nhọn chỉ là ký hiệu giữ chỗ.

Classic SDP SPP UUID `1101` (đầy đủ `00001101-0000-1000-8000-00805F9B34FB`), kênh RFCOMM 1 trên loa thử. BLE là đường riêng, Battery Service `180F` / characteristic `2A19` và UUID nguồn riêng bên dưới. UUID quảng bá chỉ là gợi ý nhận diện. A2DP truyền âm thanh; AVRCP Absolute Volume đồng bộ âm lượng đầu ra Mac với loa; app không phát lệnh AVRCP thô. Media-control điều khiển trình phát trên Mac chứ không phải giao thức riêng của UE.

### Ví dụ mã và quy trình xác nhận

| Nấc âm lượng (thang UI 0–31) | TX |
|---|---|
| 0 (mục tiêu mute, cần xác minh giới hạn firmware) | `03 01 8D 00` |
| 7 | `03 01 8D 07` |
| 8 | `03 01 8D 08` |
| 16 (~52%) | `03 01 8D 10` |
| 25 | `03 01 8D 19` |
| 31 (mức cao nhất quan sát được) | `03 01 8D 1F` |

```text
TX 02 01 8E       # đọc trước
RX 03 01 8F 11    # nấc hiện tại 17
TX 03 01 8D 10    # đặt nấc 16
RX 05 00 00 01 8D 00
# chờ khoảng 500 ms
TX 02 01 8E
RX 03 01 8F 10    # khớp đích mới xác nhận
```

Ví dụ bật nguồn với MAC host giả: `AA BB CC DD EE FF 01`; tắt: `AA BB CC DD EE FF 02`. Không dùng MAC của loa. Ưu tiên GATT write with response, xác minh đặc tính trước khi ghi; không suy ra nguồn vật lý từ ACK. Dùng bộ đệm frame đầy đủ để tránh dữ liệu RFCOMM bị chia/gộp. Timeout riêng từng bước 4 giây; nếu mất kết nối hoặc phản hồi không khớp, không báo thành công và không gửi lại mù. Chỉ đóng kênh RFCOMM lệnh, không ngắt A2DP. Dùng khóa chung tránh tranh chấp với pin/nguồn/âm báo; giữ delegate thêm một thời gian ngắn, bỏ kết quả nếu đổi loa. Chu kỳ đọc pin ~10 phút, volume loa ~5–6 giây (backoff khoảng 12 giây khi lỗi), volume Mac ~1 giây, media ~2 giây. Không ghi đè khi đang kéo slider.

Các lệnh đã thử trên Mac:
```sh
osascript -e 'output volume of (get volume settings)'
osascript -e 'set volume output volume 50'
osascript -e 'output muted of (get volume settings)'
media-control toggle-play-pause
media-control next-track
media-control previous-track
media-control get --micros --no-artwork
media-control seek 60
```

Chỉ cặp đọc/ghi âm lượng RFCOMM được xác nhận trực tiếp bằng thử nghiệm mới trên BOOM 3; các lệnh nguồn/pin/âm báo có mức bằng chứng ghi trong bảng, không khẳng định kiểm thử toàn bộ. Không phát lại opcode chưa hiểu. Chưa có mã xác minh cho giành quyền phát, EQ và firmware update.


### Phạm vi bằng chứng

Bắt 8.984 bản ghi Android HCI snoop của app chính hãng; quan sát 78 phản hồi `05 00 00 01 8D 00`. Sau đó thử đọc/đặt âm lượng bằng Swift IOBluetooth trên Mac với một BOOM 3 thật và xác nhận điều khiển được. Không suy rộng cho mọi loa hoặc firmware. ACK ghi thành công không nhất thiết chứng minh phần cứng đã thực thi.

### Bluetooth Classic SPP / RFCOMM

Payload HEX dưới đây không bao gồm header RFCOMM/L2CAP/HCI. Dò dịch vụ SPP UUID 0x1101 qua SDP; kênh 1 hoạt động trên mẫu thử nhưng không nên hard-code.

| Chức năng | TX | RX / bằng chứng |
|---|---|---|
| Đặt âm lượng | `03 01 8D VV` | `05 00 00 01 8D 00` — thử loa thật |
| Đọc âm lượng | `02 01 8E` | `03 01 8F VV` — thử loa thật |
| Bật âm báo | `03 01 65 01` | `05 00 00 01 65 00` — HCI, đã tích hợp |
| Tắt âm báo | `03 01 65 00` | `05 00 00 01 65 00` — HCI, đã tích hợp |
| Thử âm báo | `04 01 6C 60 C0` | `05 00 00 01 6C 00` — HCI, đã tích hợp |
| Loa đọc pin | `02 01 6B` | `05 00 00 01 6B 00` — HCI, đã tích hợp |
| Tắt nguồn Classic | `02 01 B6` | ACK `05 00 00 01 B6 00` quan sát được; có thể ngắt kết nối |
| Đọc tên loa | `02 01 6D` | `LL 01 6E <tên>` — quan sát, chưa có nút riêng |
| Truy vấn liên quan phiên bản | `02 00 03` | `05 00 04 01 04 26` trên mẫu thử; chưa giải nghĩa từng byte |
| Trạng thái định kỳ | `02 01 75` | `0E 01 76 <12 byte>`; chưa giải nghĩa các trường |

`VV` là nấc âm lượng. Quan sát `02`–`1F`; app dùng thang thực nghiệm 0–31 (32 mức). Quy đổi `round(100 * VV / 31)` và `round(31 * clamp(percent, 0, 100)/100)`. Đọc trước khi tăng/giảm, giới hạn 0–31; lưu mức khác 0 để khôi phục mute. Ví dụ `03 01 8D 10` tương ứng nấc 16 (~52%); `02 01 8E` → `03 01 8F 11` là nấc 17. Lệnh cũ `04 01 BB 01 01` trả `05 00 00 01 BB 08` và không tăng trên BOOM 3; ý nghĩa mã `08` chưa rõ.

### BLE GATT

| Chức năng | UUID | Dữ liệu |
|---|---|---|
| Bật nguồn | `C6D6DC0D-07F5-47EF-9B59-630622B01FD3` | 6 byte MAC Bluetooth host từng ghép đôi, nối `01` |
| Tắt nguồn | UUID như trên | 6 byte MAC host, nối `02` |
| Đọc pin | `2A19` | Byte phần trăm 0–100 |

Dùng cơ chế đã tích hợp trước đây, không phải tất cả được xác minh lại bởi HCI của lần thử âm lượng. Xác minh GATT của thiết bị đúng trước khi lưu liên kết. Bluetooth Standby có thể cần thiết cho bật từ xa. Không suy ra trạng thái nguồn vật lý chỉ từ mất kết nối.

### Cách app xử lý kết nối

- Dùng Classic baseband trước SDP; tái sử dụng bản ghi dịch vụ đã lưu. Timeout Classic 20 giây, SDP 15 giây, mở RFCOMM 15 giây. Không ghi nếu chưa mở kênh.
- Dùng khóa tác vụ chung cho lệnh volume/âm báo/nguồn, nhận dữ liệu qua delegate, ghép frame theo byte độ dài, lọc đúng opcode, giới hạn bộ đệm, đóng phiên khi kết thúc. Không tự gửi lại lệnh thay đổi khi không biết kết quả.
- Âm lượng: `02 01 8E` → kiểm tra `03 01 8F VV` → gửi `03 01 8D target` → chờ ACK `8D 00` → đợi khoảng 500 ms → đọc lại `8E`. Chỉ xác nhận nếu readback khớp; mỗi bước chờ khoảng 4 giây. Đọc mức định kỳ khoảng 5–6 giây khi sẵn sàng; không ghi đè thao tác đang kéo slider.
- Bật âm báo: gửi `65 01`, đợi hai giây, gửi `6C 60 C0` trên cùng kênh. Không có lệnh đọc lại trạng thái âm báo đã xác minh.
- Mac system volume: `osascript -e 'output volume of (get volume settings)'` và `osascript -e 'set volume output volume 50'`; kiểm tra định danh đầu ra CoreAudio trước/sau, đọc lại và đồng bộ khoảng 1 giây. AVRCP có thể đồng bộ volume loa với đầu ra Mac, không gửi thêm lệnh chỉ vì thanh kia đổi.
- Media-control 0.9.1: `toggle-play-pause`, `next-track`, `previous-track`, `get --micros --no-artwork`, `seek 60`. Các nút media đã thử hoạt động; dữ liệu và seek phụ thuộc trình phát. Timeline dùng thời gian báo cáo, chỉ ngoại suy lúc đang phát, xác minh bài trước khi seek.

### Các opcode quan sát được nhưng chưa giải nghĩa

| TX | RX hoặc tiền tố |
|---|---|
| `02 00 06` | `0A 00 07 <data>` |
| `02 01 BE` | `04 01 BF 01 13` |
| `02 04 14` | `04 04 15 00 00` |
| `02 01 7C` | `0F 01 7D <data>` |
| `02 01 85` | `05 01 86 02 00 00` |
| `02 01 77` | `03 01 78 04` (có biến thể) |
| `02 01 60` | `03 01 61 00` |
| `02 01 93` | `03 01 94 00` |
| `02 04 44` | `03 04 45 00` |
| `02 01 88` | `08 01 89 <data>` |
| `02 01 9B` | `03 01 9C FF` |
| `02 01 63` | `03 01 64 00` |
| `03 01 7E XX` | `LL 01 7F <data>` |
| `02 01 B7` | `03 01 B8 00/01` |
| `02 01 96` | `04 01 97 00 0F` |
| `02 04 2A` | `03 04 2B 01` |

Các mã ghi ACK 0 khác: `01:62`, `01:79`, `01:8A`, `01:95`, `01:B9`, `04:26`. Không phát lại tùy tiện: chưa hiểu ý nghĩa. EQ, đọc trạng thái âm báo, giành quyền phát chưa giải mã. Không công bố MAC thật/serial/HCI thô.


## Ghi nhận

Nghiên cứu và triển khai bởi [trisanghy](https://github.com/trisanghy), tham khảo [countableSet/ue-boom-re](https://github.com/countableSet/ue-boom-re), [skilo-sh/Reversing-UE-Boom](https://github.com/skilo-sh/Reversing-UE-Boom) và [ungive/media-control](https://github.com/ungive/media-control) (BSD-3-Clause). Đây là tiện ích độc lập, không liên kết với Logitech hoặc Ultimate Ears. Chưa tự đặt giấy phép mới cho mã nguồn tác giả.
