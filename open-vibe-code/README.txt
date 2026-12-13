OPEN VIBE CODE 0.14.0 — BẢN THỬ NGHIỆM

WINDOWS (64-bit): mở OpenVibeCode.exe. Không cần quyền Administrator.
MAC (Intel hoặc Apple Silicon): giải nén ZIP, mở Open Vibe Code.app. Ứng dụng chưa được Apple notarize hoặc ký Developer ID, nên hệ điều hành có thể chặn. Chỉ mở nếu bạn tin cậy tệp và mã nguồn. Không tắt cơ chế bảo mật toàn hệ thống. Nếu macOS không cho mở, có thể tự build từ mã nguồn.

Lần đầu: ứng dụng kiểm tra OpenCode CLI hiện có, nếu không có bản tương thích sẽ tải Node.js 22 LTS từ nodejs.org, kiểm SHA-256, rồi cài @opencode/cli từ npm vào thư mục dữ liệu riêng. Cần internet. Nếu lỗi, bấm Thử lại. Không cần Node cài sẵn. Cửa sổ ứng dụng sử dụng Edge/Chrome hoặc trình duyệt mặc định. Đóng cửa sổ không nhất thiết kết thúc tiến trình; bấm Thoát ứng dụng.

1. Chọn thư mục mã nguồn tin cậy (không chọn cả ổ đĩa / home).
2. Chọn model cloud miễn phí hoặc model Ollama/LM Studio đã chạy trên máy. Model mặc định DeepSeek V4.1 Flash Free. Cloud có thể đổi giá, hạn mức hoặc yêu cầu kết nối tài khoản. Không đảm bảo luôn miễn phí. Không tự đổi local sang cloud. Để dùng offline, cài Ollama hoặc LM Studio riêng, tải model hỗ trợ tool calling, chạy local server, nhấn nút quét.
3. Gõ lỗi hoặc yêu cầu. Có thể gửi ảnh / log (tối đa 3 tệp, 5 MB mỗi tệp, tổng 12 MB). Model cần hỗ trợ ảnh để đọc ảnh. Enter gửi, Shift+Enter xuống dòng.
4. Agent chạy với --auto, tự đọc, sửa, chạy lệnh, kiểm thử; xem nhật ký bên dưới. Bấm nút vuông để dừng. Chỉ chạy một tác vụ một lần.
5. Nếu Git có sẵn và đang ở main/master/lab hoặc detached HEAD, chương trình thử tạo nhánh vibecode/... trước khi gửi yêu cầu. Nếu không tạo được, dừng. Agent nhận hướng dẫn không push, không force-push, chỉ commit khi người dùng yêu cầu. Đây là hướng dẫn, không phải sandbox hay bảo đảm chống sửa ngoài dự án. Agent có quyền người dùng hiện tại; chỉ chạy với dự án tin cậy, nên sao lưu trước. Cloud có thể nhận nội dung mã nguồn; không đưa bí mật vào chat.

Kiểm thử: Go test và go vet; biên dịch chéo Windows x64/macOS arm64/x64; backend Linux với CLI giả lập đã qua kiểm tra xác thực, cấu hình, gửi, tệp, đọc sự kiện, lịch sử phiên, đổi giao diện, chat mới. JavaScript syntax check, giao diện sáng/tối kiểm tra với dữ liệu giả lập trong Chromium. Chưa chạy thực tế trên Windows/macOS, chưa xác minh tải CLI thật, provider cloud hoặc model local vì môi trường build không có kết nối npm. Ảnh giao diện là ảnh chụp giao diện thật với dữ liệu thử, không phải bằng chứng đã kết nối AI thật.

Mã nguồn Go không có thư viện ngoài. Build: go test ./...; go build .
Windows: GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -ldflags="-H windowsgui" -o OpenVibeCode.exe . (cú pháp shell POSIX).
macOS: GOOS=darwin GOARCH=arm64 CGO_ENABLED=0 go build -o OpenVibeCode . (đổi amd64 nếu Intel).

Tài liệu engine: https://opencode.ai/docs/cli/commands/ và https://opencode.ai/docs/models/

v0.2.0: Giao diện workspace sáng/tối, thẻ gợi ý, thanh dự án và composer thiết kế mới. CI chụp 8 trạng thái giao diện trên Windows và macOS bằng fixture giả lập; không phải kết quả chạy AI thật.


