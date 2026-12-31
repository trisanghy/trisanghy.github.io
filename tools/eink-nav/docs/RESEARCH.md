# Nghiên cứu & Thiết kế Kiến trúc App Dẫn Đường Google Maps cho Màn Hình E-Ink (Có Màu & Không Màu — Android & iOS)

> **Phạm vi nghiên cứu**: Thiết kế giải pháp hoàn chỉnh (phần cứng, giao thức BLE, nguồn dữ liệu dẫn đường Google Maps, thuật toán làm mới tối ưu cho từng hệ màu E-Ink, giao diện Vector HUD, và kiến trúc ứng dụng di động đa nền tảng Android + iOS) cho dòng thẻ mực điện tử ESL chạy chip Nordic `nRF52` (như mẫu `NRF_EPD_AAF3` 2.13" 250×128 và các biến thể 2.9", 4.2", 7.5" đơn sắc & đa sắc).

---

## 1. Phân tích Phần cứng & Hệ sinh thái Thẻ E-Ink mục tiêu

Từ ảnh thực tế thiết bị (`NRF_EPD_AAF3` + giao diện ứng dụng kết nối BLE):

| Thuộc tính | Thông số thực tế quan sát | Ý nghĩa kỹ thuật cho App Dẫn Đường |
|---|---|---|
| **Tên BLE quảng bá** | `NRF_EPD_AAF3` (`NRF_EPD_XXXX`) | Chuẩn firmware cộng đồng **`EPD-nRF5`** (`tsl0922/EPD-nRF5` và các nhánh Việt hóa như `ptrinh/nRF5-ePaper`) |
| **Vi điều khiển** | Nordic `nRF52` (thường là `nRF52810` / `nRF52811` / `nRF52832`) | RAM 24–64 KB, Flash 192–512 KB, BLE 5.0 hỗ trợ MTU lên tới 247 bytes & Write Without Response → truyền ảnh 250×128 nén RLE chỉ mất **~0.2–0.6 giây** |
| **Màn hình tham chiếu** | `2.13"` độ phân giải `250×128` (hoặc `250×122`) | Hiển thị cực nét dưới nắng gắt, góc nhìn ~180°, không tiêu tốn pin khi giữ hình |
| **Nguồn điện** | Pin đồng xu 2× CR2450 / pin lithium (hiển thị `3.6V` trên thẻ) | Pin cúc áo không chịu dòng xả cao liên tục (refresh liên tục mỗi 2s sẽ tụt áp nhanh); cần chiến lược **Smart Throttle** + khuyến nghị mod pin LiPo/USB-C nếu gắn cố định xe máy |
| **Khả năng mở rộng màn hình** | 1.54" (200×200), 2.13" (250×128), 2.9" (296×128), 4.2" (400×300), 5.83", 7.5" (800×480) | App cần thiết kế **Layout Engine responsive theo tỉ lệ khung hình** và **Driver Profile Registry** |

### Các dòng IC điều khiển & hệ màu phổ biến trên thẻ ESL

| Hệ màu | Tên viết tắt | IC tiêu biểu | Số màu | BPP / Plane | Thời gian Full Refresh | Hỗ trợ Partial Refresh? |
|---|---|---|---|---|---|---|
| **Không màu** | `BW` | SSD1680, SSD1675A, SSD1619, UC8176, UC8179 | 2 (Đen, Trắng) | 1 bpp (1 plane) | ~1.5 – 2.5 giây | **Có (~0.35 – 0.8 giây)**, không nháy toàn màn |
| **3 màu** | `BWR` / `BWY` | SSD1680, SSD1619, SSD1677, UC8151, UC8176 | 3 (Đen, Trắng, Đỏ/Vàng) | 2 × 1 bpp (BW + Color plane) | **~12 – 18 giây** (nháy mạnh) | **Hỗ trợ Hybrid trên SSD16xx!** (chỉ cập nhật BW bằng Display Mode 2 trong ~0.5–1.0s, giữ nguyên nền đỏ) |
| **4 màu** | `BWRY` | JD79668, JD79665 | 4 (Đen, Trắng, Đỏ, Vàng) | 2 bpp (1 plane) | **~15 – 22 giây** | **Không** (OTP waveform 4 sắc không hỗ trợ partial) |
| **6 màu** | `E6` (Spectra 6) | EL073 / Spectra 6 | 6 (Đen, Trắng, Đỏ, Vàng, Xanh dương, Xanh lá) | 4 bpp (1 plane) | **~20 – 30 giây** | **Không** |

---

