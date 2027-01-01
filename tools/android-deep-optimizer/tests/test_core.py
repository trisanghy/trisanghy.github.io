"""Unit tests for Android Deep Optimizer v1.1.0 core & 12-OEM profile database."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from core.device_inspector import (
    detect_oem_skin,
    parse_meminfo,
    parse_storage_df,
    parse_supported_refresh_rates,
)
from core.oem_profiles_db import (
    OEM_BLOAT_PROFILES,
    OEM_SENTINEL_PROTECTED,
    detect_suspicious_user_apps,
    resolve_oem_family,
)
from core.profile_engine import ProfileEngine
from core.safety_guard import SafetyGuard
from core.vanced_manager import parse_vanced_html, select_best_abi_url
from core.updater import SettingsStore, parse_semver, select_platform_asset
from main import run_self_test


class TestSafetyAndMultiOEMProfiles(unittest.TestCase):
    def test_anti_brick_protections_across_oems(self) -> None:
        guard = SafetyGuard(adb=None)
        installed = [
            "com.miui.securitycenter",
            "com.samsung.android.messaging",
            "com.samsung.android.knox.containercore",
            "com.coloros.athena",
            "com.oppo.launcher",
            "com.vivo.permissionmanager",
            "com.hihonor.fido.uafclient",
            "com.transsion.hilauncher",
            "com.android.vending",
            "com.android.webview",
            "com.android.chrome",
            "com.samsung.android.game.gos",
            "com.nearme.gamecenter",
            "com.hihonor.hiviewtunnel",
            "com.transsion.palmstore",
            "com.zing.zalo",
            "com.android.stk",
        ]
        user_apps = ["com.zing.zalo"]
        roles = {
            "android.app.role.HOME": {"com.oppo.launcher"},
            "android.app.role.SMS": {"com.samsung.android.messaging"},
            "android.app.role.BROWSER": {"com.android.chrome"},
            "IME": {"com.samsung.android.honeyboard"},
        }
        protected = guard.compute_protected_set(
            installed, user_apps, roles, manufacturer="Xiaomi", allow_remove_browsers=True
        )
        for must_keep in (
            "com.miui.securitycenter",
            "com.samsung.android.messaging",
            "com.samsung.android.knox.containercore",
            "com.coloros.athena",
            "com.oppo.launcher",
            "com.vivo.permissionmanager",
            "com.hihonor.fido.uafclient",
            "com.transsion.hilauncher",
            "com.android.vending",
            "com.android.webview",
            "com.zing.zalo",
        ):
            self.assertIn(must_keep, protected)

        for safe_bloat in (
            "com.android.chrome",
            "com.samsung.android.game.gos",
            "com.nearme.gamecenter",
            "com.hihonor.hiviewtunnel",
            "com.transsion.palmstore",
            "com.android.stk",
        ):
            self.assertNotIn(safe_bloat, protected)

    def test_oppo_cph1853_legacy_coloros_and_adware(self) -> None:
        guard = SafetyGuard(adb=None)
        engine = ProfileEngine(guard)
        installed = [
            "com.oppo.launcher",
            "com.coloros.athena",
            "com.nearme.gamecenter",
            "com.coloros.avastofferwall",
            "com.coloros.pictorial",
            "com.coloros.mcs",
            "com.oppo.market",
            "com.google.android.music",
            "com.junkcleaner.daveseeburn",
            "com.zing.zalo",
            "com.vnid",
        ]
        user_apps = ["com.junkcleaner.daveseeburn", "com.zing.zalo", "com.vnid"]
        protected = guard.compute_protected_set(installed, user_apps, {}, manufacturer="OPPO")
        targets = engine.select_targets(
            installed, protected, {"senior_mode": True, "remove_adware": True}, manufacturer="OPPO"
        )
        for expected in (
            "com.nearme.gamecenter",
            "com.coloros.avastofferwall",
            "com.coloros.pictorial",
            "com.coloros.mcs",
            "com.oppo.market",
            "com.google.android.music",
            "com.junkcleaner.daveseeburn",
        ):
            self.assertIn(expected, targets)
        self.assertNotIn("com.oppo.launcher", targets)
        self.assertNotIn("com.coloros.athena", targets)
        self.assertNotIn("com.zing.zalo", targets)
        self.assertNotIn("com.vnid", targets)

    def test_adware_and_low_ram_duplicate_detector(self) -> None:
        hits = detect_suspicious_user_apps(
            ["com.junkcleaner.daveseeburn", "com.facebook.katana", "com.facebook.lite", "com.zing.zalo"],
            ram_total_gb=3.0,
        )
        pkgs = {h["package"]: h["severity"] for h in hits}
        self.assertEqual(pkgs.get("com.junkcleaner.daveseeburn"), "high")
        self.assertEqual(pkgs.get("com.facebook.katana"), "advisory")
        self.assertNotIn("com.zing.zalo", pkgs)

    def test_12_oem_families_present(self) -> None:
        self.assertGreaterEqual(len(OEM_BLOAT_PROFILES), 12)
        self.assertGreaterEqual(len(OEM_SENTINEL_PROTECTED), 10)
        self.assertEqual(resolve_oem_family("TECNO"), "transsion")
        self.assertEqual(resolve_oem_family("HONOR"), "huawei_honor")
        self.assertEqual(resolve_oem_family("OPPO"), "oppo_bbk")


class TestDeviceParsers(unittest.TestCase):
    def test_oem_skin_detection(self) -> None:
        self.assertEqual(detect_oem_skin("Samsung", {"ro.build.version.oneui": "60100"}), "One UI 6.1")
        self.assertEqual(detect_oem_skin("Xiaomi", {"ro.mi.os.version.name": "OS1.0"}), "HyperOS OS1.0")
        self.assertEqual(detect_oem_skin("OPPO", {"ro.build.version.opporom": "V5.1"}), "ColorOS V5.1")
        self.assertEqual(detect_oem_skin("HONOR", {}), "MagicOS")
        self.assertEqual(detect_oem_skin("TECNO", {}), "HiOS (Transsion)")
        self.assertEqual(detect_oem_skin("Google", {}), "Stock Android")

    def test_meminfo_and_storage(self) -> None:
        mem = parse_meminfo("MemTotal:        8388608 kB\nMemAvailable:    4194304 kB\nSwapTotal:       2097152 kB\nSwapFree:        1048576 kB\n")
        self.assertEqual(mem["ram_total_gb"], 8.0)
        self.assertEqual(mem["ram_avail_gb"], 4.0)
        st = parse_storage_df("Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/block/dm-0 125829120 62914560 62914560 50% /data\n")
        self.assertEqual(st["storage_total_gb"], 120.0)
        self.assertEqual(st["storage_free_gb"], 60.0)

    def test_refresh_rate_parser(self) -> None:
        self.assertEqual(parse_supported_refresh_rates("fps=60.0 fps=120.0"), [60, 120])
        self.assertEqual(parse_supported_refresh_rates("no match"), [60])


class TestVancedParser(unittest.TestCase):
    def test_abi_selection_and_html_parse(self) -> None:
        html = """
        <a href="https://cdn.vanced.to/morphe-microg-v0.3.1-universal.apk">MicroG</a>
        <a href="https://cdn.vanced.to/revanced-manager-plus-v1.22.0-arm64-v8a.apk">Mgr</a>
        <a href="https://cdn.vanced.to/youtube-morphe-v19.45.38-arm64-v8a.apk">YT Morphe</a>
        <a href="https://cdn.vanced.to/youtube-revanced-v19.45.38-arm64-v8a.apk">YT RV</a>
        <a href="https://cdn.vanced.to/youtube-revanced-v19.45.38-armeabi-v7a.apk">YT RV 32</a>
        """
        cat_64 = parse_vanced_html(html, "arm64-v8a")
        self.assertIn("arm64-v8a", cat_64["youtube_revanced"]["download_url"])
        cat_32 = parse_vanced_html(html, "armeabi-v7a")
        self.assertIn("armeabi-v7a", cat_32["youtube_revanced"]["download_url"])
        self.assertIsNone(select_best_abi_url([], "arm64-v8a"))

    def test_main_self_test(self) -> None:
        self.assertEqual(run_self_test(), 0)


class TestUpdaterAndSettings(unittest.TestCase):
    def test_semver_and_dmg_exe_selection(self) -> None:
        self.assertGreater(parse_semver("android-deep-optimizer-v1.1.0.1"), parse_semver("1.1.0"))
        assets = [
            {"name": "AndroidDeepOptimizer-macOS-arm64.zip", "browser_download_url": "https://x/app.zip", "size": 100},
            {"name": "AndroidDeepOptimizer-macOS-arm64.dmg", "browser_download_url": "https://x/app.dmg", "size": 120},
            {"name": "AndroidDeepOptimizer-Windows-x64.exe", "browser_download_url": "https://x/app.exe", "size": 130},
        ]
        mac = select_platform_asset(assets, platform_name="Darwin")
        win = select_platform_asset(assets, platform_name="Windows")
        self.assertIsNotNone(mac)
        self.assertTrue(mac["name"].endswith(".dmg"))
        self.assertIsNotNone(win)
        self.assertTrue(win["name"].endswith(".exe"))

    def test_auto_update_toggle_persistence(self) -> None:
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            store = SettingsStore(Path(tmp) / "settings.json")
            self.assertTrue(store.load()["auto_check_updates"])
            store.save({"auto_check_updates": False})
            self.assertFalse(store.load()["auto_check_updates"])
            store.save({"auto_check_updates": True})
            self.assertTrue(store.load()["auto_check_updates"])


    def test_ssl_context_and_uad_status(self):
        from core.net_utils import build_ssl_context
        ctx = build_ssl_context()
        self.assertIsNotNone(ctx)
        pe = ProfileEngine(SafetyGuard())
        st = pe.get_uad_status()
        self.assertIn("synced", st)
        self.assertIn("count", st)


    def test_v1103_exempt_games_and_google_bloat(self):
        sg = SafetyGuard()
        pe = ProfileEngine(sg)
        installed = [
            "com.zing.zalo",
            "com.vnid",
            "com.facebook.lite",
            "com.google.android.apps.tachyon",
            "com.google.android.music",
            "com.google.android.videos",
            "com.king.candycrushsaga",
            "com.blockblast.vn",
            "com.wood.block.sudoku.puzzle.bm",
            "com.coloros.appmanager",
            "com.daemon.shelper",
            "com.dropboxchmod",
            "com.oppo.qualityprotect",
            "com.qualcomm.wfd.service",
            "com.oppo.launcher",
        ]
        user_pkgs = {
            "com.zing.zalo",
            "com.vnid",
            "com.facebook.lite",
            "com.google.android.apps.tachyon",
            "com.google.android.music",
            "com.google.android.videos",
            "com.king.candycrushsaga",
            "com.blockblast.vn",
            "com.wood.block.sudoku.puzzle.bm",
        }
        opts = {
            "remove_oem_bloat": True,
            "remove_google_bloat": True,
            "remove_games": True,
            "remove_browsers": True,
            "remove_sim_apps": True,
            "senior_mode": True,
        }
        exempt = pe.get_exempt_user_packages(installed, opts)
        protected = sg.compute_protected_set(
            installed, user_pkgs, {}, manufacturer="OPPO", exempt_user_packages=exempt
        )
        targets = set(pe.select_targets(installed, protected, opts, manufacturer="OPPO"))
        # Real user apps & launcher MUST remain protected
        for keep in ("com.zing.zalo", "com.vnid", "com.facebook.lite", "com.oppo.launcher"):
            self.assertNotIn(keep, targets)
            self.assertIn(keep, protected)
        # Google bloat, games & ColorOS 5.x bloat MUST be targeted
        for rem in (
            "com.google.android.apps.tachyon",
            "com.google.android.music",
            "com.google.android.videos",
            "com.king.candycrushsaga",
            "com.blockblast.vn",
            "com.wood.block.sudoku.puzzle.bm",
            "com.coloros.appmanager",
            "com.daemon.shelper",
            "com.dropboxchmod",
            "com.oppo.qualityprotect",
            "com.qualcomm.wfd.service",
        ):
            self.assertIn(rem, targets)


    def test_v1104_uad_recommended_all_oems_old_and_new(self):
        sg = SafetyGuard()
        pe = ProfileEngine(sg)
        pe.uad_data = {
            "com.samsung.android.oldbloat": {"removal": "Recommended"},
            "com.xiaomi.new.hyperos.ad": {"removal": "Recommended"},
            "com.lge.legacy.telemetry": {"removal": "Recommended"},
            "com.vivo.originos.bloat": {"removal": "Recommended"},
            "com.android.vending": {"removal": "Recommended"},  # Safety must block!
            "com.google.android.gms": {"removal": "Recommended"},  # Safety must block!
            "com.zing.zalo": {"removal": "Recommended"},  # User app must stay protected!
            "com.some.advanced.pkg": {"removal": "Advanced"},  # Not auto-removed!
        }
        installed = list(pe.uad_data.keys()) + ["com.random.sudoku.free", "com.android.settings"]
        user_pkgs = {"com.zing.zalo", "com.random.sudoku.free"}
        opts = {
            "remove_oem_bloat": True,
            "remove_google_bloat": True,
            "remove_games": True,
            "use_uad_recommended": True,
        }
        exempt = pe.get_exempt_user_packages(installed, opts)
        protected = sg.compute_protected_set(installed, user_pkgs, {}, manufacturer="Samsung", exempt_user_packages=exempt)
        targets = set(pe.select_targets(installed, protected, opts, manufacturer="Samsung"))
        for expected_rm in (
            "com.samsung.android.oldbloat",
            "com.xiaomi.new.hyperos.ad",
            "com.lge.legacy.telemetry",
            "com.vivo.originos.bloat",
            "com.random.sudoku.free",
        ):
            self.assertIn(expected_rm, targets)
        for expected_keep in (
            "com.android.vending",
            "com.google.android.gms",
            "com.zing.zalo",
            "com.android.settings",
            "com.some.advanced.pkg",
        ):
            self.assertNotIn(expected_keep, targets)


if __name__ == "__main__":
    unittest.main()
