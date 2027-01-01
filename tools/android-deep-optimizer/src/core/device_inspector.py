"""Device inspection: 12+ OEM skins, SoC, RAM/Swap, Storage, Refresh Rate, ABI, Senior Mode hints."""
from __future__ import annotations

import re
from typing import Any, Dict, List

from .adb_runner import ADBRunner
from .oem_profiles_db import resolve_oem_family


def detect_oem_skin(manufacturer: str, props: Dict[str, str]) -> str:
    m = manufacturer.lower()
    if "samsung" in m or props.get("ro.build.version.oneui"):
        oneui = props.get("ro.build.version.oneui", "")
        if oneui.isdigit() and len(oneui) >= 5:
            major = int(oneui) // 10000
            minor = (int(oneui) % 10000) // 100
            return f"One UI {major}.{minor}"
        return "One UI"
    if any(k in m for k in ("xiaomi", "redmi", "poco")):
        if props.get("ro.mi.os.version.name"):
            return f"HyperOS {props['ro.mi.os.version.name']}"
        miui = props.get("ro.miui.ui.version.name", "")
        return f"MIUI {miui}".strip()
    if "oneplus" in m:
        return "OxygenOS"
    if "realme" in m:
        return "Realme UI"
    if "oppo" in m:
        color = props.get("ro.build.version.opporom", "")
        return f"ColorOS {color}".strip()
    if any(k in m for k in ("vivo", "iqoo")):
        os_name = props.get("ro.vivo.os.name", "")
        if "origin" in os_name.lower():
            return "OriginOS"
        return "FuntouchOS"
    if "honor" in m:
        return "MagicOS"
    if "huawei" in m:
        return "EMUI / HarmonyOS"
    if "tecno" in m:
        return "HiOS (Transsion)"
    if "infinix" in m:
        return "XOS (Transsion)"
    if "itel" in m:
        return "itel OS (Transsion)"
    if "motorola" in m:
        return "MyUX / Hello UI"
    if "lenovo" in m:
        return "ZUI"
    if "asus" in m:
        return "ZenUI / ROG UI"
    if "sony" in m:
        return "Xperia UI"
    if "amazon" in m:
        return "Fire OS"
    if any(k in m for k in ("google", "nokia", "hmd", "nothing")):
        return "Stock Android"
    return "Android"


def parse_meminfo(meminfo_text: str) -> Dict[str, float]:
    def grab_kb(key: str) -> int:
        m = re.search(rf"^{key}:\s+(\d+)\s+kB", meminfo_text, re.M)
        return int(m.group(1)) if m else 0

    total_kb = grab_kb("MemTotal")
    avail_kb = grab_kb("MemAvailable") or grab_kb("MemFree")
    swap_total_kb = grab_kb("SwapTotal")
    swap_free_kb = grab_kb("SwapFree")
    return {
        "ram_total_gb": round(total_kb / (1024 * 1024), 2),
        "ram_avail_gb": round(avail_kb / (1024 * 1024), 2),
        "swap_total_gb": round(swap_total_kb / (1024 * 1024), 2),
        "swap_used_gb": round(max(0, swap_total_kb - swap_free_kb) / (1024 * 1024), 2),
    }


def parse_storage_df(df_text: str) -> Dict[str, float]:
    for line in df_text.splitlines():
        parts = line.split()
        if len(parts) >= 4 and (parts[-1] == "/data" or "/data" in parts[-1]):
            try:
                total_kb = int(parts[1])
                avail_kb = int(parts[3])
                return {
                    "storage_total_gb": round(total_kb / (1024 * 1024), 2),
                    "storage_free_gb": round(avail_kb / (1024 * 1024), 2),
                }
            except ValueError:
                pass
    return {"storage_total_gb": 0.0, "storage_free_gb": 0.0}


def parse_supported_refresh_rates(display_dump: str) -> List[int]:
    rates = set()
    for m in re.finditer(r"(?:fps=|refreshRate=)(\d+(?:\.\d+)?)", display_dump):
        val = int(round(float(m.group(1))))
        if 48 <= val <= 165:
            rates.add(val)
    if not rates:
        return [60]
    return sorted(rates)


