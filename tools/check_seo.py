#!/usr/bin/env python3
"""Validate crawlable pages, language pairs and URLs in the actual Pages artifact."""
import argparse
from html.parser import HTMLParser
import json
from pathlib import Path
from urllib.parse import urljoin, urlsplit
import xml.etree.ElementTree as ET

from site_seo import BASE, HOME, REPO_ROOT, SITEMAP_NS, route


class Page(HTMLParser):
    def __init__(self, source):
        super().__init__(convert_charrefs=True)
        self.metas, self.links, self.hrefs, self.images = {}, [], [], []
        self.ids, self.jsonld, self.text, self.headings, self.titles, self.stack = [], [], [], [], [], []
        self.lang = None
        self.feed(source)
        self.close()

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "html":
            self.lang = attrs.get("lang")
        if tag == "meta":
            self.metas.setdefault(attrs.get("name") or attrs.get("property"), []).append(attrs.get("content", ""))
        if tag == "link":
            self.links.append(attrs)
        if tag == "a":
            self.hrefs.append(attrs.get("href", ""))
        if tag == "img":
            self.images.append(attrs)
        if "id" in attrs:
            self.ids.append(attrs["id"])
        if tag in ("title", "h1", "script", "style"):
            self.stack.append((tag, attrs, []))

    def handle_endtag(self, tag):
        if self.stack and self.stack[-1][0] == tag:
            name, attrs, data = self.stack.pop()
            value = "".join(data).strip()
            if name == "title":
                self.titles.append(value)
            elif name == "h1":
                self.headings.append(value)
            elif name == "script" and attrs.get("type") == "application/ld+json":
                self.jsonld.append(json.loads(value))

    def handle_data(self, data):
        if self.stack:
            self.stack[-1][2].append(data)
        if not self.stack or self.stack[-1][0] not in ("script", "style"):
            self.text.append(data)


def verify(site):
    projects = json.loads((REPO_ROOT / "content/project-pages.json").read_text(encoding="utf-8"))["projects"]
    expected = {route(lang=lang): HOME[lang] for lang in ("en", "vi")}
    expected.update({route(p, lang): p[lang] for p in projects for lang in ("en", "vi")})
    parsed = {}
    for path, metadata in expected.items():
        file = site / path.lstrip("/") / "index.html"
        assert file.is_file(), "Missing published page: " + path
        source = file.read_text(encoding="utf-8")
        page = parsed[path] = Page(source)
        assert page.lang == ("vi" if path.startswith("/vi/") else "en"), (path, "HTML language")
        assert page.titles == [metadata["title"]], (path, "unique title")
        assert page.metas.get("description") == [metadata["description"]], (path, "description")
        assert page.metas.get("og:title") == page.titles, (path, "Open Graph title")
        assert page.metas.get("og:description") == page.metas["description"], (path, "Open Graph description")
        assert page.metas.get("og:url") == [BASE + path], (path, "Open Graph URL")
        assert page.metas.get("twitter:title") == page.titles, (path, "Twitter title")
        assert len(page.headings) == 1 and page.headings[0], (path, "single H1")
        assert len(set(page.ids)) == len(page.ids), (path, "duplicate IDs")
        assert page.metas.get("robots") and all("noindex" not in v for v in page.metas["robots"]), (path, "indexable")
        assert len(page.jsonld) == 1 and page.jsonld[0]["@graph"], (path, "structured data")
        assert "aggregateRating" not in json.dumps(page.jsonld), "Do not invent ratings"
        assert [l.get("href") for l in page.links if l.get("rel") == "canonical"] == [BASE + path], (path, "self canonical")
        for href in page.hrefs:
            resolved = urlsplit(urljoin(BASE + path, href))
            if resolved.netloc != urlsplit(BASE).netloc or resolved.path.startswith("/open-iptv-pro/"):
                continue  # Separate project Pages repository, checked over HTTP.
            target = site / resolved.path.lstrip("/")
            if resolved.path.endswith("/"):
                target = target / "index.html"
            assert target.is_file(), (path, "broken internal link", href)
            if resolved.path == path and resolved.fragment:
                assert resolved.fragment in page.ids, (path, "broken anchor", href)
        for image in page.images:
            assert "alt" in image and image.get("width") and image.get("height"), (path, "image dimensions/alt")
            src = urlsplit(urljoin(BASE + path, image["src"]))
            if src.netloc == urlsplit(BASE).netloc and not src.path.startswith("/open-iptv-pro/"):
                assert (site / src.path.lstrip("/")).is_file(), (path, "missing image", image["src"])
        visible = " ".join(page.text)
        if "/projects/" in path:
            assert len(visible.split()) > 300, (path, "substantive HTML content")
        else:
            assert all(p["name"] in visible for p in projects), (path, "project names without JavaScript")
            assert "trisang-language-links" in page.ids, (path, "crawlable language selector")
            assert "const homeMeta=" in source and "apply(candidate||(window.location.pathname" in source, (path, "runtime language/metadata")
    for path, page in parsed.items():
        alts = {l.get("hreflang"): l["href"] for l in page.links if l.get("rel") == "alternate"}
        assert set(alts) == {"en", "vi", "x-default"}, (path, "real language URLs only")
        assert alts["x-default"] == alts["en"], (path, "default language")
        for code in ("en", "vi"):
            other = alts[code].removeprefix(BASE)
            assert other in parsed and parsed[other].lang == code, (path, "language target")
            reciprocal = {l.get("hreflang"): l["href"] for l in parsed[other].links if l.get("rel") == "alternate"}
            assert reciprocal == alts, (path, "reciprocal language links")
    assert all(route(p) in parsed["/"].hrefs for p in projects), "Home links to all projects"
    assert all(route(p,"vi") in parsed["/vi/"].hrefs for p in projects), "VI home links to all projects"
    urls = [n.text for n in ET.parse(site / "sitemap.xml").findall(".//{" + SITEMAP_NS + "}loc")]
    assert len(urls) == len(set(urls)) == 13, "13 unique canonical sitemap URLs"
    assert all(BASE + path in urls for path in expected), "Project sitemap coverage"
    for path in ("/donate/", "/swift/", "/positron/"):
        assert BASE + path in urls, "Preserve existing auxiliary URLs"
    robots = (site / "robots.txt").read_text(encoding="utf-8")
    assert "Sitemap: " + BASE + "/sitemap.xml" in robots and "Disallow: /" not in robots
    assert 'content="noindex"' in (site / "404.html").read_text(encoding="utf-8")
    verification = parsed["/"].metas.get("google-site-verification")
    assert verification and parsed["/vi/"].metas.get("google-site-verification") == verification, "Keep Search Console verification"
    print("PASS: 8 EN/VI pages; content; 13 sitemap URLs; canonical/hreflang; links; structured data; images; verification; 404")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", type=Path, required=True)
    args = parser.parse_args()
    verify(args.site.resolve())
