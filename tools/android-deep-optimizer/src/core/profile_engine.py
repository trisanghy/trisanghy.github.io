"""Multi-OEM bloatware profiles + Universal Android Debloater NG online sync & cache."""
from __future__ import annotations

import gzip
import json
import time
import urllib.request
from typing import Any, Dict, Iterable, List, Set

from .adb_runner import get_app_data_dir
from .net_utils import urlopen_safe
from .oem_profiles_db import (
    detect_suspicious_user_apps,
    get_all_oem_bloat,
    resolve_oem_family,
)
from .safety_guard import SafetyGuard

UAD_LISTS_URL = (
    "https://raw.githubusercontent.com/Universal-Debloater-Alliance/"
    "universal-android-debloater-next-generation/main/resources/assets/uad_lists.json"
)

CATEGORY_PACKAGES: Dict[str, Set[str]] = {
    "oem_bloat": get_all_oem_bloat(),
    "google_bloat": {
        "com.google.android.apps.tachyon",
        "com.google.android.music",
        "com.google.android.videos",
        "com.google.android.apps.youtube.music",
        "com.google.android.youtube",
        "com.google.android.apps.magazines",
        "com.google.android.apps.books",
        "com.google.android.apps.podcasts",
        "com.google.android.apps.subscriptions.red",
        "com.google.android.apps.wellbeing",
        "com.google.android.feedback",
        "com.google.android.partnersetup",
        "com.google.android.projection.gearhead",
        "com.google.android.googlequicksearchbox",
        "com.google.android.apps.googleassistant",
        "com.google.android.apps.bard",
        "com.google.android.gm",
        "com.google.android.apps.docs",
        "com.google.android.apps.docs.editors.docs",
        "com.google.android.apps.docs.editors.sheets",
        "com.google.android.apps.docs.editors.slides",
        "com.google.android.apps.maps",
        "com.google.android.apps.photos",
        "com.google.android.keep",
        "com.google.android.calendar",
        "com.google.android.adservices.api",
        "com.google.android.ondevicepersonalization.services",
        "com.google.mainline.adservices",
        "com.google.mainline.telemetry",
        "com.google.android.safetycore",
        "com.google.android.apps.turbo",
    },
    "browsers": {
        "com.android.chrome",
        "com.sec.android.app.sbrowser",
        "com.mi.globalbrowser",
        "com.android.browser",
        "com.heytap.browser",
        "com.vivo.browser",
        "com.transsion.phoenix",
        "com.huawei.browser",
        "com.hihonor.browser",
        "com.opera.browser",
        "com.opera.mini.native",
        "com.microsoft.emmx",
    },
    "games": {
        "com.king.candycrushsaga",
        "com.king.candycrushsodasaga",
        "com.facebook.services",
        "com.facebook.system",
        "com.facebook.appmanager",
        "com.dti.samsung",
        "com.ironsource.appcloud.oobe",
        "com.aura.oobe.samsung",
        "com.aura.oobe.samsung.gl",
        "com.gameloft.android.GloftAGMP",
        "com.playrix.gardenscapes",
        "com.playrix.homescapes",
        "com.zynga.words3",
        "com.blockblast.vn",
        "com.wood.block.sudoku.puzzle.bm",
    },
    "sim_apps": {
        "com.android.stk",
        "com.android.stk2",
        "com.android.simappdialog",
    },
    "senior_hazards": {
        "com.google.android.marvin.talkback",
        "com.samsung.android.accessibility.talkback",
        "com.samsung.android.app.cocktailbarservice",
        "com.samsung.android.app.appsedge",
        "com.samsung.android.app.taskedge",
        "com.samsung.android.dynamiclock",
        "com.glance.internet",
        "com.miui.android.fashiongallery",
        "com.heytap.pictorial",
        "com.coloros.pictorial",
        "com.coloros.avastofferwall",
        "com.huawei.magazine",
        "com.hihonor.magazine",
        "com.vivo.magazine",
        "com.transsion.magazineservice",
        "com.transsion.magazineservice.hios",
        "com.transsion.magazineservice.xos",
    },
    "round2_extras": {
        "com.samsung.android.app.aodservice",
        "com.oppo.aod",
        "com.google.android.settings.intelligence",
        "com.samsung.android.settings.intelligence",
        "com.samsung.cmh",
        "com.android.printspooler",
        "com.android.bips",
        "com.google.android.printservice.recommendation",
        "com.android.providers.partnerbookmarks",
        "com.caf.fmradio",
        "com.dsi.ant.server",
        "com.samsung.android.forest",
        "com.samsung.android.smartmirroring",
        "com.android.email.partnerprovider",
        "com.android.htmlviewer",
        "com.android.calllogbackup",
        "com.android.wallpaper.livepicker",
        "com.android.wallpaperbackup",
        "com.android.wallpapercropper",
        "com.android.carrierdefaultapp",
        "com.mediatek.omacp",
        "com.qualcomm.qti.loadcarrier",
        "com.qualcomm.wfd.service",
        "com.qualcomm.embms",
        "com.google.android.onetimeinitializer",
        "com.google.android.tag",
    },
}