## 2. Bài toán Cốt lõi #1: Tốc độ Refresh giữa E-Ink Không Màu vs Có Màu

Đây là rào cản kỹ thuật lớn nhất khi làm thiết bị dẫn đường bằng màn hình E-Ink. Nếu xử lý ngây thơ (gửi Full Refresh mỗi khi khoảng cách đổi từ 200m → 190m → 180m), màn hình màu sẽ **nháy liên tục suốt 15 giây**, vừa che mất thông tin lúc sắp rẽ, vừa nhanh chai màn hình và tụt pin.

### Kiến trúc 3 tầng **Adaptive Refresh Engine**

App cần phân tách rõ **3 chế độ làm mới** tự động theo khả năng của panel:

#### A. Chế độ `FAST_PARTIAL` — Dành cho màn Không Màu (`BW`)
- **Cơ chế**:
  - Lần đầu mở tuyến: Full Refresh (`0xF7` trên SSD16xx) để xóa sạch bóng mờ và đồng bộ cả 2 bộ nhớ đệm `RAM1 (0x24)` & `RAM2 (0x26)`.
  - Các lần cập nhật tiếp theo (đếm ngược khoảng cách `300m → 200m → 100m → 50m`, tốc độ, ETA): Dùng **Partial Refresh (SSD16xx Display Mode 2: `0x22 = 0xFF`, `0x20`)** — chỉ đẩy các pixel thay đổi trong ~0.4–0.8 giây, **không chớp trắng/đen**.
  - Sau mỗi **12–15 lần Partial** hoặc khi **chuyển sang bước rẽ mới** (mũi tên đổi hẳn hình dạng): tự động xen kẽ 1 lần **Full Refresh (~1.8s)** để khử bóng mờ (anti-ghosting).
- **Tần suất cập nhật tối ưu**:
  - Còn xa (> 500m): cập nhật mỗi **100m** hoặc **15 giây**.
  - Đang tiến gần (100m – 500m): cập nhật tại các mốc **400m, 300m, 200m, 150m, 100m**.
  - Sắp rẽ (< 100m): cập nhật nhanh tại **80m, 50m, 30m, 15m, Rẽ ngay!** (và **đảo màu nền Đen – chữ Trắng** khi `< 40m` để tạo hiệu ứng cảnh báo thị giác cực mạnh ngay cả trên màn đơn sắc!).

#### B. Chế độ `HYBRID_COLOR` — Đột phá cho màn 3 Màu (`BWR` / `BWY`) dùng IC `SSD16xx`
Một màn 3 màu BWR mất ~15 giây để vẽ màu đỏ, nhưng **vẫn có thể vẽ nhanh đen/trắng trong ~0.6–1.0 giây** nếu khai thác đúng thanh ghi của dòng `SSD1680 / SSD1619 / SSD1677` (như cách `ptrinh/nRF5-ePaper` làm đồng hồ cập nhật phút không chớp trên màn 3 màu!):
1. **Khi bắt đầu bước rẽ mới và còn xa (> 350m) hoặc xe đang dừng (< 3 km/h)**:
   - Thực hiện **1 lần Full Color Refresh (~14s)**: Vẽ khung/nhãn cảnh báo màu ĐỎ ở vùng tĩnh (ví dụ thanh tiêu đề đỏ, biểu tượng chú ý, hoặc mũi tên đỏ nếu là rẽ gấp/quay đầu).
2. **Trong suốt quá trình xe di chuyển tiến tới ngã rẽ**:
   - Đẩy các lần đếm ngược khoảng cách (`300m → 200m → 100m → 50m → 20m`) bằng **Partial BW Refresh (Display Mode 2)** vào vùng chữ số & mũi tên đen/trắng: tốc độ **< 1 giây**, giữ nguyên các pixel màu đỏ không đổi!
3. **Tùy chọn "Turbo BW Mode khi lái xe"**:
   - Người dùng màn 3 màu có thể bật công tắc **Chạy xe tốc độ cao (ưu tiên BW)** → toàn bộ chuyến đi chỉ dùng waveform BW nhanh (~0.8–1.5s), và chỉ tự động trả về Full 3 màu khi: (a) hiển thị tổng quan tuyến trước khi đi, (b) có cảnh báo khẩn cấp / đi lệch hướng (màn hình ĐỎ rực "TÌM LẠI ĐƯỜNG"), (c) đến nơi / quay lại chế độ Đồng hồ.

