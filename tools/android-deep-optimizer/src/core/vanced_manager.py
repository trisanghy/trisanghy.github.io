"""Real-time vanced.to APK fetcher, ABI matcher, Local Cache, and post-install configurator."""
from __future__ import annotations

import hashlib
import json
import re
import shutil
import subprocess
import urllib.request
from datetime import datetime
from pathlib import Path
from typing import Any, Dict, List, Optional

from .adb_runner import ADBRunner, get_app_data_dir, hidden_subprocess_kwargs
from .net_utils import urlopen_safe

VANCED_URL = "https://vanced.to/"
LOCAL_SKILL_SCRIPT = Path(
    "/Users/sang/.gemini/config/skills/android-deep-optimize/scripts/fetch_vanced_to.py"
)

DEFAULT_APPS = [
    {
        "id": "morphe_microg",
        "name": "Morphe MicroG",
        "package": "app.revanced.android.gms",
        "alt_packages": ["com.mgoogle.android.gms", "app.morphe.android.gms"],
        "keywords": ["microg", "gms"],
        "description": "Dịch vụ đăng nhập Google nền — tự động miễn tối ưu pin & standby active.",
        "selected": True,
    },
    {
        "id": "revanced_manager_plus",
        "name": "ReVanced Manager Plus",
        "package": "app.revanced.manager.flutter",
        "alt_packages": ["app.revanced.manager"],
        "keywords": ["manager"],
        "description": "Trình quản lý cập nhật các bản vá YouTube không quảng cáo.",
        "selected": True,
    },
    {
        "id": "youtube_morphe",
        "name": "YouTube Morphe",
        "package": "app.morphe.android.youtube",
        "alt_packages": ["app.revanced.android.youtube"],
        "keywords": ["morphe", "youtube"],
        "description": "YouTube không quảng cáo bản Morphe tối ưu mượt nhẹ.",
        "selected": True,
    },
    {
        "id": "youtube_revanced",
        "name": "YouTube ReVanced",
        "package": "app.revanced.android.youtube",
        "alt_packages": [],
        "keywords": ["revanced", "youtube"],
        "description": "YouTube ReVanced — tự động gán mở mặc định link youtube.com & youtu.be.",
        "selected": True,
    },
]


def select_best_abi_url(urls: List[str], cpu_abi: str) -> Optional[str]:
    if not urls:
        return None
    abi_low = cpu_abi.lower()
    # Prefer exact ABI match
    for u in urls:
        ul = u.lower()
        if abi_low in ul:
            return u
    # Prefer universal / nodpi / arm64 fallback
    for token in ("universal", "all", "arm64", "v8a"):
        if token in ("arm64", "v8a") and "v7a" in abi_low:
            continue
        for u in urls:
            if token in u.lower():
                return u
    return urls[0]


def parse_vanced_html(html: str, cpu_abi: str = "arm64-v8a") -> Dict[str, Dict[str, Any]]:
    """Extract APK links and version hints from vanced.to HTML."""
    apk_urls = list(dict.fromkeys(re.findall(r'https?://[^\s"\'<>\\]+\.apk(?:\?[^\s"\'<>\\]*)?', html, re.I)))
    catalog: Dict[str, Dict[str, Any]] = {}
    for app in DEFAULT_APPS:
        matched: List[str] = []
        for u in apk_urls:
            ul = u.lower()
            if app["id"] == "morphe_microg" and ("microg" in ul or "gmscore" in ul):
                matched.append(u)
            elif app["id"] == "revanced_manager_plus" and "manager" in ul:
                matched.append(u)
            elif app["id"] == "youtube_morphe" and "morphe" in ul and "microg" not in ul:
                matched.append(u)
            elif app["id"] == "youtube_revanced" and "youtube" in ul and "morphe" not in ul and "music" not in ul:
                matched.append(u)
        chosen = select_best_abi_url(matched, cpu_abi)
        ver_match = re.search(r"v?(\d+\.\d+(?:\.\d+)?)", chosen or "")
        catalog[app["id"]] = {
            **app,
            "download_url": chosen or "",
            "version": ver_match.group(1) if ver_match else "latest",
            "abi": cpu_abi,
        }
    return catalog