OS_LOCKED_KNOWN: Set[str] = {
    "com.samsung.android.game.gos",
    "com.samsung.android.themecenter",
    "com.osp.app.signin",
    "com.wssyncmldm",
    "com.sec.android.soagent",
    "com.miui.msa.global",
    "com.miui.analytics",
    "com.oplus.ota",
    "com.oppo.ota",
    "com.coloros.sau",
    "com.nearme.romupdate",
}


class ProfileEngine:
    def __init__(self, safety_guard: SafetyGuard):
        self.safety_guard = safety_guard
        self.cache_file = get_app_data_dir() / "uad_lists.json"
        self.uad_data: Dict[str, dict] = {}
        self._load_local_cache()

    def _load_local_cache(self) -> None:
        if self.cache_file.is_file():
            try:
                self.uad_data = json.loads(self.cache_file.read_text(encoding="utf-8"))
            except Exception:
                self.uad_data = {}

    def get_uad_status(self) -> Dict[str, Any]:
        cached = self.cache_file.is_file() and bool(self.uad_data)
        updated_at = int(self.cache_file.stat().st_mtime) if self.cache_file.is_file() else 0
        return {
            "synced": cached,
            "count": len(self.uad_data),
            "updated_at": updated_at,
        }

    def sync_uad_online(self, force: bool = False) -> Dict[str, Any]:
        if not force and self.uad_data and self.cache_file.is_file():
            age_hours = (time.time() - self.cache_file.stat().st_mtime) / 3600.0
            if age_hours < 24:
                return {"ok": True, "source": "cache", "count": len(self.uad_data)}
        try:
            req = urllib.request.Request(
                UAD_LISTS_URL,
                headers={
                    "User-Agent": "AndroidDeepOptimizer/1.1",
                    "Accept-Encoding": "gzip",
                },
            )
            with urlopen_safe(req, timeout=30) as resp:
                raw = resp.read()
                if resp.headers.get("Content-Encoding", "").lower() == "gzip":
                    raw = gzip.decompress(raw)
                parsed = json.loads(raw.decode("utf-8"))
            if isinstance(parsed, dict) and parsed:
                self.uad_data = parsed
                self.cache_file.write_text(
                    json.dumps(parsed, ensure_ascii=False), encoding="utf-8"
                )
                return {"ok": True, "source": "online", "count": len(parsed)}
        except Exception as exc:
            return {"ok": False, "source": "local", "count": len(self.uad_data), "error": str(exc)}
        return {"ok": False, "source": "local", "count": len(self.uad_data)}

    def classify_packages(
        self,
        installed_packages: Iterable[str],
        user_packages: Iterable[str],
        protected_set: Set[str],
        ram_total_gb: float = 0.0,
    ) -> List[Dict[str, Any]]:
        user_set = set(user_packages)
        adware_map = {
            item["package"]: item
            for item in detect_suspicious_user_apps(user_set, ram_total_gb=ram_total_gb)
        }
        results: List[Dict[str, Any]] = []
        for pkg in sorted(set(installed_packages)):
            if pkg in adware_map and adware_map[pkg]["severity"] == "high":
                tier = "safe"
                label = "Nghi ngờ Adware / Rác QC"
                cat = "adware"
                desc = adware_map[pkg]["reason"]
            elif self.safety_guard.is_protected(pkg, protected_set):
                tier = "protected"
                label = "App người dùng (Giữ 100%)" if pkg in user_set else "Lõi hệ thống cấm gỡ"
                desc = adware_map[pkg]["reason"] if pkg in adware_map else self.uad_data.get(pkg, {}).get("description", "")
                cat = "user" if pkg in user_set else "core"
            else:
                cat = self._match_category(pkg)
                uad_entry = self.uad_data.get(pkg, {})
                uad_removal = str(uad_entry.get("removal", "")).lower()
                desc = uad_entry.get("description", "")
                if cat in ("oem_bloat", "google_bloat", "browsers", "games", "sim_apps", "senior_hazards", "round2_extras"):
                    tier = "safe"
                    label = "An toàn gỡ"
                elif uad_removal == "recommended":
                    tier = "safe"
                    label = "An toàn gỡ (UAD)"
                elif uad_removal in ("advanced", "expert"):
                    tier = "caution"
                    label = "Cần cân nhắc"
                elif uad_removal == "unsafe":
                    tier = "protected"
                    label = "Lõi hệ thống cấm gỡ"
                else:
                    tier = "caution"
                    label = "Cần cân nhắc"

            results.append({
                "package": pkg,
                "tier": tier,
                "label": label,
                "category": cat,
                "is_user_app": pkg in user_set,
                "description": desc,
            })
        return results

    def _match_category(self, pkg: str) -> str:
        for cat, pkgs in CATEGORY_PACKAGES.items():
            if pkg in pkgs:
                return cat
        low = pkg.lower()
        if any(k in low for k in (".game.", "gameloft", "candycrush", "solitaire", "blockblast", "sudoku")):
            return "games"
        return "other"

    GAME_SUBSTRINGS = (".game.", "gameloft", "candycrush", "solitaire", "blockblast", "sudoku")

    def _is_game_package(self, pkg: str) -> bool:
        low = pkg.lower()
        return any(k in low for k in self.GAME_SUBSTRINGS)

    def get_exempt_user_packages(
        self,
        installed_packages: Iterable[str],
        options: Dict[str, Any],
    ) -> Set[str]:
        installed = set(installed_packages)
        exempt: Set[str] = set()
        if options.get("remove_google_bloat", True):
            exempt.update(CATEGORY_PACKAGES["google_bloat"])
        if options.get("remove_games", True):
            exempt.update(CATEGORY_PACKAGES["games"])
            exempt.update(p for p in installed if self._is_game_package(p))
        if options.get("remove_browsers", True):
            exempt.update(CATEGORY_PACKAGES["browsers"])
        return exempt.intersection(installed)

    def select_targets(
        self,
        installed_packages: Iterable[str],
        protected_set: Set[str],
        options: Dict[str, Any],
        manufacturer: str = "",
    ) -> List[str]:
        installed = set(installed_packages)
        targets: Set[str] = set()
        if options.get("remove_oem_bloat", True):
            targets.update(CATEGORY_PACKAGES["oem_bloat"])
            targets.update(CATEGORY_PACKAGES["round2_extras"])
        if options.get("remove_google_bloat", True):
            targets.update(CATEGORY_PACKAGES["google_bloat"])
        if options.get("remove_games", True):
            targets.update(CATEGORY_PACKAGES["games"])
            targets.update(p for p in installed if self._is_game_package(p))
        if options.get("remove_browsers", True):
            targets.update(CATEGORY_PACKAGES["browsers"])
        if options.get("remove_sim_apps", True):
            targets.update(CATEGORY_PACKAGES["sim_apps"])
        if options.get("senior_mode", False):
            targets.update(CATEGORY_PACKAGES["senior_hazards"])
        # Universal coverage for BOTH old & new OEM devices via UAD-NG "Recommended" list
        if options.get("use_uad_recommended", True) and self.uad_data:
            for pkg in installed:
                entry = self.uad_data.get(pkg)
                if isinstance(entry, dict) and str(entry.get("removal", "")).lower() == "recommended":
                    targets.add(pkg)

        # Never touch protected packages, except explicitly flagged high-severity adware if opted in
        final = [
            p for p in sorted(targets.intersection(installed))
            if not self.safety_guard.is_protected(p, protected_set)
        ]
        if options.get("remove_adware", True):
            for item in detect_suspicious_user_apps(installed):
                if item["severity"] == "high" and item["package"] not in final:
                    final.append(item["package"])
        return sorted(set(final))
