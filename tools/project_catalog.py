#!/usr/bin/env python3
"""Public project directory overlay for the root Pages site.

The IPTV homepage upstream remains untouched. All project metadata comes from
public GitHub endpoints; private, archived, disabled and homepage repos excluded.
"""
import argparse
import html
import json
import os
from pathlib import Path
import re
import urllib.error
import urllib.parse
import urllib.request

OWNER = "trisanghy"
API = "https://api.github.com"
ROOT = OWNER + ".github.io"
EXCLUDED = frozenset({"iptv-studio", "open-iptv-pro-tizen"})
KNOWN = {
    "open-clipboard-pro": ("Open Clipboard Pro", "macOS · Windows",
        "Sao chép trên Mac, dán trên Windows hoặc ngược lại. Tìm lại nội dung đã sao chép và chuyển văn bản, ảnh, tệp nhỏ giữa hai máy qua Wi-Fi/LAN. Chỉ cần ghép đôi một lần bằng mã 6 số.",
        "Copy on your Mac and paste on your PC, or the other way around. Find earlier clipboard entries and share text, images and small files over your local network. Pair your devices once with a six-digit code.",
        "clipboard", "https://github.com/trisanghy/open-clipboard-pro/blob/main/docs/LAN-PAIRING.md"),
    "keep-screen-on-apps-schedule": ("Keep Screen On – Apps Schedule", "macOS · Windows",
        "Giữ màn hình sáng đến khi bạn hoàn thành công việc. Đặt lịch mở hoặc đóng ứng dụng, cho máy ngủ, tắt máy hay khởi động lại. Viết bằng Swift và Go, không cần Electron.",
        "Keep the screen awake and schedule app launches, closures, sleep, shutdown or restart. Native Swift/Go, no Electron.",
        "clock", None),
    "open-media-player": ("Open Media Player", "macOS · Windows",
        "Nghe nhạc lossless, xem video bằng libVLC, duyệt ảnh và phát IPTV/HLS trong một ứng dụng native. Có lời bài hát đồng bộ, Spectrum, trình chiếu, PiP và phát trên TV.",
        "Play lossless music, libVLC video, photos and authorized IPTV/HLS in one native app, with synchronized lyrics, visualizers, slideshows, PiP and TV output.",
        "tv", "https://github.com/trisanghy/open-media-player#readme"),
    "open-iptv-pro": ("Open IPTV Pro", "Web · macOS · Windows · Mobile",
        "Trình phát IPTV/M3U mã nguồn mở với hai bản Desktop chính ngang hàng: Rust/Tauri (gọn nhẹ, WebView hệ thống) và Electron (Chromium tích hợp).",
        "Open-source IPTV/M3U player with two equal primary desktop editions: Rust/Tauri (lightweight system WebView) and Electron (bundled Chromium).",
        "tv", "https://trisanghy.github.io/open-iptv-pro/"),
    "ue-boom-control": ("BOOM Control", "macOS · Android · iOS", "Điều khiển loa BOOM; tải đúng nền tảng.", "Control BOOM speakers; choose your platform.", "tv", "https://github.com/trisanghy/ue-boom-control#readme"),
}
ORDER = list(KNOWN)
MAC_INSTALL_COMMANDS = {
    "ue-boom-control": "/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/ue-boom-control/main/ue-boom-control/scripts/install-mac-stable.sh -o \"$p\"; /bin/bash \"$p\"'",
    "open-media-player": "/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-media-player/experiment/open-media-player-lab/installers/install-latest-stable-mac.sh -o \"$p\"; /bin/bash \"$p\"'",
    "open-iptv-pro": "/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-mac-stable.sh -o \"$p\"; chmod u+x \"$p\"; /bin/bash \"$p\"'",
    "open-clipboard-pro": "/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o \"$p\"; chmod u+x \"$p\"; /bin/bash \"$p\"'",
    "keep-screen-on-apps-schedule": "/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_MAC_STABLE.sh -o \"$p\"; chmod u+x \"$p\"; /bin/bash \"$p\"'"
}
WINDOWS_INSTALL_COMMANDS = {
    "open-media-player": "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-media-player/experiment/open-media-player-lab/installers/install-latest-stable-windows.ps1').Content))\"",
    "open-iptv-pro": "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-windows-stable.ps1').Content)) -Edition electron\"",
    "open-clipboard-pro": "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))\"",
    "keep-screen-on-apps-schedule": "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_WINDOWS_STABLE.ps1').Content))\""
}
RUST_WINDOWS_COMMAND = "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-windows-stable.ps1').Content)) -Edition rust\""
TERMINAL_LABELS = {
    "Bản Lab thử nghiệm, chưa có Stable.": "Experimental Lab build, not Stable.",
    "Mac Apple Silicon: build từ mã nguồn mới nhất; có thể cần công cụ phát triển Apple và xác nhận quyền hệ thống.": "Apple Silicon Mac: builds latest source; Apple developer tools and system approval may be required.",
    "Windows x64: tải bản CI mới nhất đã qua kiểm thử Windows, xác minh SHA-256, cài và mở app. Nếu chưa có token GitHub, tải ZIP qua trình duyệt rồi nhập đường dẫn.": "Windows x64: installs and opens the latest tested Windows CI build after SHA-256 verification. Without a GitHub token, download the ZIP in the browser and enter its path.",

    "Cài / cập nhật Mac": "Install / update Mac",
    "Cài / cập nhật Windows": "Install / update Windows",
    "Đóng": "Close",
    "Cài / cập nhật Windows bằng CMD / PowerShell": "Install / update Windows via CMD / PowerShell",
    "Thoát ứng dụng cũ, mở CMD hoặc PowerShell, dán lệnh rồi nhấn Enter.": "Quit the old app, open CMD or PowerShell, paste the command and press Enter.",
    "Tạo shortcut Desktop, mở ứng dụng; xác nhận UAC nếu được hỏi. Không cần cài thêm công cụ.": "Creates a desktop shortcut and launches; approve UAC if prompted. No extra tools required.",
    "Electron — Windows": "Electron — Windows",
    "Rust/Tauri — Windows": "Rust/Tauri — Windows",
    "Rust/Tauri — macOS": "Rust/Tauri — macOS",
    "Electron — macOS": "Electron — macOS",
    "Rust ưu tiên gói phù hợp trong các bản phát hành Stable.": "Rust prefers compatible published Stable packages.",
    "Cài / cập nhật Mac bằng Terminal": "Install / update Mac via Terminal",
    "Sao chép lệnh": "Copy command",
    "Thoát ứng dụng cũ, mở Terminal, dán lệnh rồi nhấn Enter.": "Quit the old app, open Terminal, paste the command and press Enter.",
    "Tự tải Stable mới nhất, xác minh SHA-256, cài và mở ứng dụng.": "Downloads the latest Stable, verifies SHA-256, installs and opens the app.",
    "Quyền Trợ năng hoặc Giám sát đầu vào phải được xác nhận trong Cài đặt hệ thống.": "Accessibility or Input Monitoring permission must be approved in System Settings."
}
TERMINAL_STYLE = ".project-install-actions{display:grid;grid-template-columns:1fr 1fr;gap:8px;border-top:1px solid var(--border);padding-top:12px}.project-install-actions .btn{min-height:44px;padding:9px;font:inherit;font-size:12px;cursor:pointer;white-space:normal;text-align:center}.project-terminal{box-sizing:border-box;position:fixed;inset:0;margin:auto;width:min(680px,calc(100% - 32px));max-width:680px;max-height:calc(100vh - 32px);max-height:calc(100dvh - 32px);overflow:auto;overscroll-behavior:contain;padding:24px;border:1px solid #414966;border-radius:20px;background:#141d2e;color:#eef1fb;box-shadow:0 24px 90px #0009;min-width:0}.project-terminal:not([open]){display:none}.project-terminal::backdrop{background:#050812b8;backdrop-filter:blur(5px)}.project-modal-head{display:flex;align-items:flex-start;justify-content:space-between;gap:16px;margin-bottom:14px}.project-modal-head h3{font-size:20px;line-height:1.3;margin:0 0 5px;color:#f5f3ff}.project-modal-head small{color:#b7c1d4;font-size:13px}.project-modal-close{border:1px solid #414966;background:#202a3d;color:#eef1fb;border-radius:11px;width:40px;height:40px;flex:none;font-size:23px;cursor:pointer}.project-terminal code{display:block;white-space:pre-wrap;overflow-wrap:anywhere;user-select:text;padding:12px;margin:9px 0;background:#0d1322;border:1px solid #30394e;border-radius:10px;font-size:12px;color:#eef1fb}.project-terminal p{font-size:13px;line-height:1.6;margin:8px 0;color:#b7c1d4;flex:none}.project-terminal .btn{font:inherit;font-size:13px;cursor:pointer;min-height:44px;padding:9px 14px}.project-command{margin:12px 0;padding:12px;border:1px solid #30394e;border-radius:12px;background:#101827}.project-command strong{color:#ddd3ff}.project-terminal-output{font-size:12px;margin-left:8px;color:#a6e5bc}body.project-modal-open{overflow:hidden}@media(max-width:540px){.project-terminal{width:calc(100% - 20px);max-height:calc(100dvh - 20px);padding:16px;border-radius:16px}.project-modal-head h3{font-size:18px}.project-command{padding:10px}}"
TERMINAL_COPY = "<script id=\"project-terminal-copy\">\ndocument.addEventListener('click',async function(e){\n const target=e.target;\n if(!(target instanceof Element))return;\n const opener=target.closest('button[data-project-modal]');\n if(opener){\n  const dialog=document.getElementById(opener.dataset.projectModal);\n  if(dialog && !dialog.open){\n   dialog.showModal();document.body.classList.add('project-modal-open');\n   dialog.addEventListener('close',()=>{document.body.classList.remove('project-modal-open');opener.focus({preventScroll:true})},{once:true});\n  }\n  return;\n }\n const close=target.closest('button[data-project-modal-close]');\n if(close){close.closest('dialog').close();return}\n if(target.matches('dialog.project-terminal')){\n  const rect=target.getBoundingClientRect();\n  if(e.clientX<rect.left||e.clientX>rect.right||e.clientY<rect.top||e.clientY>rect.bottom)target.close();\n  return;\n }\n const b=target.closest('button[data-project-terminal-copy]');if(!b)return;\n const panel=b.closest('.project-command'),code=panel.querySelector('code'),status=panel.querySelector('.project-terminal-output');\n try{\n  if(navigator.clipboard && window.isSecureContext){try{await navigator.clipboard.writeText(code.textContent)}catch(err){fallback()}}else{fallback()}\n  status.textContent='✓';status.setAttribute('aria-label','Copied');\n }catch(err){const r=document.createRange();r.selectNodeContents(code);const s=window.getSelection();s.removeAllRanges();s.addRange(r);status.textContent='⌘C / Ctrl+C'}\n function fallback(){const a=document.createElement('textarea');a.value=code.textContent;a.style.position='fixed';a.style.opacity='0';panel.append(a);a.select();try{if(!document.execCommand('copy'))throw Error('copy unavailable')}finally{a.remove();b.focus({preventScroll:true})}}\n});\n</script>"

