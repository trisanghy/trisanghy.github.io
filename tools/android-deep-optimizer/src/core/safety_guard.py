"""Anti-brick & anti-bootloop protection layer (Android 8-15 compatible)."""
from __future__ import annotations

import re
from typing import Dict, Iterable, Optional, Set

from .adb_runner import ADBRunner
from .oem_profiles_db import OEM_SENTINEL_PROTECTED, get_all_sentinel_protected, resolve_oem_family

GLOBAL_NEVER_REMOVE: Set[str] = {
    "android",
    "com.android.systemui",
    "com.android.settings",
    "com.android.phone",
    "com.android.providers.telephony",
    "com.android.providers.contacts",
    "com.android.providers.media",
    "com.android.providers.media.module",
    "com.android.providers.downloads",
    "com.android.providers.settings",
    "com.android.documentsui",
    "com.google.android.documentsui",
    "com.android.permissioncontroller",
    "com.google.android.permissioncontroller",
    "com.android.packageinstaller",
    "com.google.android.packageinstaller",
    "com.android.vending",
    "com.google.android.gms",
    "com.google.android.gsf",
    "com.google.android.gsf.login",
    "com.google.android.webview",
    "com.android.webview",
    "com.google.android.syncadapters.contacts",
    "com.google.android.syncadapters.calendar",
    "com.google.android.inputmethod.latin",
    "com.google.android.dialer",
    "com.google.android.contacts",
    "com.google.android.apps.messaging",
    "com.android.mms",
    "com.android.contacts",
    "com.android.incallui",
    "com.android.camera",
    "com.android.camera2",
    "com.android.gallery3d",
    "com.android.externalstorage",
    "com.android.inputdevices",
    "com.android.location.fused",
    "com.android.managedprovisioning",
    "com.android.mms.service",
    "com.android.certinstaller",
    "com.android.vpndialogs",
    "com.android.shell",
    "com.android.storagemanager",
    "com.android.carrierconfig",
    "com.android.calculator2",
    "com.google.android.ext.services",
    "com.google.android.ext.shared",
    "com.google.android.setupwizard",
    "com.google.android.tts",
    "com.qualcomm.qti.telephonyservice",
    "com.qualcomm.qcrilmsgtunnel",
    "org.codeaurora.ims",
    "com.coloros.wirelesssettings",
    "com.coloros.simsettings",
    "com.coloros.usbselection",
    "com.coloros.notificationmanager",
    "com.coloros.recents",
    "com.coloros.oppoguardelf",
    "com.coloros.alarmclock",
    "com.coloros.flashlight",
    "com.coloros.soundrecorder",
    "com.oppo.sos",
    "com.silead.fingerprint",
    "com.fingerprints.extension.service",
} | get_all_sentinel_protected()

PROTECTED_PREFIXES = (
    "com.samsung.android.knox",
    "com.android.providers.",
    "com.android.server.",
    "com.android.bluetooth",
    "com.android.nfc",
    "com.android.networkstack",
    "com.google.android.networkstack",
    "com.android.wifi",
    "com.google.android.wifi",
    "com.google.android.syncadapters",
    "com.samsung.android.biometrics",
    "com.android.keychain",
    "com.android.se",
)

SMS_PACKAGES = {
    "com.google.android.apps.messaging",
    "com.samsung.android.messaging",
    "com.android.mms",
    "com.android.messaging",
    "com.miui.mms",
    "com.coloros.mms",
    "com.vivo.message",
}

CRITICAL_ROLES = [
    "android.app.role.HOME",
    "android.app.role.DIALER",
    "android.app.role.SMS",
    "android.app.role.BROWSER",
    "android.app.role.ASSISTANT",
]


