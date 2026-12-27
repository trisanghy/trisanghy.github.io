import AppKit
import Foundation

// MARK: - Enums & Persistent Settings

enum SpeedUnit: String {
    case mbps = "Mbps"
    case mbs = "MB/s"
}

enum TrackingMode: String {
    case sincePopupOpen = "popup"
    case sinceAppLaunch = "app"
}

enum AppLanguage: String, CaseIterable {
    case vi = "vi"
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case ja = "ja"
    case ko = "ko"
    case es = "es"
    case fr = "fr"
    case de = "de"
    case ru = "ru"
    case pt = "pt"

    var nativeName: String {
        switch self {
        case .vi: return "Tiếng Việt"
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .ru: return "Русский"
        case .pt: return "Português"
        }
    }
}

enum MonitorTab: Int, CaseIterable {
    case network = 0
    case cpu = 1
    case gpu = 2
    case ram = 3
    case disk = 4
    case fan = 5
    case battery = 6
    case connections = 7
    case blocked = 8
}

enum PinnedOverlayStyle: Int {
    case separateCards = 0
    case singleLineBar = 1
}

enum AppTheme: String, CaseIterable {
    case system = "system"
    case light = "light"
    case dark = "dark"
    case amoled = "amoled"
    case transparent = "transparent"
    case midnight = "midnight"
    case nord = "nord"
    case emerald = "emerald"
    case rose = "rose"

    var appearanceName: NSAppearance.Name? {
        switch self {
        case .system: return nil
        case .light, .rose: return .aqua
        case .dark, .amoled, .transparent, .midnight, .nord, .emerald: return .darkAqua
        }
    }

    var visualMaterial: NSVisualEffectView.Material {
        switch self {
        case .transparent: return .hudWindow
        case .amoled: return .underWindowBackground
        default: return .popover
        }
    }

    /// Optional uniform surface tint layered smoothly over the frosted glass (nil = pure native vibrancy).
    var surfaceTint: NSColor? {
        switch self {
        case .system, .light, .dark:
            return nil
        case .amoled:
            return NSColor(calibratedRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.96)
        case .transparent:
            return NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.18)
        case .midnight:
            return NSColor(calibratedRed: 0.05, green: 0.09, blue: 0.18, alpha: 0.78)
        case .nord:
            return NSColor(calibratedRed: 0.14, green: 0.17, blue: 0.22, alpha: 0.84)
        case .emerald:
            return NSColor(calibratedRed: 0.04, green: 0.14, blue: 0.11, alpha: 0.80)
        case .rose:
            return NSColor(calibratedRed: 0.99, green: 0.91, blue: 0.94, alpha: 0.65)
        }
    }

    var rimColor: NSColor {
        switch self {
        case .amoled: return NSColor.white.withAlphaComponent(0.14)
        case .transparent: return NSColor.white.withAlphaComponent(0.24)
        case .midnight: return NSColor(calibratedRed: 0.45, green: 0.68, blue: 1.0, alpha: 0.20)
        case .nord: return NSColor(calibratedRed: 0.53, green: 0.75, blue: 0.82, alpha: 0.20)
        case .emerald: return NSColor(calibratedRed: 0.25, green: 0.85, blue: 0.60, alpha: 0.20)
        case .rose: return NSColor(calibratedRed: 0.85, green: 0.40, blue: 0.55, alpha: 0.18)
        default: return NSColor.labelColor.withAlphaComponent(0.11)
        }
    }

    func displayName(lang: AppLanguage = Settings.shared.language) -> String {
        switch self {
        case .system: return L10n.s(.themeSystem, lang: lang)
        case .light: return L10n.s(.themeLight, lang: lang)
        case .dark: return L10n.s(.themeDark, lang: lang)
        case .amoled: return "AMOLED"
        case .transparent: return L10n.s(.themeTransparent, lang: lang)
        case .midnight: return "Midnight Blue"
        case .nord: return "Nord Frost"
        case .emerald: return "Emerald Night"
        case .rose: return "Rose Quartz"
        }
    }
}

enum LogRetention: String, CaseIterable {
    case oneHour = "1h"
    case sixHours = "6h"
    case twelveHours = "12h"
    case oneDay = "1d"
    case threeDays = "3d"
    case oneWeek = "7d"
    case thirtyDays = "30d"
    case never = "never"

    var seconds: TimeInterval {
        switch self {
        case .oneHour: return 3600
        case .sixHours: return 6 * 3600
        case .twelveHours: return 12 * 3600
        case .oneDay: return 24 * 3600
        case .threeDays: return 3 * 24 * 3600
        case .oneWeek: return 7 * 24 * 3600
        case .thirtyDays: return 30 * 24 * 3600
        case .never: return 0
        }
    }

    func displayName(lang: AppLanguage = Settings.shared.language) -> String {
        switch self {
        case .oneHour: return L10n.s(.ret1h, lang: lang)
        case .sixHours: return L10n.s(.ret6h, lang: lang)
        case .twelveHours: return L10n.s(.ret12h, lang: lang)
        case .oneDay: return L10n.s(.ret1d, lang: lang)
        case .threeDays: return L10n.s(.ret3d, lang: lang)
        case .oneWeek: return L10n.s(.ret1w, lang: lang)
        case .thirtyDays: return L10n.s(.ret30d, lang: lang)
        case .never: return L10n.s(.retNever, lang: lang)
        }
    }
}

final class Settings {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    static let supportedIntervals: [Double] = [0.5, 1.0, 2.0, 5.0]

    private enum Keys {
        static let showUpload = "showUpload"
        static let showDownload = "showDownload"
        static let hideArrows = "hideArrows"
        static let hideUnit = "hideUnit"
        static let showMenuCPU = "showMenuCPU"
        static let showMenuRAM = "showMenuRAM"
        static let hideCpuRamIcons = "hideCpuRamIcons"
        static let hideCpuRamPercent = "hideCpuRamPercent"
        static let unit = "unit"
        static let language = "language"
        static let theme = "appTheme"
        static let samplingInterval = "samplingInterval"
        static let trackingMode = "trackingMode"
        static let logRetention = "logRetention"
        static let showDesktopWidget = "showDesktopWidget"
        static let pinDesktopWidgetOnTop = "pinDesktopWidgetOnTop"
        static let pinMonitorOnTop = "pinMonitorOnTop"
        static let widgetOriginX = "widgetOriginX"
        static let widgetOriginY = "widgetOriginY"
        static let hasWidgetOrigin = "hasWidgetOrigin"
        static let blockedApps = "blockedAppsV1"
        static let fanMode = "fanModeV1"
        static let fanPreset = "fanPresetV1"
        static let fanManualPercent = "fanManualPercentV1"
        static let fanCurveMinTempC = "fanCurveMinTempCV1"
        static let fanCurveMaxTempC = "fanCurveMaxTempCV1"
        static let fanCurveMinPercent = "fanCurveMinPercentV1"
        static let fanCurveMaxPercent = "fanCurveMaxPercentV1"
        static let keepAwakePreset = "keepAwakePresetV1"
        // v2.1.0 Pro A1-A5 & B1-B5
        static let overlayStyle = "overlayStyleV21"
        static let showFloatingBar = "showFloatingBarV21"
        static let enableEdgeSnap = "enableEdgeSnapV21"
        static let overlayClickThrough = "overlayClickThroughV21"
        static let overlayOpacity = "overlayOpacityV21"
        static let pinnedTabs = "pinnedTabsV21"
        static let notchAwareCompact = "notchAwareCompactV21"
        static let showMenuPing = "showMenuPingV21"
        static let showMenuCpuTemp = "showMenuCpuTempV21"
        static let showMenuGpu = "showMenuGpuV21"
        static let showMenuFan = "showMenuFanV21"
        static let showMenuPower = "showMenuPowerV21"
        static let thermalAlertTempC = "thermalAlertTempCV21"
        static let pingHost = "pingHostV21"
        static let monthlyDataQuotaGB = "monthlyDataQuotaGBV21"
        static let hotspotAlertEnabled = "hotspotAlertEnabledV21"
        static let chargeLimitEnabled = "chargeLimitEnabledV21"
        static let chargeLimitPercent = "chargeLimitPercentV21"
        static let chargeTopUpOnce = "chargeTopUpOnceV21"
        static let autoBatteryProfile = "autoBatteryProfileV21"
        static let autoFullscreenProfile = "autoFullscreenProfileV21"
        static let showMenuSparkline = "showMenuSparklineV22"
        static let enableNotifications = "enableNotificationsV22"
    }