ICONS = {
    "clipboard": '<rect x="5" y="5" width="14" height="16" rx="2"/><rect x="9" y="3" width="6" height="4" rx="1"/><path d="M8 11h8M8 15h8"/>',
    "clock": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    "tv": '<rect x="3" y="4" width="18" height="13" rx="2"/><path d="M8 21h8m-4-4v4"/>',
    "layers": '<path d="m12 3 9 5-9 5-9-5 9-5Zm-9 9 9 5 9-5M3 16l9 5 9-5"/>',
    "code": '<path d="m9 6-6 6 6 6m6-12 6 6-6 6m-2-15-2 18"/>',
}
LABELS = {
    "Dự án": "Projects",
    "Các dự án mã nguồn mở": "Open-source projects",
    "Kho dự án luôn cập nhật": "Live project directory",
    "Khám phá ứng dụng desktop, công cụ IPTV và các dự án đang phát triển. Phiên bản và lịch sử cập nhật được lấy từ GitHub.": "Explore desktop apps, IPTV tools and projects in development. Releases and recent changes are synchronized from GitHub.",
    "Bản Stable": "Stable release",
    "Chưa có Stable": "No stable release yet",
    "Bản thử nghiệm": "Preview",
    "Chưa có bản phát hành": "No release yet",
    "Cập nhật gần đây": "Recent changes",
    "Xem mã nguồn": "Source code",
    "Xem lịch sử cập nhật": "View commit history",
    "Tải Stable": "Download stable",
    "Hướng dẫn": "Guide",
    "Mở Web": "Open Web",
    "Các nhánh nghiên cứu IPTV": "IPTV research branches",
    "Nhật ký Positron": "Positron changelog",
    "Nhật ký Swift Lab": "Swift Lab changelog",
    "Chỉ giới thiệu bản thử nghiệm qua mã nguồn và changelog, không quảng bá là Stable.": "Research builds are documented through source and changelogs, not advertised as stable releases.",
    "Toàn bộ repository công khai": "All public repositories",
}
EXTRA = {
    "zh": ["项目","开源项目","实时项目目录","稳定版","尚无稳定版","预览版","尚无发布","最近更新","查看源码","提交记录","下载稳定版"],
    "ja": ["プロジェクト","オープンソースプロジェクト","最新のプロジェクト一覧","安定版","安定版なし","プレビュー","リリースなし","最近の変更","ソースコード","コミット履歴","安定版を取得"],
    "ko": ["프로젝트","오픈 소스 프로젝트","최신 프로젝트 목록","안정판","안정판 없음","미리 보기","릴리스 없음","최근 변경","소스 코드","커밋 기록","안정판 다운로드"],
    "fr": ["Projets","Projets open source","Catalogue actualisé","Version stable","Pas encore de version stable","Aperçu","Aucune version","Modifications récentes","Code source","Historique des commits","Télécharger la version stable"],
    "de": ["Projekte","Open-Source-Projekte","Aktuelles Projektverzeichnis","Stabile Version","Noch keine stabile Version","Vorschau","Keine Veröffentlichung","Letzte Änderungen","Quellcode","Commit-Verlauf","Stabile Version laden"],
    "es": ["Proyectos","Proyectos de código abierto","Catálogo actualizado","Versión estable","Aún sin versión estable","Vista previa","Sin publicación","Cambios recientes","Código fuente","Historial de cambios","Descargar estable"],
    "ru": ["Проекты","Проекты с открытым кодом","Актуальный каталог","Стабильная версия","Стабильной версии пока нет","Предварительная версия","Нет релизов","Недавние изменения","Исходный код","История коммитов","Скачать стабильную версию"],
}
EXTRA_KEYS = ["Dự án","Các dự án mã nguồn mở","Kho dự án luôn cập nhật","Bản Stable","Chưa có Stable","Bản thử nghiệm","Chưa có bản phát hành","Cập nhật gần đây","Xem mã nguồn","Xem lịch sử cập nhật","Tải Stable"]