> **Lưu ý phần cứng quan trọng**: Với firmware `EPD-nRF5` bản gốc chưa tích hợp sẵn lệnh `CMD_REFRESH_PARTIAL`, app vẫn có thể gửi chuỗi lệnh SPI thô qua opcode chuẩn `EPD_CMD_SEND_COMMAND (0x03)` và `EPD_CMD_SEND_DATA (0x04)` (xem chi tiết trong [PROTOCOL.md](PROTOCOL.md)), hoặc nâng cấp OTA bằng nhánh firmware có sẵn partial refresh!

#### C. Chế độ `EVENT_PREDICTIVE` — Dành cho màn 4 Màu (`BWRY`) & 6 Màu (`E6`) và `UC81xx` không hỗ trợ Partial
Vì phần cứng bắt buộc Full Refresh 15–25 giây mỗi lần đổi hình:
- **Nguyên tắc sắt**: Tuyệt đối KHÔNG cập nhật đếm ngược từng 20m–50m! Nếu đang refresh 18 giây mà xe chạy tốc độ 40 km/h (11 m/s), xe đã đi qua **200 mét** trong lúc màn hình còn đang nhấp nháy!
- **Thuật toán Predictive Step-Lock (Dự báo trước 1 nhịp)**:
  1. Ngay khi vừa hoàn tất ngã rẽ hiện tại (hoặc cách ngã rẽ mới > 250m), lập tức đẩy khung hình cho **ngã rẽ tiếp theo**: hiển thị rõ tổng khoảng cách tới ngã rẽ đó (VD: `Rẽ phải vào Lê Lợi (850m)`), tên ngã tư/điểm mốc, và **thanh phụ "Sau đó: ↰ Hai Bà Trưng (120m)"** ở cạnh dưới!
  2. **Khóa refresh (Refresh Lockout)** khi khoảng cách còn `< 180m` (hoặc thời gian tới ngã rẽ `< refreshTime × 1.5`) để đảm bảo màn hình **luôn đứng yên, sắc nét 100%** đúng khoảnh khắc người lái cần liếc nhìn vào ngã rẽ!
  3. **Tận dụng tối đa ngữ nghĩa màu sắc** để đọc hiểu trong 0.2 giây:
     - **Đỏ**: Rẽ gấp (`TURN_SHARP_*`), Quay đầu (`UTURN_*`), Đi lệch tuyến (`REROUTING`), Kẹt xe nặng.
     - **Vàng** (trên BWRY/E6): Chuẩn bị rẽ, Rẽ chếch, Vào vòng xuyến (`ROUNDABOUT`), Đông xe.
     - **Xanh dương / Xanh lá** (trên E6): Đường lộ trình chính / Đường thoáng / Đích đến.
     - **Đen**: Đi thẳng, tên đường chính, thông số phụ.

---

## 3. Bài toán Cốt lõi #2: Lấy dữ liệu Dẫn Đường Google Maps trên Cả Android & iOS

Đây là điểm khác biệt kiến trúc sâu sắc nhất giữa hai nền tảng di động. Một giải pháp thực sự tốt phải **tận dụng thế mạnh riêng của Android** đồng thời **giải quyết triệt để giới hạn sandbox của iOS**.

### So sánh 4 phương pháp tiếp cận

| Phương pháp | Android | iOS | Trải nghiệm Google Maps | Chi phí API | Cần sửa Firmware thẻ? | Đánh giá |
|---|---|---|---|---|---|---|
| **1. Android `NotificationListenerService`** (Đọc thông báo app Google Maps gốc) | **Hoạt động 100%** | **Không thể** (iOS cấm đọc notification app khác) | Dùng trực tiếp app Google Maps chính chủ (kẹt xe, xe máy VN, giọng nói) | **$0** | Không | **Tốt nhất cho Android** |
| **2. In-App Turn-by-Turn Engine** (`Share từ Google Maps` + **Google Routes API v2** + GPS nội bộ + fallback OSRM/MapKit) | **Hoạt động 100%** | **Hoạt động 100%** (chạy nền khóa màn hình được!) | Tìm địa điểm trên Google Maps → bấm **Chia sẻ** sang App là tự dẫn đường! | **$0 cho cá nhân** (Free tier ~10,000 Essentials / 5,000 Pro calls/tháng) | Không | **Tốt nhất cho iOS & Cross-platform** |
| **3. Google Navigation SDK** (Turn-by-Turn Data Feed `didChangeNavInfo`) | Có | Có | Chính chủ Google, có lane guidance, cảnh báo tốc độ | Trả phí thương mại + duyệt ToS khắt khe | Không | Chỉ hợp doanh nghiệp / đội xe |
| **4. nRF52 làm Apple ANCS Client** (Nhận push notification trực tiếp từ iOS) | Không (dùng BLE khác) | Chỉ nhận cảnh báo khi **màn hình iPhone khóa** | Không có đếm ngược khoảng cách liên tục (Live Activity không gửi qua ANCS) | **$0** | **Có** (rất chật RAM trên nRF52810/811) | Chỉ là phương án phụ nghiên cứu firmware |