v0.3.0: Nút Chạy thử cạnh nút gửi; tự nhận diện Go, Node, Rust, Swift Package; hiển thị tiến độ theo bước, không hiện lệnh. Kết quả dựa trên mã thoát thực tế. Nếu lỗi, nút Kiểm tra, sửa và chạy lại yêu cầu AI sửa rồi tự kiểm tra lại. Không tự cài mọi SDK hệ thống; dự án khác hoặc thiếu bộ công cụ có thể cần trợ lý xử lý. Shortcut Desktop được thử tạo khi mở lần đầu với quyền người dùng. macOS vẫn chưa notarize. Ảnh CI dùng dữ liệu giả lập.


v0.4.0: Thư viện dự án, tạo dự án mới, hàng chờ tối đa 10, tự sửa tối đa 5 vòng sau khi bấm sửa, bản sao mã nguồn tối đa 512 MB / 30.000 tệp mỗi bản (5 bản/dự án, 15 toàn bộ). Không sao lưu thư mục phụ thuộc/cache/symlink; khôi phục tạo bản riêng, không ghi đè. Xuất ZIP mã nguồn, không phải bộ cài. Hàng chờ có tệp đính kèm không tự chạy lại sau khởi động. Chưa triển khai điều khiển từ xa, cài SDK/AI offline, cập nhật ứng dụng tự động, xuất bộ cài đa nền tảng hoặc tự chụp ứng dụng của người dùng.


v0.5.0: Mở trang HTML hoặc tạo và mở tệp chạy Go; xuất tệp chạy Go cho máy hiện tại. Tải kho GitHub HTTPS bằng Git có sẵn (không tự đăng nhập). Chụp toàn màn hình sau 3 giây theo yêu cầu, lưu cục bộ, so sánh hai ảnh. Kiểm tra phiên bản GitHub, không tự thay thế tệp chạy chưa ký. Tự chuyển tối đa 2 lần giữa các AI cloud miễn phí nếu gặp lỗi giới hạn trước khi dùng công cụ hoặc trả lời; không chuyển offline sang cloud. Chưa tự cài toàn bộ SDK, chưa điều khiển điện thoại hay tự cập nhật bộ cài.


v0.6.0: Chế độ Tự động / Nhanh / Suy nghĩ kỹ / Không cần Internet. Chọn Không cần Internet để tự tải bộ Ollama chính thức từ GitHub releases (bắt buộc SHA-256 của asset) và Qwen3 4B hoặc 8B theo RAM, chạy trên loopback, một model, một yêu cầu đồng thời. Cần mạng khi cài lần đầu; chưa kiểm thử trực tiếp tải model và GPU trên máy thật. Không tự chuyển offline sang cloud. Trợ lý có thể chạy các lệnh dự án nên không phải sandbox mạng. Cập nhật app chỉ kiểm tra phiên bản, chưa tự thay thế tệp thực thi. Chưa có điều khiển từ điện thoại hoặc tự cài toàn bộ SDK hệ thống.


v0.7.0: Tự tải Go chính thức khi thiếu (kiểm SHA-256, cài trong thư mục dữ liệu, không cần admin); tự chuẩn bị Node.js cho dự án web. Tự chạy thử và sửa lại tối đa 5 vòng sau khi AI dùng công cụ với dự án nhận diện được; có ô tắt Tự chạy thử. Không tự lặp sửa khi thiếu SDK hoặc không nhận diện được dự án. Xuất Go: EXE Windows hoặc .app và DMG macOS (ad-hoc, chưa notarize); web: ZIP từ dist/build đã có index.html. Không hỗ trợ mọi loại ứng dụng hoặc xuất Android. Chưa tự kiểm thử tải SDK qua mạng hoặc thực thi bộ cài trên máy thật.


v0.8.0: Biểu tượng riêng cho Desktop Windows và bundle macOS; launcher theo phiên bản để không mở nhầm bản cũ. Thanh thao tác rút gọn và Công cụ khác. CI có bài kiểm tra tạo một dự án Go thật, chạy kiểm thử thành công rồi chủ động gây lỗi để xác nhận trạng thái thất bại không báo 100%. Chưa kiểm thử shortcut trên Desktop thật, không tự cài bộ công cụ Xcode/Android/Rust; chưa có điều khiển từ xa và cập nhật bộ cài tự động.