class VancedManager:
    def __init__(self, adb: ADBRunner):
        self.adb = adb
        self.cache_root = get_app_data_dir() / "apk-cache"
        self.cache_root.mkdir(parents=True, exist_ok=True)

    def _manifest_path(self, abi: str) -> Path:
        d = self.cache_root / abi
        d.mkdir(parents=True, exist_ok=True)
        return d / "manifest.json"

    def load_cache_manifest(self, abi: str) -> Dict[str, Any]:
        mp = self._manifest_path(abi)
        if mp.is_file():
            try:
                return json.loads(mp.read_text(encoding="utf-8"))
            except Exception:
                pass
        return {}

    def _save_cache_manifest(self, abi: str, manifest: Dict[str, Any]) -> None:
        self._manifest_path(abi).write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
        )

    def fetch_catalog(self, cpu_abi: str = "arm64-v8a", android_version: str = "") -> Dict[str, Any]:
        cache = self.load_cache_manifest(cpu_abi)
        items: Dict[str, Dict[str, Any]] = {}

        # 1. Inherit local skill script if present on macOS
        if LOCAL_SKILL_SCRIPT.is_file():
            try:
                proc = subprocess.run(
                    ["python3", str(LOCAL_SKILL_SCRIPT), "--abi", cpu_abi, "--json"],
                    timeout=25,
                    **hidden_subprocess_kwargs(),
                )
                if proc.returncode == 0 and proc.stdout.strip().startswith("{"):
                    parsed = json.loads(proc.stdout)
                    if isinstance(parsed, dict):
                        items = parsed
            except Exception:
                pass

        # 2. Live fetch from vanced.to
        if not items:
            try:
                req = urllib.request.Request(
                    VANCED_URL,
                    headers={"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"},
                )
                with urlopen_safe(req, timeout=20) as resp:
                    html = resp.read().decode("utf-8", errors="ignore")
                items = parse_vanced_html(html, cpu_abi=cpu_abi)
            except Exception as exc:
                self.adb.log(f"Không thể kết nối vanced.to ({exc}), dùng dữ liệu cache cục bộ.", "warn")
                items = {app["id"]: {**app, "download_url": "", "version": "cached", "abi": cpu_abi} for app in DEFAULT_APPS}

        # Attach local cache status
        result_list = []
        for app in DEFAULT_APPS:
            entry = items.get(app["id"], {**app, "download_url": "", "version": "latest", "abi": cpu_abi})
            c_info = cache.get(app["id"], {})
            cached_path = Path(c_info.get("path", "")) if c_info.get("path") else None
            is_cached = bool(cached_path and cached_path.is_file())
            result_list.append({
                **entry,
                "cached": is_cached,
                "cached_version": c_info.get("version", "") if is_cached else "",
                "cached_date": c_info.get("updated_at", "") if is_cached else "",
            })

        return {
            "ok": True,
            "abi": cpu_abi,
            "android_version": android_version,
            "apps": result_list,
        }

    def download_or_get_cached(self, app_entry: Dict[str, Any], abi: str, force_refresh: bool = False) -> Optional[Path]:
        app_id = app_entry["id"]
        cache = self.load_cache_manifest(abi)
        c_info = cache.get(app_id, {})
        cached_path = Path(c_info.get("path", "")) if c_info.get("path") else None

        if not force_refresh and cached_path and cached_path.is_file():
            self.adb.log(f"Dùng APK từ bộ nhớ đệm: {app_entry['name']} ({c_info.get('version', '')})", "info")
            return cached_path

        url = app_entry.get("download_url", "")
        if not url:
            return cached_path if (cached_path and cached_path.is_file()) else None

        dest_dir = self.cache_root / abi
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest_file = dest_dir / f"{app_id}.apk"
        self.adb.log(f"Đang tải {app_entry['name']} ({abi}) từ vanced.to...", "info")
        req = urllib.request.Request(
            url,
            headers={"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"},
        )
        with urlopen_safe(req, timeout=120) as resp, open(dest_file, "wb") as out:
            shutil.copyfileobj(resp, out)

        sha = hashlib.sha256(dest_file.read_bytes()).hexdigest()[:16]
        cache[app_id] = {
            "path": str(dest_file),
            "version": app_entry.get("version", "latest"),
            "updated_at": datetime.now().strftime("%Y-%m-%d %H:%M"),
            "sha256": sha,
            "url": url,
        }
        self._save_cache_manifest(abi, cache)
        return dest_file

    def install_selected(
        self,
        serial: str,
        selected_ids: List[str],
        cpu_abi: str,
        force_refresh: bool = False,
    ) -> Dict[str, Any]:
        catalog = self.fetch_catalog(cpu_abi=cpu_abi)
        apps_by_id = {a["id"]: a for a in catalog["apps"]}
        installed = []
        failed = []

        for app_id in selected_ids:
            entry = apps_by_id.get(app_id)
            if not entry:
                continue
            apk_path = self.download_or_get_cached(entry, cpu_abi, force_refresh=force_refresh)
            if not apk_path or not apk_path.is_file():
                failed.append({"id": app_id, "name": entry["name"], "error": "Chưa có link tải trực tiếp từ vanced.to"})
                continue

            self.adb.log(f"Đang cài đặt {entry['name']} lên thiết bị...", "info")
            code, out, err = self.adb.run(["install", "-r", "-g", str(apk_path)], serial=serial, timeout=120)
            if code == 0 and "success" in out.lower():
                installed.append(entry["name"])
                self._post_install_configure(serial, app_id, entry)
            else:
                failed.append({"id": app_id, "name": entry["name"], "error": err or out or "Lỗi cài APK"})

        return {"ok": len(failed) == 0, "installed": installed, "failed": failed}

    def _post_install_configure(self, serial: str, app_id: str, entry: Dict[str, Any]) -> None:
        pkgs = [entry["package"]] + list(entry.get("alt_packages", []))
        if app_id == "morphe_microg":
            for pkg in pkgs:
                self.adb.shell(f"dumpsys deviceidle whitelist +{pkg}", serial, timeout=10)
                self.adb.shell(f"am set-standby-bucket {pkg} active", serial, timeout=10)
            self.adb.log("Đã miễn tối ưu pin & đặt standby active cho Morphe MicroG.", "success")
        elif app_id == "youtube_revanced":
            pkg = entry["package"]
            self.adb.shell(
                f"pm set-app-links-user-selection --user 0 --package {pkg} true youtube.com www.youtube.com m.youtube.com youtu.be",
                serial,
                timeout=10,
            )
            self.adb.shell("pm set-app-links --package com.google.android.youtube 0 all", serial, timeout=10)
            self.adb.log("Đã gán YouTube ReVanced mở mặc định link youtube.com & youtu.be.", "success")
