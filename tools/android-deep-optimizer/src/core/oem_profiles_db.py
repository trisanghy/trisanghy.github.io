"""Comprehensive multi-OEM & multi-generation Android debloat profiles (12+ OEM families).

Curated from Universal Android Debloater Next Generation (UAD-ng), Rovoxia AI-Phone-Debloater,
MagicOS/HyperOS/ColorOS/OriginOS/HiOS community lists, and real-device audits (e.g., OPPO CPH1853 Android 8.1).
"""
from __future__ import annotations

import re
from typing import Any, Dict, Iterable, List, Set

# Hard-blocked per-OEM anti-brick / bootloop sentinels (NEVER remove)
OEM_SENTINEL_PROTECTED: Dict[str, Set[str]] = {
    "samsung": {
        "com.samsung.android.knox.containercore",
        "com.samsung.android.knox.kpecore",
        "com.samsung.android.knox.attestation",
        "com.samsung.android.kgclient",
        "com.sec.android.app.launcher",
        "com.samsung.android.dialer",
        "com.samsung.android.incallui",
        "com.samsung.android.app.contacts",
        "com.sec.android.app.camera",
        "com.sec.android.gallery3d",
        "com.sec.android.app.myfiles",
        "com.samsung.android.honeyboard",
        "com.samsung.android.biometrics.app.setting",
        "com.samsung.android.timezone.data_P",
    },
    "xiaomi": {
        "com.miui.securitycenter",
        "com.miui.home",
        "com.xiaomi.finddevice",
        "com.lbe.security.miui",
        "com.miui.gallery",
        "com.miui.fileexplorer",
        "com.android.camera",
        "com.miui.securitycore",
    },
    "oppo_bbk": {
        "com.oppo.launcher",
        "com.android.launcher",
        "com.coloros.athena",
        "com.coloros.safecenter",
        "com.coloros.securitypermission",
        "com.coloros.phonemanager",
        "com.coloros.gallery3d",
        "com.coloros.filemanager",
        "com.oppo.camera",
        "com.oplus.camera",
        "com.oneplus.gallery",
        "com.color.eyeprotect",
        "com.oplus.battery",
    },
    "vivo": {
        "com.bbk.launcher2",
        "com.vivo.permissionmanager",
        "com.vivo.gallery",
        "com.android.camera",
        "com.iqoo.secure",
        "com.vivo.daemonService",
    },
    "huawei_honor": {
        "com.huawei.android.launcher",
        "com.hihonor.android.launcher",
        "com.huawei.systemmanager",
        "com.hihonor.systemmanager",
        "com.huawei.camera",
        "com.hihonor.camera",
        "com.huawei.photos",
        "com.hihonor.photos",
        "com.hihonor.fido.uafclient",
        "com.huawei.hwid",
        "com.hihonor.esimmanager",
    },
    "transsion": {
        "com.transsion.hilauncher",
        "com.transsion.XOSLauncher",
        "com.transsion.itel.launcher",
        "com.transsion.camera",
        "com.transsion.filemanagerx",
        "com.transsion.smartpanel",
    },
    "motorola_lenovo": {
        "com.motorola.launcher3",
        "com.motorola.camera2",
        "com.motorola.camera3",
        "com.motorola.timeweatherwidget",
        "com.zui.launcher",
        "com.zui.camera",
    },
    "asus": {
        "com.asus.launcher",
        "com.asus.camera",
        "com.asus.gallery",
        "com.asus.filemanager",
    },
    "sony": {
        "com.sonymobile.home",
        "com.sonyericsson.android.camera",
        "com.sonyericsson.album",
    },
    "nokia_stock": {
        "com.google.android.apps.nexuslauncher",
        "com.android.launcher3",
        "com.google.android.GoogleCamera",
        "com.google.android.euicc",
    },
}

