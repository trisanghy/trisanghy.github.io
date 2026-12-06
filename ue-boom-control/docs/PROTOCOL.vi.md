# Giao thức UE BOOM 3 và kinh nghiệm triển khai

[English — tài liệu đầy đủ](PROTOCOL.en.md) · [Trang chủ dự án](../../README.md)

## Phạm vi bằng chứng

Bắt 8.984 bản ghi Android HCI snoop của app chính hãng; quan sát 78 phản hồi `05 00 00 01 8D 00`. Sau đó thử đọc/đặt âm lượng bằng Swift IOBluetooth trên Mac với một BOOM 3 thật và xác nhận điều khiển được. Không suy rộng cho mọi loa hoặc firmware. ACK ghi thành công không nhất thiết chứng minh phần cứng đã thực thi.

## Bluetooth Classic SPP / RFCOMM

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

## BLE GATT

| Chức năng | UUID | Dữ liệu |
|---|---|---|
| Bật nguồn | `C6D6DC0D-07F5-47EF-9B59-630622B01FD3` | 6 byte MAC Bluetooth host từng ghép đôi, nối `01` |
| Tắt nguồn | UUID như trên | 6 byte MAC host, nối `02` |
| Đọc pin | `2A19` | Byte phần trăm 0–100 |

Dùng cơ chế đã tích hợp trước đây, không phải tất cả được xác minh lại bởi HCI của lần thử âm lượng. Xác minh GATT của thiết bị đúng trước khi lưu liên kết. Bluetooth Standby có thể cần thiết cho bật từ xa. Không suy ra trạng thái nguồn vật lý chỉ từ mất kết nối.

## Cách app xử lý kết nối

- Dùng Classic baseband trước SDP; tái sử dụng bản ghi dịch vụ đã lưu. Timeout Classic 20 giây, SDP 15 giây, mở RFCOMM 15 giây. Không ghi nếu chưa mở kênh.
- Dùng khóa tác vụ chung cho lệnh volume/âm báo/nguồn, nhận dữ liệu qua delegate, ghép frame theo byte độ dài, lọc đúng opcode, giới hạn bộ đệm, đóng phiên khi kết thúc. Không tự gửi lại lệnh thay đổi khi không biết kết quả.
- Âm lượng: `02 01 8E` → kiểm tra `03 01 8F VV` → gửi `03 01 8D target` → chờ ACK `8D 00` → đợi khoảng 500 ms → đọc lại `8E`. Chỉ xác nhận nếu readback khớp; mỗi bước chờ khoảng 4 giây. Đọc mức định kỳ khoảng 5–6 giây khi sẵn sàng; không ghi đè thao tác đang kéo slider.
- Bật âm báo: gửi `65 01`, đợi hai giây, gửi `6C 60 C0` trên cùng kênh. Không có lệnh đọc lại trạng thái âm báo đã xác minh.
- Mac system volume: `osascript -e 'output volume of (get volume settings)'` và `osascript -e 'set volume output volume 50'`; kiểm tra định danh đầu ra CoreAudio trước/sau, đọc lại và đồng bộ khoảng 1 giây. AVRCP có thể đồng bộ volume loa với đầu ra Mac, không gửi thêm lệnh chỉ vì thanh kia đổi.
- Media-control 0.9.1: `toggle-play-pause`, `next-track`, `previous-track`, `get --micros --no-artwork`, `seek 60`. Các nút media đã thử hoạt động; dữ liệu và seek phụ thuộc trình phát. Timeline dùng thời gian báo cáo, chỉ ngoại suy lúc đang phát, xác minh bài trước khi seek.

## Các opcode quan sát được nhưng chưa giải nghĩa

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

Các mã ghi ACK 0 khác: `01:62`, `01:79`, `01:8A`, `01:95`, `01:B9`, `04:26`. Không phát lại tùy tiện: chưa hiểu ý nghĩa. EQ, đọc trạng thái âm báo, giành quyền phát chưa giải mã. Không công bố MAC thật/serial/HCI thô. Đóng góp: [trisanghy](https://github.com/trisanghy).
