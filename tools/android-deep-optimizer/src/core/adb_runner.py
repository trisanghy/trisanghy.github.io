"""Cross-platform hidden ADB runner (zero Terminal/CMD window popup)."""
from __future__ import annotations

import os
import platform
import shutil
import subprocess
import threading
import time
import urllib.request
from .net_utils import urlopen_safe
import zipfile
from pathlib import Path
from typing import Callable, List, Optional, Tuple

IS_WINDOWS = platform.system() == "Windows"
IS_MACOS = platform.system() == "Darwin"
CREATE_NO_WINDOW = 0x08000000 if IS_WINDOWS else 0

PLATFORM_TOOLS_URLS = {
    "Darwin": "https://dl.google.com/android/repository/platform-tools-latest-darwin.zip",
    "Windows": "https://dl.google.com/android/repository/platform-tools-latest-windows.zip",
    "Linux": "https://dl.google.com/android/repository/platform-tools-latest-linux.zip",
}


def get_app_data_dir() -> Path:
    if IS_MACOS:
        base = Path.home() / "Library" / "Application Support" / "AndroidDeepOptimizer"
    elif IS_WINDOWS:
        base = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "AndroidDeepOptimizer"
    else:
        base = Path.home() / ".local" / "share" / "AndroidDeepOptimizer"
    base.mkdir(parents=True, exist_ok=True)
    return base


def hidden_subprocess_kwargs() -> dict:
    kwargs: dict = {
        "stdout": subprocess.PIPE,
        "stderr": subprocess.PIPE,
        "text": True,
        "encoding": "utf-8",
        "errors": "replace",
    }
    if IS_WINDOWS:
        kwargs["creationflags"] = CREATE_NO_WINDOW
        si = subprocess.STARTUPINFO()
        si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        si.wShowWindow = 0
        kwargs["startupinfo"] = si
    return kwargs


class ADBRunner:
    def __init__(self, log_cb: Optional[Callable[[str, str], None]] = None):
        self.log_cb = log_cb
        self._lock = threading.Lock()
        self.adb_path: Optional[str] = self.find_adb()

    def log(self, message: str, level: str = "info") -> None:
        if self.log_cb:
            try:
                self.log_cb(message, level)
            except Exception:
                pass

    def find_adb(self) -> Optional[str]:
        exe = "adb.exe" if IS_WINDOWS else "adb"
        candidates: List[Path] = []
        if IS_MACOS:
            candidates.extend([
                Path("/Users/sang/Android/platform-tools/adb"),
                Path.home() / "Android" / "platform-tools" / "adb",
                Path.home() / "Library" / "Android" / "sdk" / "platform-tools" / "adb",
                Path("/opt/homebrew/bin/adb"),
                Path("/usr/local/bin/adb"),
            ])
        elif IS_WINDOWS:
            local_app = Path(os.environ.get("LOCALAPPDATA", str(Path.home())))
            candidates.extend([
                local_app / "Android" / "Sdk" / "platform-tools" / "adb.exe",
                Path.home() / "Android" / "platform-tools" / "adb.exe",
                Path("C:/Android/platform-tools/adb.exe"),
                Path("C:/platform-tools/adb.exe"),
            ])
        candidates.append(get_app_data_dir() / "platform-tools" / exe)

        for p in candidates:
            if p.is_file():
                return str(p)
        found = shutil.which(exe)
        if found:
            return found
        return None

    def ensure_adb(self) -> str:
        if self.adb_path and Path(self.adb_path).is_file():
            return self.adb_path
        self.adb_path = self.find_adb()
        if self.adb_path:
            return self.adb_path
        return self.download_platform_tools()

    def download_platform_tools(self) -> str:
        sys_name = platform.system()
        url = PLATFORM_TOOLS_URLS.get(sys_name, PLATFORM_TOOLS_URLS["Linux"])
        dest_root = get_app_data_dir()
        zip_path = dest_root / "platform-tools.zip"
        self.log(f"Đang tải Google Platform-Tools (ADB) cho {sys_name}...", "info")
        req = urllib.request.Request(
            url,
            headers={"User-Agent": "AndroidDeepOptimizer/1.0"},
        )
        with urlopen_safe(req, timeout=120) as resp, open(zip_path, "wb") as out:
            shutil.copyfileobj(resp, out)
        with zipfile.ZipFile(zip_path, "r") as zf:
            zf.extractall(dest_root)
        try:
            zip_path.unlink()
        except OSError:
            pass
        exe = "adb.exe" if IS_WINDOWS else "adb"
        adb_bin = dest_root / "platform-tools" / exe
        if not IS_WINDOWS and adb_bin.exists():
            adb_bin.chmod(0o755)
        self.adb_path = str(adb_bin)
        self.log(f"Đã cài đặt ADB tại: {self.adb_path}", "success")
        return self.adb_path

    def run(
        self,
        args: List[str],
        serial: Optional[str] = None,
        timeout: int = 30,
        log_cmd: bool = False,
    ) -> Tuple[int, str, str]:
        adb = self.adb_path or self.find_adb()
        if not adb:
            return 127, "", "Không tìm thấy ADB trên máy."
        cmd = [adb]
        if serial:
            cmd.extend(["-s", serial])
        cmd.extend(args)
        if log_cmd:
            self.log(f"$ adb {' '.join(args)}", "cmd")
        try:
            proc = subprocess.run(
                cmd,
                timeout=timeout,
                **hidden_subprocess_kwargs(),
            )
            return proc.returncode, (proc.stdout or "").strip(), (proc.stderr or "").strip()
        except subprocess.TimeoutExpired:
            return 124, "", f"Quá thời gian ({timeout}s): {' '.join(args)}"
        except Exception as exc:
            return 1, "", str(exc)

    def shell(
        self,
        command: str,
        serial: str,
        timeout: int = 30,
        log_cmd: bool = False,
    ) -> Tuple[int, str, str]:
        return self.run(["shell", command], serial=serial, timeout=timeout, log_cmd=log_cmd)

    def list_devices(self) -> List[dict]:
        code, out, _ = self.run(["devices", "-l"], timeout=10)
        if code != 0:
            return []
        devices = []
        for line in out.splitlines()[1:]:
            line = line.strip()
            if not line:
                continue
            parts = line.split()
            if len(parts) < 2:
                continue
            serial, state = parts[0], parts[1]
            meta = {}
            for tok in parts[2:]:
                if ":" in tok:
                    k, v = tok.split(":", 1)
                    meta[k] = v
            devices.append({
                "serial": serial,
                "state": state,
                "model": meta.get("model", serial).replace("_", " "),
                "device": meta.get("device", ""),
                "product": meta.get("product", ""),
            })
        return devices

    def wait_for_boot(self, serial: str, timeout: int = 180) -> bool:
        deadline = time.time() + timeout
        self.log("Đang chờ thiết bị khởi động lại hoàn tất...", "info")
        time.sleep(5)
        while time.time() < deadline:
            code, out, _ = self.shell("getprop sys.boot_completed", serial, timeout=8)
            if code == 0 and out.strip() == "1":
                self.log("Thiết bị đã khởi động xong và kết nối lại ADB.", "success")
                return True
            time.sleep(3)
        self.log("Hết thời gian chờ thiết bị khởi động lại.", "warn")
        return False
