# E-Ink Nav Proxy — Cloudflare Worker (Google Maps Routes + Places)

Worker siêu nhẹ giữ **1 Google Maps API Key duy nhất** ở phía server để người dùng app Android & iOS **cài vào là chạy ngay, không cần nhập API Key hay đăng nhập**.

## Tính năng bảo vệ Quota miễn phí (10,000 lượt/tháng)
- Yêu cầu header **`X-App-Token`** bí mật (`APP_TOKEN`).
- Giới hạn cứng theo **IP/ngày**: mặc định `60` lượt `/search` và `30` lượt `/route` mỗi ngày/IP (hỗ trợ Cloudflare KV nếu muốn đồng bộ toàn cầu).
- Dùng `routingPreference: "TRAFFIC_UNAWARE"` và `X-Goog-FieldMask` tối giản để tối ưu nằm gọn trong gói **Google Maps Platform Essentials miễn phí**.

## Deploy trong 1 phút

```bash
cd tools/eink-nav/worker
npm install

# 1. Nạp Google Maps API Key (bật Places API (New) & Routes API trên Google Cloud Console)
npx wrangler secret put GOOGLE_MAPS_API_KEY

# 2. Nạp token bảo vệ app (trùng với APP_TOKEN cấu hình trong app)
npx wrangler secret put APP_TOKEN

# 3. Deploy lên Cloudflare Workers (miễn phí 100,000 req/ngày)
npx wrangler deploy
```

## Endpoints

- `GET /health` → Kiểm tra trạng thái Worker.
- `GET /search?q=Ho+Guom&lat=21.0285&lng=105.8542` (header `X-App-Token`) → Tìm điểm đến tiếng Việt.
- `POST /route` (header `X-App-Token`):
  ```json
  {
    "origin": { "lat": 21.0285, "lng": 105.8542 },
    "destination": { "lat": 21.0268, "lng": 105.8759 },
    "travelMode": "TWO_WHEELER"
  }
  ```
