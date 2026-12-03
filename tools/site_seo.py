#!/usr/bin/env python3
"""Build complete HTML project/language pages after the upstream catalog sync."""
import argparse
import html
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import shutil
import struct
from urllib.parse import quote
import xml.etree.ElementTree as ET

from project_catalog import KNOWN, TERMINAL_COPY, TERMINAL_STYLE, TERMINAL_LABELS, terminal_panel

BASE = "https://trisanghy.github.io"
REPO_ROOT = Path(__file__).resolve().parent.parent
SITEMAP_NS = "http://www.sitemaps.org/schemas/sitemap/0.9"
HOME = {
    "en": {
        "title": "TriSang — Free Open-Source Apps for Mac, Windows & Web",
        "description": "Discover Open Clipboard Pro, Open Awake and Open IPTV Pro: free, open-source apps for clipboard history, screen timers and IPTV on Mac, Windows and the Web."
    },
    "vi": {
        "title": "TriSang — Ứng dụng mã nguồn mở cho Mac, Windows và Web",
        "description": "Khám phá Open Clipboard Pro, Open Awake và Open IPTV Pro: ứng dụng miễn phí để quản lý clipboard, giữ màn hình sáng và xem IPTV trên Mac, Windows và Web."
    }
}
INTRO = "Tìm lại nội dung đã sao chép, giữ màn hình sáng hoặc xem những kênh bạn yêu thích. Khám phá Open Clipboard Pro, Open Awake và Open IPTV Pro — những ứng dụng miễn phí, có mã nguồn công khai cho Mac, Windows và Web."
NEW_TRANSLATIONS = {
    "Ứng dụng mở.": "Open-source apps.",
    "Cho việc mỗi ngày.": "For your everyday work.",
    INTRO: "Find something you copied, keep your screen awake or watch your favorite channels. Explore Open Clipboard Pro, Open Awake and Open IPTV Pro — free apps with public source code for Mac, Windows and the Web.",
    "Miễn phí": "Free to use",
    "Xem các dự án": "Explore the projects",
    "Giới thiệu dự án": "Project details",
    "Ứng dụng miễn phí, mã nguồn mở cho công việc và giải trí mỗi ngày.": "Free, open-source apps for everyday work and entertainment.",
    "🍎 Cài Open IPTV Pro trên Mac · Hướng dẫn sửa lỗi “is damaged and can’t be opened”": "🍎 Install Open IPTV Pro on Mac · Fix “is damaged and can’t be opened”",
    "Tải DMG đúng dòng máy:": "Choose the right DMG:",
    "Mac M1/M2/M3/M4... chọn": "For an M-series Mac, choose",
    ", Mac Intel chọn": ", for an Intel Mac, choose",
    "ở phía trên.": "above.",
    "Kiểm tra tệp:": "Verify the file:",
    "chỉ dùng": "only use",
    "GitHub Releases chính thức": "official GitHub Releases",
    "; đối chiếu SHA-256 với mã được công bố trong bản phát hành.": "; compare its SHA-256 with the checksum published in the release.",
    "Cài đặt:": "Install:",
    "nhấp đúp file": "double-click the downloaded",
    "đã tải → kéo": "file → drag",
    "vào": "to",
    "Applications (Ứng dụng)": "Applications",
    "→ mở ứng dụng từ thư mục Applications.": "→ open the app from Applications.",
    "Nếu macOS chặn:": "If macOS blocks the app:",
    "nếu có tùy chọn.": "if the option is available.",
    "Nếu vẫn hiện “is damaged”": "If you still see “is damaged”",
    "nhưng bạn đã xác minh file an toàn và lỗi chỉ do quarantine: mở": "after verifying the file is safe and the issue is only quarantine: open",
    "bằng": "with",
    "→ nhập": "→ type",
    "→ dán lệnh dưới đây (": "→ paste the command below (",
    ") → nhấn": ") → press",
    "→ mở lại ứng dụng.": "→ reopen the app.",
    "Lệnh Terminal dành riêng cho Open IPTV Pro:": "Terminal command specifically for Open IPTV Pro:",
    "📋 Sao chép lệnh Terminal": "📋 Copy Terminal command",
    "Sao chép lệnh Terminal xử lý lỗi Mac": "Copy the Terminal command for Mac",
    "⌘ Mở Terminal (hướng dẫn)": "⌘ Open Terminal (instructions)",
    "Cách mở Terminal trên Mac:": "How to open Terminal on Mac:",
    "Nhấn": "Press",
    "→ nhấn": "→ press",
    ". Sau đó dán lệnh đã sao chép bằng": ". Then paste the copied command with",
    ". Trang web không thể tự mở ứng dụng Terminal trên thiết bị của bạn.": ". This website cannot launch Terminal on your device.",
    "Hướng dẫn của Apple": "Apple's instructions",
    "Nếu DMG không mở được, SHA-256 không khớp, chữ ký sai hoặc macOS cảnh báo mã độc,": "If the DMG will not open, the checksum or signature does not match, or macOS reports malware,",
    "không chạy lệnh này": "do not run this command",
    "; hãy tải lại/báo lỗi. Không tắt Gatekeeper cho toàn bộ máy.": "; download it again or report the issue. Keep system-wide Gatekeeper protection enabled.",
    "Có": "Yes",
    "Ủng hộ / Support": "Support the projects",
    "Ảnh giao diện IPTV trên desktop và điện thoại": "Open IPTV Pro interface on desktop and phone",
    "Xem bộ 12 ảnh giao diện": "View the twelve interface screenshots"
}


