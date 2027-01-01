"""1-Tap Deep Optimizer, 2-Pass Uninstall + OS-Locked Fallback, System Tuning & Round-2 Scan."""
from __future__ import annotations

import re
from typing import Any, Callable, Dict, List, Optional, Set, Tuple

from .adb_runner import ADBRunner
from .backup_restore import BackupRestoreManager
from .device_inspector import DeviceInspector
from .notifier import play_completion_alarm
from .profile_engine import CATEGORY_PACKAGES, OS_LOCKED_KNOWN, ProfileEngine
from .safety_guard import SafetyGuard

ProgressCb = Optional[Callable[[int, str], None]]


class OptimizerEngine:
    def __init__(
        self,
        adb: ADBRunner,
        inspector: DeviceInspector,
        safety_guard: SafetyGuard,
        profile_engine: ProfileEngine,
        backup_manager: BackupRestoreManager,
    ):
        self.adb = adb
        self.inspector = inspector
        self.safety_guard = safety_guard
        self.profile_engine = profile_engine
        self.backup_manager = backup_manager

    def list_packages(self, serial: str) -> Tuple[List[str], List[str]]:
        _, all_raw, _ = self.adb.shell("pm list packages", serial, timeout=20)
        _, usr_raw, _ = self.adb.shell("pm list packages -3", serial, timeout=20)
        all_pkgs = sorted(
            line.replace("package:", "").strip()
            for line in all_raw.splitlines()
            if line.startswith("package:")
        )
        usr_pkgs = sorted(
            line.replace("package:", "").strip()
            for line in usr_raw.splitlines()
            if line.startswith("package:")
        )
        return all_pkgs, usr_pkgs

    def uninstall_two_pass(
        self,
        serial: str,
        packages: List[str],
        protected_set: Set[str],
        dry_run: bool = False,
    ) -> Dict[str, Any]:
        removed: List[str] = []
        restricted: List[str] = []
        skipped_protected: List[str] = []
        failed: List[Dict[str, str]] = []

        # Pass 1: uninstall --user 0 (+ /data/app update cleanup)
        pass1_retry: List[str] = []
        for pkg in packages:
            if self.safety_guard.is_protected(pkg, protected_set):
                skipped_protected.append(pkg)
                continue
            if dry_run:
                removed.append(pkg)
                continue
            code, out, err = self.adb.shell(f"pm uninstall --user 0 {pkg}", serial, timeout=20)
            if code == 0 and "success" in out.lower():
                removed.append(pkg)
                continue
            # Try removing /data/app update first then user 0 uninstall
            self.adb.shell(f"pm uninstall {pkg}", serial, timeout=15)
            code2, out2, err2 = self.adb.shell(f"pm uninstall --user 0 {pkg}", serial, timeout=20)
            if code2 == 0 and "success" in out2.lower():
                removed.append(pkg)
            else:
                pass1_retry.append(pkg)

        # Pass 2: OS-locked fallback (disable-user + suspend + appops ignore + restricted)
        for pkg in pass1_retry:
            if dry_run:
                restricted.append(pkg)
                continue
            cmds = [
                f"pm disable-user --user 0 {pkg}",
                f"pm suspend {pkg}",
                f"cmd appops set {pkg} RUN_IN_BACKGROUND ignore",
                f"cmd appops set {pkg} RUN_ANY_IN_BACKGROUND ignore",
                f"am set-standby-bucket {pkg} restricted",
            ]
            ok_any = False
            last_err = ""
            for cmd in cmds:
                c, o, e = self.adb.shell(cmd, serial, timeout=15)
                if c == 0 and "exception" not in (o + e).lower():
                    ok_any = True
                elif e or o:
                    last_err = e or o
            if ok_any or pkg in OS_LOCKED_KNOWN:
                restricted.append(pkg)
            else:
                failed.append({"package": pkg, "error": last_err or "Không thể gỡ/khóa"})

        return {
            "removed": removed,
            "restricted": restricted,
            "skipped_protected": skipped_protected,
            "failed": failed,
        }

    def apply_adblock_and_privacy(self, serial: str, dry_run: bool = False) -> List[str]:
        cmds = [
            "settings put global private_dns_mode hostname",
            "settings put global private_dns_specifier dns.adguard-dns.com",
            "settings put global adservices_enabled 0",
            "settings put global privacy_sandbox_enabled 0",
            "settings put secure send_action_app_error 0",
            "settings put global upload_log_pref 0",
            "settings put global wifi_scan_always_enabled 0",
            "settings put global ble_scan_always_enabled 0",
            "settings put secure nearby_sharing_slice_uri ''",
        ]
        if dry_run:
            return cmds
        for cmd in cmds:
            self.adb.shell(cmd, serial, timeout=10)
        return cmds

    def apply_hardware_smoothness(
        self,
        serial: str,
        device_info: Dict[str, Any],
        senior_mode: bool = False,
        dry_run: bool = False,
    ) -> List[str]:
        cmds = [
            # Disable RAM Plus / Swap expansion
            "settings put global ram_expand_size 0",
            "settings put global zram_enabled 0",
            # Snappy 0.5x animations
            "settings put global window_animation_scale 0.5",
            "settings put global transition_animation_scale 0.5",
            "settings put global animator_duration_scale 0.5",
            # Cached Apps Freezer & responsiveness
            "settings put global cached_apps_freezer enabled",
            "settings put global activity_starts_logging_enabled 0",
        ]
        # Only enable 90/120Hz if hardware supports > 60Hz
        max_hz = int(device_info.get("max_hz", 60))
        if max_hz >= 90:
            target_hz = 120 if max_hz >= 120 else 90
            cmds.append(f"settings put system peak_refresh_rate {target_hz}.0")
            cmds.append(f"settings put system min_refresh_rate 60.0")

        # Note: in senior_mode, explicitly DO NOT alter font_scale, screen_off_timeout, or eye_comfort
        if not dry_run:
            for cmd in cmds:
                self.adb.shell(cmd, serial, timeout=10)
            # Trim caches
            self.adb.shell("pm trim-caches 999999999999", serial, timeout=30)
        return cmds

    def compile_speed_profile(
        self, serial: str, user_packages: List[str], dry_run: bool = False
    ) -> int:
        if dry_run:
            return len(user_packages)
        compiled = 0
        # Compile core + user packages with speed-profile (capped cleanly per timeout)
        core_targets = ["com.android.systemui", "com.android.vending"]
        for pkg in core_targets + user_packages[:40]:
            code, _, _ = self.adb.shell(
                f"cmd package compile -m speed-profile -f {pkg}", serial, timeout=25
            )
            if code == 0:
                compiled += 1
        return compiled

    def run_deep_optimize(
        self,
        serial: str,
        options: Dict[str, Any],
        progress_cb: ProgressCb = None,
    ) -> Dict[str, Any]:
        dry_run = bool(options.get("dry_run", False))
        senior_mode = bool(options.get("senior_mode", False))
        auto_reboot = bool(options.get("auto_reboot", False))
        play_alarm = bool(options.get("play_alarm", True))

        def step(pct: int, msg: str) -> None:
            self.adb.log(msg, "info")
            if progress_cb:
                progress_cb(pct, msg)

        step(5, "Đang đọc thông số thiết bị trước khi tối ưu...")
        before = self.inspector.inspect(serial)

        step(15, "Đang đọc danh sách gói & quyền Role mặc định (chống brick)...")
        all_pkgs, usr_pkgs = self.list_packages(serial)
        roles = self.safety_guard.read_default_roles(serial)
        protected = self.safety_guard.compute_protected_set(
            all_pkgs,
            usr_pkgs,
            roles,
            manufacturer=before.get("manufacturer", ""),
            allow_remove_browsers=bool(options.get("remove_browsers", True)),
        )

        targets = self.profile_engine.select_targets(all_pkgs, protected, options)
        step(25, f"Xác định {len(targets)} gói rác mục tiêu (giữ nguyên {len(usr_pkgs)} app người dùng).")

        backup_rec = None
        if not dry_run and targets:
            backup_rec = self.backup_manager.create_backup(
                serial, before.get("model", serial), targets, before
            )
            self.adb.log(f"Đã lưu bản sao lưu khôi phục: {backup_rec['id']}", "success")

        step(40, "Đang thực thi gỡ 2 lượt (kèm khóa cứng fallback cho gói bị OS khóa)...")
        debloat_res = self.uninstall_two_pass(serial, targets, protected, dry_run=dry_run)

        if options.get("enable_adblock", True):
            step(62, "Đang bật AdGuard Private DNS & tắt telemetry / quét nền...")
            self.apply_adblock_and_privacy(serial, dry_run=dry_run)

        if options.get("enable_smoothness", True):
            step(75, "Đang tắt RAM Plus, đặt hiệu ứng 0.5x & tối ưu tần số quét theo phần cứng...")
            self.apply_hardware_smoothness(serial, before, senior_mode=senior_mode, dry_run=dry_run)

        compiled_count = 0
        if options.get("compile_apps", True):
            step(85, "Đang biên dịch speed-profile cho ứng dụng chính & ứng dụng người dùng...")
            compiled_count = self.compile_speed_profile(serial, usr_pkgs, dry_run=dry_run)

        rebooted = False
        if auto_reboot and not dry_run:
            step(90, "Đang khởi động lại thiết bị & chờ xác nhận lần cuối...")
            self.adb.run(["reboot"], serial=serial, timeout=15)
            rebooted = self.adb.wait_for_boot(serial, timeout=180)

        step(96, "Đang đo thông số sau tối ưu (So sánh Trước / Sau)...")
        after = self.inspector.inspect(serial) if not dry_run else before

        diff = {
            "ram_avail_before_gb": before["ram_avail_gb"],
            "ram_avail_after_gb": after["ram_avail_gb"],
            "ram_delta_gb": round(after["ram_avail_gb"] - before["ram_avail_gb"], 2),
            "swap_before_gb": before["swap_total_gb"],
            "swap_after_gb": after["swap_total_gb"],
            "storage_free_before_gb": before["storage_free_gb"],
            "storage_free_after_gb": after["storage_free_gb"],
            "storage_freed_gb": round(after["storage_free_gb"] - before["storage_free_gb"], 2),
            "private_dns_before": before["private_dns_specifier"] or before["private_dns_mode"],
            "private_dns_after": after["private_dns_specifier"] or after["private_dns_mode"],
            "removed_count": len(debloat_res["removed"]),
            "restricted_count": len(debloat_res["restricted"]),
            "compiled_count": compiled_count,
        }

        if play_alarm and not dry_run:
            play_completion_alarm()

        step(100, "Hoàn tất tối ưu sâu!" if not dry_run else "Hoàn tất mô phỏng Dry-Run!")
        return {
            "ok": True,
            "dry_run": dry_run,
            "rebooted": rebooted,
            "backup_id": backup_rec["id"] if backup_rec else None,
            "debloat": debloat_res,
            "before": before,
            "after": after,
            "diff": diff,
        }

    def scan_processes_and_services(self, serial: str) -> Dict[str, Any]:
        _, mem_raw, _ = self.adb.shell(
            "dumpsys meminfo --short | head -n 45", serial, timeout=15
        )
        top_ram: List[Dict[str, Any]] = []
        for line in mem_raw.splitlines():
            m = re.match(r"\s*([\d,]+)K:\s+([^\s]+)\s+\(pid\s+(\d+)", line)
            if m:
                kb = int(m.group(1).replace(",", ""))
                top_ram.append({
                    "process": m.group(2),
                    "pid": int(m.group(3)),
                    "ram_mb": round(kb / 1024.0, 1),
                })

        _, svc_raw, _ = self.adb.shell(
            "dumpsys activity services | grep 'ServiceRecord{' | head -n 40",
            serial,
            timeout=15,
        )
        services: List[str] = []
        for line in svc_raw.splitlines():
            m = re.search(r"([a-zA-Z0-9_.]+/[a-zA-Z0-9_.$]+)", line)
            if m and m.group(1) not in services:
                services.append(m.group(1))

        all_pkgs, usr_pkgs = self.list_packages(serial)
        roles = self.safety_guard.read_default_roles(serial)
        protected = self.safety_guard.compute_protected_set(all_pkgs, usr_pkgs, roles)
        round2_candidates = [
            p for p in sorted(CATEGORY_PACKAGES["round2_extras"].intersection(all_pkgs))
            if not self.safety_guard.is_protected(p, protected)
        ]

        return {
            "top_ram": top_ram[:15],
            "services": services[:25],
            "round2_candidates": round2_candidates,
        }

    def clean_round2(self, serial: str, packages: Optional[List[str]] = None) -> Dict[str, Any]:
        all_pkgs, usr_pkgs = self.list_packages(serial)
        roles = self.safety_guard.read_default_roles(serial)
        protected = self.safety_guard.compute_protected_set(all_pkgs, usr_pkgs, roles)
        targets = packages if packages is not None else list(
            CATEGORY_PACKAGES["round2_extras"].intersection(all_pkgs)
        )
        if targets:
            info = self.inspector.inspect(serial)
            self.backup_manager.create_backup(serial, info.get("model", serial), targets, info)
        return self.uninstall_two_pass(serial, targets, protected, dry_run=False)