# Curated OEM bloatware packages (Tier 1 safe + telemetry + OEM stores/OTA/themes/ads)
OEM_BLOAT_PROFILES: Dict[str, Set[str]] = {
    "samsung": {
        "com.osp.app.signin",
        "com.samsung.android.game.gos",
        "com.samsung.android.game.gametools",
        "com.samsung.android.game.gamehome",
        "com.samsung.android.bixby.agent",
        "com.samsung.android.bixby.wakeup",
        "com.samsung.android.app.spage",
        "com.samsung.android.visionintelligence",
        "com.samsung.android.themestore",
        "com.samsung.android.themecenter",
        "com.samsung.android.arzone",
        "com.samsung.android.aremoji",
        "com.samsung.android.ardrawing",
        "com.sec.android.app.samsungapps",
        "com.wssyncmldm",
        "com.sec.android.soagent",
        "com.samsung.android.rubin.app",
        "com.samsung.android.beaconmanager",
        "com.samsung.android.scloud",
        "com.samsung.android.app.tips",
        "com.samsung.android.voc",
        "com.samsung.android.mateagent",
        "com.samsung.android.samsungpass",
        "com.samsung.android.samsungpassautofill",
        "com.samsung.android.spay",
        "com.samsung.android.app.watchmanagerstub",
        "com.samsung.android.kidsinstaller",
        "com.samsung.android.mdx",
        "com.samsung.android.mdecservice",
        "com.dti.samsung",
        "com.ironsource.appcloud.oobe",
        "com.aura.oobe.samsung",
        "com.aura.oobe.samsung.gl",
    },
    "xiaomi": {
        "com.miui.msa.global",
        "com.miui.analytics",
        "com.miui.daemon",
        "com.miui.hybrid",
        "com.miui.hybrid.accessory",
        "com.miui.yellowpage",
        "com.xiaomi.mipicks",
        "com.xiaomi.glgm",
        "com.xiaomi.joyose",
        "com.xiaomi.payment",
        "com.miui.cloudservice",
        "com.miui.cloudbackup",
        "com.miui.micloudsync",
        "com.android.thememanager",
        "com.miui.miservice",
        "com.miui.bugreport",
        "com.miui.player",
        "com.miui.videoplayer",
        "com.android.updater",
        "com.xiaomi.account",
        "com.miui.android.fashiongallery",
        "com.miui.touchassistant",
        "com.xiaomi.mirecycle",
        "com.xiaomi.midrop",
    },
    "oppo_bbk": {
        # Legacy ColorOS 5-7 (verified on OPPO CPH1853 Android 8.1)
        "com.nearme.gamecenter",
        "com.nearme.themespace",
        "com.nearme.romupdate",
        "com.nearme.atlas",
        "com.nearme.deamon",
        "com.nearme.statistics.rom",
        "com.oppo.market",
        "com.oppo.ota",
        "com.oppo.usercenter",
        "com.oppo.quicksearchbox",
        "com.oppo.logkit",
        "com.oppo.logkitsdservice",
        "com.oppo.criticallog",
        "com.oppo.operationManual",
        "com.oppo.aod",
        "com.oppo.music",
        "com.oppoex.afterservice",
        "com.oppo.partnerbrowsercustomizations",
        "com.coloros.avastofferwall",
        "com.coloros.pictorial",
        "com.coloros.assistantscreen",
        "com.coloros.mcs",
        "com.coloros.cloud",
        "com.coloros.backuprestore",
        "com.coloros.backuprestore.remoteservice",
        "com.coloros.wifibackuprestore",
        "com.coloros.sau",
        "com.coloros.operationtips",
        "com.coloros.childrenspace",
        "com.coloros.floatassistant",
        "com.coloros.smartdrive",
        "com.coloros.musiclink",
        "com.coloros.oshare",
        "com.coloros.healthcheck",
        "com.coloros.sceneservice",
        "com.coloros.translate.engine",
        "com.coloros.compass",
        "com.coloros.video",
        "com.coloros.weather",
        "com.coloros.weather.service",
        "com.coloros.widget.smallweather",
        "com.coloros.gamespace",
        "com.ted.number",
        "com.coloros.appmanager",
        "com.coloros.colorfilestand",
        "com.coloros.oppomultiapp",
        "com.coloros.screenrecorder",
        "com.coloros.exserviceui",
        "com.coloros.exsupport",
        "com.daemon.shelper",
        "com.dropboxchmod",
        "com.oppo.qualityprotect",
        "com.oppo.oppopowermonitor",
        "com.oppo.freefallingmonitor",
        "com.oppo.localservice",
        "android.autoinstalls.config.oppo",
        # Modern ColorOS / Realme UI / OxygenOS (HeyTap & Oplus)
        "com.heytap.market",
        "com.heytap.themestore",
        "com.heytap.cloud",
        "com.heytap.usercenter",
        "com.heytap.pictorial",
        "com.heytap.habit.analysis",
        "com.heytap.mcs",
        "com.oplus.games",
        "com.oplus.ota",
        "com.oplus.statistics.rom",
        "com.oplus.logkit",
        "com.oplus.apprecover",
        "com.oplus.pay",
        "com.redteamobile.roaming",
    },
    "vivo": {
        "com.vivo.appstore",
        "com.vivo.game",
        "com.vivo.gamecube",
        "com.vivo.easyshare",
        "com.vivo.website",
        "com.vivo.abe",
        "com.vivo.magazine",
        "com.vivo.hiboard",
        "com.vivo.browser",
        "com.vivo.email",
        "com.vivo.weather",
        "com.vivo.weather.provider",
        "com.vivo.assistant",
        "com.vivo.aiengine",
        "com.bbk.account",
        "com.bbk.cloud",
        "com.bbk.theme",
        "com.bbk.updater",
        "com.bbk.iqoo.logsystem",
    },
    "huawei_honor": {
        "com.huawei.appmarket",
        "com.huawei.gameassistant",
        "com.huawei.hiview",
        "com.huawei.hiviewtunnel",
        "com.huawei.magazine",
        "com.huawei.himovie",
        "com.huawei.himovie.overseas",
        "com.huawei.music",
        "com.huawei.android.thememanager",
        "com.huawei.android.pushagent",
        "com.huawei.search",
        "com.huawei.tips",
        "com.huawei.vassistant",
        "com.huawei.android.hwouc",
        "com.hihonor.id",
        "com.hihonor.android.pushagent",
        "com.hihonor.hiviewtunnel",
        "com.hihonor.systemappsupdater",
        "com.hihonor.hisight",
        "com.hihonor.cooperatedconfig",
        "com.hihonor.magazine",
        "com.hihonor.ouc",
        "com.hihonor.hnoffice",
        "com.hihonor.videoeditor",
        "com.hihonor.carrierlocation",
        "android.autoinstalls.config.honor.device",
    },
    "transsion": {
        "com.transsion.magazineservice",
        "com.transsion.magazineservice.hios",
        "com.transsion.magazineservice.xos",
        "com.transsion.palmstore",
        "com.transsion.aha",
        "com.transsion.phoenix",
        "com.transsion.carlcare",
        "com.transsion.otaupdate",
        "com.transsion.magicshow",
        "com.transsion.plat.appupdate",
        "com.transsion.aivoiceassistant",
        "com.transsion.letschat",
        "com.transsion.boomplay",
        "com.transsion.wezone",
    },
    "motorola_lenovo": {
        "com.motorola.demo",
        "com.motorola.ccc.ota",
        "com.motorola.ccc.notification",
        "com.motorola.ccc.mainplm",
        "com.motorola.genie",
        "com.motorola.help",
        "com.motorola.gamemode",
        "com.motorola.brapps",
        "com.lenovo.lsf",
        "com.lenovo.ue.service",
        "com.lenovo.leos.appstore",
        "com.zui.game.service",
        "com.zui.ota",
    },
    "asus": {
        "com.asus.gamewidget",
        "com.asus.ephotocollage",
        "com.asus.weathertime",
        "com.asus.dm",
        "com.asus.loguploader",
        "com.asus.loguploaderproxy",
        "com.asus.brapp",
        "com.asus.zentalk",
    },
    "sony": {
        "com.sonymobile.xperialounge.services",
        "com.sonymobile.support",
        "com.sonymobile.entrance",
        "com.sonymobile.assist",
        "com.sonymobile.retaildemo",
        "com.sonyericsson.music",
        "com.sonyericsson.updatecenter",
    },
    "nokia_stock": {
        "com.evenwell.powermonitor",
        "com.evenwell.powersaving.g3",
        "com.evenwell.stbmonitor",
        "com.evenwell.custmanager",
        "com.evenwell.partnerbookmarks",
        "com.hmdglobal.app.activation",
        "com.google.android.apps.tips",
    },
    "amazon_fire": {
        "com.amazon.kindle.kso",
        "com.amazon.otaverifier",
        "com.amazon.device.software.ota",
        "com.amazon.device.software.ota.override",
        "com.amazon.advertisingidsettings",
        "com.amazon.geo.client.maps",
        "com.amazon.avod",
        "com.amazon.mp3",
        "com.amazon.shop",
        "com.amazon.goodreads.kindle",
    },
    "carriers": {
        "com.verizon.mips.services",
        "com.verizon.llkagent",
        "com.vzw.hss.myverizon",
        "com.att.dh",
        "com.att.myWireless",
        "com.tmobile.pr.adapt",
        "com.tmobile.echolocate",
        "com.sprint.ce.updater",
        "com.nttdocomo.android.dmenu2",
        "com.nttdocomo.android.store",
    },
}