    var showUpload: Bool {
        get { defaults.object(forKey: Keys.showUpload) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.showUpload) }
    }

    var showDownload: Bool {
        get { defaults.object(forKey: Keys.showDownload) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.showDownload) }
    }

    var hideArrows: Bool {
        get { defaults.object(forKey: Keys.hideArrows) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.hideArrows) }
    }

    var hideUnit: Bool {
        get { defaults.object(forKey: Keys.hideUnit) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.hideUnit) }
    }

    var showMenuCPU: Bool {
        get { defaults.object(forKey: Keys.showMenuCPU) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuCPU) }
    }

    var showMenuRAM: Bool {
        get { defaults.object(forKey: Keys.showMenuRAM) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuRAM) }
    }

    var hideCpuRamIcons: Bool {
        get { defaults.object(forKey: Keys.hideCpuRamIcons) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.hideCpuRamIcons) }
    }

    var hideCpuRamPercent: Bool {
        get { defaults.object(forKey: Keys.hideCpuRamPercent) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.hideCpuRamPercent) }
    }

    var unit: SpeedUnit {
        get {
            guard let raw = defaults.string(forKey: Keys.unit),
                  let parsed = SpeedUnit(rawValue: raw) else { return .mbps }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.unit) }
    }

    var language: AppLanguage {
        get {
            guard let raw = defaults.string(forKey: Keys.language),
                  let parsed = AppLanguage(rawValue: raw) else { return .vi }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.language) }
    }

    var theme: AppTheme {
        get {
            guard let raw = defaults.string(forKey: Keys.theme),
                  let parsed = AppTheme(rawValue: raw) else { return .system }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.theme) }
    }

    var samplingInterval: Double {
        get {
            let val = defaults.double(forKey: Keys.samplingInterval)
            if Self.supportedIntervals.contains(val) { return val }
            return 1.0
        }
        set {
            let clamped = Self.supportedIntervals.contains(newValue) ? newValue : 1.0
            defaults.set(clamped, forKey: Keys.samplingInterval)
        }
    }

    var trackingMode: TrackingMode {
        get {
            guard let raw = defaults.string(forKey: Keys.trackingMode),
                  let parsed = TrackingMode(rawValue: raw) else { return .sincePopupOpen }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.trackingMode) }
    }

    var logRetention: LogRetention {
        get {
            guard let raw = defaults.string(forKey: Keys.logRetention),
                  let parsed = LogRetention(rawValue: raw) else { return .oneDay }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.logRetention) }
    }

    var showDesktopWidget: Bool {
        get { defaults.object(forKey: Keys.showDesktopWidget) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showDesktopWidget) }
    }

    var pinDesktopWidgetOnTop: Bool {
        get { defaults.object(forKey: Keys.pinDesktopWidgetOnTop) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.pinDesktopWidgetOnTop) }
    }

    var pinMonitorOnTop: Bool {
        get { defaults.object(forKey: Keys.pinMonitorOnTop) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.pinMonitorOnTop) }
    }

    var widgetOrigin: NSPoint? {
        get {
            guard defaults.bool(forKey: Keys.hasWidgetOrigin) else { return nil }
            return NSPoint(
                x: defaults.double(forKey: Keys.widgetOriginX),
                y: defaults.double(forKey: Keys.widgetOriginY)
            )
        }
        set {
            if let pt = newValue {
                defaults.set(true, forKey: Keys.hasWidgetOrigin)
                defaults.set(Double(pt.x), forKey: Keys.widgetOriginX)
                defaults.set(Double(pt.y), forKey: Keys.widgetOriginY)
            } else {
                defaults.set(false, forKey: Keys.hasWidgetOrigin)
            }
        }
    }

    func loadBlockedAppsData() -> Data? {
        defaults.data(forKey: Keys.blockedApps)
    }

    func saveBlockedAppsData(_ data: Data) {
        defaults.set(data, forKey: Keys.blockedApps)
    }

    var fanMode: FanControlMode {
        get { FanControlMode(rawValue: defaults.integer(forKey: Keys.fanMode)) ?? .systemAuto }
        set { defaults.set(newValue.rawValue, forKey: Keys.fanMode) }
    }

    var fanPreset: FanPreset {
        get { FanPreset(rawValue: defaults.integer(forKey: Keys.fanPreset)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Keys.fanPreset) }
    }

    var fanManualPercent: Int {
        get { defaults.object(forKey: Keys.fanManualPercent) as? Int ?? 50 }
        set { defaults.set(newValue, forKey: Keys.fanManualPercent) }
    }

    var fanCurveMinTempC: Int {
        get { defaults.object(forKey: Keys.fanCurveMinTempC) as? Int ?? 45 }
        set { defaults.set(newValue, forKey: Keys.fanCurveMinTempC) }
    }

    var fanCurveMaxTempC: Int {
        get { defaults.object(forKey: Keys.fanCurveMaxTempC) as? Int ?? 82 }
        set { defaults.set(newValue, forKey: Keys.fanCurveMaxTempC) }
    }

    var fanCurveMinPercent: Int {
        get { defaults.object(forKey: Keys.fanCurveMinPercent) as? Int ?? 30 }
        set { defaults.set(newValue, forKey: Keys.fanCurveMinPercent) }
    }

    var fanCurveMaxPercent: Int {
        get { defaults.object(forKey: Keys.fanCurveMaxPercent) as? Int ?? 90 }
        set { defaults.set(newValue, forKey: Keys.fanCurveMaxPercent) }
    }

    var keepAwakePreset: KeepAwakePreset {
        get {
            guard let raw = defaults.object(forKey: Keys.keepAwakePreset) as? Int,
                  let p = KeepAwakePreset(rawValue: raw) else { return .hour1 }
            return p
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.keepAwakePreset) }
    }

    // MARK: - v2.1.0 Pro Settings (A1-A5 & B1-B5)

    var overlayStyle: PinnedOverlayStyle {
        get { PinnedOverlayStyle(rawValue: defaults.integer(forKey: Keys.overlayStyle)) ?? .separateCards }
        set { defaults.set(newValue.rawValue, forKey: Keys.overlayStyle) }
    }

    var showFloatingBar: Bool {
        get { defaults.object(forKey: Keys.showFloatingBar) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showFloatingBar) }
    }

    var enableEdgeSnap: Bool {
        get { defaults.object(forKey: Keys.enableEdgeSnap) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.enableEdgeSnap) }
    }

    var overlayClickThrough: Bool {
        get { defaults.object(forKey: Keys.overlayClickThrough) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.overlayClickThrough) }
    }

    var overlayOpacity: Double {
        get {
            let v = defaults.double(forKey: Keys.overlayOpacity)
            return v >= 0.55 && v <= 1.0 ? v : 0.94
        }
        set { defaults.set(max(0.55, min(1.0, newValue)), forKey: Keys.overlayOpacity) }
    }

    var pinnedTabs: [MonitorTab] {
        get {
            guard let raw = defaults.array(forKey: Keys.pinnedTabs) as? [Int] else { return [] }
            return raw.compactMap { MonitorTab(rawValue: $0) }
        }
        set { defaults.set(newValue.map { $0.rawValue }, forKey: Keys.pinnedTabs) }
    }

    var notchAwareCompact: Bool {
        get { defaults.object(forKey: Keys.notchAwareCompact) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.notchAwareCompact) }
    }

    var showMenuPing: Bool {
        get { defaults.object(forKey: Keys.showMenuPing) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuPing) }
    }

    var showMenuCpuTemp: Bool {
        get { defaults.object(forKey: Keys.showMenuCpuTemp) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuCpuTemp) }
    }

    var showMenuGpu: Bool {
        get { defaults.object(forKey: Keys.showMenuGpu) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuGpu) }
    }

    var showMenuFan: Bool {
        get { defaults.object(forKey: Keys.showMenuFan) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuFan) }
    }

    var showMenuPower: Bool {
        get { defaults.object(forKey: Keys.showMenuPower) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuPower) }
    }

    var thermalAlertTempC: Int {
        get {
            let v = defaults.integer(forKey: Keys.thermalAlertTempC)
            return v >= 65 && v <= 105 ? v : 85
        }
        set { defaults.set(max(65, min(105, newValue)), forKey: Keys.thermalAlertTempC) }
    }

    var pingHost: String {
        get {
            let h = defaults.string(forKey: Keys.pingHost) ?? "1.1.1.1"
            return h.isEmpty ? "1.1.1.1" : h
        }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.pingHost) }
    }

    var monthlyDataQuotaGB: Int {
        get { defaults.object(forKey: Keys.monthlyDataQuotaGB) as? Int ?? 100 }
        set { defaults.set(max(0, min(10000, newValue)), forKey: Keys.monthlyDataQuotaGB) }
    }

    var hotspotAlertEnabled: Bool {
        get { defaults.object(forKey: Keys.hotspotAlertEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.hotspotAlertEnabled) }
    }

    var chargeLimitEnabled: Bool {
        get { defaults.object(forKey: Keys.chargeLimitEnabled) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.chargeLimitEnabled) }
    }

    var chargeLimitPercent: Int {
        get {
            let v = defaults.integer(forKey: Keys.chargeLimitPercent)
            return v >= 60 && v <= 95 ? v : 80
        }
        set { defaults.set(max(60, min(95, newValue)), forKey: Keys.chargeLimitPercent) }
    }

    var chargeTopUpOnce: Bool {
        get { defaults.object(forKey: Keys.chargeTopUpOnce) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.chargeTopUpOnce) }
    }

    var autoBatteryProfile: Bool {
        get { defaults.object(forKey: Keys.autoBatteryProfile) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.autoBatteryProfile) }
    }

    var autoFullscreenProfile: Bool {
        get { defaults.object(forKey: Keys.autoFullscreenProfile) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.autoFullscreenProfile) }
    }

    var showMenuSparkline: Bool {
        get { defaults.object(forKey: Keys.showMenuSparkline) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.showMenuSparkline) }
    }

    var enableNotifications: Bool {
        get { defaults.object(forKey: Keys.enableNotifications) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.enableNotifications) }
    }

    var hotkeyTogglePopup: HotkeyBinding {
        get { HotkeyBinding.load(defaults, key: "hotkeyTogglePopupV22", fallback: .defaultTogglePopup) }
        set { newValue.save(defaults, key: "hotkeyTogglePopupV22") }
    }

    var hotkeyTrimRam: HotkeyBinding {
        get { HotkeyBinding.load(defaults, key: "hotkeyTrimRamV22", fallback: .defaultTrimRam) }
        set { newValue.save(defaults, key: "hotkeyTrimRamV22") }
    }

    var hotkeyToggleOverlay: HotkeyBinding {
        get { HotkeyBinding.load(defaults, key: "hotkeyToggleOverlayV22", fallback: .defaultToggleOverlay) }
        set { newValue.save(defaults, key: "hotkeyToggleOverlayV22") }
    }
}

struct HotkeyBinding: Equatable {
    let keyCode: UInt32       // Carbon virtual key code (e.g. 46 = M, 15 = R, 31 = O)
    let carbonMods: UInt32    // Carbon modifier mask (cmdKey=256, shiftKey=512, optionKey=2048, controlKey=4096)
    let enabled: Bool

    static let defaultTogglePopup   = HotkeyBinding(keyCode: 46, carbonMods: 256 | 512, enabled: true) // ⌘⇧M
    static let defaultTrimRam       = HotkeyBinding(keyCode: 15, carbonMods: 256 | 512, enabled: true) // ⌘⇧R
    static let defaultToggleOverlay = HotkeyBinding(keyCode: 31, carbonMods: 256 | 512, enabled: true) // ⌘⇧O

    static func load(_ d: UserDefaults, key: String, fallback: HotkeyBinding) -> HotkeyBinding {
        guard let dict = d.dictionary(forKey: key),
              let kc = dict["kc"] as? Int,
              let mods = dict["mods"] as? Int else { return fallback }
        let en = (dict["en"] as? Bool) ?? true
        return HotkeyBinding(keyCode: UInt32(kc), carbonMods: UInt32(mods), enabled: en)
    }

    func save(_ d: UserDefaults, key: String) {
        d.set(["kc": Int(keyCode), "mods": Int(carbonMods), "en": enabled], forKey: key)
    }

    static func carbonMods(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= 256 }
        if flags.contains(.shift)   { m |= 512 }
        if flags.contains(.option)  { m |= 2048 }
        if flags.contains(.control) { m |= 4096 }
        return m
    }

    var displayString: String {
        guard enabled else { return "Tắt" }
        var out = ""
        if (carbonMods & 4096) != 0 { out += "⌃" }
        if (carbonMods & 2048) != 0 { out += "⌥" }
        if (carbonMods & 512)  != 0 { out += "⇧" }
        if (carbonMods & 256)  != 0 { out += "⌘" }
        out += Self.keyName(for: keyCode)
        return out
    }

    static func keyName(for code: UInt32) -> String {
        let map: [UInt32: String] = [
            0:"A", 1:"S", 2:"D", 3:"F", 4:"H", 5:"G", 6:"Z", 7:"X", 8:"C", 9:"V",
            11:"B", 12:"Q", 13:"W", 14:"E", 15:"R", 16:"Y", 17:"T",
            18:"1", 19:"2", 20:"3", 21:"4", 22:"6", 23:"5", 24:"=", 25:"9", 26:"7", 27:"-", 28:"8", 29:"0",
            30:"]", 31:"O", 32:"U", 33:"[", 34:"I", 35:"P", 37:"L", 38:"J", 40:"K", 45:"N", 46:"M",
            49:"Space", 36:"↩", 48:"⇥", 51:"⌫",
            122:"F1", 120:"F2", 99:"F3", 118:"F4", 96:"F5", 97:"F6", 98:"F7", 100:"F8", 101:"F9", 109:"F10", 103:"F11", 111:"F12"
        ]
        return map[code] ?? "Key\(code)"
    }
}

// MARK: - 11-Language Localization

enum L10nKey: String {
    case tabGpu
    case tabDisk
    case tabConnections
    case tabFan
    case gpuLoadTitle
    case vramUsedTitle
    case diskReadWriteTitle
    case volumesTitle
    case connectionsTitle
    case copyIpBtn
    case noConnections
    case exportCsvTooltip
    case fanSpeedTitle
    case cpuTempTitle
    case fanPresetsTitle
    case fanControlModeTitle
    case fanPresetSystem
    case fanPresetSilent
    case fanPresetBalanced
    case fanPresetPerformance
    case fanPresetMaxCool
    case fanPresetCustom
    case fanModeSystem
    case fanModeManual
    case fanModeAutoTemp
    case fanManualSpeedLabel
    case fanCurveStartLabel
    case fanCurveMaxLabel
    case fanSensorsTitle
    case fanPassiveNote
    case fanAdminApplyBtn
    case keepScreenAwake
    case openMonitor
    case desktopWidget
    case settings
    case quit
    case showUpload
    case showDownload
    case hideArrows
    case hideUnit
    case showMenuCPU
    case showMenuRAM
    case hideCpuRamIcons
    case hideCpuRamPercent
    case unitLabel
    case samplingInterval
    case trackingScope
    case trackingSincePopup
    case trackingSinceApp
    case logAutoClear
    case clearLogNow
    case ret1h
    case ret6h
    case ret12h
    case ret1d
    case ret3d
    case ret1w
    case ret30d
    case retNever
    case showWidgetOption
    case pinWidgetOnTop
    case themeLabel
    case themeSystem
    case themeLight
    case themeDark
    case themeTransparent
    case language
    case launchAtLogin
    case sectionMenuBar
    case sectionMonitoring
    case sectionWidget
    case sectionSystem
    case tabNetwork
    case tabCPU
    case tabRAM
    case tabBattery
    case tabBlocked
    case liveSpeed
    case sessionTotal
    case systemCPU
    case peak
    case systemRAM
    case batteryChart
    case chargingPowerChart
    case estUsageTime
    case estChargeTime
    case batteryHealth
    case batteryCycles
    case adapterWatts
    case fullAtTime
    case fullyCharged
    case calculating
    case acPowerDesktop
    case energyImpact
    case hidePopupTooltip
    case pinMonitorOnTop
    case pinMonitorTooltip
    case intoBattery
    case systemDraw
    case sectionUpdateAbout
    case sectionMoreApps
    case checkUpdateBtn
    case updateNowBtn
    case checkingUpdate
    case upToDate
    case updateAvailable
    case downloadingUpdate
    case installingUpdate
    case updateError
    case developedBy
    case openLinkBtn
    case monitoring
    case appsCount
    case blockedCount
    case noNetworkApps
    case noBlockedApps
    case measuring
    case quickActionHint
    case closeAppTooltip
    case blockAppTooltip
    case protectedAppTooltip
    case resetTooltip
    case settingsTooltip
    case closeWindowTooltip
    case widgetTooltip
    case unblockButton
    case blockedSandboxBadge
    case blockedRestrictedBadge
    case blockedStrictBadge
    case openOfflineTooltip
    case totalPrefix
    case sinceAppShort
    case sincePopupShort
}