### Kiến trúc Đề Xuất: **Dual-Mode Hybrid Navigation Architecture**

Xây dựng **1 ứng dụng duy nhất** hỗ trợ **2 nguồn dẫn đường** thống nhất qua cùng một giao diện dữ liệu `NavState`:

```text
┌──────────────────────────────────────────────────────────────────────┐
│                        NGUỒN DỮ LIỆU DẪN ĐƯỜNG                       │
├───────────────────────────────────┬──────────────────────────────────┤
│  MODE 1: GOOGLE MAPS BRIDGE       │  MODE 2: BUILT-IN ROUTES ENGINE  │
│  (Chỉ Android - 0đ API)           │  (Cả iOS & Android)              │
│                                   │                                  │
│  App Google Maps gốc              │  1. Tìm nơi trong App HOẶC       │
│        │ (Ongoing Notification)   │     Share link từ Google Maps    │
│        ▼                          │     (maps.app.goo.gl / tọa độ)   │
│  NotificationListenerService      │  2. Google Routes API v2         │
│  - EXTRA_TITLE (200 m)            │     (DRIVE / TWO_WHEELER / WALK) │
│  - EXTRA_TEXT (Rẽ phải Lê Lợi)    │     hoặc fallback OSRM / MapKit  │
│  - EXTRA_SUB_TEXT (12p · 3.2km)   │  3. On-Device GPS Tracker (1Hz)  │
│  - LargeIcon (Bitmap mũi tên gốc!)│     - Snap-to-polyline           │
│                                   │     - Auto step-advance          │
│                                   │     - Auto reroute (>45m lệch)   │
└─────────────────┬─────────────────┴────────────────┬─────────────────┘
                  │                                  │
                  └──────────────┬───────────────────┘
                                 ▼
                  ┌──────────────────────────────┐
                  │   Unified NavState Stream    │
                  │  - maneuverType (18+ icons)  │
                  │  - rawGoogleIcon? (Android)  │
                  │  - distanceToTurnMeters      │
                  │  - streetName, nextStep      │
                  │  - eta, remainingKm, speed   │
                  │  - trafficLevel, offRoute    │
                  └──────────────┬───────────────┘
                                 ▼
                  ┌──────────────────────────────┐
                  │  Smart Refresh Throttle FSM  │
                  │  (BW / BWR Hybrid / 4-6 Col) │
                  └──────────────┬───────────────┘
                                 ▼
                  ┌──────────────────────────────┐
                  │   Vector HUD Canvas Renderer │
                  │   (250×128 / 296×128 / 400×) │
                  │   + Dithering / Color Map    │
                  └──────────────┬───────────────┘
                                 ▼
                  ┌──────────────────────────────┐
                  │  EPD Codec & BLE Transport   │
                  │  - Rotate 0/90/180/270°      │
                  │  - Pack 1bpp / 2-plane / 2bpp│
                  │  - RLE v1.6 + MTU Chunking   │
                  │  - EPD-nRF5 (0x01/0x30/0x05) │
                  └──────────────┬───────────────┘
                                 ▼
                       [ Thẻ E-Ink NRF_EPD ]
```

### Chi tiết triển khai quan trọng trên từng hệ điều hành

#### Trên Android
1. **Google Maps Notification Bridge (`NotificationListenerService`)**:
   - Lọc `sbn.packageName == "com.google.android.apps.maps"` và kiểm tra `Notification.FLAG_ONGOING_EVENT`.
   - **Bóc tách dữ liệu tiếng Việt & đa ngôn ngữ**:
     - `EXTRA_TITLE` / `EXTRA_TEXT` thay đổi theo phiên bản Google Maps và ngôn ngữ máy (VD: `"200 m"` / `"Rẽ phải vào Đ. Nguyễn Trãi"` hoặc gộp dòng). Cần parser chịu lỗi (regex nhận diện đơn vị `m`, `km`, `ft`, `mi` + tách tên đường).
     - **Điểm cộng cực lớn**: `notification.getLargeIcon()` chứa trực tiếp **bitmap mũi tên rẽ** mà Google Maps vẽ (kể cả vòng xuyến nhiều nhánh phức tạp!). Ta có thể:
       - Chuyển thẳng bitmap này sang đen/trắng tương phản cao (threshold) để vẽ cực sắc lên E-Ink, **HOẶC**
       - Dùng perceptual hash (dHash 8×8) so khớp sang bộ vector 18 mũi tên chuẩn để tô màu Đỏ/Vàng thông minh trên màn hình màu!
   - **Foreground Service**: Khai báo `android:foregroundServiceType="connectedDevice|location"` (Android 14+ bắt buộc) + xin quyền bỏ tối ưu pin (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) để Android không giết kết nối BLE khi bỏ điện thoại vào túi quần.