class SafetyGuard:
    def __init__(self, adb: Optional[ADBRunner] = None):
        self.adb = adb

    def _resolve_activity_pkg(self, serial: str, intent_args: str) -> Set[str]:
        if not self.adb:
            return set()
        _, out, _ = self.adb.shell(
            f"cmd package resolve-activity --brief {intent_args}", serial, timeout=8
        )
        for line in reversed(out.splitlines()):
            line = line.strip()
            if "/" in line and "." in line.split("/")[0]:
                return {line.split("/")[0]}
        return set()

    def read_default_roles(self, serial: str) -> Dict[str, Set[str]]:
        roles: Dict[str, Set[str]] = {}
        if not self.adb:
            return roles
        for role in CRITICAL_ROLES:
            _, out, _ = self.adb.shell(f"cmd role get-role-holders {role}", serial, timeout=8)
            holders = {
                tok.strip()
                for tok in re.split(r"[\s,]+", out.strip())
                if "." in tok and not tok.startswith("Error") and "unknown" not in tok.lower()
            }
            roles[role] = holders

        # Android 8/9 fallback when cmd role is unavailable
        if not roles.get("android.app.role.HOME"):
            roles["android.app.role.HOME"] = self._resolve_activity_pkg(
                serial, "-a android.intent.action.MAIN -c android.intent.category.HOME"
            )
        if not roles.get("android.app.role.SMS"):
            _, sms_out, _ = self.adb.shell(
                "settings get secure sms_default_application", serial, timeout=8
            )
            sms_pkg = sms_out.strip()
            if "." in sms_pkg and sms_pkg != "null":
                roles["android.app.role.SMS"] = {sms_pkg}
        if not roles.get("android.app.role.DIALER"):
            roles["android.app.role.DIALER"] = self._resolve_activity_pkg(
                serial, "-a android.intent.action.DIAL"
            )

        # Active IME (keyboard)
        _, ime_out, _ = self.adb.shell(
            "settings get secure default_input_method", serial, timeout=8
        )
        ime_pkg = ime_out.strip().split("/")[0] if "/" in ime_out else ""
        roles["IME"] = {ime_pkg} if (ime_pkg and "." in ime_pkg) else set()
        return roles

    def compute_protected_set(
        self,
        installed_packages: Iterable[str],
        user_packages: Iterable[str],
        roles: Dict[str, Set[str]],
        manufacturer: str = "",
        allow_remove_browsers: bool = True,
        exempt_user_packages: Optional[Iterable[str]] = None,
    ) -> Set[str]:
        installed = set(installed_packages)
        protected: Set[str] = set(GLOBAL_NEVER_REMOVE)

        # Preserve real user-installed apps by default (exempt only explicit Google bloat/game targets)
        exempt_set = set(exempt_user_packages or ())
        for upkg in user_packages:
            if upkg not in exempt_set:
                protected.add(upkg)

        # Preserve OEM-specific sentinels
        oem_family = resolve_oem_family(manufacturer)
        protected.update(OEM_SENTINEL_PROTECTED.get(oem_family, set()))

        # Preserve active default roles (HOME, DIALER, SMS, IME)
        for role_key, pkgs in roles.items():
            if role_key == "android.app.role.BROWSER" and allow_remove_browsers:
                continue
            if role_key == "android.app.role.ASSISTANT":
                continue
            protected.update(pkgs)

        # Prefix guards
        for pkg in installed:
            if any(pkg.startswith(pref) for pref in PROTECTED_PREFIXES):
                protected.add(pkg)

        # Sole SMS guard: never remove the only SMS app (preserve OTP reception)
        installed_sms = installed.intersection(SMS_PACKAGES)
        if len(installed_sms) <= 1:
            protected.update(installed_sms)
        elif "com.google.android.apps.messaging" not in installed_sms:
            protected.update(installed_sms)

        return protected

    def is_protected(self, package: str, protected_set: Set[str]) -> bool:
        if package in protected_set or package in GLOBAL_NEVER_REMOVE:
            return True
        if any(package.startswith(pref) for pref in PROTECTED_PREFIXES):
            return True
        return False