struct L10n {
    private static let table: [AppLanguage: [L10nKey: String]] = [
        .vi: [
            .openMonitor: "Mở bảng theo dõi...",
            .desktopWidget: "Widget Desktop",
            .settings: "Cài đặt...",
            .quit: "Thoát",
            .showUpload: "Hiển thị Tốc độ Upload",
            .showDownload: "Hiển thị Tốc độ Download",
            .hideArrows: "Ẩn biểu tượng mũi tên",
            .hideUnit: "Ẩn đơn vị",
            .unitLabel: "Đơn vị tốc độ",
            .samplingInterval: "Thời gian lấy mẫu",
            .trackingScope: "Tính thống kê từ",
            .trackingSincePopup: "Khi mở popup",
            .trackingSinceApp: "Khi mở app",
            .showWidgetOption: "Hiển thị Widget trên Desktop",
            .pinWidgetOnTop: "Ghim Widget luôn nổi trên cùng",
            .language: "Ngôn ngữ",
            .launchAtLogin: "Khởi động cùng máy",
            .sectionMenuBar: "Thanh menu",
            .sectionMonitoring: "Theo dõi & Lấy mẫu",
            .sectionWidget: "Widget Desktop",
            .sectionSystem: "Hệ thống",
            .tabNetwork: "Mạng",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "Đã chặn",
            .liveSpeed: "Tốc độ hiện tại",
            .sessionTotal: "Tổng lưu lượng",
            .systemCPU: "CPU hệ thống",
            .peak: "Cao nhất",
            .systemRAM: "RAM đã dùng",
            .monitoring: "Đang theo dõi",
            .appsCount: "%d ứng dụng",
            .blockedCount: "%d đã chặn",
            .noNetworkApps: "Chưa có lưu lượng mạng trong phiên này",
            .noBlockedApps: "Chưa có ứng dụng nào bị chặn mạng",
            .measuring: "Đang thu thập dữ liệu...",
            .quickActionHint: "⊘ chặn mạng · ✕ tắt hẳn",
            .closeAppTooltip: "Tắt hết toàn bộ tiến trình ứng dụng",
            .blockAppTooltip: "Chặn mạng triệt để ứng dụng này",
            .protectedAppTooltip: "Tiến trình hệ thống quan trọng (được bảo vệ)",
            .resetTooltip: "Đặt lại bộ đếm thống kê",
            .settingsTooltip: "Mở cài đặt",
            .closeWindowTooltip: "Đóng cửa sổ",
            .widgetTooltip: "Bật / tắt Widget Desktop",
            .unblockButton: "Bỏ chặn",
            .blockedSandboxBadge: "Đã chặn mạng (Cách ly IP/DNS)",
            .blockedRestrictedBadge: "Đã chặn triệt để (Dừng tiến trình)",
            .blockedStrictBadge: "Đã chặn triệt để (Dừng tiến trình)",
            .openOfflineTooltip: "Mở ứng dụng ngoại tuyến (đã cách ly mạng)",
            .totalPrefix: "Tổng",
            .sinceAppShort: "Từ lúc mở app",
            .sincePopupShort: "Từ lúc mở popup"
        ],
        .en: [
            .openMonitor: "Open Monitor...",
            .desktopWidget: "Desktop Widget",
            .settings: "Settings...",
            .quit: "Quit",
            .showUpload: "Show Upload Speed",
            .showDownload: "Show Download Speed",
            .hideArrows: "Hide Arrow Icons",
            .hideUnit: "Hide Unit",
            .unitLabel: "Speed Unit",
            .samplingInterval: "Sampling Interval",
            .trackingScope: "Track Totals Since",
            .trackingSincePopup: "Popup Open",
            .trackingSinceApp: "App Launch",
            .showWidgetOption: "Show Desktop Widget",
            .pinWidgetOnTop: "Pin Widget Always on Top",
            .language: "Language",
            .launchAtLogin: "Launch at Login",
            .sectionMenuBar: "Menu Bar",
            .sectionMonitoring: "Monitoring & Sampling",
            .sectionWidget: "Desktop Widget",
            .sectionSystem: "System",
            .tabNetwork: "Network",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "Blocked",
            .liveSpeed: "Live Speed",
            .sessionTotal: "Total Used",
            .systemCPU: "System CPU",
            .peak: "Peak",
            .systemRAM: "Memory Used",
            .monitoring: "Monitoring",
            .appsCount: "%d apps",
            .blockedCount: "%d blocked",
            .noNetworkApps: "No network traffic recorded yet",
            .noBlockedApps: "No blocked applications",
            .measuring: "Collecting metrics...",
            .quickActionHint: "⊘ block net · ✕ kill all",
            .closeAppTooltip: "Terminate all processes of this app",
            .blockAppTooltip: "Block all network access for this app",
            .protectedAppTooltip: "Critical macOS system process (protected)",
            .resetTooltip: "Reset counters",
            .settingsTooltip: "Open Settings",
            .closeWindowTooltip: "Close window",
            .widgetTooltip: "Toggle Desktop Widget",
            .unblockButton: "Unblock",
            .blockedSandboxBadge: "Network Blocked (IP/DNS Sandbox)",
            .blockedRestrictedBadge: "Strictly Blocked (Process Stopped)",
            .blockedStrictBadge: "Strictly Blocked (Process Stopped)",
            .openOfflineTooltip: "Open app offline (network blocked)",
            .totalPrefix: "Total",
            .sinceAppShort: "Since app launch",
            .sincePopupShort: "Since popup open"
        ],
        .zhHans: [
            .openMonitor: "打开监控面板...",
            .desktopWidget: "桌面小组件",
            .settings: "设置...",
            .quit: "退出",
            .showUpload: "显示上传速度",
            .showDownload: "显示下载速度",
            .hideArrows: "隐藏箭头图标",
            .hideUnit: "隐藏单位",
            .unitLabel: "速度单位",
            .samplingInterval: "采样间隔",
            .trackingScope: "统计起始时间",
            .trackingSincePopup: "打开弹窗起",
            .trackingSinceApp: "启动应用起",
            .showWidgetOption: "在桌面显示小组件",
            .pinWidgetOnTop: "小组件置顶显示",
            .language: "语言",
            .launchAtLogin: "开机自启",
            .sectionMenuBar: "菜单栏",
            .sectionMonitoring: "监控与采样",
            .sectionWidget: "桌面小组件",
            .sectionSystem: "系统",
            .tabNetwork: "网络",
            .tabCPU: "CPU",
            .tabRAM: "内存",
            .tabBlocked: "已拦截",
            .liveSpeed: "当前速度",
            .sessionTotal: "累计流量",
            .systemCPU: "系统 CPU",
            .peak: "峰值",
            .systemRAM: "已用内存",
            .monitoring: "监控中",
            .appsCount: "%d 个应用",
            .blockedCount: "%d 已拦截",
            .noNetworkApps: "当前暂无网络流量记录",
            .noBlockedApps: "暂无被断网的应用",
            .measuring: "正在采集数据...",
            .quickActionHint: "⊘ 断网 · ✕ 彻底结束",
            .closeAppTooltip: "彻底结束该应用所有进程",
            .blockAppTooltip: "彻底拦截该应用网络",
            .protectedAppTooltip: "关键系统进程（已保护）",
            .resetTooltip: "重置统计",
            .settingsTooltip: "打开设置",
            .closeWindowTooltip: "关闭窗口",
            .widgetTooltip: "切换桌面小组件",
            .unblockButton: "解除拦截",
            .blockedSandboxBadge: "已断网（IP 沙盒隔离）",
            .blockedRestrictedBadge: "网络受限（App 沙盒）",
            .blockedStrictBadge: "已拦截后台进程",
            .openOfflineTooltip: "离线打开应用（已隔离网络）",
            .totalPrefix: "总计",
            .sinceAppShort: "自应用启动",
            .sincePopupShort: "自打开弹窗"
        ],
        .zhHant: [
            .openMonitor: "開啟監控面板...",
            .desktopWidget: "桌面小工具",
            .settings: "設定...",
            .quit: "結束",
            .showUpload: "顯示上傳速度",
            .showDownload: "顯示下載速度",
            .hideArrows: "隱藏箭頭圖示",
            .hideUnit: "隱藏單位",
            .unitLabel: "速度單位",
            .samplingInterval: "取樣間隔",
            .trackingScope: "統計起始時間",
            .trackingSincePopup: "開啟視窗起",
            .trackingSinceApp: "啟動 App 起",
            .showWidgetOption: "顯示桌面小工具",
            .pinWidgetOnTop: "小工具置頂顯示",
            .language: "語言",
            .launchAtLogin: "開機自動啟動",
            .sectionMenuBar: "選單列",
            .sectionMonitoring: "監控與取樣",
            .sectionWidget: "桌面小工具",
            .sectionSystem: "系統",
            .tabNetwork: "網路",
            .tabCPU: "CPU",
            .tabRAM: "記憶體",
            .tabBlocked: "已封鎖",
            .liveSpeed: "即時速度",
            .sessionTotal: "累計流量",
            .systemCPU: "系統 CPU",
            .peak: "峰值",
            .systemRAM: "已用記憶體",
            .monitoring: "監控中",
            .appsCount: "%d 個應用",
            .blockedCount: "%d 已封鎖",
            .noNetworkApps: "目前尚無網路流量紀錄",
            .noBlockedApps: "尚無被封鎖的應用程式",
            .measuring: "正在收集資料...",
            .quickActionHint: "⊘ 封鎖網路 · ✕ 結束全部",
            .closeAppTooltip: "徹底結束此應用程式所有程序",
            .blockAppTooltip: "徹底封鎖此應用程式網路",
            .protectedAppTooltip: "關鍵系統程序（已受保護）",
            .resetTooltip: "重設統計",
            .settingsTooltip: "開啟設定",
            .closeWindowTooltip: "關閉視窗",
            .widgetTooltip: "切換桌面小工具",
            .unblockButton: "解除封鎖",
            .blockedSandboxBadge: "已封鎖網路（IP 隔離）",
            .blockedRestrictedBadge: "網路受限（App 沙盒）",
            .blockedStrictBadge: "已封鎖背景行程",
            .openOfflineTooltip: "離線開啟應用程式（已隔離網路）",
            .totalPrefix: "總計",
            .sinceAppShort: "自啟動 App",
            .sincePopupShort: "自開啟視窗"
        ],
        .ja: [
            .openMonitor: "モニターを開く...",
            .desktopWidget: "デスクトップウィジェット",
            .settings: "設定...",
            .quit: "終了",
            .showUpload: "アップロード速度を表示",
            .showDownload: "ダウンロード速度を表示",
            .hideArrows: "矢印アイコンを隠す",
            .hideUnit: "単位を隠す",
            .unitLabel: "速度の単位",
            .samplingInterval: "計測間隔",
            .trackingScope: "集計の開始タイミング",
            .trackingSincePopup: "ポップアップ表示時",
            .trackingSinceApp: "アプリ起動時",
            .showWidgetOption: "デスクトップウィジェットを表示",
            .pinWidgetOnTop: "ウィジェットを常に最前面に表示",
            .language: "言語",
            .launchAtLogin: "ログイン時に起動",
            .sectionMenuBar: "メニューバー",
            .sectionMonitoring: "監視・計測",
            .sectionWidget: "デスクトップウィジェット",
            .sectionSystem: "システム",
            .tabNetwork: "通信",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "ブロック中",
            .liveSpeed: "現在速度",
            .sessionTotal: "合計通信量",
            .systemCPU: "システム CPU",
            .peak: "最大",
            .systemRAM: "使用メモリ",
            .monitoring: "監視中",
            .appsCount: "%d アプリ",
            .blockedCount: "%d 件ブロック",
            .noNetworkApps: "通信はまだ記録されていません",
            .noBlockedApps: "ブロック中のアプリはありません",
            .measuring: "データを取得中...",
            .quickActionHint: "⊘ 通信遮断 · ✕ 完全終了",
            .closeAppTooltip: "このアプリのすべてのプロセスを終了",
            .blockAppTooltip: "このアプリの通信を完全に遮断",
            .protectedAppTooltip: "重要なシステムプロセス（保護済み）",
            .resetTooltip: "統計をリセット",
            .settingsTooltip: "設定を開く",
            .closeWindowTooltip: "閉じる",
            .widgetTooltip: "デスクトップウィジェット切替",
            .unblockButton: "解除",
            .blockedSandboxBadge: "通信遮断中 (IP隔離)",
            .blockedRestrictedBadge: "通信制限中 (App Sandbox)",
            .blockedStrictBadge: "バックグラウンド遮断中",
            .openOfflineTooltip: "オフラインでアプリを開く（通信遮断）",
            .totalPrefix: "合計",
            .sinceAppShort: "起動時から",
            .sincePopupShort: "表示時から"
        ],
        .ko: [
            .openMonitor: "모니터 열기...",
            .desktopWidget: "데스크톱 위젯",
            .settings: "설정...",
            .quit: "종료",
            .showUpload: "업로드 속도 표시",
            .showDownload: "다운로드 속도 표시",
            .hideArrows: "화살표 아이콘 숨기기",
            .hideUnit: "단위 숨기기",
            .unitLabel: "속도 단위",
            .samplingInterval: "샘플링 간격",
            .trackingScope: "누적 측정 시작",
            .trackingSincePopup: "팝업 열 때",
            .trackingSinceApp: "앱 실행 시",
            .showWidgetOption: "데스크톱 위젯 표시",
            .pinWidgetOnTop: "위젯 항상 위에 고정",
            .language: "언어",
            .launchAtLogin: "로그인 시 자동 실행",
            .sectionMenuBar: "메뉴 막대",
            .sectionMonitoring: "모니터링 및 샘플링",
            .sectionWidget: "데스크톱 위젯",
            .sectionSystem: "시스템",
            .tabNetwork: "네트워크",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "차단됨",
            .liveSpeed: "실시간 속도",
            .sessionTotal: "총 사용량",
            .systemCPU: "시스템 CPU",
            .peak: "최고",
            .systemRAM: "메모리 사용",
            .monitoring: "모니터링 중",
            .appsCount: "%d개 앱",
            .blockedCount: "%d개 차단",
            .noNetworkApps: "기록된 네트워크 트래픽이 없습니다",
            .noBlockedApps: "차단된 앱이 없습니다",
            .measuring: "데이터 수집 중...",
            .quickActionHint: "⊘ 차단 · ✕ 완전 종료",
            .closeAppTooltip: "이 앱의 모든 프로세스 종료",
            .blockAppTooltip: "이 앱의 네트워크 완전 차단",
            .protectedAppTooltip: "중요 시스템 프로세스 (보호됨)",
            .resetTooltip: "통계 초기화",
            .settingsTooltip: "설정 열기",
            .closeWindowTooltip: "창 닫기",
            .widgetTooltip: "데스크톱 위젯 켜기/끄기",
            .unblockButton: "차단 해제",
            .blockedSandboxBadge: "네트워크 차단됨 (IP 격리)",
            .blockedRestrictedBadge: "네트워크 제한됨 (App Sandbox)",
            .blockedStrictBadge: "백그라운드 프로세스 차단됨",
            .openOfflineTooltip: "오프라인으로 앱 열기 (네트워크 차단)",
            .totalPrefix: "누적",
            .sinceAppShort: "앱 시작부터",
            .sincePopupShort: "팝업부터"
        ],
        .es: [
            .openMonitor: "Abrir monitor...",
            .desktopWidget: "Widget de escritorio",
            .settings: "Ajustes...",
            .quit: "Salir",
            .showUpload: "Mostrar subida",
            .showDownload: "Mostrar bajada",
            .hideArrows: "Ocultar flechas",
            .hideUnit: "Ocultar unidad",
            .unitLabel: "Unidad de velocidad",
            .samplingInterval: "Intervalo de muestreo",
            .trackingScope: "Calcular totales desde",
            .trackingSincePopup: "Al abrir ventana",
            .trackingSinceApp: "Al abrir la app",
            .showWidgetOption: "Mostrar widget en el escritorio",
            .pinWidgetOnTop: "Fijar widget siempre encima",
            .language: "Idioma",
            .launchAtLogin: "Abrir al iniciar sesión",
            .sectionMenuBar: "Barra de menú",
            .sectionMonitoring: "Monitoreo",
            .sectionWidget: "Widget de escritorio",
            .sectionSystem: "Sistema",
            .tabNetwork: "Red",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "Bloqueadas",
            .liveSpeed: "Velocidad actual",
            .sessionTotal: "Total usado",
            .systemCPU: "CPU sistema",
            .peak: "Pico",
            .systemRAM: "Memoria usada",
            .monitoring: "Monitoreando",
            .appsCount: "%d apps",
            .blockedCount: "%d bloqueadas",
            .noNetworkApps: "Sin tráfico registrado todavía",
            .noBlockedApps: "No hay apps bloqueadas",
            .measuring: "Recopilando datos...",
            .quickActionHint: "⊘ bloquear red · ✕ cerrar todo",
            .closeAppTooltip: "Cerrar todos los procesos de esta app",
            .blockAppTooltip: "Bloquear red de esta app por completo",
            .protectedAppTooltip: "Proceso crítico del sistema (protegido)",
            .resetTooltip: "Reiniciar contadores",
            .settingsTooltip: "Abrir ajustes",
            .closeWindowTooltip: "Cerrar ventana",
            .widgetTooltip: "Mostrar/ocultar widget",
            .unblockButton: "Desbloquear",
            .blockedSandboxBadge: "Red bloqueada (Aislamiento IP)",
            .blockedRestrictedBadge: "Red restringida (App Sandbox)",
            .blockedStrictBadge: "Proceso en segundo plano bloqueado",
            .openOfflineTooltip: "Abrir app sin conexión (red bloqueada)",
            .totalPrefix: "Total",
            .sinceAppShort: "Desde inicio app",
            .sincePopupShort: "Desde apertura"
        ],
        .fr: [
            .openMonitor: "Ouvrir le moniteur...",
            .desktopWidget: "Widget de bureau",
            .settings: "Réglages...",
            .quit: "Quitter",
            .showUpload: "Afficher l'envoi",
            .showDownload: "Afficher la réception",
            .hideArrows: "Masquer les flèches",
            .hideUnit: "Masquer l'unité",
            .unitLabel: "Unité de débit",
            .samplingInterval: "Intervalle d'échantillonnage",
            .trackingScope: "Compter le total depuis",
            .trackingSincePopup: "Ouverture popup",
            .trackingSinceApp: "Lancement app",
            .showWidgetOption: "Afficher le widget sur le bureau",
            .pinWidgetOnTop: "Garder le widget au premier plan",
            .language: "Langue",
            .launchAtLogin: "Ouvrir à la session",
            .sectionMenuBar: "Barre des menus",
            .sectionMonitoring: "Suivi & Fréquence",
            .sectionWidget: "Widget de bureau",
            .sectionSystem: "Système",
            .tabNetwork: "Réseau",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "Bloquées",
            .liveSpeed: "Débit actuel",
            .sessionTotal: "Total utilisé",
            .systemCPU: "CPU système",
            .peak: "Pic",
            .systemRAM: "Mémoire utilisée",
            .monitoring: "Suivi actif",
            .appsCount: "%d apps",
            .blockedCount: "%d bloquées",
            .noNetworkApps: "Aucun trafic réseau enregistré",
            .noBlockedApps: "Aucune application bloquée",
            .measuring: "Collecte en cours...",
            .quickActionHint: "⊘ bloquer · ✕ fermer tout",
            .closeAppTooltip: "Fermer tous les processus de cette app",
            .blockAppTooltip: "Bloquer totalement le réseau de cette app",
            .protectedAppTooltip: "Processus système critique (protégé)",
            .resetTooltip: "Réinitialiser",
            .settingsTooltip: "Ouvrir les réglages",
            .closeWindowTooltip: "Fermer",
            .widgetTooltip: "Afficher/masquer le widget",
            .unblockButton: "Débloquer",
            .blockedSandboxBadge: "Réseau bloqué (Bac à sable IP)",
            .blockedRestrictedBadge: "Réseau restreint (App Sandbox)",
            .blockedStrictBadge: "Processus d’arrière-plan bloqué",
            .openOfflineTooltip: "Ouvrir l’app hors ligne (réseau bloqué)",
            .totalPrefix: "Total",
            .sinceAppShort: "Depuis lancement",
            .sincePopupShort: "Depuis ouverture"
        ],
        .de: [
            .openMonitor: "Monitor öffnen...",
            .desktopWidget: "Desktop-Widget",
            .settings: "Einstellungen...",
            .quit: "Beenden",
            .showUpload: "Upload anzeigen",
            .showDownload: "Download anzeigen",
            .hideArrows: "Pfeile ausblenden",
            .hideUnit: "Einheit ausblenden",
            .unitLabel: "Geschwindigkeitseinheit",
            .samplingInterval: "Abtastintervall",
            .trackingScope: "Gesamtwerte zählen ab",
            .trackingSincePopup: "Popup öffnen",
            .trackingSinceApp: "App-Start",
            .showWidgetOption: "Desktop-Widget anzeigen",
            .pinWidgetOnTop: "Widget immer im Vordergrund",
            .language: "Sprache",
            .launchAtLogin: "Bei Anmeldung starten",
            .sectionMenuBar: "Menüleiste",
            .sectionMonitoring: "Überwachung",
            .sectionWidget: "Desktop-Widget",
            .sectionSystem: "System",
            .tabNetwork: "Netzwerk",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "Gesperrt",
            .liveSpeed: "Aktuelle Rate",
            .sessionTotal: "Gesamtverbrauch",
            .systemCPU: "System-CPU",
            .peak: "Spitze",
            .systemRAM: "Belegter RAM",
            .monitoring: "Aktiv",
            .appsCount: "%d Apps",
            .blockedCount: "%d gesperrt",
            .noNetworkApps: "Noch kein Netzwerkverkehr erfasst",
            .noBlockedApps: "Keine gesperrten Apps",
            .measuring: "Daten werden erfasst...",
            .quickActionHint: "⊘ sperren · ✕ beenden",
            .closeAppTooltip: "Alle Prozesse dieser App beenden",
            .blockAppTooltip: "Netzwerk dieser App vollständig sperren",
            .protectedAppTooltip: "Kritischer Systemprozess (geschützt)",
            .resetTooltip: "Zurücksetzen",
            .settingsTooltip: "Einstellungen öffnen",
            .closeWindowTooltip: "Schließen",
            .widgetTooltip: "Desktop-Widget umschalten",
            .unblockButton: "Freigeben",
            .blockedSandboxBadge: "Netzwerk gesperrt (IP-Sandbox)",
            .blockedRestrictedBadge: "Netzwerk eingeschränkt (App Sandbox)",
            .blockedStrictBadge: "Hintergrundprozess gesperrt",
            .openOfflineTooltip: "App offline öffnen (Netzwerk gesperrt)",
            .totalPrefix: "Gesamt",
            .sinceAppShort: "Seit App-Start",
            .sincePopupShort: "Seit Popup"
        ],
        .ru: [
            .openMonitor: "Открыть монитор...",
            .desktopWidget: "Виджет рабочего стола",
            .settings: "Настройки...",
            .quit: "Выход",
            .showUpload: "Показывать отдачу",
            .showDownload: "Показывать загрузку",
            .hideArrows: "Скрыть стрелки",
            .hideUnit: "Скрыть единицы",
            .unitLabel: "Единица скорости",
            .samplingInterval: "Интервал опроса",
            .trackingScope: "Считать итог с",
            .trackingSincePopup: "Открытия окна",
            .trackingSinceApp: "Запуска app",
            .showWidgetOption: "Показать виджет на рабочем столе",
            .pinWidgetOnTop: "Виджет поверх всех окон",
            .language: "Язык",
            .launchAtLogin: "Запускать при входе",
            .sectionMenuBar: "Строка меню",
            .sectionMonitoring: "Мониторинг",
            .sectionWidget: "Виджет рабочего стола",
            .sectionSystem: "Система",
            .tabNetwork: "Сеть",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "Блок",
            .liveSpeed: "Текущая скорость",
            .sessionTotal: "Всего трафика",
            .systemCPU: "CPU системы",
            .peak: "Пик",
            .systemRAM: "Занято RAM",
            .monitoring: "Мониторинг",
            .appsCount: "%d прил.",
            .blockedCount: "%d заблок.",
            .noNetworkApps: "Сетевой трафик пока не зафиксирован",
            .noBlockedApps: "Нет заблокированных приложений",
            .measuring: "Сбор данных...",
            .quickActionHint: "⊘ блок сети · ✕ закрыть всё",
            .closeAppTooltip: "Завершить все процессы приложения",
            .blockAppTooltip: "Полностью заблокировать сеть для приложения",
            .protectedAppTooltip: "Критический системный процесс (защищён)",
            .resetTooltip: "Сбросить счётчики",
            .settingsTooltip: "Открыть настройки",
            .closeWindowTooltip: "Закрыть",
            .widgetTooltip: "Вкл/выкл виджет",
            .unblockButton: "Разблок.",
            .blockedSandboxBadge: "Сеть заблокирована (IP-песочница)",
            .blockedRestrictedBadge: "Сеть ограничена (App Sandbox)",
            .blockedStrictBadge: "Фоновый процесс заблокирован",
            .openOfflineTooltip: "Открыть офлайн (сеть заблокирована)",
            .totalPrefix: "Всего",
            .sinceAppShort: "С запуска app",
            .sincePopupShort: "С открытия окна"
        ],
        .pt: [
            .openMonitor: "Abrir monitor...",
            .desktopWidget: "Widget na mesa",
            .settings: "Ajustes...",
            .quit: "Sair",
            .showUpload: "Mostrar upload",
            .showDownload: "Mostrar download",
            .hideArrows: "Ocultar setas",
            .hideUnit: "Ocultar unidade",
            .unitLabel: "Unidade de velocidade",
            .samplingInterval: "Intervalo de coleta",
            .trackingScope: "Contar total desde",
            .trackingSincePopup: "Abertura do popup",
            .trackingSinceApp: "Início do app",
            .showWidgetOption: "Mostrar widget na mesa",
            .pinWidgetOnTop: "Fixar widget sempre no topo",
            .language: "Idioma",
            .launchAtLogin: "Abrir ao iniciar sessão",
            .sectionMenuBar: "Barra de menu",
            .sectionMonitoring: "Monitoramento",
            .sectionWidget: "Widget na mesa",
            .sectionSystem: "Sistema",
            .tabNetwork: "Rede",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .tabBlocked: "Bloqueados",
            .liveSpeed: "Velocidade atual",
            .sessionTotal: "Total usado",
            .systemCPU: "CPU sistema",
            .peak: "Pico",
            .systemRAM: "Memória usada",
            .monitoring: "Monitorando",
            .appsCount: "%d apps",
            .blockedCount: "%d bloqueados",
            .noNetworkApps: "Nenhum tráfego registrado ainda",
            .noBlockedApps: "Nenhum app bloqueado",
            .measuring: "Coletando dados...",
            .quickActionHint: "⊘ bloquear · ✕ encerrar tudo",
            .closeAppTooltip: "Encerrar todos os processos deste app",
            .blockAppTooltip: "Bloquear rede deste app completamente",
            .protectedAppTooltip: "Processo crítico do sistema (protegido)",
            .resetTooltip: "Reiniciar contadores",
            .settingsTooltip: "Abrir ajustes",
            .closeWindowTooltip: "Fechar",
            .widgetTooltip: "Alternar widget na mesa",
            .unblockButton: "Desbloquear",
            .blockedSandboxBadge: "Rede bloqueada (Isolamento IP)",
            .blockedRestrictedBadge: "Rede restrita (App Sandbox)",
            .blockedStrictBadge: "Processo em segundo plano bloqueado",
            .openOfflineTooltip: "Abrir app offline (rede bloqueada)",
            .totalPrefix: "Total",
            .sinceAppShort: "Desde início",
            .sincePopupShort: "Desde popup"
        ]
    ]

