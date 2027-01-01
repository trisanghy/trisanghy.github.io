"""Anti-brick & anti-bootloop protection layer."""
from __future__ import annotations

import re
from typing import Dict, Iterable, Set

from .adb_runner import ADBRunner

# Packages that must NEVER be removed on any device (Banking, VNeID, Core OS, Play Store, WebView)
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
    # Xiaomi / HyperOS critical bootloop guard
    "com.miui.securitycenter",
    "com.miui.home",
    "com.xiaomi.finddevice",
    # Samsung Knox core (Banking / VNeID / Keystore integrity)
    "com.samsung.android.knox.containercore",
    "com.samsung.android.knox.kpecore",
    "com.samsung.android.knox.attestation",
    "com.samsung.android.knox.analytics.uploader",
    "com.knox.vpn.proxyhandler",
    "com.sec.enterprise.knox.cloudmdm.smdms",
    "com.samsung.android.kgclient",
    "com.sec.android.app.launcher",
    "com.samsung.android.dialer",
    "com.samsung.android.incallui",
    "com.samsung.android.app.contacts",
    "com.sec.android.app.camera",
    "com.sec.android.gallery3d",
    "com.sec.android.app.myfiles",
    "com.samsung.android.honeyboard",
    # Common keyboards / dialers / cameras / galleries
    "com.google.android.inputmethod.latin",
    "com.google.android.dialer",
    "com.google.android.contacts",
    "com.google.android.apps.messaging",
    "com.android.mms",
    "com.android.camera",
    "com.android.camera2",
    "com.android.gallery3d",
    "com.miui.gallery",
    "com.miui.fileexplorer",
    "com.coloros.gallery3d",
    "com.coloros.filemanager",
    "com.oneplus.gallery",
    "com.vivo.gallery",
}

# Prefix-level guards for critical subsystems (Knox, Keystore, Biometrics, Auth, Core Providers)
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

    def read_default_roles(self, serial: str) -> Dict[str, Set[str]]:
        roles: Dict[str, Set[str]] = {}
        if not self.adb:
            return roles
        for role in CRITICAL_ROLES:
            _, out, _ = self.adb.shell(f"cmd role get-role-holders {role}", serial, timeout=8)
            holders = {
                tok.strip()
                for tok in re.split(r"[\s,]+", out.strip())
                if "." in tok and not tok.startswith("Error")
            }
            roles[role] = holders

        # Also read active IME (keyboard)
        _, ime_out, _ = self.adb.shell(
            "settings get secure default_input_method", serial, timeout=8
        )
        ime_pkg = ime_out.strip().split("/")[0] if "/" in ime_out else ""
        if ime_pkg and "." in ime_pkg:
            roles["IME"] = {ime_pkg}
        else:
            roles["IME"] = set()
        return roles

    def compute_protected_set(
        self,
        installed_packages: Iterable[str],
        user_packages: Iterable[str],
        roles: Dict[str, Set[str]],
        manufacturer: str = "",
        allow_remove_browsers: bool = True,
    ) -> Set[str]:
        installed = set(installed_packages)
        protected: Set[str] = set(GLOBAL_NEVER_REMOVE)

        # Preserve 100% of user-installed apps
        protected.update(user_packages)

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

        # Sole SMS guard: never remove the only SMS app (preserve Samsung Messages for OTP)
        installed_sms = installed.intersection(SMS_PACKAGES)
        if len(installed_sms) <= 1:
            protected.update(installed_sms)
        elif "com.google.android.apps.messaging" not in installed_sms:
            protected.update(installed_sms)

        # Explicit Xiaomi/HyperOS bootloop guard
        if any(k in manufacturer.lower() for k in ("xiaomi", "redmi", "poco")):
            protected.add("com.miui.securitycenter")
            protected.add("com.miui.home")
            protected.add("com.lbe.security.miui")

        return protected

    def is_protected(self, package: str, protected_set: Set[str]) -> bool:
        if package in protected_set or package in GLOBAL_NEVER_REMOVE:
            return True
        if any(package.startswith(pref) for pref in PROTECTED_PREFIXES):
            return True
        return False
