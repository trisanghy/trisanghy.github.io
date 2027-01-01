"""Unit tests for Android Deep Optimizer core modules."""
from __future__ import annotations

import sys
import tempfile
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
from core.profile_engine import ProfileEngine
from core.safety_guard import SafetyGuard
from core.vanced_manager import parse_vanced_html, select_best_abi_url
from main import run_self_test


class TestSafetyAndProfiles(unittest.TestCase):
    def test_anti_brick_protections(self) -> None:
        guard = SafetyGuard(adb=None)
        installed = [
            "com.miui.securitycenter",
            "com.samsung.android.messaging",
            "com.samsung.android.knox.containercore",
            "com.android.vending",
            "com.android.webview",
            "com.android.chrome",
            "com.samsung.android.game.gos",
            "com.zing.zalo",
            "com.android.stk",
        ]
        user_apps = ["com.zing.zalo"]
        roles = {
            "android.app.role.HOME": {"com.sec.android.app.launcher"},
            "android.app.role.SMS": {"com.samsung.android.messaging"},
            "android.app.role.BROWSER": {"com.android.chrome"},
            "IME": {"com.samsung.android.honeyboard"},
        }
        protected = guard.compute_protected_set(
            installed, user_apps, roles, manufacturer="Xiaomi", allow_remove_browsers=True
        )
        # Must protect Xiaomi securitycenter, sole SMS app, Knox, Play Store, WebView, and user apps
        for must_keep in (
            "com.miui.securitycenter",
            "com.samsung.android.messaging",
            "com.samsung.android.knox.containercore",
            "com.android.vending",
            "com.android.webview",
            "com.zing.zalo",
            "com.samsung.android.honeyboard",
        ):
            self.assertIn(must_keep, protected)

        # Chrome, GOS, SIM Toolkit should be eligible when allow_remove_browsers=True
        self.assertNotIn("com.android.chrome", protected)
        self.assertNotIn("com.samsung.android.game.gos", protected)
        self.assertNotIn("com.android.stk", protected)

    def test_senior_mode_targets(self) -> None:
        guard = SafetyGuard(adb=None)
        engine = ProfileEngine(guard)
        installed = [
            "com.google.android.marvin.talkback",
            "com.samsung.android.dynamiclock",
            "com.samsung.android.game.gos",
            "com.zing.zalo",
        ]
        protected = guard.compute_protected_set(installed, ["com.zing.zalo"], {})
        targets_normal = engine.select_targets(installed, protected, {"senior_mode": False})
        targets_senior = engine.select_targets(installed, protected, {"senior_mode": True})
        self.assertNotIn("com.google.android.marvin.talkback", targets_normal)
        self.assertIn("com.google.android.marvin.talkback", targets_senior)
        self.assertIn("com.samsung.android.dynamiclock", targets_senior)
        self.assertNotIn("com.zing.zalo", targets_senior)


class TestDeviceParsers(unittest.TestCase):
    def test_oem_skin_detection(self) -> None:
        self.assertEqual(detect_oem_skin("Samsung", {"ro.build.version.oneui": "60100"}), "One UI 6.1")
        self.assertEqual(detect_oem_skin("Xiaomi", {"ro.mi.os.version.name": "OS1.0"}), "HyperOS OS1.0")
        self.assertEqual(detect_oem_skin("OPPO", {}), "ColorOS")
        self.assertEqual(detect_oem_skin("Google", {}), "Stock Android")

    def test_meminfo_and_storage(self) -> None:
        mem = parse_meminfo("MemTotal:        8388608 kB\nMemAvailable:    4194304 kB\nSwapTotal:       2097152 kB\nSwapFree:        1048576 kB\n")
        self.assertEqual(mem["ram_total_gb"], 8.0)
        self.assertEqual(mem["ram_avail_gb"], 4.0)
        self.assertEqual(mem["swap_total_gb"], 2.0)
        self.assertEqual(mem["swap_used_gb"], 1.0)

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
        self.assertIn("microg", cat_64["morphe_microg"]["download_url"])

        cat_32 = parse_vanced_html(html, "armeabi-v7a")
        self.assertIn("armeabi-v7a", cat_32["youtube_revanced"]["download_url"])
        self.assertIsNone(select_best_abi_url([], "arm64-v8a"))

    def test_main_self_test(self) -> None:
        self.assertEqual(run_self_test(), 0)


if __name__ == "__main__":
    unittest.main()