    private static let extraTable: [AppLanguage: [L10nKey: String]] = [
        .vi: [
            .showMenuCPU: "Hiển thị CPU trên thanh menu",
            .showMenuRAM: "Hiển thị RAM trên thanh menu",
            .hideCpuRamIcons: "Ẩn biểu tượng CPU / RAM",
            .hideCpuRamPercent: "Ẩn dấu % (CPU / RAM)",
            .logAutoClear: "Tự động xoá log sau",
            .clearLogNow: "Xoá ngay",
            .ret1h: "1 giờ", .ret6h: "6 giờ", .ret12h: "12 giờ",
            .ret1d: "1 ngày", .ret3d: "3 ngày", .ret1w: "1 tuần",
            .ret30d: "30 ngày", .retNever: "Không tự xoá"
        ],
        .en: [
            .showMenuCPU: "Show CPU in Menu Bar",
            .showMenuRAM: "Show RAM in Menu Bar",
            .hideCpuRamIcons: "Hide CPU / RAM Icons",
            .hideCpuRamPercent: "Hide % Sign (CPU / RAM)",
            .logAutoClear: "Auto-clear Log After",
            .clearLogNow: "Clear Now",
            .ret1h: "1 hour", .ret6h: "6 hours", .ret12h: "12 hours",
            .ret1d: "1 day", .ret3d: "3 days", .ret1w: "1 week",
            .ret30d: "30 days", .retNever: "Never"
        ],
        .zhHans: [
            .showMenuCPU: "菜单栏显示 CPU",
            .showMenuRAM: "菜单栏显示内存",
            .hideCpuRamIcons: "隐藏 CPU / 内存图标",
            .hideCpuRamPercent: "隐藏 % 符号",
            .logAutoClear: "自动清理日志周期",
            .clearLogNow: "立即清空",
            .ret1h: "1 小时", .ret6h: "6 小时", .ret12h: "12 小时",
            .ret1d: "1 天", .ret3d: "3 天", .ret1w: "1 周",
            .ret30d: "30 天", .retNever: "不自动清理"
        ],
        .zhHant: [
            .showMenuCPU: "選單列顯示 CPU",
            .showMenuRAM: "選單列顯示記憶體",
            .hideCpuRamIcons: "隱藏 CPU / 記憶體圖示",
            .hideCpuRamPercent: "隱藏 % 符號",
            .logAutoClear: "自動清除紀錄週期",
            .clearLogNow: "立即清除",
            .ret1h: "1 小時", .ret6h: "6 小時", .ret12h: "12 小時",
            .ret1d: "1 天", .ret3d: "3 天", .ret1w: "1 週",
            .ret30d: "30 天", .retNever: "不自動清除"
        ],
        .ja: [
            .showMenuCPU: "メニューバーに CPU を表示",
            .showMenuRAM: "メニューバーに RAM を表示",
            .hideCpuRamIcons: "CPU / RAM アイコンを隠す",
            .hideCpuRamPercent: "% 記号を隠す",
            .logAutoClear: "ログ自動消去",
            .clearLogNow: "今すぐ消去",
            .ret1h: "1 時間", .ret6h: "6 時間", .ret12h: "12 時間",
            .ret1d: "1 日", .ret3d: "3 日", .ret1w: "1 週間",
            .ret30d: "30 日", .retNever: "自動消去しない"
        ],
        .ko: [
            .showMenuCPU: "메뉴 막대에 CPU 표시",
            .showMenuRAM: "메뉴 막대에 RAM 표시",
            .hideCpuRamIcons: "CPU / RAM 아이콘 숨기기",
            .hideCpuRamPercent: "% 기호 숨기기",
            .logAutoClear: "로그 자동 삭제",
            .clearLogNow: "지금 삭제",
            .ret1h: "1시간", .ret6h: "6시간", .ret12h: "12시간",
            .ret1d: "1일", .ret3d: "3일", .ret1w: "1주일",
            .ret30d: "30일", .retNever: "자동 삭제 안 함"
        ],
        .es: [
            .showMenuCPU: "Mostrar CPU en barra",
            .showMenuRAM: "Mostrar RAM en barra",
            .hideCpuRamIcons: "Ocultar iconos CPU / RAM",
            .hideCpuRamPercent: "Ocultar símbolo %",
            .logAutoClear: "Borrar registro cada",
            .clearLogNow: "Borrar",
            .ret1h: "1 hora", .ret6h: "6 horas", .ret12h: "12 horas",
            .ret1d: "1 día", .ret3d: "3 días", .ret1w: "1 semana",
            .ret30d: "30 días", .retNever: "Nunca"
        ],
        .fr: [
            .showMenuCPU: "Afficher CPU dans la barre",
            .showMenuRAM: "Afficher RAM dans la barre",
            .hideCpuRamIcons: "Masquer icônes CPU / RAM",
            .hideCpuRamPercent: "Masquer le signe %",
            .logAutoClear: "Effacer le journal après",
            .clearLogNow: "Effacer",
            .ret1h: "1 heure", .ret6h: "6 heures", .ret12h: "12 heures",
            .ret1d: "1 jour", .ret3d: "3 jours", .ret1w: "1 semaine",
            .ret30d: "30 jours", .retNever: "Jamais"
        ],
        .de: [
            .showMenuCPU: "CPU in Menüleiste anzeigen",
            .showMenuRAM: "RAM in Menüleiste anzeigen",
            .hideCpuRamIcons: "CPU / RAM-Symbole ausblenden",
            .hideCpuRamPercent: "%-Zeichen ausblenden",
            .logAutoClear: "Log automatisch löschen nach",
            .clearLogNow: "Löschen",
            .ret1h: "1 Stunde", .ret6h: "6 Stunden", .ret12h: "12 Stunden",
            .ret1d: "1 Tag", .ret3d: "3 Tage", .ret1w: "1 Woche",
            .ret30d: "30 Tage", .retNever: "Nie"
        ],
        .ru: [
            .showMenuCPU: "Показывать CPU в строке меню",
            .showMenuRAM: "Показывать RAM в строке меню",
            .hideCpuRamIcons: "Скрыть иконки CPU / RAM",
            .hideCpuRamPercent: "Скрыть знак %",
            .logAutoClear: "Автоочистка лога через",
            .clearLogNow: "Очистить",
            .ret1h: "1 час", .ret6h: "6 часов", .ret12h: "12 часов",
            .ret1d: "1 день", .ret3d: "3 дня", .ret1w: "1 неделю",
            .ret30d: "30 дней", .retNever: "Не очищать"
        ],
        .pt: [
            .showMenuCPU: "Mostrar CPU na barra",
            .showMenuRAM: "Mostrar RAM na barra",
            .hideCpuRamIcons: "Ocultar ícones CPU / RAM",
            .hideCpuRamPercent: "Ocultar sinal %",
            .logAutoClear: "Limpar log automaticamente",
            .clearLogNow: "Limpar",
            .ret1h: "1 hora", .ret6h: "6 horas", .ret12h: "12 horas",
            .ret1d: "1 dia", .ret3d: "3 dias", .ret1w: "1 semana",
            .ret30d: "30 dias", .retNever: "Nunca"
        ]
    ]