# Suspicious user-installed adware / fake cleaner / booster patterns
ADWARE_PATTERNS = [
    (re.compile(r"(junkcleaner|cleanmaster|phonebooster|ramcleaner|supercleaner|turbocleaner|viruscleaner)", re.I), "App dọn rác / tăng tốc giả (hay bật quảng cáo)"),
    (re.compile(r"(ejendomsmeagler\.bolig)", re.I), "Gói lạ nghi ngờ adware"),
    (re.compile(r"(locationfinder\.driving\.directions|live\.earth\.map\.gps)", re.I), "App bản đồ ngoài hay đẩy thông báo quảng cáo"),
    (re.compile(r"(flashlight\.bright|super\.torch|battery\.saver\.doctor)", re.I), "App tiện ích giả hay gắn quảng cáo nền"),
]


def resolve_oem_family(manufacturer: str) -> str:
    m = (manufacturer or "").lower()
    if "samsung" in m:
        return "samsung"
    if any(k in m for k in ("xiaomi", "redmi", "poco")):
        return "xiaomi"
    if any(k in m for k in ("oppo", "realme", "oneplus")):
        return "oppo_bbk"
    if any(k in m for k in ("vivo", "iqoo")):
        return "vivo"
    if any(k in m for k in ("huawei", "honor")):
        return "huawei_honor"
    if any(k in m for k in ("tecno", "infinix", "itel", "transsion")):
        return "transsion"
    if any(k in m for k in ("motorola", "lenovo")):
        return "motorola_lenovo"
    if "asus" in m:
        return "asus"
    if "sony" in m:
        return "sony"
    if "amazon" in m:
        return "amazon_fire"
    return "nokia_stock"


def get_all_oem_bloat() -> Set[str]:
    merged: Set[str] = set()
    for pkgs in OEM_BLOAT_PROFILES.values():
        merged.update(pkgs)
    return merged


def get_all_sentinel_protected() -> Set[str]:
    merged: Set[str] = set()
    for pkgs in OEM_SENTINEL_PROTECTED.values():
        merged.update(pkgs)
    return merged


def detect_suspicious_user_apps(
    user_packages: Iterable[str], ram_total_gb: float = 0.0
) -> List[Dict[str, Any]]:
    usr = set(user_packages)
    findings: List[Dict[str, Any]] = []
    for pkg in sorted(usr):
        for pat, reason in ADWARE_PATTERNS:
            if pat.search(pkg):
                findings.append({"package": pkg, "severity": "high", "reason": reason})
                break
    # Low-RAM duplicate heavy app check
    if 0 < ram_total_gb <= 4.0 and "com.facebook.katana" in usr and "com.facebook.lite" in usr:
        findings.append({
            "package": "com.facebook.katana",
            "severity": "advisory",
            "reason": "Máy RAM <= 4GB đã cài Facebook Lite — bản Facebook thường ngốn >200MB RAM.",
        })
    return findings
