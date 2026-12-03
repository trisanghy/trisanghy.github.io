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

## Bất biến đồng bộ Open Media Player (03/12/2026)
- macOS ARM64 SwiftUI + VLCKit và Windows x64 WPF + LibVLCSharp cùng phát triển trên nhánh experiment/open-media-player-demo.
- Mỗi thay đổi tính năng, UI hoặc sửa lỗi phải cập nhật/đối chiếu cả hai nền tảng trong cùng vòng. Không tuyên bố đồng bộ nếu một bên chưa triển khai hoặc chưa kiểm thử.
- Cùng version và contract hành vi. CI bắt buộc build/test cả macOS và Windows; ghi rõ kết quả riêng, lưu ảnh thực tế nếu có. Không phát hành Stable/Latest nếu chưa có lệnh riêng.
- Windows self-contained, không yêu cầu người dùng cài .NET hoặc VLC riêng; không phân phối binary VLC trước khi audit giấy phép.
- Bản Windows 0.4 mới: local library, M3U/HLS, stream, favorites, photos, lyrics, artwork, subtitle selector. Các khác biệt (tự tìm phụ đề nền, poster UI, format ảnh tùy codec, HTTP playlist, native screenshot) cần khép trước khi xác nhận parity.

- 0.5: ask on first installed launch before changing media associations. macOS uses NSWorkspace supported API for content types; Windows registers per-user capabilities then opens Default Apps settings. Never override Windows UserChoice. Temporary macOS mounted preview does not ask; settings allow retry. File-open handling added. Also repair subtitle UI type-checking and Windows ambiguous MediaPlayer import. Both CI jobs required.

- 0.6 localization: shared catalog.json (offline) for Swift/WPF; English default, saved choice, language selector in header, app-owned labels/status/default prompts localized. Adopt Open IPTV Pro base languages en,vi,es,pt-BR,zh-CN,th,lo,km; incomplete languages are kept as drafts, never selectable until catalog coverage gate passes. Native OS dialogs/error strings and media/provider content retain their original language. Additional languages and full UI screenshot QA pending.

- CI priority: macOS build/playback/preview packaging runs before Windows; Windows still runs after the Mac job completes, even if Mac fails. Both platform results and locale gate required for parity. Mac playback now waits for the drawable to be attached to a real window before starting, with smoke diagnostics.

- 0.7: home library tile grid, saved local playback history, continue watching (seek on ready), accent-insensitive search including Vietnamese đ, background scan refresh every 60 seconds (opt-out), five native themes, shared localization keys. Mac video now uses VLCKit VLCVideoView and CI tests software decode with H.264 MKV; output still must be confirmed, no fake pass. Artwork thumbnails/poster cache, TV seasons, AI, cast, NAS and sync are separate follow-up features. Mac CI first; both platforms required.
