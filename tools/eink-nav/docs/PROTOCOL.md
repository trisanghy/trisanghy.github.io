# Đặc tả Giao thức BLE `EPD-nRF5` & Codec Hình ảnh E-Ink

Tài liệu này mô tả chính xác ở mức byte giao thức Bluetooth Low Energy của firmware **`EPD-nRF5`** (`tsl0922/EPD-nRF5`, `ptrinh/nRF5-ePaper`, tên quảng bá `NRF_EPD_XXXX` như thẻ `NRF_EPD_AAF3`) để triển khai đồng nhất trên WebBLE, Flutter (Android/iOS) và kiểm thử tự động.

---

## 1. Cấu trúc GATT Service & Characteristics

- **Base 128-bit UUID**: `6275XXXX-d828-918d-fb46-b6c11c675aec`
  *(trong C little-endian: `{0xEC, 0x5A, 0x67, 0x1C, 0xC1, 0xB6, 0x46, 0xFB, 0x8D, 0x91, 0x28, 0xD8, 0x22, 0x36, 0x75, 0x62}`)*

| Thành phần | Short UUID | Full 128-bit UUID | Thuộc tính | Chức năng |
|---|---|---|---|---|
| **EPD Service** | `0x0001` | `62750001-d828-918d-fb46-b6c11c675aec` | Primary Service | Service điều khiển chính của thẻ |
| **EPD Control/Data Char** | `0x0002` | `62750002-d828-918d-fb46-b6c11c675aec` | Write, Write Without Response, Notify | Gửi lệnh, truyền dữ liệu ảnh & nhận phản hồi trạng thái (`mtu=...`, `t=...`) |
| **App Version Char** | `0x0003` | `62750003-d828-918d-fb46-b6c11c675aec` | Read | Đọc phiên bản firmware (1 byte, VD: `0x1a` = v1.6+) |

### Chuỗi bắt tay khi kết nối (Handshake)

1. Kết nối GATT → khám phá Service `62750001-...` → lấy Characteristic `62750002-...`.
2. Bật Notification (`startNotifications()` / `setNotifyValue(true)`) trên `62750002-...`.
3. Gửi lệnh `INIT` (`[0x01]` hoặc `[0x01, model_id]`).
4. Thẻ trả về các gói Notify dạng UTF-8 ASCII:
   - `mtu=<N> rle=1` → cho biết kích thước payload ATT tối đa (`max_data_len`, thường là `20` trên nRF51/S110 hoặc `244` trên nRF52/S112) và xác nhận firmware hỗ trợ **nén RLE v1.6**.
   - `t=<unix_timestamp>` → thời gian RTC hiện tại trên thẻ.

---

## 2. Bảng Mã Lệnh (`EpdCmd`)

Mỗi gói ghi xuống Characteristic `0x0002` có định dạng: `[CMD_BYTE, ...PAYLOAD]`.

| Opcode | Tên lệnh | Payload | Mô tả |
|---|---|---|---|
| `0x00` | `SET_PINS` | 7–8 bytes chân GPIO | Cấu hình chân SPI (MOSI, SCLK, CS, DC, RST, BUSY, BS, EN) |
| `0x01` | `INIT` | `[]` hoặc `[model_id]` | Khởi tạo driver EPD & trả về `mtu=... rle=1`, `t=...` |
| `0x02` | `CLEAR` | `[]` hoặc `[refresh_bool]` | Xóa trắng màn hình (chuyển sang `MODE_PICTURE`) |
| `0x03` | `SEND_COMMAND` | `[spi_cmd]` | Gửi trực tiếp 1 byte lệnh SPI xuống IC màn hình (SSD16xx/UC81xx) |
| `0x04` | `SEND_DATA` | `[d0, d1, ...]` | Gửi trực tiếp mảng byte dữ liệu SPI xuống IC màn hình |
| `0x05` | `REFRESH` | `[]` | Kích hoạt làm mới màn hình (Full Refresh chuẩn của driver) |
| `0x06` | `SLEEP` | `[]` | Đưa IC màn hình vào Deep Sleep |
| `0x20` | `SET_TIME` | `[ts_be32 (4B), tz_i8, mode]` | Đồng bộ giờ + chuyển chế độ (`0`: Picture, `1`: Calendar, `2`: Clock) |
| `0x21` | `SET_WEEK_START` | `[day]` | Ngày đầu tuần (`0` = CN, `1` = Thứ 2) |
| `0x30` | `WRITE_IMAGE` | `[flags, ...chunk]` | Truyền dữ liệu ảnh (hỗ trợ nhiều plane & nén RLE v1.6) |
| `0x90` | `SET_CONFIG` | struct config | Ghi cấu hình đầy đủ vào flash |
| `0x91` | `SYS_RESET` | `[]` | Khởi động lại MCU nRF52 |
| `0x92` | `SYS_SLEEP` | `[]` | Đưa MCU vào System OFF sleep |