def esc(value):
    return html.escape(str(value), quote=True)


def json_script(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c")


def route(project=None, lang="en"):
    return ("/vi/" if lang == "vi" else "/") + ("projects/" + project["slug"] + "/" if project else "")


def alternates(project=None):
    return "\n".join('<link rel="alternate" hreflang="' + lang + '" href="' + BASE + path + '">'
                     for lang, path in (("en", route(project)), ("vi", route(project, "vi")), ("x-default", route(project))))


def meta_head(title, description, path, image, lang, graph, project=None):
    return f'''<meta name="description" content="{esc(description)}">
<meta name="robots" content="index, follow, max-image-preview:large">
<link rel="canonical" href="{BASE}{path}">
{alternates(project)}
<link rel="icon" type="image/svg+xml" href="/assets/trisang.svg">
<meta property="og:type" content="website">
<meta property="og:site_name" content="TriSang Projects">
<meta property="og:locale" content="{"vi_VN" if lang == "vi" else "en_US"}">
<meta property="og:locale:alternate" content="{"en_US" if lang == "vi" else "vi_VN"}">
<meta property="og:title" content="{esc(title)}">
<meta property="og:description" content="{esc(description)}">
<meta property="og:url" content="{BASE}{path}">
<meta property="og:image" content="{BASE}{image}">
<meta property="og:image:alt" content="{esc(title)}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="{esc(title)}">
<meta name="twitter:description" content="{esc(description)}">
<meta name="twitter:image" content="{BASE}{image}">
<link rel="sitemap" type="application/xml" href="{BASE}/sitemap.xml">
<script type="application/ld+json">{json_script({"@context":"https://schema.org","@graph":graph})}</script>'''


class TranslateHTML(HTMLParser):
    """Translate visible text and labels, retaining scripts/styles/commands."""
    def __init__(self, translations):
        super().__init__(convert_charrefs=False)
        self.translations, self.output, self.skip = translations, [], []
        self.in_body = False

    def handle_starttag(self, tag, attrs):
        raw = self.get_starttag_text()
        if tag == "body":
            self.in_body = True
        if tag in ("script", "style", "option", "code"):
            self.skip.append(tag)
        if self.in_body and not self.skip:
            for key, value in attrs:
                if key in ("title", "aria-label", "alt") and value in self.translations:
                    raw = raw.replace(key + '="' + esc(value) + '"', key + '="' + esc(self.translations[value]) + '"')
        self.output.append(raw)

    def handle_startendtag(self, tag, attrs):
        self.output.append(self.get_starttag_text())

    def handle_endtag(self, tag):
        self.output.append("</" + tag + ">")
        if self.skip and self.skip[-1] == tag:
            self.skip.pop()
        if tag == "body":
            self.in_body = False

    def handle_data(self, data):
        word = html.unescape(data.strip())
        if self.in_body and not self.skip and word in self.translations:
            data = data.replace(data.strip(), esc(self.translations[word]))
        self.output.append(data)

    def handle_entityref(self, name):
        self.output.append("&" + name + ";")

    def handle_charref(self, name):
        self.output.append("&#" + name + ";")

    def handle_comment(self, data):
        self.output.append("<!--" + data + "-->")

    def handle_decl(self, decl):
        self.output.append("<!" + decl + ">")


def translate(source, mapping):
    parser = TranslateHTML(mapping)
    parser.feed(source)
    parser.close()
    return "".join(parser.output)


def read_translations(source):
    match = re.search(r"const translations=(\{.*?\});\nconst nativeHome=", source, re.S)
    if not match:
        raise ValueError("Homepage translation dictionary changed upstream")
    translations = json.loads(match[1])["en"]
    match = re.search(r"const projectLocales=(\{.*?\});\nfor", source, re.S)
    if match:
        translations.update(json.loads(match[1])["en"])
    translations.update(NEW_TRANSLATIONS)
    return translations


def prepare_home(source, lang, projects):
    source = re.sub(r"<html\b[^>]*>", '<html lang="' + lang + '">', source, count=1)
    source = re.sub(r"<title>.*?</title>", lambda m: "<title>" + esc(HOME[lang]["title"]) + "</title>", source, count=1, flags=re.S)
    source = re.sub(r'<meta\s+(?:name|property)="(?:description|robots|twitter:[^"]+|og:[^"]+)"[^>]*>\s*', "", source)
    source = re.sub(r'<link\s+rel="(?:canonical|alternate|icon|sitemap)"[^>]*>\s*', "", source)
    source = re.sub(r'<script type="application/ld\+json">.*?</script>\s*', "", source, flags=re.S)
    source = re.sub(r'<style id="trisang-language-style">.*?</style>\s*', "", source, flags=re.S)
    graph = [
        {"@type":"WebSite", "@id":BASE+"/#website", "name":"TriSang Projects", "alternateName":"TriSang", "url":BASE+"/", "inLanguage":["en","vi"]},
        {"@type":"CollectionPage", "@id":BASE+route(lang=lang)+"#webpage", "url":BASE+route(lang=lang),
         "name":HOME[lang]["title"], "description":HOME[lang]["description"], "inLanguage":lang,
         "isPartOf":{"@id":BASE+"/#website"}, "mainEntity":{"@type":"ItemList","itemListElement":[
             {"@type":"ListItem","position":i+1,"name":p["name"],"url":BASE+route(p,lang)} for i,p in enumerate(projects)]}}
    ]
    source = source.replace("</head>", meta_head(HOME[lang]["title"], HOME[lang]["description"], route(lang=lang), "/assets/gallery/desktop-tv.png", lang, graph) + "\n</head>", 1)
    source = re.sub(r'(<a class="brand"[^>]*>).*?(</a>)',
                    lambda m: '<a class="brand" href="'+route(lang=lang)+'"><img alt="" width="39" height="39" src="/assets/trisang.svg">TriSang Projects</a>', source, count=1, flags=re.S)
    source = re.sub(r'<h1 id="hero-title">.*?</h1>', '<h1 id="hero-title">Ứng dụng mở.<br><span>Cho việc mỗi ngày.</span></h1>', source, count=1, flags=re.S)
    source = re.sub(r'(<section class="hero".*?</h1>)\s*<p>.*?</p>', lambda m:m[1]+"<p>"+INTRO+"</p>", source, count=1, flags=re.S)
    source = source.replace('<span class="pill">Không kèm danh sách kênh</span>','<span class="pill">Miễn phí</span>',1)
    actions = '<div class="actions"><a class="btn primary" href="#du-an">Xem các dự án</a><a class="btn" href="'+route(projects[0],lang)+'">Open Clipboard Pro</a><a class="btn" href="https://github.com/trisanghy">GitHub</a></div>'
    source = re.sub(r'(<section class="hero".*?)<div class="actions">.*?</div>', lambda m:m[1]+actions, source, count=1, flags=re.S)
    for p in projects:
        name = KNOWN[p["repo"]][0]
        linked = '<h3><a href="'+route(p,lang)+'">'+p["name"]+'</a></h3>'
        source, count = re.subn(r'<h3>(?:<a href="[^"]+">)?(?:'+re.escape(name)+"|"+re.escape(p["name"])+r')(?:</a>)?</h3>',lambda m:linked,source,count=1)
        if count != 1:
            raise ValueError("Missing reviewed project heading "+p["repo"])
        start = source.find('data-project-modal="install-'+p["repo"]+'-mac"')
        index = source.find('<div class="project-links">',start) if start>=0 else -1
        if index<0:
            raise ValueError("Missing project card "+p["repo"])
        index += len('<div class="project-links">')
        link = '<a data-project-details href="'+route(p,lang)+'">Giới thiệu dự án</a>'
        if source[index:].startswith('<a data-project-details'):
            source = source[:index]+re.sub(r'<a data-project-details[^>]*>.*?</a>',lambda m:link,source[index:],count=1)
        else:
            source = source[:index]+link+source[index:]
    source = re.sub(r'(<footer>.*?<p>).*?(</p>)',
                    lambda m:m[1]+'<strong>TriSang Projects</strong> · <span>Ứng dụng miễn phí, mã nguồn mở cho công việc và giải trí mỗi ngày.</span>'+m[2],source,count=1,flags=re.S)
    if "const triSangText=" not in source:
        source = source.replace("const en=translations.en;", "const triSangText="+json_script(NEW_TRANSLATIONS)+";\nObject.assign(translations.en,triSangText);\nconst en=translations.en;",1)
        source = source.replace("function resolve(word,code){\n if(code==='vi')return word;",
                                "const englishKeys=new Map(Object.entries(en).map(([key,value])=>[value,key]));\nfunction resolve(word,code){\n word=englishKeys.get(word)||word;\n if(code==='vi')return word;",1)
        source, count = re.subn(r" document.title=.*?;\n const desc=document.querySelector.*?\n if\(desc&&code==='vi'\).*?;\n",
            lambda m: " const homeMeta="+json_script(HOME)+";\n document.title=(homeMeta[code]||homeMeta.en).title;\n const desc=document.querySelector('meta[name=\"description\"]');\n if(desc)desc.content=(homeMeta[code]||homeMeta.en).description;\n",source,count=1,flags=re.S)
        if count != 1:
            raise ValueError("Homepage metadata controller changed upstream")
        source, count = re.subn(r"let candidate=null;.*?apply\(candidate\|\|'vi'\);",
            "let candidate=null;\ntry{candidate=normalize(new URL(window.location.href).searchParams.get('lang'));}catch(e){}\napply(candidate||(window.location.pathname.startsWith('/vi/')?'vi':'en'));",source,count=1,flags=re.S)
        if count != 1:
            raise ValueError("Homepage language initialization changed upstream")
        source = source.replace(" const selected=normalize(picker.value)||'vi';\n apply(selected);",
            " const selected=normalize(picker.value)||'en';\n if(selected==='en'||selected==='vi'){\n  window.location.assign((selected==='vi'?'/vi/':'/')+window.location.hash);return;\n }\n apply(selected);",1)
    language_links='<nav id="trisang-language-links" aria-label="Language"><a href="/" hreflang="en" lang="en">🇬🇧 English</a> · <a href="/vi/" hreflang="vi" lang="vi">🇻🇳 Tiếng Việt</a></nav>'
    if 'id="trisang-language-links"' not in source:
        source = re.sub(r'<main\b[^>]*\bid="main"[^>]*>',lambda m:m[0]+language_links,source,count=1)
    source = source.replace("</head>", '<style id="trisang-language-style">#trisang-language-links{padding-top:16px;text-align:right;font-size:14px}.project-card-head h3 a{color:inherit;text-decoration:none}.project-card-head h3 a:hover{text-decoration:underline}</style>\n</head>',1)
    if lang=="en":
        source=translate(source,read_translations(source))
    # Keep the HTML-only language picker consistent with its page.
    source = re.sub(r'(<option\b[^>]*?)\sselected(?:="[^"]*")?',r'\1',source)
    source = source.replace('<option value="'+lang+'">','<option value="'+lang+'" selected>',1)
    return source


def page_css(source):
    match=re.search(r"<style>(.*?)</style>",source,re.S)
    if not match:
        raise ValueError("Missing upstream stylesheet")
    return match[1]+"\n"+TERMINAL_STYLE+"""
.project-top{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:16px;padding:20px 0}
.project-top a{text-decoration:none}.project-top nav{display:flex;flex-wrap:wrap;gap:20px;font-size:14px}
.project-intro{padding:50px 0 40px;max-width:900px}.project-intro h1{font-size:clamp(38px,6vw,68px);letter-spacing:-.05em;line-height:1.1;margin:18px 0}
.project-intro .lead{font-size:clamp(21px,3vw,30px);line-height:1.4;color:#dbd1ff;margin:0 0 20px}
.project-intro p{font-size:17px;color:#bac7df;max-width:78ch}.project-shot{margin:0 0 40px;padding:20px;border:1px solid var(--border);border-radius:20px;background:#111827}
.project-shot img{display:block;max-height:580px;width:100%;height:auto;object-fit:contain}.project-shot figcaption{margin-top:14px;color:var(--muted);font-size:14px}
.project-content{padding:42px 0;border-top:1px solid var(--border)}.project-content h2{font-size:clamp(27px,4vw,38px);letter-spacing:-.035em;line-height:1.2;margin:0 0 24px}
.project-content .card p{font-size:16px}.project-content .card h3{font-size:19px}.project-content li{margin:10px 0;color:#bdc9df;font-size:16px}
.project-content .faq{grid-template-columns:repeat(2,minmax(0,1fr))}.project-content .faq p,.project-content .faq summary{font-size:16px}
.project-content .note{font-size:16px}.project-install-actions{max-width:600px}.project-breadcrumbs{font-size:14px;color:var(--muted);margin-top:24px}
.project-other{display:flex;flex-wrap:wrap;gap:12px}.project-other a{padding:13px 17px;border:1px solid var(--border);border-radius:12px}
@media(max-width:700px){.project-content .faq{grid-template-columns:1fr}.project-intro{padding-top:26px}.project-shot{padding:12px}.project-top{align-items:flex-start}.project-top nav{gap:12px}}
"""


def render_project(p,lang,projects,snapshot):
    text=p[lang]
    is_vi=lang=="vi"
    choose=lambda en,vi:vi if is_vi else en
    path=route(p,lang)
    repo="https://github.com/trisanghy/"+p["repo"]
    stable=next((r.get("stable") for r in snapshot if r["name"]==p["repo"]),None)
    release=repo+"/releases/tag/"+quote(stable["tag"],safe="") if stable else repo+"/releases"
    graph=[
        {"@type":"WebPage","@id":BASE+path+"#webpage","url":BASE+path,"name":text["title"],"description":text["description"],"inLanguage":lang,"isPartOf":{"@id":BASE+"/#website"},"mainEntity":{"@id":BASE+path+"#software"}},
        {"@type":"SoftwareSourceCode","@id":BASE+path+"#software","name":p["name"],"url":BASE+path,"description":text["description"],"codeRepository":repo,"image":BASE+p["image"],"runtimePlatform":p["platform"],"isAccessibleForFree":True,**({"alternateName":p["alternate_name"]} if p.get("alternate_name") else {})},
        {"@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","position":1,"name":"TriSang Projects","item":BASE+route(lang=lang)},{"@type":"ListItem","position":2,"name":p["name"],"item":BASE+path}]}
    ]
    features="".join('<article class="card"><h3>'+esc(a)+'</h3><p>'+esc(b)+'</p></article>' for a,b in text["features"])
    steps="".join("<li>"+esc(step)+"</li>" for step in text["steps"])
    faq="".join("<details><summary>"+esc(q)+"</summary><p>"+esc(a)+"</p></details>" for q,a in text["faq"])
    others="".join('<a href="'+route(o,lang)+'">'+esc(o["name"])+"</a>" for o in projects if o["slug"]!=p["slug"])
    install=terminal_panel(p["repo"]) if stable else ""
    if not is_vi:
        install=translate("<body>"+install+"</body>",TERMINAL_LABELS)[6:-7]
    extra=""
    if p["repo"]=="open-iptv-pro":
        extra='<a class="btn" href="/open-iptv-pro/">'+choose("Open Web player","Mở trình phát Web")+'</a><a class="btn" href="https://github.com/trisanghy/open-iptv-pro/blob/main/docs/DESKTOP_EDITIONS.md">'+choose("Compare desktop editions","So sánh bản Desktop")+"</a>"
    stamp='<span class="pill">'+choose("Published Stable","Stable đã phát hành")+" "+esc(stable["tag"])+"</span>" if stable else ""
    return f'''<!doctype html>
<html lang="{lang}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><meta name="theme-color" content="#080c18">
<title>{esc(text["title"])}</title>
{meta_head(text["title"],text["description"],path,p["image"],lang,graph,p)}
<link rel="stylesheet" href="/assets/project-pages.css">
</head><body>
<a class="skip" href="#main">{choose("Skip to content","Đi tới nội dung chính")}</a>
<header><div class="wrap project-top"><a class="brand" href="{route(lang=lang)}"><img width="39" height="39" src="/assets/trisang.svg" alt="">TriSang Projects</a>
<nav aria-label="{choose("Navigation and language","Điều hướng và ngôn ngữ")}"><a href="{route(lang=lang)}#du-an">{choose("All projects","Tất cả dự án")}</a><a href="{route(p)}" hreflang="en" lang="en"{' aria-current="page"' if not is_vi else ''}>🇬🇧 English</a><a href="{route(p,"vi")}" hreflang="vi" lang="vi"{' aria-current="page"' if is_vi else ''}>🇻🇳 Tiếng Việt</a></nav></div></header>
<main class="wrap" id="main">
<nav class="project-breadcrumbs" aria-label="Breadcrumb"><a href="{route(lang=lang)}">TriSang Projects</a> / {esc(p["name"])}</nav>
<section class="project-intro"><span class="eyebrow">{esc(p["platform"])} · {choose("FREE & OPEN SOURCE","MIỄN PHÍ · MÃ NGUỒN MỞ")}</span>
<h1>{esc(p["name"])}</h1><p class="lead">{esc(text["tagline"])}</p><p>{esc(text["intro"])}</p>
<div class="tagline">{stamp}<span class="pill">{choose("No account required to get started","Bắt đầu không cần tài khoản")}</span></div>
<div class="actions"><a class="btn primary" href="{esc(release)}">{choose("Download published builds","Tải bản đã phát hành")}</a>{extra}<a class="btn" href="{repo}">{choose("View source","Xem mã nguồn")}</a></div></section>
<figure class="project-shot"><img src="{p["image"]}" alt="{esc(text["image_alt"])}" width="{p["image_width"]}" height="{p["image_height"]}" fetchpriority="high"><figcaption>{esc(text["image_caption"])}</figcaption></figure>
<section class="project-content"><h2>{choose("What you can do","Ứng dụng giúp bạn làm gì")}</h2><div class="grid">{features}</div></section>
<section class="project-content" id="install"><h2>{choose("Download and get started","Tải và bắt đầu sử dụng")}</h2><ol>{steps}</ol>
{install}<p><a href="{repo}/blob/main/{'README.md' if is_vi else p['guide_en']}">{choose("Read the project guide","Đọc hướng dẫn dự án")}</a> · <a href="{repo}/releases">{choose("Release history","Lịch sử phát hành")}</a> · <a href="{repo}/issues">{choose("Report an issue","Báo lỗi")}</a></p>
<p class="note">{esc(text["scope"])}</p></section>
<section class="project-content"><h2>{choose("Questions before you start","Giải đáp trước khi dùng")}</h2><div class="faq">{faq}</div></section>
<section class="project-content"><h2>{choose("More from TriSang","Các dự án khác của TriSang")}</h2><nav class="project-other">{others}</nav></section>
</main><footer><div class="wrap foot"><p>TriSang Projects · {choose("Free, open-source apps for everyday work.","Ứng dụng miễn phí, mã nguồn mở cho công việc mỗi ngày.")}</p><a href="/donate/">{choose("Support the projects","Ủng hộ các dự án")}</a></div></footer>
{TERMINAL_COPY}
</body></html>
'''


