"""Per-device folder JSON backup, delete/cleanup, and 1-tap restore engine."""
from __future__ import annotations

import json
import re
import shutil
import time
from datetime import datetime
from pathlib import Path
from typing import Any, Dict, List, Optional

from .adb_runner import ADBRunner, get_app_data_dir

MAX_BACKUPS_PER_DEVICE = 20


def _safe_slug(value: str, fallback: str = "device") -> str:
    slug = re.sub(r"[^A-Za-z0-9_-]+", "_", str(value or "")).strip("_")
    return slug or fallback


def _device_folder_name(model: str, serial: str) -> str:
    safe_model = _safe_slug(model, "device")
    safe_serial = _safe_slug(serial, "unknown")
    return f"{safe_model}_{safe_serial}"


class BackupRestoreManager:
    def __init__(self, adb: ADBRunner):
        self.adb = adb
        self.backup_dir = get_app_data_dir() / "backups"
        self.backup_dir.mkdir(parents=True, exist_ok=True)
        self._migrate_legacy_files()

    def _migrate_legacy_files(self) -> None:
        """Move legacy flat backup JSON files into per-device subfolders."""
        for f in list(self.backup_dir.glob("*.json")):
            if not f.is_file():
                continue
            try:
                data = json.loads(f.read_text(encoding="utf-8"))
                model = str(data.get("model") or "device")
                serial = str(data.get("serial") or "unknown")
                folder_name = _device_folder_name(model, serial)
                target_dir = self.backup_dir / folder_name
                target_dir.mkdir(parents=True, exist_ok=True)
                target_path = target_dir / f.name
                if not target_path.exists():
                    shutil.move(str(f), str(target_path))
                else:
                    f.unlink(missing_ok=True)
            except Exception:
                continue

    def _prune_device_folder(self, device_dir: Path, keep: int = MAX_BACKUPS_PER_DEVICE) -> None:
        if keep <= 0 or not device_dir.is_dir():
            return
        files = sorted(device_dir.glob("*.json"), key=lambda p: p.stat().st_mtime, reverse=True)
        for old in files[keep:]:
            try:
                old.unlink(missing_ok=True)
            except Exception:
                continue

    def _find_backup_file(self, backup_id: str) -> Optional[Path]:
        if not backup_id or "/" in backup_id or "\\" in backup_id or ".." in backup_id:
            return None
        filename = f"{backup_id}.json"
        for match in self.backup_dir.glob(f"*/{filename}"):
            if match.is_file():
                return match
        direct = self.backup_dir / filename
        if direct.is_file():
            return direct
        return None

    def create_backup(
        self,
        serial: str,
        model: str,
        packages_to_remove: List[str],
        before_metrics: Dict[str, Any],
    ) -> Dict[str, Any]:
        folder_name = _device_folder_name(model, serial)
        device_dir = self.backup_dir / folder_name
        device_dir.mkdir(parents=True, exist_ok=True)

        ts = datetime.now().strftime("%Y%m%d_%H%M%S")
        backup_id = f"{folder_name}_{ts}"
        record = {
            "id": backup_id,
            "device_key": folder_name,
            "created_at": datetime.now().isoformat(timespec="seconds"),
            "timestamp": int(time.time()),
            "serial": serial,
            "model": model,
            "packages": sorted(set(packages_to_remove)),
            "before_metrics": before_metrics,
        }
        path = device_dir / f"{backup_id}.json"
        path.write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
        self._prune_device_folder(device_dir)
        return record

    def list_backups(self) -> List[Dict[str, Any]]:
        self._migrate_legacy_files()
        items: List[Dict[str, Any]] = []
        for f in self.backup_dir.glob("*/*.json"):
            try:
                data = json.loads(f.read_text(encoding="utf-8"))
                data.setdefault("device_key", f.parent.name)
                items.append(data)
            except Exception:
                continue
        items.sort(key=lambda x: (int(x.get("timestamp") or 0), str(x.get("created_at") or "")), reverse=True)
        return items

    def list_grouped_backups(self) -> List[Dict[str, Any]]:
        """Return backups grouped as 1 folder per device, newest device first."""
        items = self.list_backups()
        groups_map: Dict[str, Dict[str, Any]] = {}
        for item in items:
            model = str(item.get("model") or "Thiết bị")
            serial = str(item.get("serial") or "unknown")
            device_key = str(item.get("device_key") or _device_folder_name(model, serial))
            if device_key not in groups_map:
                groups_map[device_key] = {
                    "device_key": device_key,
                    "serial": serial,
                    "model": model,
                    "folder_name": device_key,
                    "count": 0,
                    "total_packages": 0,
                    "latest_at": str(item.get("created_at") or ""),
                    "latest_ts": int(item.get("timestamp") or 0),
                    "backups": [],
                }
            g = groups_map[device_key]
            g["backups"].append(item)
            g["count"] += 1
            g["total_packages"] += len(item.get("packages") or [])
            item_ts = int(item.get("timestamp") or 0)
            if item_ts >= g["latest_ts"]:
                g["latest_ts"] = item_ts
                g["latest_at"] = str(item.get("created_at") or "")
        groups = list(groups_map.values())
        groups.sort(key=lambda g: (g["latest_ts"], g["latest_at"]), reverse=True)
        return groups

    def delete_backup(self, backup_id: str) -> Dict[str, Any]:
        path = self._find_backup_file(backup_id)
        if not path:
            return {"ok": False, "error": "Không tìm thấy bản sao lưu để xóa."}
        parent = path.parent
        path.unlink(missing_ok=True)
        # Clean up empty device folder
        if parent != self.backup_dir and parent.is_dir():
            try:
                if not any(parent.iterdir()):
                    parent.rmdir()
            except Exception:
                pass
        return {"ok": True, "deleted_id": backup_id}

    def delete_device_backups(self, device_key_or_serial: str) -> Dict[str, Any]:
        target = str(device_key_or_serial or "").strip()
        if not target or "/" in target or "\\" in target or ".." in target:
            return {"ok": False, "error": "Thư mục thiết bị không hợp lệ."}
        removed_count = 0
        removed_folders: List[str] = []
        for sub in list(self.backup_dir.iterdir()):
            if not sub.is_dir():
                continue
            matched = sub.name == target or sub.name.endswith(f"_{_safe_slug(target, '__none__')}")
            if not matched:
                for f in sub.glob("*.json"):
                    try:
                        data = json.loads(f.read_text(encoding="utf-8"))
                        if str(data.get("serial") or "") == target:
                            matched = True
                            break
                    except Exception:
                        continue
            if matched:
                removed_count += len(list(sub.glob("*.json")))
                shutil.rmtree(sub, ignore_errors=True)
                removed_folders.append(sub.name)
        if not removed_folders:
            return {"ok": False, "error": "Không tìm thấy thư mục sao lưu của thiết bị này."}
        return {"ok": True, "removed_folders": removed_folders, "deleted_count": removed_count}

    def clear_all_backups(self) -> Dict[str, Any]:
        deleted_count = 0
        for item in list(self.backup_dir.iterdir()):
            try:
                if item.is_dir():
                    deleted_count += len(list(item.glob("*.json")))
                    shutil.rmtree(item, ignore_errors=True)
                elif item.is_file() and item.suffix == ".json":
                    deleted_count += 1
                    item.unlink(missing_ok=True)
            except Exception:
                continue
        return {"ok": True, "deleted_count": deleted_count}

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
        path = self._find_backup_file(backup_id)
        if not path:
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