---

## 3. Giao thức Truyền Ảnh `WRITE_IMAGE (0x30)` & Nén RLE v1.6

### 3.1. Byte cờ `flags`

- **Firmware hỗ trợ RLE (`rle=1`)**:
  ```text
  flags = planeBit | beginBit | rleBit
    - planeBit: 0x00 = BW (hoặc dữ liệu packed 4/6 màu), 0x01 = Color plane (Red/Yellow của BWR)
    - beginBit: 0x02 = gói đầu tiên của plane (reset con trỏ RAM), 0x00 = các gói tiếp theo
    - rleBit  : 0x04 = payload nén RLE, 0x00 = dữ liệu thô (chỉ dùng RLE khi kích thước nén < raw)
  ```
- **Firmware cũ (`rle=0`)**:
  ```text
  flags = (step === 'bw' ? 0x0F : 0x00) | (chunkIndex === 0 ? 0x00 : 0xF0)
  ```

### 3.2. Thuật toán nén RLE v1.6 (PackBits-style)

Dữ liệu đầu vào được mã hóa thành chuỗi các mã lệnh nối tiếp nhau:
- **Repeat Run** (lặp cùng 1 byte `N` lần, `3 ≤ N ≤ 130`):
  - 2 byte: `[0x80 | (N - 3), byteValue]`
- **Literal Run** (chuỗi `L` byte không lặp, `1 ≤ L ≤ maxLiteralSize ≤ 128`):
  - `1 + L` byte: `[L - 1, b_0, b_1, ..., b_{L-1}]`

**Quy tắc cắt gói theo MTU (Chunk Alignment)**:
- Kích thước tối đa 1 chunk = `maxChunkSize = mtu - 2` (trừ 1 byte `0x30` và 1 byte `flags`).
- **KHÔNG BAO GIỜ cắt đôi một RLE code qua 2 gói BLE!** Do đó `maxLiteralSize = min(maxChunkSize - 1, 128)` và cắt gói đúng tại ranh giới giữa các mã lệnh RLE để mỗi gói đều giải nén độc lập trong RAM giới hạn của nRF52.

### 3.3. Tối ưu tốc độ truyền (Interleaved Write Without Response)

Để đạt tốc độ < 300 ms mà không tràn bộ đệm SoftDevice trên nRF52:
- Gửi `K` gói (mặc định `K = 4..8`) bằng **`Write Without Response`**.
- Gói thứ `K + 1` gửi bằng **`Write With Response`** làm điểm đồng bộ luồng (flow control barrier).

---

## 4. Định dạng Đóng gói Pixel theo Hệ Màu

### 4.1. Không màu (`BW` — 1 bpp)
- Kích thước: `ceil(width / 8) × height` bytes.
- Thứ tự bit trong mỗi byte: **MSB-first** (`bitIndex = 7 - (x % 8)`).
- Quy ước mức màu: **`1` = Trắng**, **`0` = Đen**.

### 4.2. Ba màu (`BWR` / `BWY` — 2 planes × 1 bpp)
- Gồm 2 mặt phẳng gửi tuần tự:
  1. **Plane `bw` (`flags` planeBit `0x00`)**: `1` = Trắng (hoặc Đỏ/Vàng), `0` = Đen.
  2. **Plane `red` (`flags` planeBit `0x01`)**: `0` = Đỏ/Vàng (active low theo chuẩn `EPD-nRF5`), `1` = Không có màu.
- *Lưu ý độ sắc nét*: Với điểm ảnh màu Đỏ thuần `(255, 0, 0)`, trên các màn SSD16xx nên đặt `bwBit = 1, redBit = 0` (hoặc theo cấu hình driver) để màu đỏ tươi, không bị pha lẫn hạt đen bên dưới.

### 4.3. Bốn màu (`BWRY` — 2 bpp, JD79668 / JD79665)
- Kích thước: `ceil(width × height / 4)` bytes, gửi toàn bộ vào plane `bw`.
- Mỗi byte chứa **4 pixel**, từ trái sang phải (`shift = 6 - (x % 4) * 2`):
  - `0b00` (`0x00`): **Đen**
  - `0b01` (`0x01`): **Trắng**
  - `0b10` (`0x02`): **Vàng**
  - `0b11` (`0x03`): **Đỏ**