def update_auxiliary(site):
    for path,description in (
        ("swift","Nhật ký phát triển Open IPTV Pro Swift Lab cho macOS: tính năng, đối chiếu Rust/Tauri, kết quả kiểm thử, ảnh giao diện và bộ cài thử nghiệm."),
        ("positron","Nhật ký Open IPTV Pro Positron: tính năng theo phiên bản, ảnh kiểm thử và liên kết các bản thử nghiệm.")):
        file=site/path/"index.html"
        if not file.is_file():
            raise ValueError("Missing published changelog "+path)
        source=file.read_text(encoding="utf-8")
        source=re.sub(r'<link rel="canonical"[^>]*>\s*',"",source)
        if '<meta name="description"' not in source:
            source=source.replace("</head>",'<meta name="description" content="'+esc(description)+'"></head>',1)
        source=source.replace("</head>",'<link rel="canonical" href="'+BASE+"/"+path+'/"></head>',1)
        file.write_text(source,encoding="utf-8")
    if site!=REPO_ROOT:
        shutil.copyfile(REPO_ROOT/"404.html",site/"404.html")


def write_sitemap(site,paths,old_source):
    ET.register_namespace("",SITEMAP_NS)
    previous={}
    if old_source:
        for node in ET.fromstring(old_source):
            previous[node.findtext("{"+SITEMAP_NS+"}loc")]=node.findtext("{"+SITEMAP_NS+"}lastmod")
    root=ET.Element("{"+SITEMAP_NS+"}urlset")
    for path in paths:
        loc=BASE+path
        node=ET.SubElement(root,"{"+SITEMAP_NS+"}url")
        ET.SubElement(node,"{"+SITEMAP_NS+"}loc").text=loc
        # Do not invent modification dates or bump them on scheduled syncs.
        if path in ("/open-iptv-pro/","/open-iptv-pro/huong-dan.html") and previous.get(loc):
            ET.SubElement(node,"{"+SITEMAP_NS+"}lastmod").text=previous[loc]
    ET.indent(root)
    (site/"sitemap.xml").write_bytes(ET.tostring(root,encoding="UTF-8",xml_declaration=True)+b"\n")


