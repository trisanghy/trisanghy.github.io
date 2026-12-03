# Open Projects — ý tưởng phát triển sau

## Open Media Player
- Ngày ghi nhận: 03/12/2026.
- Trạng thái: backlog / demo macOS; chưa triển khai sản phẩm chính thức.
- Mục tiêu: bộ phát đa phương tiện mạnh như VLC, giao diện hiện đại SwiftUI + AppKit, tối giản, dark mode, thư viện/playlist, điều khiển phát rõ ràng.
- Demo 0.1: macOS ARM64, AVFoundation/AVKit để kiểm tra giao diện, mở tệp, URL, playlist, điều khiển và lịch sử phiên. Không tuyên bố tương thích codec VLC.
- Giai đoạn sau: tích hợp VLCKit/libVLC (LGPL, kiểm tra license và đóng gói thư viện ARM64); phụ đề/track âm thanh, EQ, tăng tốc phần cứng, streaming, PiP/AirPlay, AI phụ đề tùy chọn. Đánh giá tương thích thực tế, không hứa parity trước khi test.
- Repo riêng dự kiến: trisanghy/open-media-player. Tạm lưu demo trên nhánh experiment/open-media-player-demo, không sửa trang chủ, không tạo Stable, không lập lịch triển khai mới.

- Demo 0.2: chuyển backend sang VLCKit 3.7.3 chính thức; kiểm tra phát MKV tổng hợp trên CI macOS. Chưa phát hành DMG chứa VLCKit ra public trước khi kiểm tra nghĩa vụ phân phối mã nguồn và giấy phép.

- Preview 0.3: local opt-in folder scan with saved paths, startup rescan, category library (video/music/photos/playlists/IPTV), M3U titles/groups, HLS distinction, remote playlist import, photo viewer, search, favorites, shuffle/repeat. No automatic network playback from scanning. Regression tests added; native validation pending.

- Startup scan: first launch automatically indexes standard Movies, Music, Pictures, Downloads folders; future launches rescan saved paths. Explicit opt-out is retained across restarts; no whole-disk scan. Fix Swift compiler whitespace error in folder picker.

- Preview 0.4: embedded/local cover artwork, online MusicBrainz/CAA and TMDB poster lookup (opt-in and TMDB token); local LRC and LRCLIB timed/plain lyrics with playback sync and offset; matching local subtitle files, OpenSubtitles language/version search and selected download, VLC subtitle attachment. Session-only credentials, no embedded key; real provider tests need credentials. TMDB attribution/license review before release. Added timing/title regression tests.
