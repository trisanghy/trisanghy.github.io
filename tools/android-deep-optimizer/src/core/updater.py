"""Self-updater and persisted settings (macOS .dmg/.zip & Windows .exe)."""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

from .adb_runner import IS_MACOS, IS_WINDOWS, get_app_data_dir, hidden_subprocess_kwargs
from .net_utils import urlopen_safe

RELEASES_API_URL = "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100"
RELEASE_BY_TAG_URL = "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases/tags/{tag}"
RAW_VERSION_URL = (
    "https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/"
    "tools/android-deep-optimizer/tools/android-deep-optimizer/VERSION"
)
TAG_PREFIX = "android-deep-optimizer-v"
APP_BUNDLE_NAME = "Android Deep Optimizer.app"


def parse_semver(text: str) -> Tuple[int, ...]:
    m = re.search(r"(\d+(?:\.\d+)*)", text or "")
    if not m:
        return (0,)
    return tuple(int(p) for p in m.group(1).split("."))


def select_platform_asset(assets: List[Dict[str, Any]], platform_name: Optional[str] = None) -> Optional[Dict[str, Any]]:
    is_mac = (platform_name == "Darwin") if platform_name else IS_MACOS
    is_win = (platform_name == "Windows") if platform_name else IS_WINDOWS

    if is_mac:
        # Prefer .dmg on macOS, fallback to .zip
        for ext in (".dmg", ".zip"):
            for a in assets:
                name = str(a.get("name", "")).lower()
                if "macos" in name and name.endswith(ext):
                    return a
    elif is_win:
        for a in assets:
            name = str(a.get("name", "")).lower()
            if "windows" in name and name.endswith(".exe"):
                return a
    return None