def api(path, missing=False):
    token = os.environ.get("GITHUB_TOKEN", "")
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "trisanghy-public-projects"}
    if token:
        headers["Authorization"] = "Bearer " + token
    try:
        with urllib.request.urlopen(urllib.request.Request(API + path, headers=headers), timeout=25) as response:
            return json.load(response)
    except urllib.error.HTTPError as e:
        # Public endpoints do not require authentication; installations can lack
        # permission to read public repositories outside the installed repo.
        if token and e.code in (401,403,404):
            headers.pop("Authorization", None)
            try:
                with urllib.request.urlopen(urllib.request.Request(API + path, headers=headers), timeout=25) as response:
                    return json.load(response)
            except urllib.error.HTTPError as public_error:
                if missing and public_error.code == 404:
                    return None
                raise
        if missing and e.code == 404:
            return None
        raise

def collect():
    rows = []
    for page in range(1, 21):
        repos = api(f"/users/{OWNER}/repos?type=owner&per_page=100&page={page}")
        if not isinstance(repos, list):
            raise ValueError("Unexpected repository listing")
        for repo in repos:
            name = repo.get("name", "")
            if (repo.get("owner", {}).get("login", "").lower() != OWNER or repo.get("private") is not False
                or repo.get("visibility", "public") != "public" or repo.get("archived") or repo.get("disabled")
                or name == ROOT or name.lower() in EXCLUDED or not re.fullmatch(r"[A-Za-z0-9_.-]+", name)):
                continue
            branch = repo.get("default_branch") or "main"
            prefix = "/repos/" + OWNER + "/" + name
            stable = api(prefix + "/releases/latest", missing=True)
            if stable and (stable.get("draft") or stable.get("prerelease")):
                stable = None
            releases = api(prefix + "/releases?per_page=5")
            preview = next((x for x in releases if x.get("prerelease") and not x.get("draft")), None)
            try:
                commits = api(prefix + "/commits?sha=" + urllib.parse.quote(branch, safe="") + "&per_page=3")
            except urllib.error.HTTPError as e:
                if e.code != 409:
                    raise
                commits = []
            def release_data(r):
                return {"tag": r.get("tag_name", ""), "date": (r.get("published_at") or "")[:10], "assets": [a["name"] for a in r.get("assets", []) if isinstance(a.get("name"), str)]} if r else None
            changes = []
            for commit in commits:
                sha = commit.get("sha", "")
                if not re.fullmatch(r"[a-f0-9]{40}", sha):
                    continue
                info = commit.get("commit", {})
                subject = (info.get("message") or "").splitlines()
                changes.append({"sha": sha, "subject": (subject[0] if subject else "")[:160],
                    "date": (info.get("committer", {}).get("date") or "")[:10]})
            rows.append({"name": name, "description": (repo.get("description") or "")[:300],
                "branch": branch, "stable": release_data(stable), "preview": release_data(preview), "commits": changes})
        if len(repos) < 100:
            break
    else:
        raise ValueError("Too many repositories; refusing partial directory")
    names = {x["name"] for x in rows}
    if "open-iptv-pro" not in names:
        raise ValueError("Missing primary public project; do not deploy an incomplete catalog")
    return sorted(rows, key=lambda x: (ORDER.index(x["name"]) if x["name"] in ORDER else len(ORDER), x["name"].lower()))