v0.9.0: Điều khiển điện thoại qua Tailscale đã kết nối. Chỉ mở trên IP riêng Tailscale, token ngẫu nhiên mỗi lần bật, ghép với đúng dự án. Không chia sẻ API chính, không có truy cập tệp/thay đổi cấu hình từ xa. Tailscale phải cài/đăng nhập trước; chưa kiểm thử thiết bị thật. Liên kết HTTP đi qua mạng riêng được Tailscale mã hóa; không dùng trên mạng công cộng. Không chia sẻ link.


v0.10.0: Kênh prerelease ovc-v* riêng trên GitHub, chỉ phát hành sau CI Windows/macOS thành công. Tự kiểm tra khi mở; bấm Cập nhật ngay để tải ZIP, kiểm tra SHA-256 do GitHub công bố và mở bản mới. Không cập nhật trong khi làm việc. Không phải chứng chỉ nhà phát hành độc lập; Mac chưa notarize, Windows chưa Authenticode. Giữ bản cũ trên máy. Chưa kiểm thử cập nhật giữa hai máy thật.


v0.11.0: Tự chuẩn bị Rust khi thấy Cargo.toml, dùng rustup-init chính thức và SHA-256, không sửa PATH hệ thống. Cần C++ Microsoft trên Windows hoặc công cụ Apple trên Mac; không tự chấp nhận điều khoản hay nâng quyền. Chưa kiểm thử tải rustup thật.


v0.12.0: Android Gradle dự án app hoặc thư mục android/ (Capacitor). Tự tải Java 17 Temurin và Android command-line tools chính thức, kiểm SHA-256, cài platform-tools, nền tảng compileSdk và build-tools sau khi người dùng xác nhận điều khoản. Chạy assembleDebug và testDebugUnitTest. Chưa kiểm thử tải SDK thật; dự án khác cấu trúc, SDK/NDK hoặc Java khác có thể cần thêm cấu hình.


v0.13.0: Nhận diện dự án Apple, kiểm tra Xcode first launch, dùng DEVELOPER_DIR cục bộ, mở App Store/Xcode hoặc yêu cầu Command Line Tools nếu thiếu. Có nút tải thành phần iOS bằng xcodebuild -downloadPlatform iOS khi Xcode đã sẵn sàng. C++ Windows mở trang Microsoft nếu thiếu. Không tự chấp nhận điều khoản, đăng nhập hoặc nâng quyền. Chưa hỗ trợ chọn scheme/build mọi dự án Xcode.


v0.14.0: Kiểm tra kết nối AI thật trên máy đang chạy, gửi chuỗi ngẫu nhiên từ thư mục trống với model đã chọn, không gửi mã nguồn/lịch sử, không tự cho phép công cụ. Chỉ báo thành công nếu nhận đúng phản hồi JSON. CI chạy kiểm tra mạng OpenCode thật riêng trên Windows/macOS; lỗi dịch vụ ngoài không chặn đóng gói. Chưa có quyền chạy trên máy cá nhân người dùng.


v0.15.0: Telegram bot riêng, long polling HTTPS, không mở cổng, token chỉ trong RAM. Ghép bằng liên kết ngẫu nhiên hết hạn 5 phút và xác nhận tài khoản trên máy tính. Chỉ tin nhắn riêng từ đúng ID và dự án đã ghép. /status /build /repair /stop, gửi yêu cầu thường. Không tự đổi webhook bot khác, không ghi token, không nhận file hay lệnh shell riêng. Cần nhập token BotFather và thử với bot thật; Telegram không phải kênh offline.


v0.16.0: Thông báo kết thúc lượt xử lý hoặc build, không tự gửi nhật ký/mã nguồn. /result lấy phản hồi văn bản gần nhất theo yêu cầu; /queue đếm hàng chờ. Không tự phát lại yêu cầu Telegram cũ quá 5 phút. Thông báo chỉ cho dự án và tài khoản đã duyệt; mất kết nối có thể bỏ lỡ thông báo.


v0.17.0: Xuất ứng dụng Android: chạy assembleDebug, tìm APK debug trong thư mục đầu ra Gradle, kiểm cấu trúc ZIP/manifest, sao chép vào thư mục xuất và mở thư mục. Không phải xác minh chữ ký APK hoặc bản release; chưa kiểm thử dự án Android thật trên máy cá nhân.


