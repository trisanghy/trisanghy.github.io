# TriSang — Trang giới thiệu các dự án mã nguồn mở

Nếu bạn đang tìm Open IPTV Pro, hãy xem [sự khác nhau giữa Rust/Tauri Desktop và Electron Desktop](https://github.com/trisanghy/open-iptv-pro/blob/main/docs/DESKTOP_EDITIONS.md) để chọn phiên bản phù hợp. Cả hai đều là phiên bản chính. Trang Releases Latest cung cấp bộ cài Stable đã phát hành, không bao gồm bản Preview.


Đây là nơi mình giới thiệu các dự án công khai, chia sẻ hướng dẫn và liên kết tải ứng dụng. Nếu bạn muốn xem IPTV trực tiếp, hãy mở trình phát theo địa chỉ bên dưới.

- Trang chủ: https://trisanghy.github.io/
- Trình phát: https://trisanghy.github.io/open-iptv-pro/
- Hướng dẫn: https://trisanghy.github.io/open-iptv-pro/huong-dan.html
- Mã nguồn: https://github.com/trisanghy/open-iptv-pro/tree/web/online
- Bộ cài: https://github.com/trisanghy/open-iptv-pro/releases/latest

## Cài đặt/cập nhật ứng dụng — một lệnh

Không cần công cụ ngoài hệ điều hành. Thoát ứng dụng trước khi cập nhật. Script tải Stable đã công bố, kiểm tra SHA-256, cài, tạo shortcut Desktop và mở ứng dụng. Quyền macOS và UAC cần xác nhận thủ công; ưu tiên Stable đúng nền tảng; chỉ dùng bản nhánh đã xác minh nếu chưa có Stable tương thích và có bộ cài nhánh an toàn. Không tự chuyển kênh khi lỗi mạng, checksum hoặc chữ ký.

### Open Media Player

**macOS Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-media-player/experiment/open-media-player-lab/installers/install-latest-stable-mac.sh -o "$p"; /bin/bash "$p"'
```

**Windows CMD / PowerShell**

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-media-player/experiment/open-media-player-lab/installers/install-latest-stable-windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-media-player/releases/latest)

### BOOM Control

**macOS Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/ue-boom-control/main/ue-boom-control/scripts/install-mac-stable.sh -o "$p"; /bin/bash "$p"'
```

[Android / iOS / macOS releases](https://github.com/trisanghy/ue-boom-control/releases)

### Open Clipboard Pro

**macOS Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o "$p"; /bin/bash "$p"'
```

**Windows CMD / PowerShell**

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/open-clipboard-pro/releases/latest)

### Open Awake

**macOS Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_MAC_STABLE.sh -o "$p"; /bin/bash "$p"'
```

**Windows CMD / PowerShell**

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_WINDOWS_STABLE.ps1').Content))"
```

[Stable Releases](https://github.com/trisanghy/keep-screen-on-apps-schedule/releases/latest)

### Open IPTV Pro — Electron

**macOS Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-mac-stable.sh -o "$p"; /bin/bash "$p" electron'
```

**Windows CMD / PowerShell**

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-windows-stable.ps1').Content)) -Edition electron"
```

[Stable Releases](https://github.com/trisanghy/open-iptv-pro/releases/latest)

### Open IPTV Pro — Rust/Tauri

**macOS Terminal**

```bash
/bin/bash -c 'set -e; p=$(mktemp); trap "rm -f \"$p\"" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-mac-stable.sh -o "$p"; /bin/bash "$p" rust'
```

**Windows CMD / PowerShell**

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-windows-stable.ps1').Content)) -Edition rust"
```

[Stable Releases](https://github.com/trisanghy/open-iptv-pro/releases/latest)

**Dùng ngay trên trình duyệt:** [Open IPTV Pro](https://trisanghy.github.io/open-iptv-pro/) không yêu cầu cài đặt. IPTV Studio và phiên bản Tizen hiện được phát triển trong Open IPTV Pro, chưa có bộ cài Stable riêng.

## Website được cập nhật như thế nào?

Nội dung giới thiệu IPTV, ảnh Web và robots lấy từ repository
`trisanghy/open-iptv-pro`, nhánh `web/online` quản lý.
Workflow `.github/workflows/publish-home.yml` lấy bộ tệp từ
**cùng một SHA commit**, kiểm tra canonical, các mục chính và sơ đồ URL,
sau đó thêm danh mục và các trang dự án do repository này quản lý trước
khi triển khai bằng GitHub Pages.

Trang chủ giới thiệu toàn bộ dự án tại / (tiếng Anh) và /vi/
(tiếng Việt). Mỗi dự án có trang riêng:

- [Open Clipboard Pro](https://trisanghy.github.io/projects/open-clipboard-pro/)
- [Open Awake / Keep Screen On](https://trisanghy.github.io/projects/open-awake/)
- [Open IPTV Pro](https://trisanghy.github.io/projects/open-iptv-pro/)

Thêm /vi trước đường dẫn để mở bản tiếng Việt. Nội dung chính, liên kết
và thông tin tìm kiếm có sẵn trong HTML, không cần chờ JavaScript dịch.
Các lựa chọn ngôn ngữ khác trên trang chủ vẫn được giữ lại.
Nội dung đã biên tập nằm ở content/project-pages.json.
Công cụ tools/site_seo.py tạo trang, canonical, hreflang, thông tin chia sẻ
và sitemap. Mỗi lần đồng bộ đều chạy bước này nên nội dung SEO không
bị trang IPTV gốc ghi đè.

Kiểm tra bản dựng bằng python3 tools/check_seo.py --site _site.
Xem [quy trình SEO](docs/SEO.md) trước khi thêm trang hoặc đổi đường dẫn.

Workflow chạy khi đẩy lên `main` của repository này, chạy thủ công,
và theo lịch phút 07/37 mỗi giờ. GitHub có thể trì hoãn lịch; không đồng
bộ tức thì. Không cần PAT, không truy cập dữ liệu IPTV riêng tư.

## Thiết lập website lần đầu

Repository cần tồn tại tại `trisanghy/trisanghy.github.io`, là repository
**Public**, nhánh mặc định `main`. Gói `openiptv-user-homepage.zip`
do GitHub Actions nhánh `web/online` tạo có sẵn `index.html`,
`robots.txt`, `sitemap.xml`, `.github/workflows/publish-home.yml`.
Workflow cố gắng tự kích hoạt Pages bằng `enablement: true`; nếu chính
sách tài khoản từ chối, bật Pages Source = GitHub Actions trong Settings.

Dự án `trisanghy/open-iptv-pro` tiếp tục xuất bản trình phát ở
`/open-iptv-pro/` mà không thay thế `index.html` bằng trang giới thiệu.

Google có thể thu thập dữ liệu qua sitemap nhưng không bảo đảm lập chỉ mục.
Người dùng tự chịu trách nhiệm đối với playlist/nội dung mình có quyền xem.


Bootstrap: repository activated on 2026-11-19; website managed by `web/online`.

## Danh mục dự án tự động

`tools/project_catalog.py` tạo khu vực `#du-an` trên trang chủ sau khi lấy bản IPTV gốc. Mỗi lần workflow chạy, danh sách repository công khai đang hoạt động của `trisanghy`, release Stable chính thức, bản thử nghiệm gần nhất và ba commit mới nhất trên nhánh mặc định được cập nhật từ GitHub. Repo mới tự xuất hiện; repo riêng tư, lưu trữ, vô hiệu hóa, chính repo trang chủ và hai repo loại trừ `iptv-studio`, `open-iptv-pro-tizen` không được đưa vào danh mục. `projects.json` lưu snapshot công khai. Link tải Stable chỉ xuất hiện nếu GitHub xác nhận release không phải draft/prerelease. Không công bố link launcher thử nghiệm riêng. Các nhánh Positron/Swift tiếp tục có changelog riêng, đồng bộ như trước. Thay đổi dữ liệu được xuất bản theo lịch phút 07/37; nếu GitHub API lỗi thì dùng snapshot đã kiểm tra và tiếp tục loại trừ hai repo trên. Không chỉnh sửa source của các ứng dụng khác. Tự kiểm tra overlay bằng `python3 tools/project_catalog.py --self-test`.

## Kiểm toán Stable

Ba dự án công khai có lệnh cài/cập nhật macOS qua Terminal ngay trên thẻ dự án và trên Release hiện hành. [Open Clipboard Pro](https://github.com/trisanghy/open-clipboard-pro/releases/latest) · [Keep Screen On](https://github.com/trisanghy/keep-screen-on-apps-schedule/releases/latest) · [Open IPTV Pro](https://github.com/trisanghy/open-iptv-pro/releases/latest).

Workflow [Audit published Stable installers](https://github.com/trisanghy/trisanghy.github.io/actions/workflows/stable-audit.yml) tải các gói Stable đã công bố, kiểm tra SHA-256 và kiểm tra bộ asset Windows/macOS của Open Media Player, Open Clipboard Pro, Open IPTV Pro và Keep Screen On. Smoke test macOS là chẩn đoán vì DMG ad-hoc có thể bị runner sạch từ chối; kết quả asset/checksum mới là kiểm tra bắt buộc. Kết quả thực tế xem trên Actions. Không thay đổi tag, release hay tệp phát hành.
