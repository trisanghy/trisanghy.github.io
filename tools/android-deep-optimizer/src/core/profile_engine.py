"""Multi-OEM bloatware profiles + Universal Android Debloater NG online sync & cache."""
from __future__ import annotations

import gzip
import json
import time
import urllib.request
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Set

from .adb_runner import get_app_data_dir
from .safety_guard import SafetyGuard

UAD_LISTS_URL = (
    "https://raw.githubusercontent.com/Universal-Debloater-Alliance/"
    "universal-android-debloater-next-generation/main/resources/assets/uad_lists.json"
)

# Built-in curated rules per category (cross-OEM)
CATEGORY_PACKAGES: Dict[str, Set[str]] = {
    "oem_bloat": {
        # Samsung
        "com.osp.app.signin",
        "com.samsung.android.game.gos",
        "com.samsung.android.game.gametools",
        "com.samsung.android.game.gamehome",
        "com.samsung.android.bixby.agent",
        "com.samsung.android.bixby.wakeup",
        "com.samsung.android.app.spage",
        "com.samsung.android.visionintelligence",
        "com.samsung.android.themestore",
        "com.samsung.android.themecenter",
        "com.samsung.android.arzone",
        "com.samsung.android.aremoji",
        "com.samsung.android.ardrawing",
        "com.sec.android.app.samsungapps",
        "com.wssyncmldm",
        "com.sec.android.soagent",
        "com.samsung.android.rubin.app",
        "com.samsung.android.beaconmanager",
        "com.samsung.android.scloud",
        "com.samsung.android.app.tips",
        "com.samsung.android.voc",
        "com.samsung.android.mateagent",
        "com.samsung.android.samsungpass",
        "com.samsung.android.samsungpassautofill",
        "com.samsung.android.spay",
        "com.samsung.android.app.watchmanagerstub",
        "com.samsung.android.kidsinstaller",
        "com.samsung.android.mdx",
        "com.samsung.android.mdecservice",
        # Xiaomi / Redmi / POCO
        "com.miui.msa.global",
        "com.miui.analytics",
        "com.miui.daemon",
        "com.miui.hybrid",
        "com.miui.hybrid.accessory",
        "com.miui.yellowpage",
        "com.xiaomi.mipicks",
        "com.xiaomi.glgm",
        "com.xiaomi.joyose",
        "com.xiaomi.payment",
        "com.miui.cloudservice",
        "com.miui.cloudbackup",
        "com.miui.micloudsync",
        "com.android.thememanager",
        "com.miui.miservice",
        "com.miui.bugreport",
        "com.miui.player",
        "com.miui.videoplayer",
        "com.android.updater",
        "com.xiaomi.account",
        # OPPO / Realme / OnePlus
        "com.heytap.market",
        "com.heytap.themestore",
        "com.heytap.cloud",
        "com.heytap.usercenter",
        "com.heytap.pictorial",
        "com.oplus.games",
        "com.oplus.ota",
        "com.oplus.statistics.rom",
        "com.oplus.logkit",
        "com.coloros.gamespace",
        "com.nearme.gamecenter",
        "com.nearme.statistics.rom",
        # Vivo / iQOO
        "com.vivo.appstore",
        "com.vivo.game",
        "com.vivo.gamecube",
        "com.vivo.easyshare",
        "com.vivo.website",
        "com.vivo.abe",
        "com.bbk.account",
        "com.bbk.cloud",
        "com.bbk.theme",
        "com.bbk.updater",
    },
    "google_bloat": {
        "com.google.android.apps.tachyon",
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
        "com.google.android.apps.turbo",
    },
    "browsers": {
        "com.android.chrome",
        "com.sec.android.app.sbrowser",
        "com.mi.globalbrowser",
        "com.android.browser",
        "com.heytap.browser",
        "com.vivo.browser",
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
    },
    "round2_extras": {
        "com.samsung.android.app.aodservice",
        "com.google.android.settings.intelligence",
        "com.samsung.android.settings.intelligence",
        "com.samsung.cmh",
        "com.android.printspooler",
        "com.android.bips",
        "com.google.android.printservice.recommendation",
        "com.samsung.android.forest",
        "com.samsung.android.smartmirroring",
    },
}

# Packages known to be OS-locked on many devices (eligible for 2nd-pass fallback)
OS_LOCKED_KNOWN: Set[str] = {
    "com.samsung.android.game.gos",
    "com.samsung.android.themecenter",
    "com.osp.app.signin",
    "com.wssyncmldm",
    "com.sec.android.soagent",
    "com.miui.msa.global",
    "com.miui.analytics",
    "com.oplus.ota",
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

    def sync_uad_online(self, force: bool = False) -> Dict[str, Any]:
        if not force and self.uad_data and self.cache_file.is_file():
            age_hours = (time.time() - self.cache_file.stat().st_mtime) / 3600.0
            if age_hours < 24:
                return {"ok": True, "source": "cache", "count": len(self.uad_data)}
        try:
            req = urllib.request.Request(
                UAD_LISTS_URL,
                headers={
                    "User-Agent": "AndroidDeepOptimizer/1.0",
                    "Accept-Encoding": "gzip",
                },
            )
            with urllib.request.urlopen(req, timeout=30) as resp:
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
    ) -> List[Dict[str, Any]]:
        user_set = set(user_packages)
        results: List[Dict[str, Any]] = []
        for pkg in sorted(set(installed_packages)):
            if self.safety_guard.is_protected(pkg, protected_set):
                tier = "protected"
                label = "Lõi hệ thống cấm gỡ"
                if pkg in user_set:
                    label = "App người dùng (Giữ 100%)"
                desc = self.uad_data.get(pkg, {}).get("description", "")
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
        if any(k in low for k in (".game.", "gameloft", "candycrush", "solitaire")):
            return "games"
        return "other"

    def select_targets(
        self,
        installed_packages: Iterable[str],
        protected_set: Set[str],
        options: Dict[str, Any],
    ) -> List[str]:
        installed = set(installed_packages)
        targets: Set[str] = set()
        if options.get("remove_oem_bloat", True):
            targets.update(CATEGORY_PACKAGES["oem_bloat"])
        if options.get("remove_google_bloat", True):
            targets.update(CATEGORY_PACKAGES["google_bloat"])
        if options.get("remove_games", True):
            targets.update(CATEGORY_PACKAGES["games"])
        if options.get("remove_browsers", True):
            targets.update(CATEGORY_PACKAGES["browsers"])
        if options.get("remove_sim_apps", True):
            targets.update(CATEGORY_PACKAGES["sim_apps"])
        if options.get("senior_mode", False):
            targets.update(CATEGORY_PACKAGES["senior_hazards"])

        # Only keep packages currently installed and not protected
        final = [
            p for p in sorted(targets.intersection(installed))
            if not self.safety_guard.is_protected(p, protected_set)
        ]
        return final