#### Trên iOS
1. **Luồng UX "1 chạm từ Google Maps" (khắc phục hoàn toàn việc iOS không đọc được notification)**:
   - Viết **iOS Share Extension** (Swift, ~150 dòng) đăng ký nhận `public.url` và `public.plain-text`.
   - Người dùng tìm quán ăn/địa chỉ trên app **Google Maps** như bình thường → bấm **Chia sẻ** → chọn **E-Ink Nav**.
   - App tự gọi HTTP `HEAD` theo redirect của link rút gọn `https://maps.app.goo.gl/...` để trích xuất chính xác tọa độ `@lat,lng` hoặc `q=...` / `!3d...!4d...`, rồi lập tức tính tuyến đường và đẩy ngay lên thẻ E-Ink!
2. **Chạy nền khi tắt/khóa màn hình iPhone (CỰC KỲ QUAN TRỌNG)**:
   - Trong `Info.plist`, bật cả 2 `UIBackgroundModes`:
     - `location` (GPS dẫn đường nền — `allowsBackgroundLocationUpdates = true`, `pausesLocationUpdatesAutomatically = false`, `activityType = .automotiveNavigation`)
     - `bluetooth-central` (giữ kết nối CoreBluetooth với `NRF_EPD_xxxx` và hỗ trợ State Restoration).
   - **Bí quyết kỹ thuật iOS**: Bình thường iOS sẽ đình chỉ timer của app sau vài giây khóa màn hình, nhưng khi `CLLocationManager` đang chạy chế độ dẫn đường nền (`location`), mỗi sự kiện `didUpdateLocations` (~1 giây/lần) sẽ cấp quyền thực thi CPU hợp lệ cho app để tính toán khoảng cách, render bitmap và gọi `CBPeripheral.writeValue(..., type: .withoutResponse)` đẩy dữ liệu sang thẻ E-Ink bình thường **ngay cả khi iPhone khóa màn hình trong cốp/túi**!
   - Kết hợp **Live Activity (ActivityKit)** hiển thị trạng thái kết nối thẻ + ngã rẽ trên màn hình khóa iPhone và **AVSpeechSynthesizer** đọc chỉ dẫn tiếng Việt qua tai nghe Bluetooth.
3. **Nguồn routing & Chi phí API (cập nhật 2025–2026)**:
   - **Google Routes API v2 (`routes.googleapis.com/directions/v2:computeRoutes`)**:
     - Hỗ trợ **`TWO_WHEELER`** (tuyến đường dành riêng cho **xe máy tại Việt Nam** — tránh cao tốc ô tô, đi hẻm hợp lệ!), `DRIVE`, `WALK`, `BICYCLE`, tiếng Việt (`languageCode: "vi"`).
     - Free tier theo chính sách Google Maps Platform (từ 03/2025): **~10,000 request/tháng miễn phí** cho SKU Essentials (tuyến cơ bản), **~5,000 request/tháng miễn phí** cho SKU Pro (có `TRAFFIC_AWARE` / `TWO_WHEELER`).
     - Vì app chỉ gọi API **1 lần lúc bắt đầu chuyến** (+ 1 lần nếu đi lạc đường quá 45m), 1 người dùng chạy 10 chuyến/ngày chỉ tốn ~300–450 request/tháng → **nằm gọn trong hạn mức 0đ**!
   - **Fallback miễn phí 100% không cần thẻ Visa**:
     - **Apple MapKit (`MKDirections`)** trên iOS (miễn phí tuyệt đối, không cần API key, hỗ trợ ô tô & đi bộ).
     - **OSRM / Valhalla (OpenStreetMap)** (miễn phí / tự host được, hỗ trợ cả xe máy qua profile tùy chỉnh).

---

## 4. Thiết kế Giao diện (Vector HUD Layout Engine) cho Màn Hình Nhỏ 2.13" – 4.2"