    private static let batteryThemeTable: [AppLanguage: [L10nKey: String]] = [
        .vi: [
            .themeLabel: "Giao diện (Theme)",
            .themeSystem: "Theo hệ thống",
            .themeLight: "Sáng",
            .themeDark: "Tối",
            .themeTransparent: "Trong suốt",
            .tabBattery: "Pin",
            .batteryChart: "Biểu đồ pin",
            .chargingPowerChart: "Biểu đồ công suất sạc",
            .estUsageTime: "Thời gian sử dụng",
            .estChargeTime: "Dự đoán sạc đầy",
            .batteryHealth: "Sức khoẻ",
            .batteryCycles: "chu kỳ",
            .adapterWatts: "Bộ sạc",
            .fullAtTime: "Đầy 100% lúc",
            .fullyCharged: "Đã sạc đầy",
            .calculating: "Đang tính...",
            .acPowerDesktop: "Nguồn điện trực tiếp",
            .energyImpact: "Mức tiêu thụ pin",
            .hidePopupTooltip: "Ẩn popup xuống thanh menu (vẫn giữ phiên theo dõi)"
        ],
        .en: [
            .themeLabel: "Theme",
            .themeSystem: "System Auto",
            .themeLight: "Light",
            .themeDark: "Dark",
            .themeTransparent: "Transparent",
            .tabBattery: "Battery",
            .batteryChart: "Battery Chart",
            .chargingPowerChart: "Charging Power",
            .estUsageTime: "Est. Remaining",
            .estChargeTime: "Time to Full",
            .batteryHealth: "Health",
            .batteryCycles: "cycles",
            .adapterWatts: "Adapter",
            .fullAtTime: "Full at",
            .fullyCharged: "Fully Charged",
            .calculating: "Calculating...",
            .acPowerDesktop: "AC Power (Desktop)",
            .energyImpact: "Energy Impact",
            .hidePopupTooltip: "Hide popup to menu bar (keeps tracking)"
        ],
        .zhHans: [
            .themeLabel: "主题外观",
            .themeSystem: "跟随系统",
            .themeLight: "浅色",
            .themeDark: "深色",
            .themeTransparent: "透明玻璃",
            .tabBattery: "电池",
            .batteryChart: "电量曲线",
            .chargingPowerChart: "充电功率",
            .estUsageTime: "预计续航",
            .estChargeTime: "预计充满",
            .batteryHealth: "健康度",
            .batteryCycles: "循环",
            .adapterWatts: "充电器",
            .fullAtTime: "预计充满",
            .fullyCharged: "已充满",
            .calculating: "计算中...",
            .acPowerDesktop: "交流电源",
            .energyImpact: "耗电排行",
            .hidePopupTooltip: "隐藏弹窗到菜单栏（保持后台统计）"
        ],
        .zhHant: [
            .themeLabel: "主題外觀",
            .themeSystem: "跟隨系統",
            .themeLight: "淺色",
            .themeDark: "深色",
            .themeTransparent: "透明玻璃",
            .tabBattery: "電池",
            .batteryChart: "電量圖表",
            .chargingPowerChart: "充電功率",
            .estUsageTime: "預估續航",
            .estChargeTime: "預估充飽",
            .batteryHealth: "健康度",
            .batteryCycles: "循環",
            .adapterWatts: "充電器",
            .fullAtTime: "預估充飽",
            .fullyCharged: "已充飽",
            .calculating: "計算中...",
            .acPowerDesktop: "交流電源",
            .energyImpact: "耗電排行",
            .hidePopupTooltip: "隱藏視窗到選單列（保持監控）"
        ],
        .ja: [
            .themeLabel: "テーマ",
            .themeSystem: "システム自動",
            .themeLight: "ライト",
            .themeDark: "ダーク",
            .themeTransparent: "透明ガラス",
            .tabBattery: "バッテリー",
            .batteryChart: "バッテリー推移",
            .chargingPowerChart: "充電電力 (W)",
            .estUsageTime: "残り使用時間",
            .estChargeTime: "満充電まで",
            .batteryHealth: "最大容量",
            .batteryCycles: "回",
            .adapterWatts: "電源",
            .fullAtTime: "完了予定",
            .fullyCharged: "充電完了",
            .calculating: "計算中...",
            .acPowerDesktop: "AC 電源",
            .energyImpact: "消費電力",
            .hidePopupTooltip: "ポップアップを隠す（計測継続）"
        ],
        .ko: [
            .themeLabel: "테마",
            .themeSystem: "시스템 자동",
            .themeLight: "라이트",
            .themeDark: "다크",
            .themeTransparent: "투명 글래스",
            .tabBattery: "배터리",
            .batteryChart: "배터리 그래프",
            .chargingPowerChart: "충전 전력",
            .estUsageTime: "남은 사용 시간",
            .estChargeTime: "완충 예상",
            .batteryHealth: "성능 상태",
            .batteryCycles: "사이클",
            .adapterWatts: "어댑터",
            .fullAtTime: "완충 예정",
            .fullyCharged: "충전 완료",
            .calculating: "계산 중...",
            .acPowerDesktop: "전원 어댑터",
            .energyImpact: "배터리 소모",
            .hidePopupTooltip: "팝업 숨기기 (측정 계속)"
        ],
        .es: [
            .themeLabel: "Tema",
            .themeSystem: "Sistema",
            .themeLight: "Claro",
            .themeDark: "Oscuro",
            .themeTransparent: "Transparente",
            .tabBattery: "Batería",
            .batteryChart: "Gráfico de batería",
            .chargingPowerChart: "Potencia de carga",
            .estUsageTime: "Tiempo restante",
            .estChargeTime: "Carga completa en",
            .batteryHealth: "Salud",
            .batteryCycles: "ciclos",
            .adapterWatts: "Cargador",
            .fullAtTime: "100% a las",
            .fullyCharged: "Cargada",
            .calculating: "Calculando...",
            .acPowerDesktop: "Corriente AC",
            .energyImpact: "Consumo energético",
            .hidePopupTooltip: "Ocultar ventana (seguir midiendo)"
        ],
        .fr: [
            .themeLabel: "Thème",
            .themeSystem: "Système",
            .themeLight: "Clair",
            .themeDark: "Sombre",
            .themeTransparent: "Transparent",
            .tabBattery: "Batterie",
            .batteryChart: "Courbe batterie",
            .chargingPowerChart: "Puissance de charge",
            .estUsageTime: "Autonomie estimée",
            .estChargeTime: "Charge complète",
            .batteryHealth: "Santé",
            .batteryCycles: "cycles",
            .adapterWatts: "Chargeur",
            .fullAtTime: "Pleine à",
            .fullyCharged: "Chargée",
            .calculating: "Calcul...",
            .acPowerDesktop: "Alimentation secteur",
            .energyImpact: "Impact énergétique",
            .hidePopupTooltip: "Masquer la fenêtre (suivi actif)"
        ],
        .de: [
            .themeLabel: "Design (Theme)",
            .themeSystem: "System",
            .themeLight: "Hell",
            .themeDark: "Dunkel",
            .themeTransparent: "Transparent",
            .tabBattery: "Akku",
            .batteryChart: "Akkuverlauf",
            .chargingPowerChart: "Ladeleistung",
            .estUsageTime: "Restlaufzeit",
            .estChargeTime: "Voll geladen in",
            .batteryHealth: "Zustand",
            .batteryCycles: "Zyklen",
            .adapterWatts: "Netzteil",
            .fullAtTime: "100% um",
            .fullyCharged: "Voll geladen",
            .calculating: "Berechnung...",
            .acPowerDesktop: "Netzbetrieb",
            .energyImpact: "Energieverbrauch",
            .hidePopupTooltip: "Fenster ausblenden (weiter messen)"
        ],
        .ru: [
            .themeLabel: "Тема оформления",
            .themeSystem: "Системная",
            .themeLight: "Светлая",
            .themeDark: "Тёмная",
            .themeTransparent: "Прозрачная",
            .tabBattery: "Батарея",
            .batteryChart: "График батареи",
            .chargingPowerChart: "Мощность зарядки",
            .estUsageTime: "Осталось работы",
            .estChargeTime: "До полной зарядки",
            .batteryHealth: "Здоровье",
            .batteryCycles: "циклов",
            .adapterWatts: "Адаптер",
            .fullAtTime: "100% в",
            .fullyCharged: "Заряжено",
            .calculating: "Расчёт...",
            .acPowerDesktop: "Питание от сети",
            .energyImpact: "Энергопотребление",
            .hidePopupTooltip: "Свернуть в строку меню (продолжить учёт)"
        ],
        .pt: [
            .themeLabel: "Tema",
            .themeSystem: "Sistema",
            .themeLight: "Claro",
            .themeDark: "Escuro",
            .themeTransparent: "Transparente",
            .tabBattery: "Bateria",
            .batteryChart: "Gráfico da bateria",
            .chargingPowerChart: "Potência de carga",
            .estUsageTime: "Tempo restante",
            .estChargeTime: "Carga completa em",
            .batteryHealth: "Saúde",
            .batteryCycles: "ciclos",
            .adapterWatts: "Carregador",
            .fullAtTime: "100% às",
            .fullyCharged: "Carregada",
            .calculating: "Calculando...",
            .acPowerDesktop: "Energia AC",
            .energyImpact: "Consumo de bateria",
            .hidePopupTooltip: "Ocultar janela (manter medição)"
        ]
    ]

