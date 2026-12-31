# E-Ink Google Maps Navigator (`tools/eink-nav`)

Nghiên cứu kiến trúc, đặc tả giao thức BLE và bộ mô phỏng/thử nghiệm WebBLE cho ứng dụng **dẫn đường Google Maps hiển thị lên thẻ màn hình E-Ink (ESL)** — hỗ trợ **cả màn không màu (BW) lẫn màn có màu (BWR 3 màu, BWRY 4 màu, Spectra 6 màu)** trên **cả Android và iOS**.

## Mục tiêu & Phần cứng đối tượng

Thiết bị mục tiêu được nhận diện từ ảnh thực tế (`NRF_EPD_AAF3`):
- **Chip BLE**: Nordic `nRF52` (`nRF52810` / `nRF52811` / `nRF52832`) hoặc tương đương (`nRF51822`).
- **Màn hình tham chiếu**: Thẻ giá siêu thị ESL **2.13" (250×128 / 250×122)**, mở rộng sang **2.9" (296×128)**, **4.2" (400×300)**, **5.83" / 7.5"**.
- **Hệ màu hỗ trợ**:
  - **Không màu (BW — 1-bit)**: Đen / Trắng — hỗ trợ **Partial Refresh (~0.35–0.8s)** mượt, không chớp nháy.
  - **3 màu (BWR / BWY — 2 planes)**: Đen / Trắng / Đỏ (hoặc Vàng) — áp dụng **Chiến lược Hybrid Refresh** (Partial BW khi đang chạy xe + Full Color khi cần cảnh báo đỏ/dừng đèn đỏ/bắt đầu tuyến).
  - **4 màu (BWRY — 2-bit/pixel)** & **6 màu (Spectra 6 — 4-bit/pixel)**: Áp dụng **Event-Driven Predictive Refresh** (chỉ làm mới theo sự kiện ngã rẽ + hiển thị sẵn bước kế tiếp + mã hóa màu giao thông).
- **Firmware tương thích**: Chuẩn BLE **`EPD-nRF5`** (`tsl0922/EPD-nRF5`, `ptrinh/nRF5-ePaper`, và các bản firmware Việt hóa phát tên `NRF_EPD_xxxx`).

## Cấu trúc thư mục

```text
tools/eink-nav/
├── README.md                 # Tài liệu tổng quan (file này)
├── docs/
│   ├── RESEARCH.md           # Báo cáo nghiên cứu đầy đủ: Phần cứng, Android vs iOS, Refresh màu/BW, Kiến trúc Flutter
│   └── PROTOCOL.md           # Đặc tả kỹ thuật BLE EPD-nRF5, nén RLE v1.6, đóng gói pixel BW/BWR/BWRY/E6 & Partial Refresh
├── prototype/
│   ├── index.html            # Lab mô phỏng E-Ink Navigation + WebBLE Sender gửi trực tiếp ra thẻ NRF_EPD thật
│   ├── epd-codec.js          # Module mã hóa pixel (BW/BWR/BWRY/E6), xoay khung hình & nén RLE v1.6 chuẩn EPD-nRF5
│   └── nav-engine.js         # Bộ máy mô phỏng dẫn đường, Smart Refresh Throttle & vẽ Vector HUD 250×128 / 296×128 / 400×300
└── tests/
    └── epd-codec.test.mjs    # Kiểm thử tự động RLE v1.6, MTU chunking, pixel packing 1/2/4bpp & Smart Throttle
```

## Tóm tắt kiến trúc đề xuất (Android + iOS)

| Thành phần | Android | iOS |
|---|---|---|
| **Nguồn dữ liệu dẫn đường chính** | **Chế độ A (0đ API)**: `NotificationListenerService` đọc trực tiếp thông báo & icon mũi tên từ app **Google Maps gốc** | **Chế độ B (In-App Engine)**: Nhận điểm đến từ **Share Google Maps** (iOS Share Extension) → **Google Routes API v2** (`computeRoutes`, hỗ trợ `TWO_WHEELER` xe máy) + fallback miễn phí **OSRM / Apple MapKit** |
| **Nguồn dữ liệu phụ** | Hỗ trợ luôn Chế độ B (dùng chung codebase) | Hỗ trợ tùy chọn **Google Navigation SDK** (thương mại) hoặc firmware **ANCS** (nâng cao, giới hạn cảnh báo khóa màn hình) |
| **Chạy nền khi tắt màn hình** | `ForegroundService` (`connectedDevice` + `location`) | `UIBackgroundModes`: `location` + `bluetooth-central` (CoreLocation đánh thức định kỳ + CoreBluetooth đẩy gói BLE) |
| **Tech Stack khuyên dùng** | **Flutter** (1 codebase duy nhất: `flutter_blue_plus`, `geolocator`, `Canvas` pixel-perfect, MethodChannel cho Android Notification Listener) | Dùng chung 95% codebase Flutter + Share Extension Swift mỏng |
| **Gửi khung hình E-Ink** | BLE GATT `EPD-nRF5` + nén RLE v1.6 + Smart Refresh Throttle theo loại màn hình | Giống hệt Android (CoreBluetooth tự thương lượng MTU ~185–247 bytes) |

## Dùng thử nhanh Lab mô phỏng & gửi WebBLE thật

1. Mở `tools/eink-nav/prototype/index.html` qua HTTP server cục bộ (ví dụ `python3 -m http.server 8080` tại thư mục `tools/eink-nav/prototype`) hoặc GitHub Pages.
2. Chọn kích thước màn hình (**2.13" 250×128** mặc định) và hệ màu (**Không màu BW / 3 màu BWR / 4 màu BWRY / 6 màu E6**).
3. Bấm **Chạy mô phỏng tuyến đường** để xem:
   - Giao diện Vector HUD tối ưu chống lóa ngoài nắng (có dấu tiếng Việt rõ nét).
   - Sự khác biệt trực tiếp giữa **Partial Refresh (~0.5s)**, **Hybrid Refresh (BWR)** và **Event-Driven Predictive Refresh (4/6 màu)**.
   - Bộ đếm dung lượng RLE thực tế & thời gian truyền BLE ước tính.
4. *(Tùy chọn test thẻ thật)* Mở trang trên **Chrome (Android / Windows / macOS)** hoặc **Bluefy (iOS)** → bấm **Kết nối BLE (`NRF_EPD_`)** → chọn `NRF_EPD_AAF3` → bấm **Gửi khung hiện tại lên thẻ**.

## Tài liệu chi tiết

- Đọc [Báo cáo Nghiên cứu Toàn diện (`docs/RESEARCH.md`)](docs/RESEARCH.md) để xem phân tích sâu về hạn chế Android/iOS, bài toán tốc độ làm mới E-Ink màu, chi phí Google Maps API, thiết kế UI/UX, tối ưu pin và lộ trình phát triển app Flutter.
- Đọc [Đặc tả Giao thức BLE & Pixel Codec (`docs/PROTOCOL.md`)](docs/PROTOCOL.md) để xem chi tiết từng byte lệnh gửi xuống `NRF_EPD_xxxx`.
