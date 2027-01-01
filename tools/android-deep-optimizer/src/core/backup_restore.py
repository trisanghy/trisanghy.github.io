"""Per-device JSON backup and 1-tap restore engine."""
from __future__ import annotations

import json
import re
import time
from datetime import datetime
from pathlib import Path
from typing import Any, Dict, List

from .adb_runner import ADBRunner, get_app_data_dir


class BackupRestoreManager:
    def __init__(self, adb: ADBRunner):
        self.adb = adb
        self.backup_dir = get_app_data_dir() / "backups"
        self.backup_dir.mkdir(parents=True, exist_ok=True)

    def create_backup(
        self,
        serial: str,
        model: str,
        packages_to_remove: List[str],
        before_metrics: Dict[str, Any],
    ) -> Dict[str, Any]:
        safe_model = re.sub(r"[^A-Za-z0-9_-]+", "_", model).strip("_") or "device"
        ts = datetime.now().strftime("%Y%m%d_%H%M%S")
        backup_id = f"{safe_model}_{serial}_{ts}"
        record = {
            "id": backup_id,
            "created_at": datetime.now().isoformat(timespec="seconds"),
            "timestamp": int(time.time()),
            "serial": serial,
            "model": model,
            "packages": sorted(set(packages_to_remove)),
            "before_metrics": before_metrics,
        }
        path = self.backup_dir / f"{backup_id}.json"
        path.write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
        return record

    def list_backups(self) -> List[Dict[str, Any]]:
        items: List[Dict[str, Any]] = []
        for f in sorted(self.backup_dir.glob("*.json"), reverse=True):
            try:
                data = json.loads(f.read_text(encoding="utf-8"))
                items.append(data)
            except Exception:
                continue
        return items

    def restore_package(self, serial: str, package: str) -> Dict[str, Any]:
        steps = [
            f"cmd package install-existing {package}",
            f"pm enable {package}",
            f"pm unsuspend {package}",
            f"cmd appops set {package} RUN_IN_BACKGROUND allow",
            f"cmd appops set {package} RUN_ANY_IN_BACKGROUND allow",
            f"am set-standby-bucket {package} active",
        ]
        ok = False
        last_msg = ""
        for cmd in steps:
            code, out, err = self.adb.shell(cmd, serial, timeout=15)
            msg = out or err
            if code == 0 and ("installed" in msg.lower() or "enabled" in msg.lower() or msg == ""):
                ok = True
            if msg:
                last_msg = msg
        return {"package": package, "ok": ok, "message": last_msg or "Đã khôi phục"}

    def restore_backup(self, serial: str, backup_id: str) -> Dict[str, Any]:
        path = self.backup_dir / f"{backup_id}.json"
        if not path.is_file():
            return {"ok": False, "error": "Không tìm thấy bản sao lưu."}
        data = json.loads(path.read_text(encoding="utf-8"))
        restored = []
        failed = []
        for pkg in data.get("packages", []):
            res = self.restore_package(serial, pkg)
            if res["ok"]:
                restored.append(pkg)
            else:
                failed.append({"package": pkg, "message": res["message"]})
        return {
            "ok": True,
            "backup_id": backup_id,
            "restored_count": len(restored),
            "failed_count": len(failed),
            "failed": failed,
        }
