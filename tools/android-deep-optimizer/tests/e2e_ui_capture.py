"""End-to-end UI functional tests & Retina screenshot capture (macOS WebKit / Chromium)."""
from __future__ import annotations

import argparse
import json
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from core.backup_restore import BackupRestoreManager
from core.device_inspector import DeviceInspector
from core.optimizer_engine import OptimizerEngine
from core.profile_engine import ProfileEngine
from core.safety_guard import SafetyGuard
from core.vanced_manager import parse_vanced_html


class MockADB:
    """Deterministic ADB mock exercising the real Python engines without a physical USB phone."""

    def __init__(self, logs: List[Dict[str, str]]):
        self.logs = logs
        self.adb_path = "/Users/sang/Android/platform-tools/adb"
        self.after_opt = False

    def log(self, message: str, level: str = "info") -> None:
        self.logs.append({"level": level, "message": message})

    def list_devices(self) -> List[Dict[str, str]]:
        return [
            {
                "serial": "R5CW40MOCK1",
                "state": "device",
                "model": "Galaxy S24",
                "device": "e1q",
                "product": "e1qxxx",
            }
        ]

    def run(self, args: List[str], serial: str | None = None, timeout: int = 30, log_cmd: bool = False):
        return 0, "Success", ""

    def shell(self, command: str, serial: str, timeout: int = 30, log_cmd: bool = False):
        if "echo MFR=" in command:
            ram_plus = "0" if self.after_opt else "4096"
            dns_mode = "hostname" if self.after_opt else "off"
            dns_spec = "dns.adguard-dns.com" if self.after_opt else ""
            out = "\n".join([
                "MFR=Samsung",
                "BRAND=samsung",
                "MODEL=SM-S921B",
                "ANDROID=14",
                "SDK=34",
                "ABI=arm64-v8a",
                "ABILIST=arm64-v8a,armeabi-v7a",
                "SOC=SM8650",
                "BOARD=pineapple",
                "ONEUI=60100",
                "HYPEROS=",
                "MIUI=",
                "VIVOOS=",
                "FONT=1.35",
                "EASY=0",
                f"DNS_MODE={dns_mode}",
                f"DNS_SPEC={dns_spec}",
                f"RAM_PLUS={ram_plus}",
                "PEAK_HZ=120.0",
            ])
            return 0, out, ""
        if command.startswith("cat /proc/meminfo"):
            avail = "5662310" if self.after_opt else "3984588"
            swap_total = "0" if self.after_opt else "4194304"
            swap_free = "0" if self.after_opt else "2516582"
            return 0, (
                f"MemTotal:        8388608 kB\n"
                f"MemAvailable:    {avail} kB\n"
                f"SwapTotal:       {swap_total} kB\n"
                f"SwapFree:        {swap_free} kB\n"
            ), ""
        if command.startswith("df -k /data"):
            avail = "198180864" if self.after_opt else "193986560"
            return 0, f"Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/block/dm-0 268435456 74448896 {avail} 28% /data", ""
        if command.startswith("dumpsys battery"):
            return 0, "  level: 87\n  temperature: 310\n", ""
        if "dumpsys display" in command:
            return 0, "mode 1 fps=60.0\nmode 2 fps=120.0\n", ""
        if command == "pm list packages":
            pkgs = [
                "com.android.vending",
                "com.android.webview",
                "com.samsung.android.knox.containercore",
                "com.samsung.android.messaging",
                "com.samsung.android.honeyboard",
                "com.sec.android.app.launcher",
                "com.zing.zalo",
                "com.vnpay.bidv",
                "vn.gov.vneid",
                "com.samsung.android.game.gos",
                "com.samsung.android.bixby.agent",
                "com.samsung.android.themestore",
                "com.osp.app.signin",
                "com.android.chrome",
                "com.sec.android.app.sbrowser",
                "com.android.stk",
                "com.google.android.marvin.talkback",
                "com.samsung.android.dynamiclock",
                "com.samsung.android.app.aodservice",
                "com.samsung.android.settings.intelligence",
                "com.samsung.cmh",
                "com.android.printspooler",
                "com.king.candycrushsaga",
            ]
            return 0, "\n".join(f"package:{p}" for p in pkgs), ""
        if command == "pm list packages -3":
            return 0, "\n".join(
                f"package:{p}" for p in ["com.zing.zalo", "com.vnpay.bidv", "vn.gov.vneid"]
            ), ""
        if "cmd role get-role-holders" in command:
            if "HOME" in command:
                return 0, "com.sec.android.app.launcher", ""
            if "SMS" in command:
                return 0, "com.samsung.android.messaging", ""
            if "BROWSER" in command:
                return 0, "com.android.chrome", ""
            return 0, "", ""
        if "default_input_method" in command:
            return 0, "com.samsung.android.honeyboard/.service.HoneyBoardService", ""
        if command.startswith("pm uninstall"):
            if "gos" in command or "osp.app.signin" in command:
                return 1, "Failure [DELETE_FAILED_INTERNAL_ERROR]", ""
            return 0, "Success", ""
        if "dumpsys meminfo" in command:
            return 0, (
                "  412,672K: com.android.systemui (pid 2104 / activities)\n"
                "  286,400K: com.zing.zalo (pid 5410 / activities)\n"
                "  198,120K: com.samsung.android.game.gos (pid 3882)\n"
                "  145,920K: com.samsung.android.bixby.agent (pid 4120)\n"
                "  112,384K: com.samsung.cmh (pid 4491)\n"
            ), ""
        if "dumpsys activity services" in command:
            return 0, (
                "  * ServiceRecord{a1 u0 com.samsung.android.game.gos/.GosService}\n"
                "  * ServiceRecord{b2 u0 com.samsung.cmh/.service.CMHService}\n"
                "  * ServiceRecord{c3 u0 com.samsung.android.app.aodservice/.AODService}\n"
                "  * ServiceRecord{d4 u0 com.google.android.gms/.chimera.GmsIntentOperationService}\n"
            ), ""
        if command.startswith("settings put"):
            self.after_opt = True
            return 0, "", ""
        return 0, "Success", ""