### Tại sao KHÔNG nên chụp màn hình bản đồ Google Maps gửi lên E-Ink 2.13"?
- Màn 2.13" chỉ có **250×128 px** (nhỏ hơn một widget thời tiết). Chụp bản đồ nền rồi dither sang 1-bit hoặc 3 màu sẽ tạo ra đốm nhiễu (Floyd-Steinberg noise), **không thể đọc được khi đang lái xe ở 40 km/h** và làm dung lượng nén RLE phình gấp 4–5 lần (làm chậm BLE!).
- Ngược lại, **Vector Turn-by-Turn HUD** với nét dày, nền sạch, chữ không khử răng cưa mờ (crisp 1-bit threshold) cho độ tương phản cực đại và **nén RLE giảm 70–85% dung lượng** (chỉ còn ~500–1,200 bytes cho cả màn hình 250×128)!

### Bố cục tối ưu theo kích thước màn hình

#### 1. Màn nhỏ `2.13" (250×128)` & `2.9" (296×128)` — **Split Vector HUD**
```text
┌──────────┬─────────────────────────────────┐
│          │  150 m               [🔴 RẼ GẤP] │  ← Khoảng cách cực lớn (32–36px bold)
│   ╭──►   ├─────────────────────────────────┤
│   │      │  Nguyễn Thị Minh Khai           │  ← Tên đường VN có dấu (16–18px, tự rút gọn)
│   │      │                                 │
│  (96×128)├─────────────────────────────────┤
│          │  Sau: ↰ Lê Lợi  | 14:18 · 2.4km │  ← Thanh đáy: Bước kế tiếp + ETA / Pin
└──────────┴─────────────────────────────────┘
```
- **Quy tắc rút gọn tên đường tiếng Việt thông minh**:
  - `Đường Nguyễn Thị Minh Khai` → `Nguyễn Thị Minh Khai` (bỏ tiền tố `Đường`, `Phố` khi vượt độ rộng)
  - `Đại lộ Thăng Long` → `ĐL Thăng Long`
  - `Quốc lộ 1A` → `QL 1A`
  - `Vòng xoay Ngã 6 Phù Đổng` → `VX Ngã 6 Phù Đổng`
- **Cảnh báo sắp rẽ trên màn Không Màu (BW)**: Khi khoảng cách `≤ 40m`, tự động **Invert (nền ĐEN, mũi tên & số khoảng cách TRẮNG)** → mắt người lái nhận ra ngay trong tầm nhìn ngoại vi!

#### 2. Màn lớn `4.2" (400×300)` trở lên — **HUD + Mini-Polyline Radar**
- Nửa trên: Mũi tên rẽ cỡ lớn + khoảng cách + tên đường.
- Nửa dưới trái: **Mini-Polyline Vector** (chỉ vẽ nét đậm tuyến đường phía trước xoay theo hướng xe **Heading-Up**, không vẽ nền nhiễu) để nhìn rõ hình dáng ngã tư / nút giao chữ Y / vòng xuyến.
- Nửa dưới phải: Bước tiếp theo (`Sau đó`), tốc độ hiện tại (`km/h`), ETA, tổng quãng đường còn lại và mức pin thẻ.

### Quy ước Mã Màu Ngữ Nghĩa (Semantic Color Mapping)

| Tình huống giao thông | BW (Không màu) | BWR (3 màu) | BWRY (4 màu) | Spectra 6 (6 màu) |
|---|---|---|---|---|
| Đi thẳng, còn xa (> 300m) | Nền Trắng, hình Đen | Nền Trắng, hình Đen (giữ Partial nhanh!) | Nền Trắng, hình Đen | Nền Trắng, đường Xanh dương, chữ Đen |
| Chuẩn bị rẽ (100m – 300m) / Vòng xuyến | Nền Trắng, khung đậm Đen | Nền Trắng, mũi tên Đen, badge Đỏ | Badge & mũi tên **Vàng** viền Đen | Mũi tên **Vàng/Xanh dương** |
| Sắp rẽ gấp (< 100m) / Quay đầu | **Đảo màu (Nền Đen, chữ Trắng)** | Mũi tên & khoảng cách **ĐỎ** nổi bật | Mũi tên & khoảng cách **ĐỎ** | Mũi tên & khoảng cách **ĐỎ** |
| Đi lạc tuyến / Đang tìm lại đường | Khung sọc chéo Đen | Banner **ĐỎ toàn phần** `TÌM LẠI ĐƯỜNG` | Banner **ĐỎ + Vàng** | Banner **ĐỎ** |
| Đã đến đích | Biểu tượng cờ Đen | Cờ **ĐỎ** + nền Trắng | Cờ **Vàng/Đỏ** | Cờ **Xanh lá** |