    private static let detailPowerTable: [AppLanguage: [L10nKey: String]] = [
        .vi: [.pinMonitorOnTop: "Ghim bảng theo dõi luôn nổi", .pinMonitorTooltip: "Bật / tắt luôn nổi trên cùng", .intoBattery: "Vào pin", .systemDraw: "Máy dùng"],
        .en: [.pinMonitorOnTop: "Keep Monitor Always on Top", .pinMonitorTooltip: "Toggle always on top", .intoBattery: "To battery", .systemDraw: "System"],
        .zhHans: [.pinMonitorOnTop: "监控窗口始终置顶", .pinMonitorTooltip: "切换窗口置顶", .intoBattery: "充入电池", .systemDraw: "整机功耗"],
        .zhHant: [.pinMonitorOnTop: "監控視窗永遠置頂", .pinMonitorTooltip: "切換視窗置頂", .intoBattery: "充入電池", .systemDraw: "系統功耗"],
        .ja: [.pinMonitorOnTop: "モニターを常に最前面に表示", .pinMonitorTooltip: "最前面表示を切替", .intoBattery: "バッテリーへ", .systemDraw: "システム"],
        .ko: [.pinMonitorOnTop: "모니터 창 항상 위에 고정", .pinMonitorTooltip: "항상 위 고정 켜기/끄기", .intoBattery: "배터리 충전", .systemDraw: "시스템 소비"],
        .es: [.pinMonitorOnTop: "Mantener monitor siempre encima", .pinMonitorTooltip: "Alternar siempre encima", .intoBattery: "A batería", .systemDraw: "Sistema"],
        .fr: [.pinMonitorOnTop: "Garder le moniteur au premier plan", .pinMonitorTooltip: "Activer/désactiver au premier plan", .intoBattery: "Vers batterie", .systemDraw: "Système"],
        .de: [.pinMonitorOnTop: "Monitor immer im Vordergrund", .pinMonitorTooltip: "Immer im Vordergrund umschalten", .intoBattery: "In Akku", .systemDraw: "System"],
        .ru: [.pinMonitorOnTop: "Окно монитора поверх всех окон", .pinMonitorTooltip: "Закрепить поверх окон", .intoBattery: "В батарею", .systemDraw: "Система"],
        .pt: [.pinMonitorOnTop: "Manter monitor sempre no topo", .pinMonitorTooltip: "Alternar sempre no topo", .intoBattery: "P/ bateria", .systemDraw: "Sistema"]
    ]