class DeviceInspector:
    def __init__(self, adb: ADBRunner):
        self.adb = adb

    def inspect(self, serial: str) -> Dict[str, Any]:
        cmd = (
            "echo MFR=$(getprop ro.product.manufacturer); "
            "echo BRAND=$(getprop ro.product.brand); "
            "echo MODEL=$(getprop ro.product.model); "
            "echo ANDROID=$(getprop ro.build.version.release); "
            "echo SDK=$(getprop ro.build.version.sdk); "
            "echo ABI=$(getprop ro.product.cpu.abi); "
            "echo ABILIST=$(getprop ro.product.cpu.abilist); "
            "echo SOC=$(getprop ro.soc.model); "
            "echo BOARD=$(getprop ro.board.platform); "
            "echo ONEUI=$(getprop ro.build.version.oneui); "
            "echo OPPOROM=$(getprop ro.build.version.opporom); "
            "echo HYPEROS=$(getprop ro.mi.os.version.name); "
            "echo MIUI=$(getprop ro.miui.ui.version.name); "
            "echo VIVOOS=$(getprop ro.vivo.os.name); "
            "echo FONT=$(settings get system font_scale); "
            "echo EASY=$(settings get system easy_mode_switch); "
            "echo DNS_MODE=$(settings get global private_dns_mode); "
            "echo DNS_SPEC=$(settings get global private_dns_specifier); "
            "echo RAM_PLUS=$(settings get global ram_expand_size); "
            "echo PEAK_HZ=$(settings get system peak_refresh_rate)"
        )
        _, raw, _ = self.adb.shell(cmd, serial, timeout=15)
        kv: Dict[str, str] = {}
        for line in raw.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                val = v.strip()
                kv[k.strip()] = "" if val in ("null", "None") else val

        manufacturer = kv.get("MFR") or kv.get("BRAND") or "Unknown"
        props_map = {
            "ro.build.version.oneui": kv.get("ONEUI", ""),
            "ro.build.version.opporom": kv.get("OPPOROM", ""),
            "ro.mi.os.version.name": kv.get("HYPEROS", ""),
            "ro.miui.ui.version.name": kv.get("MIUI", ""),
            "ro.vivo.os.name": kv.get("VIVOOS", ""),
        }
        skin = detect_oem_skin(manufacturer, props_map)
        soc = kv.get("SOC") or kv.get("BOARD") or "Unknown"
        sdk_int = int(kv.get("SDK") or 0)

        _, mem_raw, _ = self.adb.shell("cat /proc/meminfo", serial, timeout=10)
        mem = parse_meminfo(mem_raw)

        _, df_raw, _ = self.adb.shell("df -k /data", serial, timeout=10)
        storage = parse_storage_df(df_raw)

        _, bat_raw, _ = self.adb.shell("dumpsys battery", serial, timeout=10)
        bat_level = 0
        m_bat = re.search(r"level:\s*(\d+)", bat_raw)
        if m_bat:
            bat_level = int(m_bat.group(1))

        _, disp_raw, _ = self.adb.shell(
            "dumpsys display | grep -E 'fps=|refreshRate=' | head -n 25",
            serial,
            timeout=10,
        )
        supported_hz = parse_supported_refresh_rates(disp_raw)
        max_hz = max(supported_hz) if supported_hz else 60
        try:
            current_hz = int(round(float(kv.get("PEAK_HZ") or max_hz)))
        except ValueError:
            current_hz = max_hz

        try:
            font_scale = round(float(kv.get("FONT") or "1.0"), 2)
        except ValueError:
            font_scale = 1.0

        easy_raw = kv.get("EASY", "")
        easy_mode_on = (easy_raw == "0") if "samsung" in manufacturer.lower() else (easy_raw == "1")
        senior_suggested = font_scale >= 1.3 or easy_mode_on

        return {
            "serial": serial,
            "manufacturer": manufacturer,
            "oem_family": resolve_oem_family(manufacturer),
            "model": kv.get("MODEL") or serial,
            "android_version": kv.get("ANDROID") or "?",
            "sdk_int": sdk_int,
            "supports_private_dns": sdk_int == 0 or sdk_int >= 28,
            "skin": skin,
            "soc": soc,
            "cpu_abi": kv.get("ABI") or "arm64-v8a",
            "cpu_abilist": kv.get("ABILIST") or kv.get("ABI") or "arm64-v8a",
            "ram_total_gb": mem["ram_total_gb"],
            "ram_avail_gb": mem["ram_avail_gb"],
            "swap_total_gb": mem["swap_total_gb"],
            "swap_used_gb": mem["swap_used_gb"],
            "ram_plus_setting": kv.get("RAM_PLUS") or "N/A",
            "storage_total_gb": storage["storage_total_gb"],
            "storage_free_gb": storage["storage_free_gb"],
            "battery_level": bat_level,
            "supported_hz": supported_hz,
            "max_hz": max_hz,
            "current_hz": current_hz,
            "font_scale": font_scale,
            "easy_mode_on": easy_mode_on,
            "senior_mode_suggested": senior_suggested,
            "private_dns_mode": kv.get("DNS_MODE") or ("n/a (Android <9)" if 0 < sdk_int < 28 else "off"),
            "private_dns_specifier": kv.get("DNS_SPEC") or "",
        }