class SimulatedDesktopAPI:
    """Runs the real core Python engines against MockADB for E2E verification & screenshots."""

    def __init__(self, tmp_dir: Path):
        self.logs: List[Dict[str, str]] = [
            {"level": "info", "message": "Đã phát hiện ADB tại /Users/sang/Android/platform-tools/adb"},
            {"level": "success", "message": "Kết nối thành công: Samsung SM-S921B (One UI 6.1 • 120Hz • arm64-v8a)"},
        ]
        self.adb = MockADB(self.logs)
        self.inspector = DeviceInspector(self.adb)
        self.safety_guard = SafetyGuard(self.adb)
        self.profile_engine = ProfileEngine(self.safety_guard)
        self.backup_manager = BackupRestoreManager(self.adb)
        self.backup_manager.backup_dir = tmp_dir / "backups"
        self.backup_manager.backup_dir.mkdir(parents=True, exist_ok=True)
        self.optimizer = OptimizerEngine(
            self.adb,
            self.inspector,
            self.safety_guard,
            self.profile_engine,
            self.backup_manager,
        )

    def dispatch(self, method: str, args: List[Any]) -> Any:
        if method == "get_status":
            return {
                "version": "1.1.0.1",
                "adb_path": self.adb.adb_path,
                "progress": {"percent": 100, "message": "Sẵn sàng", "busy": False},
                "logs": self.logs,
            }
        if method == "clear_logs":
            self.logs.clear()
            return {"ok": True}
        if method == "list_devices":
            return {"devices": self.adb.list_devices(), "adb_path": self.adb.adb_path}
        if method == "inspect_device":
            return self.inspector.inspect(args[0])
        if method == "scan_packages":
            info = self.inspector.inspect(args[0])
            all_pkgs, usr_pkgs = self.optimizer.list_packages(args[0])
            roles = self.safety_guard.read_default_roles(args[0])
            protected = self.safety_guard.compute_protected_set(
                all_pkgs, usr_pkgs, roles, manufacturer=info["manufacturer"]
            )
            classified = self.profile_engine.classify_packages(all_pkgs, usr_pkgs, protected)
            return {"total": len(classified), "user_count": len(usr_pkgs), "packages": classified}
        if method == "run_deep_optimize":
            opts = dict(args[1])
            opts["play_alarm"] = False
            opts["auto_reboot"] = False
            res = self.optimizer.run_deep_optimize(args[0], opts)
            return res
        if method == "fetch_vanced":
            abi = args[0] if args else "arm64-v8a"
            sample_html = """
            <a href="https://cdn.vanced.to/morphe-microg-v0.3.1-universal.apk">MicroG</a>
            <a href="https://cdn.vanced.to/revanced-manager-plus-v1.23.1-arm64-v8a.apk">Manager</a>
            <a href="https://cdn.vanced.to/youtube-morphe-v19.47.53-arm64-v8a.apk">Morphe</a>
            <a href="https://cdn.vanced.to/youtube-revanced-v19.47.53-arm64-v8a.apk">ReVanced</a>
            """
            parsed = parse_vanced_html(sample_html, cpu_abi=abi)
            apps = []
            for idx, app in enumerate(parsed.values()):
                apps.append({
                    **app,
                    "cached": idx in (0, 3),
                    "cached_version": app["version"] if idx in (0, 3) else "",
                    "cached_date": "2027-01-01 18:00" if idx in (0, 3) else "",
                })
            return {"ok": True, "abi": abi, "apps": apps}
        if method == "scan_processes":
            return self.optimizer.scan_processes_and_services(args[0])
        if method == "list_backups":
            return {
                "backups": self.backup_manager.list_backups(),
                "groups": self.backup_manager.list_grouped_backups(),
            }
        if method == "delete_backup":
            return self.backup_manager.delete_backup(args[0])
        if method == "delete_device_backups":
            return self.backup_manager.delete_device_backups(args[0])
        if method == "clear_all_backups":
            return self.backup_manager.clear_all_backups()
        if method == "sync_uad":
            return {"ok": True, "source": "cache", "count": 1248}
        if method == "get_settings":
            return {"auto_check_updates": True}
        if method == "set_auto_update":
            return {"auto_check_updates": bool(args[0])}
        if method == "check_update":
            return {"ok": True, "has_update": False, "current_version": "1.1.0.1", "latest_version": "1.1.0.1"}
        if method == "test_alarm":
            return {"ok": True}
        return {"ok": True}