    private static let updaterCreditsTable: [AppLanguage: [L10nKey: String]] = [
        .vi: [
            .sectionUpdateAbout: "Cập nhật & Thông tin",
            .sectionMoreApps: "Các ứng dụng khác của trisanghy",
            .checkUpdateBtn: "Kiểm tra",
            .updateNowBtn: "Cập nhật",
            .checkingUpdate: "Đang kiểm tra...",
            .upToDate: "Đã là bản mới nhất",
            .updateAvailable: "Có bản mới",
            .downloadingUpdate: "Đang tải & xác minh...",
            .installingUpdate: "Đang cài & khởi động lại...",
            .updateError: "Không kiểm tra được",
            .developedBy: "Phát triển bởi trisanghy",
            .openLinkBtn: "Xem ↗"
        ],
        .en: [
            .sectionUpdateAbout: "Updates & About",
            .sectionMoreApps: "More Apps by trisanghy",
            .checkUpdateBtn: "Check",
            .updateNowBtn: "Update",
            .checkingUpdate: "Checking...",
            .upToDate: "Up to date",
            .updateAvailable: "New version",
            .downloadingUpdate: "Downloading & verifying...",
            .installingUpdate: "Installing & relaunching...",
            .updateError: "Check failed",
            .developedBy: "Developed by trisanghy",
            .openLinkBtn: "Open ↗"
        ],
        .zhHans: [
            .sectionUpdateAbout: "更新与关于",
            .sectionMoreApps: "trisanghy 的更多应用",
            .checkUpdateBtn: "检查更新",
            .updateNowBtn: "立即更新",
            .checkingUpdate: "正在检查...",
            .upToDate: "已是最新版本",
            .updateAvailable: "发现新版本",
            .downloadingUpdate: "正在下载并校验...",
            .installingUpdate: "正在安装并重启...",
            .updateError: "检查失败",
            .developedBy: "由 trisanghy 开发",
            .openLinkBtn: "查看 ↗"
        ],
        .zhHant: [
            .sectionUpdateAbout: "更新與關於",
            .sectionMoreApps: "trisanghy 的更多應用",
            .checkUpdateBtn: "檢查更新",
            .updateNowBtn: "立即更新",
            .checkingUpdate: "正在檢查...",
            .upToDate: "已是最新版本",
            .updateAvailable: "有新版本",
            .downloadingUpdate: "正在下載與驗證...",
            .installingUpdate: "正在安裝並重啟...",
            .updateError: "檢查失敗",
            .developedBy: "由 trisanghy 開發",
            .openLinkBtn: "查看 ↗"
        ],
        .ja: [
            .sectionUpdateAbout: "アップデート & 情報",
            .sectionMoreApps: "trisanghy の他のアプリ",
            .checkUpdateBtn: "確認",
            .updateNowBtn: "更新",
            .checkingUpdate: "確認中...",
            .upToDate: "最新バージョンです",
            .updateAvailable: "新しいバージョン",
            .downloadingUpdate: "ダウンロード中...",
            .installingUpdate: "インストールして再起動...",
            .updateError: "確認に失敗しました",
            .developedBy: "開発: trisanghy",
            .openLinkBtn: "開く ↗"
        ],
        .ko: [
            .sectionUpdateAbout: "업데이트 및 정보",
            .sectionMoreApps: "trisanghy의 다른 앱",
            .checkUpdateBtn: "확인",
            .updateNowBtn: "업데이트",
            .checkingUpdate: "확인 중...",
            .upToDate: "최신 버전입니다",
            .updateAvailable: "새 버전 있음",
            .downloadingUpdate: "다운로드 및 검증 중...",
            .installingUpdate: "설치 및 재시작 중...",
            .updateError: "확인 실패",
            .developedBy: "개발: trisanghy",
            .openLinkBtn: "열기 ↗"
        ],
        .es: [
            .sectionUpdateAbout: "Actualizaciones y Acerca de",
            .sectionMoreApps: "Más apps de trisanghy",
            .checkUpdateBtn: "Buscar",
            .updateNowBtn: "Actualizar",
            .checkingUpdate: "Buscando...",
            .upToDate: "Actualizado",
            .updateAvailable: "Nueva versión",
            .downloadingUpdate: "Descargando...",
            .installingUpdate: "Instalando y reiniciando...",
            .updateError: "Error al buscar",
            .developedBy: "Desarrollado por trisanghy",
            .openLinkBtn: "Ver ↗"
        ],
        .fr: [
            .sectionUpdateAbout: "Mises à jour & À propos",
            .sectionMoreApps: "Autres apps de trisanghy",
            .checkUpdateBtn: "Vérifier",
            .updateNowBtn: "Mettre à jour",
            .checkingUpdate: "Vérification...",
            .upToDate: "À jour",
            .updateAvailable: "Nouvelle version",
            .downloadingUpdate: "Téléchargement...",
            .installingUpdate: "Installation...",
            .updateError: "Échec",
            .developedBy: "Développé par trisanghy",
            .openLinkBtn: "Ouvrir ↗"
        ],
        .de: [
            .sectionUpdateAbout: "Updates & Über",
            .sectionMoreApps: "Weitere Apps von trisanghy",
            .checkUpdateBtn: "Prüfen",
            .updateNowBtn: "Updaten",
            .checkingUpdate: "Prüfe...",
            .upToDate: "Aktuell",
            .updateAvailable: "Neue Version",
            .downloadingUpdate: "Lade herunter...",
            .installingUpdate: "Installiere...",
            .updateError: "Fehler",
            .developedBy: "Entwickelt von trisanghy",
            .openLinkBtn: "Öffnen ↗"
        ],
        .ru: [
            .sectionUpdateAbout: "Обновления и о программе",
            .sectionMoreApps: "Другие приложения trisanghy",
            .checkUpdateBtn: "Проверить",
            .updateNowBtn: "Обновить",
            .checkingUpdate: "Проверка...",
            .upToDate: "Последняя версия",
            .updateAvailable: "Доступно обновление",
            .downloadingUpdate: "Загрузка и проверка...",
            .installingUpdate: "Установка и перезапуск...",
            .updateError: "Ошибка проверки",
            .developedBy: "Разработчик: trisanghy",
            .openLinkBtn: "Открыть ↗"
        ],
        .pt: [
            .sectionUpdateAbout: "Atualizações e Sobre",
            .sectionMoreApps: "Mais apps de trisanghy",
            .checkUpdateBtn: "Verificar",
            .updateNowBtn: "Atualizar",
            .checkingUpdate: "Verificando...",
            .upToDate: "Atualizado",
            .updateAvailable: "Nova versão",
            .downloadingUpdate: "Baixando...",
            .installingUpdate: "Instalando...",
            .updateError: "Falha",
            .developedBy: "Desenvolvido por trisanghy",
            .openLinkBtn: "Abrir ↗"
        ]
    ]

    private static let fanAwakeTable: [AppLanguage: [L10nKey: String]] = [
        .vi: [
            .tabGpu: "GPU",
            .tabDisk: "Ổ đĩa",
            .tabConnections: "Kết nối",
            .tabFan: "Nhiệt/Quạt",
            .gpuLoadTitle: "Tải GPU",
            .vramUsedTitle: "Bộ nhớ GPU",
            .diskReadWriteTitle: "Đọc / Ghi ổ đĩa",
            .volumesTitle: "Ổ đĩa & Phân vùng",
            .connectionsTitle: "Kết nối TCP / UDP",
            .copyIpBtn: "Copy IP",
            .noConnections: "Chưa có kết nối mạng hoạt động",
            .exportCsvTooltip: "Xuất log phiên ra CSV (Downloads)",
            .fanSpeedTitle: "Tốc độ quạt",
            .cpuTempTitle: "Nhiệt độ CPU / SoC",
            .fanPresetsTitle: "PRESET QUẠT NHANH",
            .fanControlModeTitle: "CHẾ ĐỘ ĐIỀU KHIỂN",
            .fanPresetSystem: "Hệ thống",
            .fanPresetSilent: "Yên tĩnh",
            .fanPresetBalanced: "Cân bằng",
            .fanPresetPerformance: "Hiệu năng",
            .fanPresetMaxCool: "Mát tối đa",
            .fanPresetCustom: "Tuỳ chỉnh",
            .fanModeSystem: "Hệ thống",
            .fanModeManual: "Thủ công",
            .fanModeAutoTemp: "Theo nhiệt độ",
            .fanManualSpeedLabel: "Tốc độ mục tiêu",
            .fanCurveStartLabel: "Bắt đầu tăng (°C)",
            .fanCurveMaxLabel: "Quạt tối đa (°C)",
            .fanSensorsTitle: "QUẠT & CẢM BIẾN APPLE SMC",
            .fanPassiveNote: "Không phát hiện quạt vật lý (Mac tản nhiệt thụ động hoặc máy ảo)",
            .fanAdminApplyBtn: "Áp dụng SMC (Admin)",
            .keepScreenAwake: "Giữ sáng màn hình"
        ],
        .en: [
            .tabGpu: "GPU",
            .tabDisk: "Disk",
            .tabConnections: "Sockets",
            .tabFan: "Thermal/Fan",
            .gpuLoadTitle: "GPU Load",
            .vramUsedTitle: "GPU Memory",
            .diskReadWriteTitle: "Disk Read / Write",
            .volumesTitle: "Disks & Volumes",
            .connectionsTitle: "TCP / UDP Sockets",
            .copyIpBtn: "Copy IP",
            .noConnections: "No active network sockets",
            .exportCsvTooltip: "Export session CSV to Downloads",
            .fanSpeedTitle: "Fan Speed",
            .cpuTempTitle: "CPU / SoC Temp",
            .fanPresetsTitle: "QUICK FAN PRESETS",
            .fanControlModeTitle: "CONTROL MODE",
            .fanPresetSystem: "System",
            .fanPresetSilent: "Silent",
            .fanPresetBalanced: "Balanced",
            .fanPresetPerformance: "Performance",
            .fanPresetMaxCool: "Max Cool",
            .fanPresetCustom: "Custom",
            .fanModeSystem: "System",
            .fanModeManual: "Manual",
            .fanModeAutoTemp: "Auto Temp",
            .fanManualSpeedLabel: "Target Speed",
            .fanCurveStartLabel: "Ramp Start (°C)",
            .fanCurveMaxLabel: "Max Fan (°C)",
            .fanSensorsTitle: "FANS & APPLE SMC SENSORS",
            .fanPassiveNote: "No physical fan detected (fanless Mac or virtual machine)",
            .fanAdminApplyBtn: "Apply SMC (Admin)",
            .keepScreenAwake: "Keep Screen Awake"
        ],
        .zhHans: [.tabFan: "风扇", .keepScreenAwake: "保持屏幕常亮"],
        .zhHant: [.tabFan: "風扇", .keepScreenAwake: "保持螢幕恆亮"],
        .ja: [.tabFan: "ファン", .keepScreenAwake: "画面をスリープしない"],
        .ko: [.tabFan: "팬", .keepScreenAwake: "화면 켜짐 유지"],
        .es: [.tabFan: "Vent.", .keepScreenAwake: "Mantener pantalla activa"],
        .fr: [.tabFan: "Vent.", .keepScreenAwake: "Garder l’écran allumé"],
        .de: [.tabFan: "Lüfter", .keepScreenAwake: "Bildschirm wach halten"],
        .ru: [.tabFan: "Вент.", .keepScreenAwake: "Не выключать экран"],
        .pt: [.tabFan: "Vent.", .keepScreenAwake: "Manter tela ligada"]
    ]

    static func s(_ key: L10nKey, lang: AppLanguage = Settings.shared.language) -> String {
        if let val = table[lang]?[key] { return val }
        if let val = extraTable[lang]?[key] { return val }
        if let val = batteryThemeTable[lang]?[key] { return val }
        if let val = detailPowerTable[lang]?[key] { return val }
        if let val = updaterCreditsTable[lang]?[key] { return val }
        if let val = fanAwakeTable[lang]?[key] { return val }
        if let val = table[.en]?[key] { return val }
        if let val = extraTable[.en]?[key] { return val }
        if let val = batteryThemeTable[.en]?[key] { return val }
        if let val = detailPowerTable[.en]?[key] { return val }
        if let val = updaterCreditsTable[.en]?[key] { return val }
        return fanAwakeTable[.en]?[key] ?? key.rawValue
    }

    static func appsCount(_ count: Int, lang: AppLanguage = Settings.shared.language) -> String {
        String(format: s(.appsCount, lang: lang), count)
    }

    static func blockedCount(_ count: Int, lang: AppLanguage = Settings.shared.language) -> String {
        String(format: s(.blockedCount, lang: lang), count)
    }
}

// MARK: - Formatters

struct SpeedFormatter {
    static func menuBarValue(bytesPerSec: Double, unit: SpeedUnit, hideUnit: Bool) -> String {
        let converted: Double = (unit == .mbps)
            ? max(0, bytesPerSec) * 8.0 / 1_000_000.0
            : max(0, bytesPerSec) / 1_000_000.0

        let num: String
        if converted >= 1000.0 {
            num = String(format: "%.0f", converted)
        } else if converted >= 100.0 {
            num = String(format: "%.1f", converted)
        } else {
            num = String(format: "%.2f", converted)
        }
        return hideUnit ? num : "\(num) \(unit.rawValue)"
    }

    static func appRate(bytesPerSec: Double, unit: SpeedUnit) -> String {
        let bps = max(0, bytesPerSec)
        switch unit {
        case .mbps:
            let mbps = bps * 8.0 / 1_000_000.0
            if mbps >= 100.0 { return String(format: "%.1f Mbps", mbps) }
            if mbps >= 0.01 { return String(format: "%.2f Mbps", mbps) }
            let kbps = bps * 8.0 / 1_000.0
            return kbps >= 1.0 ? String(format: "%.0f Kbps", kbps) : "0 Kbps"
        case .mbs:
            let mbs = bps / 1_000_000.0
            if mbs >= 100.0 { return String(format: "%.1f MB/s", mbs) }
            if mbs >= 0.01 { return String(format: "%.2f MB/s", mbs) }
            let kbs = bps / 1_000.0
            return kbs >= 1.0 ? String(format: "%.0f KB/s", kbs) : "0 KB/s"
        }
    }

    static func dataSize(bytes: UInt64) -> String {
        let b = Double(bytes)
        if b >= 1_073_741_824.0 { return String(format: "%.2f GB", b / 1_073_741_824.0) }
        if b >= 1_048_576.0 {
            let mb = b / 1_048_576.0
            return mb >= 100 ? String(format: "%.1f MB", mb) : String(format: "%.2f MB", mb)
        }
        if b >= 1_024.0 { return String(format: "%.1f KB", b / 1_024.0) }
        return "\(bytes) B"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        return h > 0 ? String(format: "%02d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    static func etaMinutes(_ minutes: Int, lang: AppLanguage = Settings.shared.language) -> String {
        let clamped = max(1, minutes)
        let h = clamped / 60
        let m = clamped % 60
        if lang == .vi {
            return h > 0 ? "\(h)g \(m)p" : "\(m) phút"
        }
        return h > 0 ? "\(h)h \(m)m" : "\(m) min"
    }

    static func clockAfterMinutes(_ minutes: Int) -> String {
        let target = Date().addingTimeInterval(TimeInterval(max(1, minutes) * 60))
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: target)
    }

    static func intervalLabel(_ sec: Double) -> String {
        sec == floor(sec) ? String(format: "%.0fs", sec) : String(format: "%.1fs", sec)
    }
}

// MARK: - Borderless Themed Frosted-Glass Surface (Zero Corner Halo!)