---

## 5. Ước tính Hiệu năng BLE, Nhiệt & Pin Thực Tế

Với thẻ `2.13" 250×128` (`nRF52811` / `nRF52832`):
- **Kích thước raw 1 plane**: `ceil(250 / 8) × 128` = `32 × 128` = **4,096 bytes** (hoặc `16 × 250` = **4,000 bytes** khi xoay 90° theo RAM gốc 128×250!).
- **Sau khi nén RLE v1.6** (do HUD nền trắng mảng lớn): chỉ còn **~550 – 1,300 bytes** (tỷ lệ nén **70% – 86%**!).
- **Tốc độ truyền BLE**:
  - Với MTU = 247 bytes (chuẩn Android 8+ & iOS 12+ với nRF52 S112/S132), mỗi gói `WRITE_IMG` chở ~240 bytes RLE → chỉ cần **3 đến 6 gói BLE**!
  - Dùng `Write Without Response` xen kẽ 1 `Write With Response` mỗi 4–8 gói → thời gian truyền qua không khí chỉ **~80 – 250 ms**!
  - *Kết luận quan trọng*: Nút thắt cổ chai **KHÔNG nằm ở tốc độ Bluetooth**, mà nằm ở **thời gian đẩy hạt mực điện tử (EPD LUT refresh time)** và **dòng xả đỉnh của pin cúc áo**.

### Bài toán Pin & Gắn Xe Máy thực tế
- 1 lần Full Refresh BW tiêu thụ ~15–25 mA trong ~2 giây (~0.01 mAh); 1 lần Partial Refresh tiêu thụ ít hơn ~3–4 lần (~0.003 mAh).
- 1 lần Full Refresh BWR 3 màu tiêu thụ ~20–30 mA trong ~15 giây (~0.10 mAh) — gấp **~30 lần** Partial BW!
- Với 2 viên CR2450 (~600 mAh, nhưng nội trở cao ~15–30 Ω):
  - Ở chế độ `BW Partial` (~3 lần refresh/phút): chạy được hàng chục giờ lái xe, nhưng cần theo dõi điện áp `Vdd` (nếu `< 2.6V` app tự cảnh báo pin yếu & giảm tần suất refresh để tránh brown-out reset nRF52).
  - Nếu dùng thường xuyên làm màn hình gắn ghi-đông xe máy: khuyến nghị thay pin CR2450 bằng **1 cell LiFePO4 3.2V (14500/18650)** hoặc **LiPo 3.7V qua LDO 3.3V** (giống nhiều thẻ đã có `3.6V` như trong ảnh thực tế `3.6V` — rất có thể đã lắp pin lithium sạc lại hoặc 2 cell pin mới!).
  - **Nhiệt độ nắng nóng**: Màn hình E-Ink hoạt động tốt nhất `0°C – 50°C` (màn BW) và `0°C – 40°C` (màn màu BWR/BWRY); trên 50°C dưới nắng gắt dễ bị giảm tương phản tạm thời. Thẻ có sẵn cảm biến nhiệt độ nội bộ trong IC SSD16xx/UC81xx (`19°C` hiển thị ở ảnh gốc) — app có thể đọc cảnh báo nhiệt độ nếu cần.

---

## 6. Lựa chọn Tech Stack & Kiến trúc App Production (Android + iOS)

### So sánh nền tảng phát triển

| Tiêu chí | **Flutter (Khuyên dùng)** | React Native | Native (Kotlin + Swift) | PWA / WebBLE |
|---|---|---|---|---|
| Chia sẻ code Android & iOS | ~95% (BLE, Codec, Vector HUD, Routes Engine, UI) | ~85% (Canvas native phức tạp hơn) | 0% (viết 2 lần) | 100% |
| Chạy nền BLE + GPS khi khóa màn hình iOS | **Tốt** (`flutter_blue_plus` + `geolocator` / native bridge) | Khá | **Tốt nhất** | **KHÔNG ĐƯỢC** (Safari không có WebBLE; Bluefy chết khi khóa màn hình) |
| Render bitmap pixel-perfect 1-bit/2-bit/4-bit | **Rất nhanh** (`dart:ui PictureRecorder` → RGBA → byte packer < 10ms) | Chậm hơn qua bridge | Rất nhanh | Nhanh (chỉ dùng để test/lab) |
| Đọc Notification Google Maps (Android) | Dễ dàng qua 1 `MethodChannel` Kotlin (~200 dòng) | Qua Native Module | Trực tiếp | **Không thể** |
| Share Extension từ Google Maps (iOS) | Hỗ trợ chuẩn (`receive_sharing_intent` / App Group Swift) | Hỗ trợ | Trực tiếp | Không |

