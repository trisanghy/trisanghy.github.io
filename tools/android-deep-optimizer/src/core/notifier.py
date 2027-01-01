"""Cross-platform completion alarm notification (macOS Alarm.m4r / Windows chime)."""
from __future__ import annotations

import platform
import subprocess
import threading
from pathlib import Path

from .adb_runner import IS_MACOS, IS_WINDOWS, hidden_subprocess_kwargs

MACOS_ALARM_PATH = Path(
    "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/Ringtones/Alarm.m4r"
)
MACOS_FALLBACK_SOUND = Path("/System/Library/Sounds/Glass.aiff")


def play_completion_alarm(duration_sec: int = 5) -> bool:
    """Play completion alarm asynchronously in background without blocking UI."""
    if IS_MACOS:
        sound = MACOS_ALARM_PATH if MACOS_ALARM_PATH.is_file() else MACOS_FALLBACK_SOUND
        if not sound.is_file():
            return False

        def _play_mac() -> None:
            try:
                proc = subprocess.Popen(
                    ["afplay", "-t", str(duration_sec), str(sound)],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                proc.wait(timeout=duration_sec + 3)
            except Exception:
                pass

        threading.Thread(target=_play_mac, daemon=True).start()
        return True

    if IS_WINDOWS:
        def _play_win() -> None:
            try:
                import winsound  # type: ignore

                for freq, dur in [(880, 220), (1175, 220), (1397, 360), (1175, 200), (1760, 480)]:
                    winsound.Beep(freq, dur)
            except Exception:
                try:
                    subprocess.run(
                        [
                            "powershell",
                            "-NoProfile",
                            "-Command",
                            "[System.Media.SystemSounds]::Exclamation.Play()",
                        ],
                        timeout=5,
                        **hidden_subprocess_kwargs(),
                    )
                except Exception:
                    pass

        threading.Thread(target=_play_win, daemon=True).start()
        return True

    return False