def esc(value):
    return html.escape(str(value), quote=True)

def command_box(command, label=""):
    title = f'<p><strong>{esc(label)}</strong></p>' if label else ""
    return f'<div class="project-command">{title}<code>{esc(command)}</code><button class="btn" type="button" data-project-terminal-copy>Sao chép lệnh</button><span class="project-terminal-output" aria-live="polite"></span></div>'

def terminal_panel(name, stable=None):
    mac = MAC_INSTALL_COMMANDS.get(name)
    win = WINDOWS_INSTALL_COMMANDS.get(name)
    if not mac:
        return ""
    title = KNOWN[name][0]
    if name == "open-media-player" and stable:
        mac = "/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-media-player/experiment/open-media-player-lab/installers/install-latest-stable-mac.sh -o \"$p\"; /bin/bash \"$p\"'"
        win = "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-media-player/experiment/open-media-player-lab/installers/install-latest-stable-windows.ps1').Content))\""
    mac_commands = command_box(mac, "Electron — macOS" if name == "open-iptv-pro" else "")
    win_commands = command_box(win, "Electron — Windows" if name == "open-iptv-pro" else "") if win else ""
    rust_note = ""
    if name == "open-iptv-pro":
        mac_commands += command_box(mac[:-1] + " rust'", "Rust/Tauri — macOS")
        win_commands += command_box(RUST_WINDOWS_COMMAND, "Rust/Tauri — Windows")
        rust_note = "<p>Rust chỉ cài được khi có bộ cài Stable tương ứng.</p>"
    def modal(platform, heading, intro, commands, note):
        summary = "Tự tải Stable mới nhất, xác minh SHA-256, cài và mở ứng dụng."
        if name == "open-media-player" and not stable:
            summary = "Bản Lab thử nghiệm, chưa có Stable."
            note = "Mac Apple Silicon: build từ mã nguồn mới nhất; có thể cần công cụ phát triển Apple và xác nhận quyền hệ thống." if platform == "mac" else "Windows x64: tải bản CI mới nhất đã qua kiểm thử Windows, xác minh SHA-256, cài và mở app. Nếu chưa có token GitHub, tải ZIP qua trình duyệt rồi nhập đường dẫn."
        if name == "open-media-player" and stable:
            note = ("macOS: tải DMG Stable đúng kiến trúc đã phát hành; không cần Xcode." if platform == "mac" else "Windows x64: tải ZIP Stable, không cần GitHub token hoặc .NET riêng.")
        ident = f'install-{name}-{platform}'
        return (f'<dialog class="project-terminal" id="{ident}" aria-labelledby="{ident}-title">'
                f'<div class="project-modal-head"><div><h3 id="{ident}-title">{esc(title)}</h3><small>{heading}</small></div>'
                f'<button class="project-modal-close" type="button" data-project-modal-close aria-label="Đóng" autofocus>×</button></div>'
                f'<p>{intro}</p>{commands}'
                f'<p>{summary}</p><p>{note}</p>{rust_note}</dialog>')
    if not win:
        return (f'<div class="project-install-actions"><button class="btn" type="button" data-project-modal="install-{name}-mac" aria-haspopup="dialog">Cài / cập nhật Mac</button></div>'
                + modal("mac", "Cài / cập nhật Mac bằng Terminal", "Mở Terminal, dán lệnh rồi nhấn Enter.", mac_commands, "Ưu tiên Stable macOS; chỉ dùng DMG nhánh đã xác minh khi chưa có Stable."))
    return (f'<div class="project-install-actions">'
            f'<button class="btn" type="button" data-project-modal="install-{name}-mac" aria-haspopup="dialog">Cài / cập nhật Mac</button>'
            f'<button class="btn" type="button" data-project-modal="install-{name}-win" aria-haspopup="dialog">Cài / cập nhật Windows</button></div>'
            + modal("mac", "Cài / cập nhật Mac bằng Terminal", "Thoát ứng dụng cũ, mở Terminal, dán lệnh rồi nhấn Enter.", mac_commands, "Quyền Trợ năng hoặc Giám sát đầu vào phải được xác nhận trong Cài đặt hệ thống.")
            + modal("win", "Cài / cập nhật Windows bằng CMD / PowerShell", "Thoát ứng dụng cũ, mở CMD hoặc PowerShell, dán lệnh rồi nhấn Enter.", win_commands, "Tạo shortcut Desktop, mở ứng dụng; xác nhận UAC nếu được hỏi. Không cần cài thêm công cụ."))