def build(site,homepage_source=None):
    site=site.resolve()
    projects=json.loads((REPO_ROOT/"content/project-pages.json").read_text(encoding="utf-8"))["projects"]
    snapshot=json.loads((site/"projects.json").read_text(encoding="utf-8"))["projects"]
    source_path=homepage_source or (site/"vi/index.html" if (site/"vi/index.html").exists() else site/"index.html")
    source=source_path.read_text(encoding="utf-8")
    sitemap_path=site/"sitemap.xml"
    old_sitemap=sitemap_path.read_text(encoding="utf-8") if sitemap_path.exists() else None
    assets=site/"assets"
    assets.mkdir(exist_ok=True)
    if site!=REPO_ROOT:
        shutil.copyfile(REPO_ROOT/"assets/trisang.svg",assets/"trisang.svg")
        shutil.copytree(REPO_ROOT/"assets/projects",assets/"projects",dirs_exist_ok=True)
    (assets/"project-pages.css").write_text(page_css(source),encoding="utf-8")
    paths=[]
    for lang in ("en","vi"):
        path=route(lang=lang)
        file=site/path.lstrip("/")/"index.html"
        file.parent.mkdir(parents=True,exist_ok=True)
        file.write_text(prepare_home(source,lang,projects),encoding="utf-8")
        paths.append(path)
        for project in projects:
            data=(site/project["image"].lstrip("/")).read_bytes()
            if data[:8]!=b"\x89PNG\r\n\x1a\n":
                raise ValueError("Invalid screenshot "+project["image"])
            width,height=struct.unpack(">II",data[16:24])
            p=dict(project,image_width=width,image_height=height)
            path=route(p,lang)
            file=site/path.lstrip("/")/"index.html"
            file.parent.mkdir(parents=True,exist_ok=True)
            file.write_text(render_project(p,lang,projects,snapshot),encoding="utf-8")
            paths.append(path)
    update_auxiliary(site)
    paths+=["/donate/","/swift/","/positron/","/open-iptv-pro/","/open-iptv-pro/huong-dan.html"]
    write_sitemap(site,paths,old_sitemap)
    print("Built 6 project pages, EN/VI homepages and",len(paths),"canonical sitemap URLs")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site",type=Path,required=True)
    parser.add_argument("--homepage-source",type=Path)
    args=parser.parse_args()
    build(args.site,args.homepage_source)