class SettingsStore:
    def __init__(self, path: Optional[Path] = None):
        self.path = path or (get_app_data_dir() / "settings.json")

    def load(self) -> Dict[str, Any]:
        defaults = {"auto_check_updates": True}
        if self.path.is_file():
            try:
                data = json.loads(self.path.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    defaults.update(data)
            except Exception:
                pass
        return defaults

    def save(self, updates: Dict[str, Any]) -> Dict[str, Any]:
        cur = self.load()
        cur.update(updates)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_text(json.dumps(cur, ensure_ascii=False, indent=2), encoding="utf-8")
        return cur


class AppUpdater:
    def __init__(self, current_version: str, settings: Optional[SettingsStore] = None):
        self.current_version = current_version
        self.settings = settings or SettingsStore()

    def _fetch_json(self, url: str) -> Any:
        req = urllib.request.Request(
            url,
            headers={
                "User-Agent": f"AndroidDeepOptimizer/{self.current_version}",
                "Accept": "application/vnd.github+json",
                "Cache-Control": "no-cache",
            },
        )
        with urlopen_safe(req, timeout=20) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def _fetch_latest_matching_release(self) -> Optional[Dict[str, Any]]:
        # 1) Direct lookup via branch VERSION file -> exact release tag (immune to other tools pushing releases)
        try:
            req = urllib.request.Request(
                RAW_VERSION_URL,
                headers={
                    "User-Agent": f"AndroidDeepOptimizer/{self.current_version}",
                    "Cache-Control": "no-cache",
                },
            )
            with urlopen_safe(req, timeout=15) as resp:
                remote_ver = resp.read().decode("utf-8").strip()
            if re.match(r"^\d+(?:\.\d+)*$", remote_ver):
                tag = f"{TAG_PREFIX}{remote_ver}"
                rel = self._fetch_json(RELEASE_BY_TAG_URL.format(tag=tag))
                if (
                    isinstance(rel, dict)
                    and not rel.get("draft")
                    and str(rel.get("tag_name", "")).startswith(TAG_PREFIX)
                ):
                    return rel
        except Exception:
            pass

        # 2) Paginated fallback across repo releases (up to 5 pages x 100 = 500 releases)
        matching: List[Dict[str, Any]] = []
        for page in range(1, 6):
            data = self._fetch_json(f"{RELEASES_API_URL}&page={page}")
            if not isinstance(data, list) or not data:
                break
            for r in data:
                if (
                    isinstance(r, dict)
                    and not r.get("draft")
                    and str(r.get("tag_name", "")).startswith(TAG_PREFIX)
                ):
                    matching.append(r)
            if matching or len(data) < 100:
                break

        if not matching:
            return None
        matching.sort(key=lambda r: parse_semver(str(r.get("tag_name", ""))), reverse=True)
        return matching[0]

    def check_for_update(self) -> Dict[str, Any]:
        try:
            latest = self._fetch_latest_matching_release()
        except Exception as exc:
            return {
                "ok": False,
                "has_update": False,
                "current_version": self.current_version,
                "error": str(exc),
            }

        if not latest:
            return {
                "ok": True,
                "has_update": False,
                "current_version": self.current_version,
                "latest_version": self.current_version,
            }

        latest_tag = str(latest["tag_name"])
        latest_ver = latest_tag.replace(TAG_PREFIX, "")
        asset = select_platform_asset(latest.get("assets", []))

        has_update = (
            parse_semver(latest_ver) > parse_semver(self.current_version)
            and asset is not None
        )
        return {
            "ok": True,
            "has_update": has_update,
            "current_version": self.current_version,
            "latest_version": latest_ver,
            "tag_name": latest_tag,
            "release_url": latest.get("html_url", ""),
            "asset_name": asset["name"] if asset else "",
            "download_url": asset["browser_download_url"] if asset else "",
            "size_mb": round(asset["size"] / (1024 * 1024), 2) if asset else 0.0,
        }

    def install_update(self, download_url: str, asset_name: str) -> Dict[str, Any]:
        if not download_url or not asset_name:
            return {"ok": False, "error": "Thiếu liên kết tải bản cập nhật."}

        tmp_dir = Path(tempfile.mkdtemp(prefix="ado_update_"))
        dest_file = tmp_dir / asset_name
        try:
            req = urllib.request.Request(
                download_url,
                headers={"User-Agent": f"AndroidDeepOptimizer/{self.current_version}"},
            )
            with urlopen_safe(req, timeout=180) as resp, open(dest_file, "wb") as out:
                shutil.copyfileobj(resp, out)

            if IS_MACOS:
                return self._apply_macos_update(dest_file, tmp_dir)
            if IS_WINDOWS:
                return self._apply_windows_update(dest_file)
            return {"ok": False, "error": "Tự cập nhật chỉ hỗ trợ macOS và Windows."}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}

    def _apply_macos_update(self, downloaded: Path, tmp_dir: Path) -> Dict[str, Any]:
        target_app = Path("/Applications") / APP_BUNDLE_NAME
        if downloaded.suffix.lower() == ".dmg":
            mount_dir = tmp_dir / "mnt"
            mount_dir.mkdir(exist_ok=True)
            subprocess.run(
                ["hdiutil", "attach", "-nobrowse", "-quiet", "-mountpoint", str(mount_dir), str(downloaded)],
                check=True,
                timeout=60,
                **hidden_subprocess_kwargs(),
            )
            try:
                src_app = mount_dir / APP_BUNDLE_NAME
                if not src_app.exists():
                    found = list(mount_dir.glob("*.app"))
                    if not found:
                        return {"ok": False, "error": "Không tìm thấy file .app trong DMG."}
                    src_app = found[0]
                if target_app.exists():
                    shutil.rmtree(target_app)
                subprocess.run(["ditto", str(src_app), str(target_app)], check=True, timeout=60)
            finally:
                subprocess.run(
                    ["hdiutil", "detach", "-quiet", str(mount_dir)],
                    timeout=30,
                    **hidden_subprocess_kwargs(),
                )
        else:
            if target_app.exists():
                shutil.rmtree(target_app)
            subprocess.run(["ditto", "-xk", str(downloaded), "/Applications/"], check=True, timeout=60)

        subprocess.run(
            ["xattr", "-dr", "com.apple.quarantine", str(target_app)],
            timeout=20,
            **hidden_subprocess_kwargs(),
        )
        subprocess.Popen(["open", "-n", str(target_app)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return {"ok": True, "relaunching": True, "installed_path": str(target_app)}

    def _apply_windows_update(self, downloaded_exe: Path) -> Dict[str, Any]:
        current_exe = Path(sys.executable) if getattr(sys, "frozen", False) else (
            Path(os.environ.get("LOCALAPPDATA", str(Path.home())))
            / "AndroidDeepOptimizer"
            / "AndroidDeepOptimizer.exe"
        )
        current_exe.parent.mkdir(parents=True, exist_ok=True)
        pid = os.getpid()
        ps_script = (
            f"Start-Sleep -Seconds 2; "
            f"try {{ Wait-Process -Id {pid} -Timeout 15 -ErrorAction SilentlyContinue }} catch {{}}; "
            f"Move-Item -Force -LiteralPath '{downloaded_exe}' -Destination '{current_exe}'; "
            f"Start-Process -FilePath '{current_exe}'"
        )
        subprocess.Popen(
            ["powershell", "-NoProfile", "-WindowStyle", "Hidden", "-Command", ps_script],
            **hidden_subprocess_kwargs(),
        )
        return {"ok": True, "relaunching": True, "installed_path": str(current_exe)}
