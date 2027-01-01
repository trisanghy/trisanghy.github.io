"""Android Deep Optimizer — Cross-platform Desktop App (macOS .app/.dmg & Windows .exe)."""
from __future__ import annotations

import json
import sys
import threading
from pathlib import Path
from typing import Any, Dict, List

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from core.adb_runner import ADBRunner
from core.backup_restore import BackupRestoreManager
from core.device_inspector import DeviceInspector
from core.notifier import play_completion_alarm
from core.optimizer_engine import OptimizerEngine
from core.profile_engine import ProfileEngine
from core.safety_guard import SafetyGuard
from core.updater import AppUpdater, SettingsStore
from core.vanced_manager import VancedManager

APP_VERSION = "1.1.0.12"


def get_ui_index_path() -> Path:
    if getattr(sys, "frozen", False) and hasattr(sys, "_MEIPASS"):
        base = Path(sys._MEIPASS) / "ui" / "index.html"
        if base.is_file():
            return base
    return SRC_DIR / "ui" / "index.html"


class DesktopAPI:
    def __init__(self) -> None:
        self._logs: List[Dict[str, str]] = []
        self._log_lock = threading.Lock()
        self._progress: Dict[str, Any] = {"percent": 0, "message": "Sẵn sàng", "busy": False}
        self.adb = ADBRunner(log_cb=self._append_log)
        self.inspector = DeviceInspector(self.adb)
        self.safety_guard = SafetyGuard(self.adb)
        self.profile_engine = ProfileEngine(self.safety_guard)
        self.backup_manager = BackupRestoreManager(self.adb)
        self.optimizer = OptimizerEngine(
            self.adb,
            self.inspector,
            self.safety_guard,
            self.profile_engine,
            self.backup_manager,
        )
        self.vanced = VancedManager(self.adb)
        self.settings = SettingsStore()
        self.updater = AppUpdater(APP_VERSION, self.settings)

    def _append_log(self, message: str, level: str = "info") -> None:
        with self._log_lock:
            self._logs.append({"level": level, "message": message})
            if len(self._logs) > 400:
                self._logs = self._logs[-400:]

    def _set_progress(self, percent: int, message: str, busy: bool = True) -> None:
        self._progress = {"percent": percent, "message": message, "busy": busy}

    def get_status(self) -> Dict[str, Any]:
        with self._log_lock:
            logs_copy = list(self._logs)
        return {
            "version": APP_VERSION,
            "adb_path": self.adb.adb_path or "",
            "settings": self.settings.load(),
            "progress": self._progress,
            "logs": logs_copy,
        }

    def get_settings(self) -> Dict[str, Any]:
        return self.settings.load()

    def set_auto_update(self, enabled: bool) -> Dict[str, Any]:
        saved = self.settings.save({"auto_check_updates": bool(enabled)})
        self._append_log(
            f"Đã {'bật' if saved['auto_check_updates'] else 'tắt'} tự động kiểm tra bản cập nhật mới.",
            "info",
        )
        return saved

    def check_update(self) -> Dict[str, Any]:
        self._append_log("Đang quét bản phát hành mới nhất từ GitHub Releases...", "info")
        res = self.updater.check_for_update()
        if res.get("has_update"):
            self._append_log(
                f"Phát hiện bản mới v{res['latest_version']} ({res['asset_name']} — {res['size_mb']} MB).",
                "success",
            )
        elif res.get("ok"):
            self._append_log(f"Đang dùng bản mới nhất (v{APP_VERSION}).", "info")
        else:
            self._append_log(f"Không kiểm tra được cập nhật: {res.get('error', '')}", "warn")
        return res

    def install_update(self, download_url: str, asset_name: str) -> Dict[str, Any]:
        self._set_progress(35, f"Đang tải & cài đặt bản mới ({asset_name})...", busy=True)
        try:
            res = self.updater.install_update(download_url, asset_name)
            if res.get("ok"):
                self._set_progress(100, "Đã cài xong bản mới! Đang khởi động lại ứng dụng...", busy=False)
                self._append_log("Cập nhật hoàn tất — đang khởi động lại ứng dụng.", "success")
                threading.Timer(1.2, lambda: sys.exit(0)).start()
            else:
                self._set_progress(0, "Cập nhật thất bại.", busy=False)
                self._append_log(f"Lỗi cập nhật: {res.get('error', '')}", "warn")
            return res
        finally:
            self._progress["busy"] = False

    def clear_logs(self) -> Dict[str, Any]:
        with self._log_lock:
            self._logs.clear()
        return {"ok": True}

    def ensure_adb(self) -> Dict[str, Any]:
        try:
            path = self.adb.ensure_adb()
            return {"ok": True, "adb_path": path}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}

    def list_devices(self) -> Dict[str, Any]:
        return {"devices": self.adb.list_devices(), "adb_path": self.adb.adb_path or ""}

    def inspect_device(self, serial: str) -> Dict[str, Any]:
        return self.inspector.inspect(serial)

    def get_uad_status(self) -> Dict[str, Any]:
        return self.profile_engine.get_uad_status()

    def sync_uad(self, force: bool = False) -> Dict[str, Any]:
        self._append_log("Đang đồng bộ cơ sở dữ liệu UAD-NG online...", "info")
        res = self.profile_engine.sync_uad_online(force=force)
        if res.get("ok"):
            self._append_log(f"Đã tải {res.get('count', 0)} gói từ UAD-NG ({res.get('source')}).", "success")
        else:
            err = res.get("error", "lỗi kết nối")
            self._append_log(f"Không tải được UAD-NG online ({err}), dùng hồ sơ 12 hãng tích hợp sẵn.", "warn")
        return res

    def scan_packages(self, serial: str) -> Dict[str, Any]:
        self._set_progress(15, "Đang quét thông số & danh sách gói trên máy...", busy=True)
        try:
            info = self.inspector.inspect(serial)
            all_pkgs, usr_pkgs = self.optimizer.list_packages(serial)
            roles = self.safety_guard.read_default_roles(serial)
            protected = self.safety_guard.compute_protected_set(
                all_pkgs, usr_pkgs, roles, manufacturer=info.get("manufacturer", "")
            )
            classified = self.profile_engine.classify_packages(
                all_pkgs, usr_pkgs, protected, ram_total_gb=info.get("ram_total_gb", 0.0)
            )
            self._set_progress(100, f"Đã quét {len(classified)} gói.", busy=False)
            return {
                "total": len(classified),
                "user_count": len(usr_pkgs),
                "packages": classified,
            }
        finally:
            self._progress["busy"] = False

    def run_deep_optimize(self, serial: str, options: Dict[str, Any]) -> Dict[str, Any]:
        self._set_progress(1, "Bắt đầu tối ưu sâu...", busy=True)
        try:
            res = self.optimizer.run_deep_optimize(
                serial,
                options,
                progress_cb=lambda p, m: self._set_progress(p, m, busy=p < 100),
            )
            return res
        finally:
            self._progress["busy"] = False

    def fetch_vanced(self, cpu_abi: str = "arm64-v8a", android_version: str = "") -> Dict[str, Any]:
        return self.vanced.fetch_catalog(cpu_abi=cpu_abi, android_version=android_version)

    def install_vanced(
        self, serial: str, selected_ids: List[str], cpu_abi: str, force_refresh: bool = False
    ) -> Dict[str, Any]:
        self._set_progress(15, "Đang cài bộ YouTube không quảng cáo...", busy=True)
        try:
            res = self.vanced.install_selected(serial, selected_ids, cpu_abi, force_refresh=force_refresh)
            self._set_progress(100, "Hoàn tất cài đặt YouTube không quảng cáo.", busy=False)
            return res
        finally:
            self._progress["busy"] = False

    def scan_processes(self, serial: str) -> Dict[str, Any]:
        self._set_progress(10, "Đang quét tiến trình RAM & dịch vụ nền...", busy=True)
        try:
            res = self.optimizer.scan_processes_and_services(
                serial,
                progress_cb=lambda p, m: self._set_progress(p, m, busy=p < 100),
            )
            self._set_progress(
                100,
                f"Đã quét: {len(res.get('top_ram', []))} tiến trình RAM, {len(res.get('services', []))} dịch vụ, {len(res.get('round2_candidates', []))} gói lượt 2.",
                busy=False,
            )
            return res
        finally:
            self._progress["busy"] = False

    def clean_round2(self, serial: str, packages: List[str]) -> Dict[str, Any]:
        self._set_progress(30, "Đang sao lưu & dọn gói dư thừa lượt 2...", busy=True)
        try:
            res = self.optimizer.clean_round2(serial, packages)
            self._set_progress(
                100,
                f"Đã dọn lượt 2: gỡ {len(res.get('removed', []))} • khóa {len(res.get('restricted', []))}.",
                busy=False,
            )
            return res
        finally:
            self._progress["busy"] = False

    def list_backups(self) -> Dict[str, Any]:
        return {
            "backups": self.backup_manager.list_backups(),
            "groups": self.backup_manager.list_grouped_backups(),
        }

    def delete_backup(self, backup_id: str) -> Dict[str, Any]:
        res = self.backup_manager.delete_backup(backup_id)
        if res.get("ok"):
            self._append_log(f"Đã xóa bản sao lưu: {backup_id}", "info")
        return res

    def delete_device_backups(self, device_key: str) -> Dict[str, Any]:
        res = self.backup_manager.delete_device_backups(device_key)
        if res.get("ok"):
            self._append_log(
                f"Đã xóa thư mục sao lưu của thiết bị {device_key} ({res.get('deleted_count', 0)} bản).",
                "info",
            )
        return res

    def clear_all_backups(self) -> Dict[str, Any]:
        res = self.backup_manager.clear_all_backups()
        if res.get("ok"):
            self._append_log(f"Đã xóa toàn bộ {res.get('deleted_count', 0)} bản sao lưu.", "info")
        return res

    def restore_package(self, serial: str, package: str) -> Dict[str, Any]:
        return self.backup_manager.restore_package(serial, package)

    def restore_backup(self, serial: str, backup_id: str) -> Dict[str, Any]:
        return self.backup_manager.restore_backup(serial, backup_id)

    def test_alarm(self) -> Dict[str, Any]:
        ok = play_completion_alarm(duration_sec=3)
        return {"ok": ok}


def run_self_test() -> int:
    api = DesktopAPI()
    ui_path = get_ui_index_path()
    assert ui_path.is_file(), f"Missing UI file: {ui_path}"
    protected = api.safety_guard.compute_protected_set(
        ["com.miui.securitycenter", "com.samsung.android.messaging", "com.android.chrome"],
        ["com.zing.zalo"],
        {"android.app.role.SMS": {"com.samsung.android.messaging"}},
        manufacturer="Xiaomi",
    )
    assert "com.miui.securitycenter" in protected
    assert "com.samsung.android.messaging" in protected
    assert "com.zing.zalo" in protected
    assert "com.android.chrome" not in protected
    print(json.dumps({"self_test": "PASS", "version": APP_VERSION, "ui": str(ui_path)}))
    return 0


def main() -> int:
    if "--self-test" in sys.argv:
        return run_self_test()

    import webview  # type: ignore

    api = DesktopAPI()
    ui_url = get_ui_index_path().as_uri()
    webview.create_window(
        title="Android Deep Optimizer",
        url=ui_url,
        js_api=api,
        width=1180,
        height=780,
        min_size=(960, 640),
        background_color="#16141A",
    )
    webview.start(debug=False)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
