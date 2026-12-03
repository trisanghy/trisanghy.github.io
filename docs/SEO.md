# SEO của TriSang Projects

Trang chủ giới thiệu các ứng dụng của TriSang. Mỗi dự án có nội dung,
tiêu đề, mô tả và URL riêng. Trình phát tại /open-iptv-pro/ vẫn do
repository ứng dụng xuất bản.

| Nội dung | Tiếng Anh | Tiếng Việt |
| --- | --- | --- |
| Trang chủ | / | /vi/ |
| Open Clipboard Pro | /projects/open-clipboard-pro/ | /vi/projects/open-clipboard-pro/ |
| Open Awake / Keep Screen On | /projects/open-awake/ | /vi/projects/open-awake/ |
| Open IPTV Pro | /projects/open-iptv-pro/ | /vi/projects/open-iptv-pro/ |

Hai phiên bản có HTML hoàn chỉnh, canonical trỏ về chính URL đó và
hreflang qua lại. x-default trỏ đến bản tiếng Anh. Ngôn ngữ EN/VI theo URL,
không tự đổi theo trình duyệt hoặc lần truy cập trước. Các ngôn ngữ
tương tác khác trên trang chủ vẫn được giữ nhưng chưa khai báo thành
URL hreflang riêng khi chưa có bản HTML tương ứng.

## Chỉnh sửa và xuất bản

Sửa nội dung tại content/project-pages.json. Chỉ mô tả tính năng đã đối chiếu
với tài liệu hiện tại. Open Awake là tên dự kiến; bộ cài vẫn mang tên
Keep Screen On. Ảnh lưu cùng website, lấy từ bản phát hành và ghi rõ nguồn CI.

Workflow lấy trang IPTV và ảnh từ revision xác minh, chạy project_catalog.py
để cập nhật danh mục, rồi chạy site_seo.py và check_seo.py trước khi lưu
kết quả và triển khai. Vì vậy bản đồng bộ theo lịch không thể tự ghi đè
các sửa đổi SEO bằng trang IPTV cũ.

    python3 tools/site_seo.py --site _site
    python3 tools/check_seo.py --site _site

Chỉnh HTML đã tạo bằng tay sẽ bị thay thế ở lần đồng bộ sau.
Các chỉnh sửa bền vững nằm trong nội dung và công cụ tạo trang.
Tùy chọn --homepage-source cho phép dựng lại từ trang nguồn chưa áp dụng SEO.

## Kiểm tra và theo dõi

Kiểm tra 8 trang EN/VI, H1, tiêu đề/mô tả, canonical, hreflang,
metadata chia sẻ, dữ liệu có cấu trúc, liên kết, ảnh, xác minh Search Console
và trang 404. Sitemap gồm 13 URL: 8 trang EN/VI, trang ủng hộ,
hai nhật ký và hai URL của trình phát Web.

Không thêm ngày cập nhật giả ở mỗi lần chạy theo lịch. Google bỏ qua
priority/changefreq trong sitemap. Trang chủ dùng WebSite/CollectionPage;
trang dự án dùng WebPage, SoftwareSourceCode và BreadcrumbList.
Không tạo điểm hay số lượt đánh giá khi chưa có dữ liệu thật.

Sau triển khai, xác minh HTTP 200 và nội dung sitemap tại URL công khai
trước khi gửi trong Search Console. Không dùng endpoint ping đã ngừng hỗ trợ.
Kiểm tra kỹ thuật đạt không chứng minh Google đã lập chỉ mục hoặc tăng hạng.

Khi đo khả năng tìm thấy, ghi từ khóa, ngày, quốc gia/ngôn ngữ và phạm vi
kết quả đã xem. Phân biệt vị trí quan sát trên trang tìm kiếm với vị trí
trung bình trong Search Console. Không thấy URL qua tìm kiếm site: chưa đủ
để kết luận URL không được lập chỉ mục.

Theo dõi các nhóm truy vấn: Open Clipboard Pro / clipboard manager Mac Windows;
Open Awake / Keep Screen On Apps Schedule; Open IPTV Pro / M3U player Web Mac Windows.
Đối chiếu chỉ mục, hiển thị, nhấp và vị trí trong Search Console sau khi
Google thu thập lại dữ liệu. Không đưa dữ liệu riêng Search Console vào repo.

## Tài liệu tham khảo

- [Tạo và gửi sitemap](https://developers.google.com/search/docs/crawling-indexing/sitemaps/build-sitemap)
- [Các phiên bản ngôn ngữ](https://developers.google.com/search/docs/specialty/international/localized-versions)
- [Dữ liệu phần mềm](https://developers.google.com/search/docs/appearance/structured-data/software-app)