### Cấu trúc Module App Flutter đề xuất

```text
eink_nav_app/
├── lib/
│   ├── core/
│   │   ├── models/
│   │   │   ├── nav_state.dart            # Trạng thái dẫn đường chuẩn hóa (Android/iOS dùng chung)
│   │   │   └── epd_profile.dart          # Hồ sơ màn hình (2.13" BW/BWR, 2.9", 4.2", BWRY, E6)
│   │   ├── epd/
│   │   │   ├── epd_codec.dart            # Đóng gói 1bpp/2-plane/2bpp/4bpp + xoay + RLE v1.6
│   │   │   ├── epd_ble_transport.dart    # Driver GATT EPD-nRF5 (có abstraction cho Telink/Gicisky)
│   │   │   └── refresh_scheduler.dart    # Smart Refresh Throttle FSM (Fast Partial / Hybrid / Predictive)
│   │   ├── renderer/
│   │   │   ├── hud_canvas_renderer.dart  # Vẽ mũi tên vector, chữ Việt sắc nét, mini-polyline
│   │   │   └── vietnamese_abbrev.dart    # Rút gọn tên đường VN thông minh
│   │   └── navigation/
│   │       ├── routes_api_client.dart    # Google Routes API v2 + fallback OSRM/MapKit
│   │       ├── gmaps_link_resolver.dart  # Giải mã link Share maps.app.goo.gl → lat,lng
│   │       ├── gps_tracker.dart          # Snap-to-route, auto-advance step, off-route reroute
│   │       └── android_gmaps_bridge.dart # Kênh nhận NavState từ Android NotificationListenerService
│   └── ui/
│       ├── device_scan_page.dart         # Quét & tự nhận thẻ NRF_EPD_xxxx
│       ├── navigation_page.dart          # Tìm đường / Nhận Share / Preview trực tiếp màn E-Ink
│       └── settings_page.dart            # Chọn chế độ màu, xoay màn, ngưỡng refresh, API key
├── android/
│   └── .../GoogleMapsNavListenerService.kt  # NotificationListenerService + trích xuất LargeIcon
└── ios/
    └── ShareExtension/ShareViewController.swift  # Nhận link "Chia sẻ" trực tiếp từ app Google Maps
```

---

## 7. Lộ trình Triển khai Đề xuất (4 Giai đoạn)

1. **Giai đoạn 1 — Nghiên cứu & Lab WebBLE Prototype *(Đã hoàn thiện ngay trong nhánh này!)***:
   - Đặc tả đầy đủ giao thức `EPD-nRF5`, bộ mã hóa RLE v1.6 & pixel codec cho BW / BWR / BWRY / E6.
   - Ứng dụng web mô phỏng + gửi BLE thật (`prototype/index.html`) để test ngay trên thẻ `NRF_EPD_AAF3` bằng Chrome Android hoặc Bluefy iOS.
2. **Giai đoạn 2 — MVP App Flutter (BLE + Render + Built-in Routes)**:
   - Xây dựng app Flutter kết nối `NRF_EPD_xxxx`, vẽ Vector HUD, chạy dẫn đường Google Routes API v2 + OSRM fallback + chạy nền khóa màn hình trên cả Android và iOS.
   - Thêm Share Extension (iOS) và Share Intent (Android) để nhận điểm đến 1 chạm từ app Google Maps.
3. **Giai đoạn 3 — Android Google Maps Notification Bridge (0đ API) & Hybrid Partial Refresh**:
   - Bổ sung `NotificationListenerService` trên Android đọc trực tiếp Google Maps gốc.
   - Tinh chỉnh chuỗi lệnh Partial Refresh (`SSD1680`/`SSD1619`) trên thẻ thật (và tùy chọn firmware OTA `EPD-nRF5` bổ sung opcode `0x07 REFRESH_PARTIAL` chuyên dụng cho dẫn đường để đạt tốc độ < 0.5s ổn định tuyệt đối!).
4. **Giai đoạn 4 — Hoàn thiện UX chạy xe & Đa giao thức**:
   - Hỗ trợ thêm thẻ `ATC_TLSR_Paper` (Telink) & `Gicisky` qua chung interface `EpdTransport`.
   - Thêm giọng nói chỉ đường tiếng Việt, tự động chuyển về mặt Đồng hồ/Lịch khi kết thúc chuyến đi!