v0.18.0: Hàng chờ FIFO theo từng cuộc trò chuyện/dự án, có nút bỏ từng yêu cầu và thông báo nếu tệp đính kèm mất. Không bị chặn bởi yêu cầu dự án khác. Khóa gửi trong khi yêu cầu HTTP đang gửi để tránh gửi trùng; giữ nội dung mới gõ. Không tự chạy hàng chờ cũ sau khởi động lại.


v0.18.1: Sửa lỗi CI xuất APK trên macOS/Windows do hệ thống chuẩn hóa đường dẫn. Kiểm tra đường dẫn tuyệt đối của thư mục gốc rồi xác minh kết quả nằm bên trong dự án; không cho phép liên kết ra ngoài. Thêm kiểm thử hồi quy.


v0.19.0: Hiện model được chọn dưới ô gửi; lưu model được yêu cầu theo từng câu trả lời và cập nhật khi fallback. Chỉ gọi là model phản hồi khi sự kiện có modelID/providerID, không suy đoán model lịch sử.


v0.20.0: Lưu token do OpenCode báo qua step_finish và hiển thị dưới câu trả lời, thống kê lịch sử trong Lượng AI đã dùng. Không suy đoán hạn mức còn lại hoặc cộng các loại token có thể chồng lặp.


v0.21.0: Phát hiện giới hạn từ sự kiện lỗi AI/stderr sau khi tiến trình AI đã mở; không coi lỗi tải SDK là giới hạn AI. Giữ yêu cầu chưa xong trong lịch sử theo cuộc trò chuyện, có nút Tiếp tục, Dùng AI trên máy và Bỏ yêu cầu. Không tự chạy lại khi đã dùng công cụ hoặc trả lời dở. Đổi model lúc tiếp tục tạo session mới; kiểm tra trạng thái dự án trước khi làm tiếp. Tệp đính kèm cần gửi lại nếu khởi động lại. Lượt tự sửa build bị giới hạn vẫn cần chạy lại từ popup build. Không tự chuyển dữ liệu sang cloud.


v0.22.0: Tự cập nhật danh sách OpenCode từ https://opencode.ai/inference/v1/models, lọc chat hỗ trợ công cụ, giá input/output rõ ràng bằng 0, không có cache giá dương hoặc multipliers. Cache 10 phút. Trước lượt cloud phải xác minh danh sách; nếu không xác minh được thì dừng thay vì chọn model có thể tính phí. Danh sách mặc định chỉ là lựa chọn ban đầu; không đảm bảo provider còn cấp truy cập miễn phí. Không tự chuyển model local sang cloud.


Cài/cập nhật Windows bằng PowerShell (cùng một lệnh):
irm https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/experiment/open-vibe-code/open-vibe-code/install.ps1 | iex
Trình cài chọn bản phát hành OVC mới nhất có SHA256, xác thực, cài theo phiên bản và tạo shortcut Desktop. Thoát phiên đang chạy trước khi cập nhật. Không yêu cầu Administrator mặc định.


v0.23.0: Cửa sổ ứng dụng riêng dùng WebView2 trên Windows và WKWebView trên macOS; không tự mở Chrome/Edge. Giữ giao diện HTML, dữ liệu cũ và API loopback xác thực. Đóng cửa sổ sẽ dừng tác vụ và lưu trạng thái. Windows cần WebView2 Evergreen Runtime (thường có sẵn). Link điều khoản và Telegram mở riêng qua API được giới hạn. CI kiểm tra thực tế cửa sổ hệ thống bằng bản đã build, không dùng ảnh giả lập cho bước smoke test.


v0.23.1: CI v0.23.0 đã render giao diện WebView2 thành công nhưng không thoát trong 15 giây. Chuyển smoke test Windows sang WM_CLOSE qua thread cửa sổ, sử dụng đường đóng cửa sổ thực tế và tiếp tục yêu cầu tiến trình thoát thành công trước khi phát hành.