final class ThemedSurfaceTintView: NSView {
    var fillColor: NSColor? { didSet { needsDisplay = true } }
    private let radius: CGFloat

    init(frame: NSRect, cornerRadius: CGFloat) {
        self.radius = cornerRadius
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let fill = fillColor else { return }
        let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()
    }
}

final class ThemedGlassSurfaceView: NSVisualEffectView {
    private let tintOverlay: ThemedSurfaceTintView
    private let rimOverlay: GlassRimOverlayView

    init(frame: NSRect, cornerRadius: CGFloat = 18) {
        tintOverlay = ThemedSurfaceTintView(frame: NSRect(origin: .zero, size: frame.size), cornerRadius: cornerRadius)
        rimOverlay = GlassRimOverlayView(frame: NSRect(origin: .zero, size: frame.size), cornerRadius: cornerRadius)
        super.init(frame: frame)

        blendingMode = .behindWindow
        state = .active
        maskImage = GlassSurface.roundedMaskImage(cornerRadius: cornerRadius)
        autoresizingMask = [.width, .height]

        tintOverlay.autoresizingMask = [.width, .height]
        addSubview(tintOverlay)

        rimOverlay.autoresizingMask = [.width, .height]
        addSubview(rimOverlay)

        applyTheme(Settings.shared.theme, to: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyTheme(_ theme: AppTheme, to window: NSWindow?) {
        material = theme.visualMaterial
        tintOverlay.fillColor = theme.surfaceTint
        rimOverlay.strokeColor = theme.rimColor
        if let name = theme.appearanceName {
            window?.appearance = NSAppearance(named: name)
            appearance = NSAppearance(named: name)
        } else {
            window?.appearance = nil
            appearance = nil
        }
        needsDisplay = true
        window?.invalidateShadow()
    }
}

enum GlassSurface {
    /// Stretchable rounded mask image so WindowServer clips backdrop blur & shadow cleanly with zero square corner halo.
    static func roundedMaskImage(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2.0 + 2.0
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }

    static func makeSurfaceView(frame: NSRect, cornerRadius: CGFloat = 18) -> ThemedGlassSurfaceView {
        ThemedGlassSurfaceView(frame: frame, cornerRadius: cornerRadius)
    }
}

final class GlassRimOverlayView: NSView {
    private let radius: CGFloat
    var strokeColor: NSColor = NSColor.labelColor.withAlphaComponent(0.11) {
        didSet { needsDisplay = true }
    }

    init(frame: NSRect, cornerRadius: CGFloat) {
        self.radius = cornerRadius
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let insetRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: max(0, radius - 0.5), yRadius: max(0, radius - 0.5))
        path.lineWidth = 0.8
        strokeColor.setStroke()
        path.stroke()
    }
}

final class TintedCardView: NSView {
    private let cornerRadius: CGFloat
    private let alpha: CGFloat

    init(frame: NSRect, cornerRadius: CGFloat = 12, alpha: CGFloat = 0.055) {
        self.cornerRadius = cornerRadius
        self.alpha = alpha
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius)
        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        path.fill()
    }
}

final class HairlineDivider: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.withAlphaComponent(0.28).setFill()
        bounds.fill()
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Smooth Mini Sparkline & Dual Battery Chart View

final class SparklineView: NSView {
    var values: [Double] = [] { didSet { needsDisplay = true } }
    var secondaryValues: [Double] = [] { didSet { needsDisplay = true } }
    var strokeColor: NSColor = .controlAccentColor { didSet { needsDisplay = true } }
    var secondaryColor: NSColor = .systemTeal { didSet { needsDisplay = true } }
    var showGrid: Bool = false { didSet { needsDisplay = true } }
    var fixedMax: Double? = nil { didSet { needsDisplay = true } }
    var unitLabel: String = "" { didSet { needsDisplay = true } }
    var showMinAvgPeak: Bool = true { didSet { needsDisplay = true } }

    private var trackingArea: NSTrackingArea?
    private var hoverIndex: Int? = nil

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        guard bounds.width > 4, values.count >= 2 else { hoverIndex = nil; return }
        let frac = max(0.0, min(1.0, loc.x / bounds.width))
        let idx = Int(round(frac * CGFloat(values.count - 1)))
        if hoverIndex != idx {
            hoverIndex = idx
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoverIndex != nil {
            hoverIndex = nil
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width
        let h = bounds.height
        guard w > 4, h > 4 else { return }

        if showGrid {
            NSColor.labelColor.withAlphaComponent(0.07).setStroke()
            for frac in [0.25, 0.5, 0.75] {
                let y = h * CGFloat(frac)
                let grid = NSBezierPath()
                grid.move(to: NSPoint(x: 0, y: y))
                grid.line(to: NSPoint(x: w, y: y))
                grid.lineWidth = 0.5
                grid.stroke()
            }
        }

        func computePoints(data: [Double], maxBound: Double?) -> [NSPoint] {
            guard data.count >= 2 else { return [] }
            let maxVal = max(maxBound ?? (data.max() ?? 1.0), 1e-6)
            let stepX = w / CGFloat(data.count - 1)
            let topPad: CGFloat = showMinAvgPeak ? 10.0 : 3.0
            let drawH = max(4.0, h - topPad - 2.0)
            return data.enumerated().map { (i, val) in
                let norm = max(0.0, min(1.0, val / maxVal))
                return NSPoint(x: CGFloat(i) * stepX, y: 2.0 + CGFloat(norm) * drawH)
            }
        }

        func drawCurve(pts: [NSPoint], color: NSColor, fill: Bool, width: CGFloat) {
            guard pts.count >= 2 else { return }
            let linePath = NSBezierPath()
            linePath.move(to: pts[0])
            for i in 1..<pts.count {
                let prev = pts[i - 1]
                let curr = pts[i]
                let midX = (prev.x + curr.x) / 2.0
                linePath.curve(
                    to: curr,
                    controlPoint1: NSPoint(x: midX, y: prev.y),
                    controlPoint2: NSPoint(x: midX, y: curr.y)
                )
            }

            if fill, let fillPath = linePath.copy() as? NSBezierPath {
                fillPath.line(to: NSPoint(x: w, y: 0))
                fillPath.line(to: NSPoint(x: 0, y: 0))
                fillPath.close()
                let grad = NSGradient(
                    starting: color.withAlphaComponent(0.28),
                    ending: color.withAlphaComponent(0.0)
                )
                grad?.draw(in: fillPath, angle: -90)
            }

            linePath.lineWidth = width
            linePath.lineCapStyle = .round
            linePath.lineJoinStyle = .round
            color.withAlphaComponent(0.94).setStroke()
            linePath.stroke()
        }

        if secondaryValues.count >= 2 {
            let secPts = computePoints(data: secondaryValues, maxBound: fixedMax ?? secondaryValues.max())
            drawCurve(pts: secPts, color: secondaryColor, fill: false, width: 1.25)
        }
        let primaryPts = computePoints(data: values, maxBound: fixedMax)
        drawCurve(pts: primaryPts, color: strokeColor, fill: true, width: 1.75)

        // Subtle Avg / Peak caption in top-right (or Hover Crosshair tooltip when hovering)
        if let hi = hoverIndex, hi >= 0 && hi < primaryPts.count && hi < values.count {
            let pt = primaryPts[hi]
            let vLine = NSBezierPath()
            vLine.move(to: NSPoint(x: pt.x, y: 0))
            vLine.line(to: NSPoint(x: pt.x, y: h))
            vLine.lineWidth = 0.8
            strokeColor.withAlphaComponent(0.45).setStroke()
            vLine.stroke()

            let dotRect = NSRect(x: pt.x - 3.0, y: pt.y - 3.0, width: 6.0, height: 6.0)
            strokeColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            let valStr = formatSample(values[hi])
            let attr = NSAttributedString(string: valStr, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .bold),
                .foregroundColor: NSColor.white
            ])
            let sz = attr.size()
            let pillW = sz.width + 8
            let pillX = max(2, min(w - pillW - 2, pt.x - pillW / 2.0))
            let pillRect = NSRect(x: pillX, y: h - 13, width: pillW, height: 12)
            strokeColor.withAlphaComponent(0.88).setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 4, yRadius: 4).fill()
            attr.draw(at: NSPoint(x: pillX + 4, y: h - 12.5))
        } else if showMinAvgPeak && values.count >= 3, let peak = values.max(), peak > 0.01 {
            let avg = values.reduce(0, +) / Double(values.count)
            let cap = "Avg \(formatSample(avg)) · Peak \(formatSample(peak))"
            let attr = NSAttributedString(string: cap, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 8.0, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.85)
            ])
            let sz = attr.size()
            attr.draw(at: NSPoint(x: max(2, w - sz.width - 2), y: h - 11))
        }
    }

    private func formatSample(_ v: Double) -> String {
        if unitLabel == "B/s" {
            return SpeedFormatter.appRate(bytesPerSec: v, unit: Settings.shared.unit)
        }
        if unitLabel == "RPM" || unitLabel == "°C" || unitLabel == "%" {
            return String(format: "%.0f%@", v, unitLabel)
        }
        if !unitLabel.isEmpty {
            return String(format: "%.1f%@", v, unitLabel)
        }
        return v >= 100 ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }
}

// MARK: - Reusable Interactive Buttons

final class HoverIconButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var normalTint: NSColor
    private let hoverTint: NSColor
    private let hoverFill: NSColor
    private var isHovered = false { didSet { needsDisplay = true } }

    init(
        frame: NSRect,
        symbolName: String,
        pointSize: CGFloat,
        normalTint: NSColor = .secondaryLabelColor,
        hoverTint: NSColor = .labelColor,
        hoverFill: NSColor = NSColor.labelColor.withAlphaComponent(0.09)
    ) {
        self.normalTint = normalTint
        self.hoverTint = hoverTint
        self.hoverFill = hoverFill
        super.init(frame: frame)
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        title = ""
        updateAppearance(symbolName: symbolName, pointSize: pointSize, normalTint: normalTint)
    }

    func updateAppearance(symbolName: String, pointSize: CGFloat = 11.5, normalTint: NSColor) {
        self.normalTint = normalTint
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            image = sym.withSymbolConfiguration(cfg) ?? sym
        }
        contentTintColor = isHovered ? hoverTint : normalTint
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            let path = NSBezierPath(ovalIn: bounds)
            hoverFill.setFill()
            path.fill()
        }
        super.draw(dirtyRect)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        contentTintColor = hoverTint
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        contentTintColor = normalTint
    }
}

final class TabPillButton: NSButton {
    var isSelectedTab = false {
        didSet {
            updateLabelStyle()
            needsDisplay = true
        }
    }
    var activeAccent: NSColor = .controlAccentColor {
        didSet {
            updateLabelStyle()
            needsDisplay = true
        }
    }

    private let symbolName: String
    private var rawTitle: String

    init(frame: NSRect, title: String, symbolName: String, tag: Int, accent: NSColor) {
        self.symbolName = symbolName
        self.rawTitle = title
        self.activeAccent = accent
        super.init(frame: frame)
        self.tag = tag
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageLeading
        imageHugsTitle = true
        updateLabelStyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setTabTitle(_ newTitle: String) {
        rawTitle = newTitle
        updateLabelStyle()
    }

    override func draw(_ dirtyRect: NSRect) {
        if isSelectedTab {
            let path = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
            activeAccent.withAlphaComponent(0.20).setFill()
            path.fill()
        }
        super.draw(dirtyRect)
    }

    private func updateLabelStyle() {
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            image = sym.withSymbolConfiguration(cfg) ?? sym
        }
        contentTintColor = isSelectedTab ? activeAccent : .secondaryLabelColor
        attributedTitle = NSAttributedString(
            string: " \(rawTitle)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: isSelectedTab ? .semibold : .medium),
                .foregroundColor: isSelectedTab ? NSColor.labelColor : NSColor.secondaryLabelColor
            ]
        )
    }
}

final class PillActionButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var accent: NSColor
    private var isHovered = false { didSet { needsDisplay = true } }

    init(frame: NSRect, title: String, accent: NSColor = .controlAccentColor) {
        self.accent = accent
        super.init(frame: frame)
        isBordered = false
        bezelStyle = .regularSquare
        setPillTitle(title, accent: accent)
    }

    func setPillTitle(_ text: String, accent newAccent: NSColor? = nil) {
        if let a = newAccent { self.accent = a }
        attributedTitle = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.2, weight: .semibold),
                .foregroundColor: self.accent
            ]
        )
        needsDisplay = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2.0, yRadius: bounds.height / 2.0)
        accent.withAlphaComponent(isHovered ? 0.24 : 0.14).setFill()
        path.fill()
        super.draw(dirtyRect)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }
}