### 4.4. Sáu màu (`E6` / Spectra 6 — 4 bpp)
- Kích thước: `ceil(width × height / 2)` bytes, gửi toàn bộ vào plane `bw`.
- Mỗi byte chứa **2 pixel** (`x` chẵn ở high nibble `<< 4`, `x` lẻ ở low nibble):
  - `0x00`: Đen · `0x01`: Trắng · `0x02`: Vàng · `0x03`: Đỏ · `0x05`: Xanh dương · `0x06`: Xanh lá.

### 4.5. Quy ước Xoay Khung Hình (Orientation Gotcha!)
Nhiều màn hình chữ nhật nhỏ như **2.13" (128×250)** và **2.9" (128×296)** có bộ nhớ RAM vật lý theo chiều dọc (`width = 128`, `height = 250/296`), nhưng khi gắn lên tường hoặc ghi-đông xe lại nằm ngang (`250×128`).
- App vẽ HUD trên canvas ngang `250×128` cho dễ bố cục.
- Trước bước đóng gói byte, bộ `EpdCodec` xoay buffer `0° / 90° / 180° / 270°` theo cấu hình từng thẻ (mặc định xoay `90°` hoặc `270°` khi chuyển canvas ngang `250×128` sang RAM dọc `128×250`).

---

## 5. Chuỗi Lệnh Partial Refresh trên IC `SSD16xx` (BW & Hybrid BWR)

Trên các IC phổ biến nhất của thẻ 2.13" / 2.9" / 4.2" (`SSD1680`, `SSD1675A`, `SSD1619`, `SSD1677`):

### 5.1. Nguyên lý Display Mode 2 (Differential Update)
IC `SSD16xx` có 2 vùng nhớ khung hình:
- `RAM1` (`0x24`): Chứa **khung hình mới** (Next BW frame).
- `RAM2` (`0x26`): Chứa **khung hình cũ** (Previous BW frame) khi chạy Display Mode 2.

Khi kích hoạt **`DISP_CTRL2 (0x22) = 0xFF`** (Load Temp + Load LUT Mode 2 + Display Mode 2) rồi **`MASTER_ACTIVATE (0x20)`**:
- IC chỉ cấp xung điện cho những pixel thay đổi giữa `RAM2` (cũ) và `RAM1` (mới)!
- **Kết quả**:
  - Thời gian làm mới giảm từ ~2s (BW) / ~15s (BWR) xuống còn **~0.35 – 0.8 giây**!
  - Không nháy đen/trắng toàn màn hình!
  - Trên màn 3 màu BWR, các pixel màu đỏ (được giữ `1` ở cả `RAM1` và `RAM2`) **không bị tác động** → tạo ra cơ chế **Hybrid Color + Fast Partial BW**!

### 5.2. Chuỗi gói BLE áp dụng trên firmware `EPD-nRF5` sẵn có

1. **Khung đầu tiên (Baseline Sync)**:
   - Gửi `INIT (0x01)` → ghi khung hình đầu bằng `WRITE_IMAGE (0x30)` → `REFRESH (0x05)` (Full Refresh).
   - Lưu lại `prevBwPlane` trên app di động.
2. **Các khung cập nhật nhanh tiếp theo (Partial Frame)**:
   - Nếu firmware đã hỗ trợ opcode mở rộng (đề xuất thêm ở Giai đoạn 3: `EPD_CMD_REFRESH_PARTIAL = 0x07`):
     - Gửi `prevBwPlane` vào `RAM2` (hoặc firmware tự giữ `RAM2` từ lần trước), gửi `nextBwPlane` vào `RAM1` qua `WRITE_IMAGE (0x30)` RLE, rồi gửi `0x07`!
   - Nếu dùng firmware gốc chỉ có `0x03 SEND_COMMAND` / `0x04 SEND_DATA`:
     1. `[0x03, 0x3C]` + `[0x04, 0x80]` *(Border Waveform = floating để viền không chớp)*
     2. `[0x03, 0x21]` + `[0x04, 0x00, 0x00]` *(Display Control 1: Normal RAM1/RAM2)*
     3. Ghi `prevBwPlane` vào `RAM2 (0x26)` (nếu lần đầu sau Full Refresh trên BWR) và `nextBwPlane` vào `RAM1 (0x24)` bằng `WRITE_IMAGE (0x30)`
     4. `[0x03, 0x22]` + `[0x04, 0xFF]` *(Display Mode 2)*
     5. `[0x03, 0x20]` *(Master Activate — màn hình cập nhật nhanh không nháy!)*
3. **Chu kỳ khử bóng mờ (Anti-Ghosting)**:
   - Cứ mỗi `12–15` lần Partial hoặc khi đổi bước rẽ lớn → gọi `REFRESH (0x05)` tiêu chuẩn 1 lần.