def render(source, rows):
    if 'id="du-an"' in source:
        raise ValueError("Project overlay already present; expected pristine upstream")
    translations = {"en": {**LABELS, **TERMINAL_LABELS}}
    for language, labels in EXTRA.items():
        translations[language] = dict(zip(EXTRA_KEYS, labels))
    cards = []
    for row in rows:
        name = row["name"]
        if name.lower() in EXCLUDED:
            continue
        if not re.fullmatch(r"[A-Za-z0-9_.-]+", name):
            raise ValueError("Invalid project identifier")
        title, platform, vi, en, icon, guide = KNOWN.get(name, (name, "", row["description"], row["description"], "code", None))
        if vi:
            translations["en"][vi] = en
        url = "https://github.com/" + OWNER + "/" + name
        stable, preview = row.get("stable"), row.get("preview")
        status = '<span class="project-state">' + ("Bản Stable" if stable else "Chưa có Stable") + '</span>'
        if stable:
            status += '<strong>' + esc(stable["tag"]) + '</strong>'
        elif preview:
            status += '<span>Bản thử nghiệm</span><strong>' + esc(preview["tag"]) + '</strong>'
        else:
            status += '<span>Chưa có bản phát hành</span>'
        changes = []
        for c in row.get("commits", [])[:3]:
            sha = c["sha"]
            if re.fullmatch(r"[a-f0-9]{40}", sha):
                changes.append(f'<li><a href="{url}/commit/{sha}" title="{esc(c["subject"])}">{esc(c["subject"])}</a><time>{esc(c["date"])}</time></li>')
        recent = ('<details class="project-changes"><summary>Cập nhật gần đây</summary><ul>' + "".join(changes) + '</ul></details>') if changes else ""
        download = f'<a class="btn primary" href="{url}/releases/tag/{urllib.parse.quote(stable["tag"], safe="")}">Tải Stable</a>' if stable else ""
        extra = f'<a href="{esc(guide)}">' + ("Mở Web" if name == "open-iptv-pro" else "Hướng dẫn") + '</a>' if guide else ""
        if name == "open-media-player":
            extra += f'<a href="{url}/actions">CI</a><a href="{url}/blob/main/README.md">README</a>'
        cards.append(f'''<article class="card project-card">
<div class="project-card-head"><span class="project-icon"><svg viewBox="0 0 24 24" aria-hidden="true">{ICONS[icon]}</svg></span><div><h3>{esc(title)}</h3><small>{esc(platform)}</small></div></div>
<div class="project-version">{status}</div><p>{esc(vi)}</p>{recent}
<div class="project-actions">{download}<a class="btn" href="{url}">Xem mã nguồn</a></div>
{terminal_panel(name, stable) if stable or name in ("open-media-player", "ue-boom-control") else ""}
<div class="project-links">{extra}<a href="{url}/commits/{urllib.parse.quote(row["branch"], safe="/")}">Xem lịch sử cập nhật</a></div></article>''')
    section = '''<section class="section" id="du-an" aria-labelledby="projects-title">
<div class="eyebrow">Kho dự án luôn cập nhật</div><h2 id="projects-title">Các dự án mã nguồn mở</h2>
<p class="intro">Khám phá ứng dụng desktop, công cụ IPTV và các dự án đang phát triển. Phiên bản và lịch sử cập nhật được lấy từ GitHub.</p>
<div class="project-grid">''' + "\n".join(cards) + '''</div>
<div class="project-labs"><h3>Các nhánh nghiên cứu IPTV</h3><p>Chỉ giới thiệu bản thử nghiệm qua mã nguồn và changelog, không quảng bá là Stable.</p><div class="links"><a href="/positron/">Nhật ký Positron</a><a href="/swift/">Nhật ký Swift Lab</a><a href="https://github.com/trisanghy?tab=repositories">Toàn bộ repository công khai</a></div></div>
</section>'''
    css = '''<style id="public-project-styles">
.project-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:16px;align-items:start}
.project-card{display:flex;flex-direction:column;gap:13px;min-width:0;overflow:hidden}
.project-card-head{display:flex;align-items:center;gap:12px;min-height:60px}
.project-card-head h3{margin:0 0 3px;font-size:19px;overflow-wrap:anywhere}
.project-card-head small{font-size:12px;color:var(--muted)}
.project-icon{width:46px;height:46px;flex:none;display:grid;place-items:center;background:#282340;color:#c4b3ff;border:1px solid rgba(167,139,250,.22);border-radius:13px}
.project-icon svg{width:25px;height:25px;stroke:currentColor;fill:none;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}
.project-version{display:flex;align-items:center;flex-wrap:wrap;gap:7px;font-size:12px;color:var(--muted)}
.project-version strong{color:#e2d6ff;overflow-wrap:anywhere}.project-state{border:1px solid var(--border);border-radius:7px;padding:3px 7px}
.project-card p{overflow-wrap:anywhere;flex:1}
.project-changes{border-top:1px solid var(--border);padding-top:9px;font-size:12px;color:var(--muted)}
.project-changes summary{cursor:pointer;font-weight:650}.project-changes ul{list-style:none;padding:7px 0 0;margin:0}
.project-changes li{display:flex;gap:10px;justify-content:space-between;padding:5px 0;font-size:12px}
.project-changes li a{min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.project-changes time{flex:none;font-variant-numeric:tabular-nums}
.project-actions{display:flex;flex-wrap:wrap;gap:8px;margin-top:auto}.project-actions .btn{padding:10px 13px;min-height:42px;font-size:12px}
.project-links{display:flex;gap:12px;flex-wrap:wrap;font-size:12px}
.project-labs{padding:22px;margin-top:20px;border:1px solid var(--border);border-radius:18px;background:var(--surface)}
.project-labs h3{margin:0 0 6px}.project-labs p{color:var(--muted);font-size:13px;margin:0}.project-labs .links{margin-bottom:0}
@media(max-width:1100px){.head>.nav{gap:3px;min-width:0}.head>.nav a{padding:7px 6px;font-size:12px}.project-grid{grid-template-columns:repeat(2,minmax(0,1fr))}}
@media(max-width:700px){.project-grid{grid-template-columns:1fr}.home-mobile-tabs{grid-template-columns:repeat(6,minmax(0,1fr))!important}.home-mobile-tabs>a{font-size:10px!important}.project-card{padding:19px}}
</style>'''
    def replace_once(a, b):
        nonlocal source
        if source.count(a) != 1:
            raise ValueError("Unexpected upstream insertion marker: " + a[:80])
        source = source.replace(a, b, 1)
    replace_once("</head>", css + "\n<style>" + TERMINAL_STYLE + "</style>\n</head>")
    if "</body>" in source:
        replace_once("</body>", TERMINAL_COPY + "\n</body>")
    replace_once('<section class="section" id="tinh-nang">', section + '\n<section class="section" id="tinh-nang">')
    replace_once('<nav class="nav" aria-label="Điều hướng">', '<nav class="nav" aria-label="Điều hướng"><a href="#du-an">Dự án</a>')
    marker = '<nav class="home-mobile-tabs" aria-label="Điều hướng trang chủ trên điện thoại">'
    replace_once(marker, marker + '<a href="#du-an" data-home-tab="projects" aria-label="Dự án"><svg class="home-tab-icon" viewBox="0 0 24 24" aria-hidden="true">' + ICONS["layers"] + '</svg><span>Dự án</span></a>')
    # The existing homepage captures text nodes at initialization. Merge our
    # translations BEFORE that step. Other locales use its English fallback.
    data = json.dumps(translations, ensure_ascii=False).replace("<", "\\u003c")
    replace_once('const supported=["vi","en","zh"', 'const projectLocales=' + data + ';\nfor(const [language,items] of Object.entries(projectLocales)){Object.assign(translations[language]||(translations[language]={}),items);}\nconst supported=["vi","en","zh"')
    replace_once('document.title=titles[code]||titles.en;', 'document.title=(titles[code]||titles.en)+" · TriSang Projects";')
    # Keep original IPTV SEO and add portfolio context.
    source = re.sub(r'(<meta name="description" content=")[^"]*(">)', r'\1Các dự án mã nguồn mở TriSang: Open IPTV Pro, Open Clipboard Pro, Keep Screen On và các công cụ đa nền tảng.\2', source, count=1)
    return source

