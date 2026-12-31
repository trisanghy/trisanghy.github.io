# E-Ink Google Maps Navigator (`tools/eink-nav`)

Ứng dụng dẫn đường chuẩn **Google Maps** hiển thị trực tiếp lên thẻ mực điện tử E-Ink BLE (`NRF_EPD_xxxx`, 2.13" **250×128** 1-bit Đen/Trắng) — chạy nền ổn định khi **tắt màn hình bỏ túi**, có sẵn **Android `.apk`** và **iOS `.ipa` unsigned cho LiveContainer**.

## Cấu trúc dự án

```text
tools/eink-nav/
├── worker/                   # Cloudflare Worker Proxy giữ 1 Google Maps API Key (Routes + Places)
├── android/                  # App Android native (Kotlin, ForegroundService location|connectedDevice, pure CPU Bitmap)
├── ios/                      # App iOS native (SwiftUI, CoreLocation + CoreBluetooth background, pure CPU CGContext, no extensions)
├── prototype/                # WebBLE Lab mô phỏng & gửi ảnh trực tiếp từ Chrome / Bluefy
├── docs/
│   ├── RESEARCH.md           # Báo cáo nghiên cứu đầy đủ (phần cứng, refresh màu/BW, Android vs iOS)
│   └── PROTOCOL.md           # Đặc tả byte-level BLE EPD-nRF5, RLE v1.6 & SSD16xx Partial Mode 2
└── tests/                    # Kiểm thử tự động codec RLE v1.6 & Smart Refresh Scheduler
```

Workflow CI đóng gói tự động: [`.github/workflows/build-eink-nav.yml`](../../.github/workflows/build-eink-nav.yml) xuất 2 artifact:
- **`eink-nav-android.apk`** — Cài trực tiếp trên Android.
- **`eink-nav-ios-unsigned.ipa`** — Nạp trực tiếp vào **LiveContainer** trên iOS (không chứa App Extensions, render 100% CPU `CGContext`).

## Thiết kế màn hình 250×128 (1-bit Đen/Trắng thuần — Pure CPU)
- **Nửa trái (`128×128`)**: Bản đồ vector tối giản xoay theo hướng đầu xe (**heading-up**), đường phụ nét mảnh 1px, tuyến đường chính tô đen đậm `5.5px`, mũi tên tam giác chỉ vị trí xe ở dưới giữa.
- **Nửa phải (`122×128`)**: Thanh trạng thái nhỏ góc trên phải (`HH:MM` + icon pin), mũi tên rẽ cỡ lớn, khoảng cách cỡ đại (`150m`, `1.2km`) và nhãn hướng dẫn tiếng Việt ngắn gọn (`Rẽ phải`, `Vòng xuyến 2`,...).
- **Chiến lược Refresh**: Mặc định **Fast / Partial Refresh** (SSD16xx Display Mode 2) + tự động chèn **1 lần Full Refresh** mỗi `5–8` lần cập nhật (mặc định `6`) hoặc ngay khi đổi bước rẽ để xóa bóng mờ. Có công tắc chuyển về Full Refresh trong Cài đặt.

## Hướng dẫn triển khai & Test nhanh tại bàn

### 1. Deploy Cloudflare Worker Proxy (1 lần duy nhất cho chủ app)
```bash
cd tools/eink-nav/worker
npm install
npx wrangler secret put GOOGLE_MAPS_API_KEY
npx wrangler secret put APP_TOKEN
npx wrangler deploy
```
Sau khi có URL `https://eink-nav-proxy.<ten-ban>.workers.dev`, điền vào mục **Cài đặt nhanh** trong app (hoặc cập nhật sẵn `DEFAULT_PROXY_URL` trong code trước khi build).

### 2. Cài app & Test ngay tại nhà (Mock GPS)
- **Android**: Tải artifact **`eink-nav-android.apk`** từ tab **GitHub Actions** → cài trực tiếp → cấp quyền Vị trí + Bluetooth + Thông báo → bấm **Tắt tối ưu pin nền**.
- **iOS (LiveContainer)**: Tải artifact **`eink-nav-ios-unsigned.ipa`** từ tab **GitHub Actions** → Import vào **LiveContainer** → mở app, cấp quyền Bluetooth & Vị trí **Luôn luôn (Always)** để chạy nền khi khóa màn hình.
- **Test ngay không cần ra đường**:
  1. Bấm **Quét thẻ BLE** → chọn `NRF_EPD_AAF3`.
  2. Bấm **Gửi test 1 chạm** để kiểm tra khung `250×128` 1-bit hiển thị ngay trên thẻ.
  3. Bấm **▶ Giả lập GPS tại bàn** (có sẵn tuyến mẫu Hoàn Kiếm Hà Nội) → tắt/khóa màn hình điện thoại để kiểm chứng BLE + CPU render tiếp tục cập nhật mượt lên thẻ!