def run_e2e(output_dir: Path) -> None:
    from playwright.sync_api import sync_playwright

    output_dir.mkdir(parents=True, exist_ok=True)
    ui_index = (ROOT / "src" / "ui" / "index.html").as_uri()

    with tempfile.TemporaryDirectory() as tmp:
        sim = SimulatedDesktopAPI(Path(tmp))

        with sync_playwright() as p:
            browser = p.webkit.launch(headless=True)
            context = browser.new_context(
                viewport={"width": 1220, "height": 820},
                device_scale_factor=2,
            )
            page = context.new_page()

            def _py_call(method: str, args: List[Any]):
                return sim.dispatch(method, args)

            page.expose_function("__pyCall", _py_call)
            page.add_init_script(
                """
                window.pywebview = {
                  api: new Proxy({}, {
                    get(_target, prop) {
                      return (...args) => window.__pyCall(String(prop), args);
                    }
                  })
                };
                """
            )

            page.goto(ui_index, wait_until="networkidle")
            page.evaluate("window.dispatchEvent(new Event('pywebviewready'))")
            page.wait_for_selector("#specModel:not(:has-text('—'))", timeout=10000)

            # 1. Verify Senior Mode banner auto-detected, accept it, run 1-tap Deep Optimize
            assert page.locator("#seniorBanner").is_visible(), "Senior Mode banner should auto-appear for font_scale=1.35"
            page.click("#btnAcceptSenior")
            assert page.locator("#optSenior").is_checked(), "Senior Mode checkbox should be checked"

            page.click("#btnDeepOptimize")
            page.wait_for_selector("#beforeAfterCard:not(.hidden)", timeout=10000)
            # Expand log drawer so Chi sees live ADB output too
            page.click("#logToggle")
            page.wait_for_timeout(350)
            page.screenshot(path=str(output_dir / "01-overview-optimize.png"))

            # Collapse log drawer for clean full-height captures on remaining tabs
            page.click("#logToggle")
            page.wait_for_timeout(200)

            # 2. Tab Packages & UAD-NG
            page.click("button[data-tab='packages']")
            page.click("#btnScanPackages")
            page.wait_for_selector("#pkgTableBody tr td code", timeout=10000)
            assert page.locator("#pkgTableBody").inner_text().find("com.samsung.android.knox.containercore") >= 0
            page.wait_for_timeout(250)
            page.screenshot(path=str(output_dir / "02-packages-uad.png"))

            # 3. Tab YouTube Không QC (vanced.to)
            page.click("button[data-tab='vanced']")
            page.wait_for_selector(".vanced-card", timeout=10000)
            assert page.locator(".vanced-card").count() == 4, "Expected 4 vanced.to app cards"
            page.wait_for_timeout(250)
            page.screenshot(path=str(output_dir / "03-vanced-youtube.png"))

            # 4. Tab Processes & Round 2
            page.click("button[data-tab='processes']")
            page.click("#btnScanProc")
            page.wait_for_selector("#topRamList li strong", timeout=10000)
            assert page.locator("#round2List li code").count() >= 3
            page.wait_for_timeout(250)
            page.screenshot(path=str(output_dir / "04-processes-round2.png"))

            # 5. Tab Backup & Restore
            page.click("button[data-tab='backup']")
            page.wait_for_selector(".backup-folder", timeout=10000)
            page.wait_for_selector(".backup-item", timeout=10000)
            assert page.locator(".backup-folder").count() >= 1
            assert page.locator(".backup-item").count() >= 1
            page.wait_for_timeout(250)
            page.screenshot(path=str(output_dir / "05-backup-restore.png"))

            browser.close()

    generated = sorted(p.name for p in output_dir.glob("*.png"))
    print(json.dumps({"e2e_ui_test": "PASS", "screenshots": generated}, ensure_ascii=False))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=str(ROOT / "screenshots"))
    args = parser.parse_args()
    run_e2e(Path(args.out))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