v0.24.0: Thay toàn bộ icon ký tự của giao diện desktop và điều khiển điện thoại bằng SVG inline, cùng viewBox 24, nét tròn, màu currentColor, geometricPrecision; không dùng font emoji hoặc ảnh bitmap cho icon UI. Giữ nguyên văn bản người dùng/AI. Có kiểm tra SVG cho welcome/chat/build và ảnh HiDPI 2x trong CI. Icon hệ điều hành ICO/ICNS vẫn là định dạng native bắt buộc.


v0.25.0: Thiết lập ban đầu tự chạy trước khi nhận yêu cầu, kiểm tra Node/OpenCode, Go, Git, bảng giá và kết nối AI thật (tối đa 3 model). Trên Windows x64 thiếu Git tự tải MinGit chính thức đã xác minh SHA256; Go/Git có cảnh báo riêng nếu không cài được. Android/Rust/Xcode tiếp tục chuẩn bị theo dự án. Hộp lỗi hiển thị nguyên nhân và chi tiết kỹ thuật; không chỉ báo Có lỗi. CI live-ai kiểm thử chính luồng thiết lập với thư mục dữ liệu mới. Không cấp quyền quản trị ngầm.


v0.25.1: Bỏ qua từng model có schema giá chưa hỗ trợ, không làm hỏng cả danh sách. Không chọn model chưa xác minh miễn phí. Chặn phát hành nếu smoke test AI thật lỗi.


v0.26.0: Thiết lập đề nghị kết nối GitHub bằng CLI chính thức đã xác minh, cấp repo/workflow qua trang đăng nhập chính thức. Tạo ứng dụng mới ưu tiên kho riêng (có thể bỏ chọn); tạo nhánh vibecode/app, AI làm việc tại máy, nút Lưu mã nguồn và chạy kiểm tra gửi snapshot mã nguồn sau xác nhận. Không dùng token trong lịch sử, không cho agent token qua biến môi trường của CLI; từ chối thông tin xác thực plaintext. Chỉ quản lý kho mới do ứng dụng tạo; không ghi đè thay đổi bên ngoài. Mẫu CI Go/npm có lockfile/HTML cơ bản; các loại khác chưa có mẫu. Bộ lọc bí mật chỉ là phòng ngừa, cần xem mã nguồn trước khi lưu. Không cấp quyền quản trị hệ điều hành.


v0.26.1: Hiện trạng thái và tên tài khoản GitHub rõ ràng. Mở kho có sẵn bằng danh sách hoặc địa chỉ GitHub/GitHub Pages gốc (owner.github.io), tải về thư mục riêng và tạo nhánh làm việc local. Không ghi vào kho cũ. AI được hướng dẫn không quét thư mục người dùng và tự tạo mã nguồn trong dự án trống. Đây là hướng dẫn agent, không phải sandbox hệ điều hành. Danh sách tối đa 100 kho gần nhất, có thể nhập kho khác. Chưa có cơ chế lưu lên kho có sẵn từ bản làm việc này.


v0.27.0: Chọn model trực tiếp dưới ô chat. Cố định model theo cuộc trò chuyện, không tự chuyển khi bị giới hạn; chế độ tự động vẫn được chọn riêng. Ghi nhận lượt thực thi, token do OpenCode báo và trạng thái quan sát gần nhất của mỗi model, kể cả lần fallback; không suy diễn phần trăm/lượt còn lại. Bộ đếm mới bắt đầu từ phiên bản này, không bao gồm ứng dụng khác hay toàn bộ tài khoản. Kiểm tra thực tế từng model qua nút kiểm tra AI hiện có; không tự gửi yêu cầu để đoán hạn mức. Model offline không có quota OpenCode.


v0.28.0: Nút cập nhật tại thanh bên, kiểm tra GitHub mỗi 15 phút. Bật Tự tải và cài phiên bản mới nhất một lần để tự tải; chỉ tự mở lại sau 60 giây không tương tác, không bản nháp/tệp đính kèm, không hộp thoại, tác vụ, hàng chờ, thiết lập hoặc điều khiển từ xa. Cập nhật thủ công giữ hộp thoại mở. Xác minh SHA256 và dung lượng, giữ bản cũ, lưu lịch sử trước khi mở bản mới; không xin quyền admin. Chưa có chữ ký số độc lập Windows hoặc notarization macOS. Tự cập nhật là tùy chọn opt-in. Không tự khẳng định bản mới đã render trên máy người dùng chỉ vì lệnh Start thành công.