def test():
    fixture = '''<head><meta name="description" content="old"></head><nav class="nav" aria-label="Điều hướng"></nav><main><section class="section" id="tinh-nang"></section></main><nav class="home-mobile-tabs" aria-label="Điều hướng trang chủ trên điện thoại"></nav><script>const supported=["vi","en","zh"];document.title=titles[code]||titles.en;</script>'''
    rows = [{"name":"open-iptv-pro","description":"","branch":"main","stable":{"tag":"v1.2.3"},"preview":None,"commits":[]},
            {"name":"new-project","description":"<script>alert(1)</script>","branch":"main","stable":None,"preview":{"tag":"beta"},"commits":[{"sha":"a"*40,"subject":"<unsafe>","date":"2026-12-02"}]}]
    rows.append({"name":"open-clipboard-pro","description":"","branch":"main","stable":{"tag":"v0.2.7"},"preview":None,"commits":[]})
    rows.extend({"name": name, "description": "excluded", "branch": "main", "stable": None, "preview": None, "commits": []} for name in EXCLUDED)
    result = render(fixture, rows)
    assert all("/" + name not in result for name in EXCLUDED)
    assert "data-project-terminal-copy" in result and "install/macos.sh" in result
    assert "INSTALL_MAC_STABLE.sh" not in result
    assert "INSTALL_WINDOWS_STABLE.ps1" not in result
    assert "install/windows.ps1" in result and "scripts/install-windows-stable.ps1" in result
    assert "-Edition electron" in result and "-Edition rust" in result
    assert result.count("data-project-terminal-copy>") == 6
    assert result.count('class="project-command"') == 6
    assert result.count('<dialog class="project-terminal"') == 4
    assert result.count('data-project-modal="install-') == 4
    assert '<details class="project-terminal">' not in result
    assert "dialog.showModal()" in TERMINAL_COPY and "project-modal-open" in TERMINAL_STYLE
    assert "align-items:start" in result
    assert "Cài / cập nhật Windows bằng CMD / PowerShell" in result
    awake = terminal_panel("keep-screen-on-apps-schedule")
    assert "INSTALL_WINDOWS_STABLE.ps1" in awake and "INSTALL_MAC_STABLE.sh" in awake
    assert terminal_panel("new-project") == ""
    media = terminal_panel("open-media-player")
    assert "install-latest-stable-mac.sh" in media and "install-latest-stable-windows.ps1" in media
    assert "build-latest-mac.sh" not in media and "open-media-player/install-latest-windows.ps1" not in media
    assert "Bản Lab thử nghiệm" in media
    assert "install-open-media-player-mac" in render(fixture, rows + [{"name":"open-media-player","description":"","branch":"experiment/open-media-player-lab","stable":None,"preview":None,"commits":[]}])
    assert "scripts/install-mac-stable.sh" in result
    assert result.count('id="du-an"') == 1 and result.count('href="#du-an"') == 2
    assert "/releases/tag/v1.2.3" in result and "/releases/tag/beta" not in result
    assert "&lt;script&gt;alert(1)&lt;/script&gt;" in result and "<script>alert(1)</script>" not in result
    assert "&lt;unsafe&gt;" in result and "new-project" in result
    assert "projectLocales" in result and "public-project-styles" in result
    media_stable = terminal_panel("open-media-player", {"tag":"v0.10.2","assets":[]})
    assert "install-latest-stable-mac.sh" in media_stable and "install-latest-stable-windows.ps1" in media_stable
    assert "build-latest-mac.sh" not in media_stable and "Bản Lab thử nghiệm" not in media_stable
    assert "install-latest-stable-mac.sh" in terminal_panel("open-media-player", {"tag":"v0.10.2.259"})
    assert "install-mac-stable.sh" in terminal_panel("ue-boom-control", {"tag":"android-v0.4.105"})
    print("PASS overlay, release policy, escaping, automatic unknown project, navigation")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--site", type=Path)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        test()
    if args.site:
        try:
            rows = collect()
        except (urllib.error.URLError, TimeoutError) as exc:
            # A public API failure must not restore excluded projects or block the site.
            cached = Path(__file__).resolve().parent.parent / "projects.json"
            snapshot = json.loads(cached.read_text(encoding="utf-8"))
            if snapshot.get("owner") != OWNER:
                raise ValueError("Invalid cached project owner") from exc
            rows = [row for row in snapshot["projects"] if row["name"].lower() not in EXCLUDED]
            if not any(row["name"] == "open-iptv-pro" for row in rows):
                raise ValueError("Missing primary cached project") from exc
            print("::warning::GitHub metadata refresh failed; preserving last verified project snapshot:", exc)
        # Refresh releases independently; a failure for another project cannot
        # freeze every Stable badge at the cached catalog version.
        for row in rows:
            try:
                latest = api("/repos/"+OWNER+"/"+row["name"]+"/releases/latest", missing=True)
                if latest and not latest.get("draft") and not latest.get("prerelease"):
                    tag = latest.get("tag_name", "")
                    if tag:
                        row["stable"] = {"tag": tag, "date": (latest.get("published_at") or "")[:10], "assets": [a["name"] for a in latest.get("assets", []) if isinstance(a.get("name"), str)]}
            except (urllib.error.URLError, TimeoutError) as exc:
                print("::warning::Release refresh unavailable for "+row["name"]+":", exc)
        index = args.site / "index.html"
        output = render(index.read_text(encoding="utf-8"), rows)
        index.write_text(output, encoding="utf-8")
        (args.site / "projects.json").write_text(json.dumps({"owner": OWNER, "projects": rows}, ensure_ascii=False, indent=2)+"\n", encoding="utf-8")
        print("Rendered", len(rows), "public projects with verified release and commit metadata")

if __name__ == "__main__":
    main()
