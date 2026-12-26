import AppKit
import Darwin
import Foundation
import ServiceManagement

// MARK: - Settings & Multi-Language Localization

enum SpeedUnit: String {
    case mbps = "Mbps"
    case mbs = "MB/s"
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

enum MonitorTab: Int {
    case network = 0
    case cpu = 1
    case ram = 2
}

final class Settings {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let showUpload = "showUpload"
        static let showDownload = "showDownload"
        static let hideArrows = "hideArrows"
        static let hideUnit = "hideUnit"
        static let unit = "unit"
        static let language = "language"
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

    var unit: SpeedUnit {
        get {
            guard let raw = defaults.string(forKey: Keys.unit),
                  let parsed = SpeedUnit(rawValue: raw) else {
                return .mbps
            }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.unit) }
    }

    var language: AppLanguage {
        get {
            guard let raw = defaults.string(forKey: Keys.language),
                  let parsed = AppLanguage(rawValue: raw) else {
                return .vi
            }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.language) }
    }
}

enum L10nKey: String {
    case showUpload
    case showDownload
    case hideArrows
    case hideUnit
    case unitMbps
    case unitMBs
    case openMonitor
    case language
    case launchAtLogin
    case quit
    case tabNetwork
    case tabCPU
    case tabRAM
    case liveSpeed
    case sessionTotal
    case systemCPU
    case peak
    case systemRAM
    case monitoring
    case appsCount
    case noNetworkApps
    case measuring
    case forceQuitHint
    case closeAppTooltip
    case resetTooltip
    case closeWindowTooltip
    case totalPrefix
}

struct L10n {
    private static let table: [AppLanguage: [L10nKey: String]] = [
        .vi: [
            .showUpload: "Hiển thị Tốc độ Upload",
            .showDownload: "Hiển thị Tốc độ Download",
            .hideArrows: "Ẩn biểu tượng mũi tên",
            .hideUnit: "Ẩn đơn vị",
            .unitMbps: "Đơn vị: Mbps",
            .unitMBs: "Đơn vị: MB/s",
            .openMonitor: "Theo dõi Mạng / CPU / RAM...",
            .language: "Ngôn ngữ",
            .launchAtLogin: "Khởi động cùng máy",
            .quit: "Thoát",
            .tabNetwork: "Mạng",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "Tốc độ hiện tại",
            .sessionTotal: "Tổng từ lúc mở",
            .systemCPU: "CPU hệ thống",
            .peak: "Cao nhất",
            .systemRAM: "RAM đã dùng",
            .monitoring: "Đang theo dõi",
            .appsCount: "%d ứng dụng",
            .noNetworkApps: "Chưa có lưu lượng mạng kể từ lúc mở",
            .measuring: "Đang khởi tạo dữ liệu theo dõi...",
            .forceQuitHint: "⌥ + ✕ buộc thoát",
            .closeAppTooltip: "Đóng nhanh ứng dụng (giữ ⌥ để buộc thoát)",
            .resetTooltip: "Đặt lại thống kê phiên",
            .closeWindowTooltip: "Đóng cửa sổ theo dõi",
            .totalPrefix: "Tổng"
        ],
        .en: [
            .showUpload: "Show Upload Speed",
            .showDownload: "Show Download Speed",
            .hideArrows: "Hide Arrow Icons",
            .hideUnit: "Hide Unit",
            .unitMbps: "Unit: Mbps",
            .unitMBs: "Unit: MB/s",
            .openMonitor: "Monitor Network / CPU / RAM...",
            .language: "Language",
            .launchAtLogin: "Launch at Login",
            .quit: "Quit",
            .tabNetwork: "Network",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "Live Speed",
            .sessionTotal: "Session Total",
            .systemCPU: "System CPU",
            .peak: "Peak",
            .systemRAM: "Memory Used",
            .monitoring: "Monitoring",
            .appsCount: "%d apps",
            .noNetworkApps: "No network traffic recorded yet",
            .measuring: "Initializing monitor...",
            .forceQuitHint: "⌥ + ✕ force quit",
            .closeAppTooltip: "Quick close app (hold ⌥ to force quit)",
            .resetTooltip: "Reset session counters",
            .closeWindowTooltip: "Close monitor",
            .totalPrefix: "Total"
        ],
        .zhHans: [
            .showUpload: "显示上传速度",
            .showDownload: "显示下载速度",
            .hideArrows: "隐藏箭头图标",
            .hideUnit: "隐藏单位",
            .unitMbps: "单位: Mbps",
            .unitMBs: "单位: MB/s",
            .openMonitor: "监控网络 / CPU / 内存...",
            .language: "语言",
            .launchAtLogin: "开机自启",
            .quit: "退出",
            .tabNetwork: "网络",
            .tabCPU: "CPU",
            .tabRAM: "内存",
            .liveSpeed: "当前速度",
            .sessionTotal: "本次已用",
            .systemCPU: "系统 CPU",
            .peak: "峰值",
            .systemRAM: "已用内存",
            .monitoring: "监控中",
            .appsCount: "%d 个应用",
            .noNetworkApps: "打开后暂未检测到网络流量",
            .measuring: "正在初始化监控...",
            .forceQuitHint: "⌥ + ✕ 强制退出",
            .closeAppTooltip: "快速关闭应用（按住 ⌥ 强制退出）",
            .resetTooltip: "重置统计",
            .closeWindowTooltip: "关闭监控窗口",
            .totalPrefix: "总计"
        ],
        .zhHant: [
            .showUpload: "顯示上傳速度",
            .showDownload: "顯示下載速度",
            .hideArrows: "隱藏箭頭圖示",
            .hideUnit: "隱藏單位",
            .unitMbps: "單位: Mbps",
            .unitMBs: "單位: MB/s",
            .openMonitor: "監控網路 / CPU / 記憶體...",
            .language: "語言",
            .launchAtLogin: "開機自動啟動",
            .quit: "結束",
            .tabNetwork: "網路",
            .tabCPU: "CPU",
            .tabRAM: "記憶體",
            .liveSpeed: "即時速度",
            .sessionTotal: "本次累計",
            .systemCPU: "系統 CPU",
            .peak: "峰值",
            .systemRAM: "已用記憶體",
            .monitoring: "監控中",
            .appsCount: "%d 個應用程式",
            .noNetworkApps: "開啟後尚未偵測到網路流量",
            .measuring: "正在初始化監控...",
            .forceQuitHint: "⌥ + ✕ 強制結束",
            .closeAppTooltip: "快速關閉應用程式（按住 ⌥ 強制結束）",
            .resetTooltip: "重設統計",
            .closeWindowTooltip: "關閉監控視窗",
            .totalPrefix: "總計"
        ],
        .ja: [
            .showUpload: "アップロード速度を表示",
            .showDownload: "ダウンロード速度を表示",
            .hideArrows: "矢印アイコンを隠す",
            .hideUnit: "単位を隠す",
            .unitMbps: "単位: Mbps",
            .unitMBs: "単位: MB/s",
            .openMonitor: "ネットワーク / CPU / RAM 監視...",
            .language: "言語",
            .launchAtLogin: "ログイン時に起動",
            .quit: "終了",
            .tabNetwork: "通信",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "現在速度",
            .sessionTotal: "セッション合計",
            .systemCPU: "システム CPU",
            .peak: "最大",
            .systemRAM: "使用メモリ",
            .monitoring: "監視中",
            .appsCount: "%d アプリ",
            .noNetworkApps: "開始後の通信はまだありません",
            .measuring: "計測を準備中...",
            .forceQuitHint: "⌥ + ✕ 強制終了",
            .closeAppTooltip: "アプリを終了（⌥ を押しながらで強制終了）",
            .resetTooltip: "セッションをリセット",
            .closeWindowTooltip: "ウィンドウを閉じる",
            .totalPrefix: "合計"
        ],
        .ko: [
            .showUpload: "업로드 속도 표시",
            .showDownload: "다운로드 속도 표시",
            .hideArrows: "화살표 아이콘 숨기기",
            .hideUnit: "단위 숨기기",
            .unitMbps: "단위: Mbps",
            .unitMBs: "단위: MB/s",
            .openMonitor: "네트워크 / CPU / RAM 모니터...",
            .language: "언어",
            .launchAtLogin: "로그인 시 자동 실행",
            .quit: "종료",
            .tabNetwork: "네트워크",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "실시간 속도",
            .sessionTotal: "세션 누적",
            .systemCPU: "시스템 CPU",
            .peak: "최고",
            .systemRAM: "메모리 사용량",
            .monitoring: "모니터링 중",
            .appsCount: "%d개 앱",
            .noNetworkApps: "시작 이후 네트워크 트래픽 없음",
            .measuring: "모니터 초기화 중...",
            .forceQuitHint: "⌥ + ✕ 강제 종료",
            .closeAppTooltip: "앱 빠르게 닫기 (⌥ 키로 강제 종료)",
            .resetTooltip: "세션 초기화",
            .closeWindowTooltip: "창 닫기",
            .totalPrefix: "누적"
        ],
        .es: [
            .showUpload: "Mostrar velocidad de subida",
            .showDownload: "Mostrar velocidad de bajada",
            .hideArrows: "Ocultar iconos de flecha",
            .hideUnit: "Ocultar unidad",
            .unitMbps: "Unidad: Mbps",
            .unitMBs: "Unidad: MB/s",
            .openMonitor: "Monitor Red / CPU / RAM...",
            .language: "Idioma",
            .launchAtLogin: "Abrir al iniciar sesión",
            .quit: "Salir",
            .tabNetwork: "Red",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "Velocidad actual",
            .sessionTotal: "Total sesión",
            .systemCPU: "CPU del sistema",
            .peak: "Pico",
            .systemRAM: "Memoria usada",
            .monitoring: "Monitoreando",
            .appsCount: "%d apps",
            .noNetworkApps: "Sin tráfico de red desde la apertura",
            .measuring: "Iniciando monitor...",
            .forceQuitHint: "⌥ + ✕ forzar cierre",
            .closeAppTooltip: "Cerrar app (mantén ⌥ para forzar)",
            .resetTooltip: "Reiniciar sesión",
            .closeWindowTooltip: "Cerrar monitor",
            .totalPrefix: "Total"
        ],
        .fr: [
            .showUpload: "Afficher la vitesse d'envoi",
            .showDownload: "Afficher la vitesse de réception",
            .hideArrows: "Masquer les flèches",
            .hideUnit: "Masquer l'unité",
            .unitMbps: "Unité : Mbps",
            .unitMBs: "Unité : MB/s",
            .openMonitor: "Moniteur Réseau / CPU / RAM...",
            .language: "Langue",
            .launchAtLogin: "Ouvrir à la session",
            .quit: "Quitter",
            .tabNetwork: "Réseau",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "Débit actuel",
            .sessionTotal: "Total session",
            .systemCPU: "CPU système",
            .peak: "Pic",
            .systemRAM: "Mémoire utilisée",
            .monitoring: "Suivi actif",
            .appsCount: "%d apps",
            .noNetworkApps: "Aucun trafic réseau enregistré",
            .measuring: "Initialisation...",
            .forceQuitHint: "⌥ + ✕ forcer à quitter",
            .closeAppTooltip: "Fermer l'app (maintenir ⌥ pour forcer)",
            .resetTooltip: "Réinitialiser la session",
            .closeWindowTooltip: "Fermer le moniteur",
            .totalPrefix: "Total"
        ],
        .de: [
            .showUpload: "Upload-Geschwindigkeit anzeigen",
            .showDownload: "Download-Geschwindigkeit anzeigen",
            .hideArrows: "Pfeilsymbole ausblenden",
            .hideUnit: "Einheit ausblenden",
            .unitMbps: "Einheit: Mbps",
            .unitMBs: "Einheit: MB/s",
            .openMonitor: "Netzwerk / CPU / RAM überwachen...",
            .language: "Sprache",
            .launchAtLogin: "Bei Anmeldung starten",
            .quit: "Beenden",
            .tabNetwork: "Netzwerk",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "Aktuelle Rate",
            .sessionTotal: "Sitzung gesamt",
            .systemCPU: "System-CPU",
            .peak: "Spitze",
            .systemRAM: "Belegter RAM",
            .monitoring: "Überwachung aktiv",
            .appsCount: "%d Apps",
            .noNetworkApps: "Noch kein Netzwerkverkehr erfasst",
            .measuring: "Monitor wird gestartet...",
            .forceQuitHint: "⌥ + ✕ sofort beenden",
            .closeAppTooltip: "App schließen (⌥ gedrückt halten zum Erzwingen)",
            .resetTooltip: "Sitzung zurücksetzen",
            .closeWindowTooltip: "Monitor schließen",
            .totalPrefix: "Gesamt"
        ],
        .ru: [
            .showUpload: "Показывать скорость отдачи",
            .showDownload: "Показывать скорость загрузки",
            .hideArrows: "Скрыть стрелки",
            .hideUnit: "Скрыть единицы",
            .unitMbps: "Единица: Mbps",
            .unitMBs: "Единица: MB/s",
            .openMonitor: "Монитор Сеть / CPU / RAM...",
            .language: "Язык",
            .launchAtLogin: "Запускать при входе",
            .quit: "Выход",
            .tabNetwork: "Сеть",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "Текущая скорость",
            .sessionTotal: "Всего за сессию",
            .systemCPU: "CPU системы",
            .peak: "Пик",
            .systemRAM: "Занято RAM",
            .monitoring: "Мониторинг",
            .appsCount: "%d прил.",
            .noNetworkApps: "Сетевой трафик пока не зафиксирован",
            .measuring: "Запуск мониторинга...",
            .forceQuitHint: "⌥ + ✕ принудительно",
            .closeAppTooltip: "Закрыть приложение (⌥ — принудительно)",
            .resetTooltip: "Сбросить счётчики",
            .closeWindowTooltip: "Закрыть окно",
            .totalPrefix: "Всего"
        ],
        .pt: [
            .showUpload: "Mostrar velocidade de upload",
            .showDownload: "Mostrar velocidade de download",
            .hideArrows: "Ocultar setas",
            .hideUnit: "Ocultar unidade",
            .unitMbps: "Unidade: Mbps",
            .unitMBs: "Unidade: MB/s",
            .openMonitor: "Monitorar Rede / CPU / RAM...",
            .language: "Idioma",
            .launchAtLogin: "Abrir ao iniciar sessão",
            .quit: "Sair",
            .tabNetwork: "Rede",
            .tabCPU: "CPU",
            .tabRAM: "RAM",
            .liveSpeed: "Velocidade atual",
            .sessionTotal: "Total da sessão",
            .systemCPU: "CPU do sistema",
            .peak: "Pico",
            .systemRAM: "Memória usada",
            .monitoring: "Monitorando",
            .appsCount: "%d apps",
            .noNetworkApps: "Nenhum tráfego de rede registrado ainda",
            .measuring: "Iniciando monitor...",
            .forceQuitHint: "⌥ + ✕ forçar encerramento",
            .closeAppTooltip: "Fechar app (segure ⌥ para forçar)",
            .resetTooltip: "Reiniciar contadores",
            .closeWindowTooltip: "Fechar monitor",
            .totalPrefix: "Total"
        ]
    ]

    static func s(_ key: L10nKey, lang: AppLanguage = Settings.shared.language) -> String {
        if let val = table[lang]?[key] {
            return val
        }
        return table[.en]?[key] ?? key.rawValue
    }

    static func appsCount(_ count: Int, lang: AppLanguage = Settings.shared.language) -> String {
        return String(format: s(.appsCount, lang: lang), count)
    }
}

// MARK: - Formatters

struct SpeedFormatter {
    static func menuBarValue(bytesPerSec: Double, unit: SpeedUnit, hideUnit: Bool) -> String {
        let converted: Double
        switch unit {
        case .mbps:
            converted = max(0, bytesPerSec) * 8.0 / 1_000_000.0
        case .mbs:
            converted = max(0, bytesPerSec) / 1_000_000.0
        }

        let numberStr: String
        if converted >= 1000.0 {
            numberStr = String(format: "%.0f", converted)
        } else if converted >= 100.0 {
            numberStr = String(format: "%.1f", converted)
        } else {
            numberStr = String(format: "%.2f", converted)
        }

        if hideUnit {
            return numberStr
        }
        return "\(numberStr) \(unit.rawValue)"
    }

    static func appRate(bytesPerSec: Double, unit: SpeedUnit) -> String {
        let bps = max(0, bytesPerSec)
        switch unit {
        case .mbps:
            let mbps = bps * 8.0 / 1_000_000.0
            if mbps >= 100.0 {
                return String(format: "%.1f Mbps", mbps)
            } else if mbps >= 0.01 {
                return String(format: "%.2f Mbps", mbps)
            } else {
                let kbps = bps * 8.0 / 1_000.0
                return kbps >= 1.0 ? String(format: "%.0f Kbps", kbps) : "0 Kbps"
            }
        case .mbs:
            let mbs = bps / 1_000_000.0
            if mbs >= 100.0 {
                return String(format: "%.1f MB/s", mbs)
            } else if mbs >= 0.01 {
                return String(format: "%.2f MB/s", mbs)
            } else {
                let kbs = bps / 1_000.0
                return kbs >= 1.0 ? String(format: "%.0f KB/s", kbs) : "0 KB/s"
            }
        }
    }

    static func dataSize(bytes: UInt64) -> String {
        let b = Double(bytes)
        if b >= 1_073_741_824.0 {
            return String(format: "%.2f GB", b / 1_073_741_824.0)
        } else if b >= 1_048_576.0 {
            let mb = b / 1_048_576.0
            return mb >= 100 ? String(format: "%.1f MB", mb) : String(format: "%.2f MB", mb)
        } else if b >= 1_024.0 {
            return String(format: "%.1f KB", b / 1_024.0)
        } else {
            return "\(bytes) B"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        let hrs = s / 3600
        let mins = (s % 3600) / 60
        let secs = s % 60
        if hrs > 0 {
            return String(format: "%02d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - System Network Speed Monitor (getifaddrs)

final class SystemNetworkMonitor {
    private struct CounterSnapshot {
        let inBytes: UInt64
        let outBytes: UInt64
    }

    private var previousCounters: [String: CounterSnapshot] = [:]
    private var lastSampleTime: CFAbsoluteTime?

    private static let excludedPrefixes = [
        "lo", "utun", "awdl", "llw", "ap", "gif", "stf",
        "XHC", "iptap", "pktap", "feth", "vmenet"
    ]

    private static func shouldIncludeInterface(name: String, flags: Int32) -> Bool {
        guard (flags & IFF_UP) != 0,
              (flags & IFF_RUNNING) != 0,
              (flags & IFF_LOOPBACK) == 0 else {
            return false
        }
        for prefix in excludedPrefixes {
            if name.hasPrefix(prefix) {
                return false
            }
        }
        return true
    }

    private static func delta32(current: UInt64, previous: UInt64) -> UInt64 {
        if current >= previous {
            return current - previous
        }
        return (UInt64(UInt32.max) - previous) + current + 1
    }

    func readInterfaceCounters() -> [String: (inBytes: UInt64, outBytes: UInt64)] {
        var result: [String: (UInt64, UInt64)] = [:]
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return result
        }
        defer { freeifaddrs(firstAddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            if let sa = interface.ifa_addr, sa.pointee.sa_family == UInt8(AF_LINK) {
                let name = String(cString: interface.ifa_name)
                let flags = Int32(interface.ifa_flags)
                if Self.shouldIncludeInterface(name: name, flags: flags),
                   let dataPtr = interface.ifa_data {
                    let data = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                    result[name] = (UInt64(data.ifi_ibytes), UInt64(data.ifi_obytes))
                }
            }
            ptr = interface.ifa_next
        }
        return result
    }

    func sample() -> (downloadBytesPerSec: Double, uploadBytesPerSec: Double, deltaInBytes: UInt64, deltaOutBytes: UInt64) {
        let now = CFAbsoluteTimeGetCurrent()
        let raw = readInterfaceCounters()

        var currentMap: [String: CounterSnapshot] = [:]
        currentMap.reserveCapacity(raw.count)
        for (name, vals) in raw {
            currentMap[name] = CounterSnapshot(inBytes: vals.inBytes, outBytes: vals.outBytes)
        }

        defer {
            previousCounters = currentMap
            lastSampleTime = now
        }

        guard let prevTime = lastSampleTime else {
            return (0, 0, 0, 0)
        }

        let elapsed = max(0.1, now - prevTime)
        var totalDeltaIn: UInt64 = 0
        var totalDeltaOut: UInt64 = 0

        for (name, current) in currentMap {
            if let prev = previousCounters[name] {
                totalDeltaIn &+= Self.delta32(current: current.inBytes, previous: prev.inBytes)
                totalDeltaOut &+= Self.delta32(current: current.outBytes, previous: prev.outBytes)
            }
        }

        return (Double(totalDeltaIn) / elapsed, Double(totalDeltaOut) / elapsed, totalDeltaIn, totalDeltaOut)
    }
}

// MARK: - System CPU & RAM Sampler (Mach)

final class SystemResourceSampler {
    private var prevUser: UInt64 = 0
    private var prevSystem: UInt64 = 0
    private var prevNice: UInt64 = 0
    private var prevIdle: UInt64 = 0
    private var hasCpuBaseline = false

    func reset() {
        hasCpuBaseline = false
    }

    func sampleCPUUsagePercent() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCpuInfo: mach_msg_type_number_t = 0
        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCpuInfo
        )
        guard kr == KERN_SUCCESS, let info = cpuInfo else {
            return 0
        }
        defer {
            let size = vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var nice: UInt64 = 0
        var idle: UInt64 = 0

        for i in 0..<Int(numCPUs) {
            let base = Int(CPU_STATE_MAX) * i
            user &+= UInt64(max(0, info[base + Int(CPU_STATE_USER)]))
            system &+= UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)]))
            nice &+= UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))
            idle &+= UInt64(max(0, info[base + Int(CPU_STATE_IDLE)]))
        }

        defer {
            prevUser = user
            prevSystem = system
            prevNice = nice
            prevIdle = idle
            hasCpuBaseline = true
        }

        guard hasCpuBaseline else { return 0 }
        let dUser = user >= prevUser ? user - prevUser : 0
        let dSys = system >= prevSystem ? system - prevSystem : 0
        let dNice = nice >= prevNice ? nice - prevNice : 0
        let dIdle = idle >= prevIdle ? idle - prevIdle : 0
        let used = dUser + dSys + dNice
        let total = used + dIdle
        guard total > 0 else { return 0 }
        return min(100.0, (Double(used) / Double(total)) * 100.0)
    }

    func sampleMemory() -> (usedBytes: UInt64, totalBytes: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        if pageSize == 0 { pageSize = 4096 }

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr: kern_return_t = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else {
            return (0, total)
        }

        let usedPages = UInt64(stats.active_count)
            + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        let usedBytes = min(total, usedPages * UInt64(pageSize))
        return (usedBytes, total)
    }
}

// MARK: - App Identity, Icon Cache & Terminator

struct ResolvedAppInfo {
    let key: String
    let displayName: String
    let bundlePath: String?
}

final class AppIdentityResolver {
    private var cache: [Int32: ResolvedAppInfo] = [:]

    func resolve(pid: Int32, rawName: String) -> ResolvedAppInfo {
        if let cached = cache[pid] {
            return cached
        }

        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        var resolved: ResolvedAppInfo?

        if pathLen > 0 {
            let fullPath = String(cString: pathBuffer)
            if let appRange = fullPath.range(of: ".app/") {
                let bundlePath = String(fullPath[..<appRange.upperBound].dropLast())
                let bundleURL = URL(fileURLWithPath: bundlePath)
                let bundleName = FileManager.default.displayName(atPath: bundlePath)
                    .replacingOccurrences(of: ".app", with: "")
                let finalName = bundleName.isEmpty ? bundleURL.deletingPathExtension().lastPathComponent : bundleName
                resolved = ResolvedAppInfo(key: bundlePath, displayName: finalName, bundlePath: bundlePath)
            } else {
                let execName = URL(fileURLWithPath: fullPath).lastPathComponent
                let display = execName.isEmpty ? rawName : execName
                resolved = ResolvedAppInfo(key: "proc:\(display)", displayName: display, bundlePath: nil)
            }
        }

        if resolved == nil {
            if let running = NSRunningApplication(processIdentifier: pid) {
                if let bundleURL = running.bundleURL {
                    let name = running.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
                    resolved = ResolvedAppInfo(key: bundleURL.path, displayName: name, bundlePath: bundleURL.path)
                } else if let name = running.localizedName, !name.isEmpty {
                    resolved = ResolvedAppInfo(key: "proc:\(name)", displayName: name, bundlePath: nil)
                }
            }
        }

        let cleanRaw = URL(fileURLWithPath: rawName).lastPathComponent
        let fallbackName = cleanRaw.isEmpty ? rawName : cleanRaw
        let finalInfo = resolved ?? ResolvedAppInfo(key: "proc:\(fallbackName)", displayName: fallbackName, bundlePath: nil)
        cache[pid] = finalInfo
        return finalInfo
    }

    func prune(keeping activePids: Set<Int32>) {
        for pid in cache.keys where !activePids.contains(pid) {
            cache.removeValue(forKey: pid)
        }
    }
}

final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage] = [:]

    func icon(key: String, bundlePath: String?) -> NSImage {
        if let cached = cache[key] {
            return cached
        }
        let raw: NSImage
        if let bundlePath = bundlePath {
            raw = NSWorkspace.shared.icon(forFile: bundlePath)
        } else if let symbol = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil) {
            raw = symbol
        } else {
            raw = NSWorkspace.shared.icon(forFile: "/bin/ps")
        }
        let resized = (raw.copy() as? NSImage) ?? raw
        resized.size = NSSize(width: 24, height: 24)
        cache[key] = resized
        return resized
    }
}

struct AppTarget {
    let key: String
    let displayName: String
    let bundlePath: String?
    let pids: [Int32]

    var canQuickClose: Bool {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        return pids.contains { $0 > 1 && $0 != selfPid }
    }
}

enum AppTerminator {
    static func terminate(target: AppTarget, force: Bool) {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        var handledByWorkspace = false

        if let bundlePath = target.bundlePath {
            let matchingApps = NSWorkspace.shared.runningApplications.filter { running in
                running.processIdentifier != selfPid && running.bundleURL?.path == bundlePath
            }
            for running in matchingApps {
                let ok = force ? running.forceTerminate() : running.terminate()
                if ok { handledByWorkspace = true }
            }
        }

        if !handledByWorkspace {
            for pid in target.pids where pid > 1 && pid != selfPid {
                if let running = NSRunningApplication(processIdentifier: pid) {
                    let ok = force ? running.forceTerminate() : running.terminate()
                    if ok { continue }
                }
                _ = Darwin.kill(pid, force ? SIGKILL : SIGTERM)
            }
        }
    }
}

// MARK: - Session Monitor Models & Engine (On-Demand when Popup Opens)

struct NettopRow {
    let pid: Int32
    let rawName: String
    let bytesIn: UInt64
    let bytesOut: UInt64
}

struct PsRow {
    let pid: Int32
    let cpuPercent: Double
    let ramBytes: UInt64
    let comm: String
}

struct AppNetworkEntry {
    let target: AppTarget
    let liveDownBps: Double
    let liveUpBps: Double
    let sessionDownBytes: UInt64
    let sessionUpBytes: UInt64

    var liveTotalBps: Double { liveDownBps + liveUpBps }
    var sessionTotalBytes: UInt64 { sessionDownBytes + sessionUpBytes }
}

struct AppCPUEntry {
    let target: AppTarget
    let currentPercent: Double
    let peakPercent: Double
}

struct AppRAMEntry {
    let target: AppTarget
    let currentBytes: UInt64
    let peakBytes: UInt64
}

struct SessionMonitorSnapshot {
    let startTime: Date
    let hasInitialized: Bool
    let systemDownBps: Double
    let systemUpBps: Double
    let sessionTotalDownBytes: UInt64
    let sessionTotalUpBytes: UInt64
    let systemCPUPercent: Double
    let peakSystemCPUPercent: Double
    let systemRAMUsedBytes: UInt64
    let systemRAMTotalBytes: UInt64
    let peakSystemRAMBytes: UInt64
    let networkApps: [AppNetworkEntry]
    let cpuApps: [AppCPUEntry]
    let ramApps: [AppRAMEntry]
}

final class SessionMonitorEngine {
    private struct PidNetSnapshot {
        let bytesIn: UInt64
        let bytesOut: UInt64
        let timestamp: CFAbsoluteTime
    }

    private struct AppNetSession {
        var info: ResolvedAppInfo
        var pids: Set<Int32>
        var sessionDownBytes: UInt64
        var sessionUpBytes: UInt64
        var liveDownBps: Double
        var liveUpBps: Double
    }

    private let queue = DispatchQueue(label: "com.trisanghy.macnetspeed.session", qos: .utility)
    private let lock = NSLock()
    private let resolver = AppIdentityResolver()
    private let resourceSampler = SystemResourceSampler()
    private let sysNetSessionSampler = SystemNetworkMonitor()

    private var isActive = false
    private var isPolling = false
    private var sessionStartTime = Date()
    private var hasNetBaseline = false
    private var hasInitialized = false

    private var prevNetByPid: [Int32: PidNetSnapshot] = [:]
    private var netSessionsByKey: [String: AppNetSession] = [:]
    private var peakCpuByKey: [String: Double] = [:]
    private var peakRamByKey: [String: UInt64] = [:]

    private var sessionSysDownBytes: UInt64 = 0
    private var sessionSysUpBytes: UInt64 = 0
    private var liveSysDownBps: Double = 0
    private var liveSysUpBps: Double = 0
    private var liveSysCpu: Double = 0
    private var peakSysCpu: Double = 0
    private var liveSysRamUsed: UInt64 = 0
    private var liveSysRamTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    private var peakSysRam: UInt64 = 0

    private var latestNetworkApps: [AppNetworkEntry] = []
    private var latestCpuApps: [AppCPUEntry] = []
    private var latestRamApps: [AppRAMEntry] = []

    func startOrResetSession(onUpdate: @escaping () -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            self.isActive = true
            self.sessionStartTime = Date()
            self.hasNetBaseline = false
            self.hasInitialized = false
            self.prevNetByPid.removeAll()
            self.netSessionsByKey.removeAll()
            self.peakCpuByKey.removeAll()
            self.peakRamByKey.removeAll()
            self.sessionSysDownBytes = 0
            self.sessionSysUpBytes = 0
            self.liveSysDownBps = 0
            self.liveSysUpBps = 0
            self.liveSysCpu = 0
            self.peakSysCpu = 0
            self.peakSysRam = 0
            self.latestNetworkApps.removeAll()
            self.latestCpuApps.removeAll()
            self.latestRamApps.removeAll()
            self.lock.unlock()

            self.resourceSampler.reset()
            _ = self.resourceSampler.sampleCPUUsagePercent()
            _ = self.sysNetSessionSampler.sample()
            self.pollNowInternal(onUpdate: onUpdate)
        }
    }

    func stopSession() {
        lock.lock()
        isActive = false
        lock.unlock()
    }

    func pollIfActive(onUpdate: @escaping () -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            let active = self.isActive
            let busy = self.isPolling
            if !active || busy {
                self.lock.unlock()
                return
            }
            self.isPolling = true
            self.lock.unlock()

            self.pollNowInternal(onUpdate: onUpdate)
        }
    }

    func removeClosedApp(key: String) {
        lock.lock()
        latestCpuApps.removeAll { $0.target.key == key }
        latestRamApps.removeAll { $0.target.key == key }
        latestNetworkApps.removeAll { $0.target.key == key }
        lock.unlock()
    }

    func snapshot() -> SessionMonitorSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return SessionMonitorSnapshot(
            startTime: sessionStartTime,
            hasInitialized: hasInitialized,
            systemDownBps: liveSysDownBps,
            systemUpBps: liveSysUpBps,
            sessionTotalDownBytes: sessionSysDownBytes,
            sessionTotalUpBytes: sessionSysUpBytes,
            systemCPUPercent: liveSysCpu,
            peakSystemCPUPercent: peakSysCpu,
            systemRAMUsedBytes: liveSysRamUsed,
            systemRAMTotalBytes: liveSysRamTotal,
            peakSystemRAMBytes: peakSysRam,
            networkApps: latestNetworkApps,
            cpuApps: latestCpuApps,
            ramApps: latestRamApps
        )
    }

    private func pollNowInternal(onUpdate: @escaping () -> Void) {
        defer {
            lock.lock()
            isPolling = false
            lock.unlock()
        }

        let now = CFAbsoluteTimeGetCurrent()

        // 1. System-level CPU, RAM, and Network totals since popup opened
        let sysNet = sysNetSessionSampler.sample()
        let sysCpu = resourceSampler.sampleCPUUsagePercent()
        let sysRam = resourceSampler.sampleMemory()

        // 2. Per-app Network via nettop
        let netOutput = Self.runCommand("/usr/bin/nettop", arguments: ["-P", "-L", "1", "-J", "bytes_in,bytes_out", "-x", "-n"])
        var nextNetByPid: [Int32: PidNetSnapshot] = [:]
        var activePids = Set<Int32>()

        // Zero out live speeds before recomputing for this tick
        for key in netSessionsByKey.keys {
            netSessionsByKey[key]?.liveDownBps = 0
            netSessionsByKey[key]?.liveUpBps = 0
        }

        if let netOutput = netOutput {
            let rows = Self.parseNettopOutput(netOutput)
            nextNetByPid.reserveCapacity(rows.count)
            for row in rows {
                activePids.insert(row.pid)
                nextNetByPid[row.pid] = PidNetSnapshot(bytesIn: row.bytesIn, bytesOut: row.bytesOut, timestamp: now)

                if hasNetBaseline {
                    let deltaIn: UInt64
                    let deltaOut: UInt64
                    let dt: Double
                    if let prev = prevNetByPid[row.pid] {
                        deltaIn = row.bytesIn >= prev.bytesIn ? (row.bytesIn - prev.bytesIn) : 0
                        deltaOut = row.bytesOut >= prev.bytesOut ? (row.bytesOut - prev.bytesOut) : 0
                        dt = max(0.2, now - prev.timestamp)
                    } else {
                        // Newly spawned process after session start: count its traffic
                        deltaIn = row.bytesIn
                        deltaOut = row.bytesOut
                        dt = 1.5
                    }

                    if deltaIn > 0 || deltaOut > 0 {
                        let info = resolver.resolve(pid: row.pid, rawName: row.rawName)
                        let downBps = Double(deltaIn) / dt
                        let upBps = Double(deltaOut) / dt
                        if var session = netSessionsByKey[info.key] {
                            session.pids.insert(row.pid)
                            session.sessionDownBytes &+= deltaIn
                            session.sessionUpBytes &+= deltaOut
                            session.liveDownBps += downBps
                            session.liveUpBps += upBps
                            netSessionsByKey[info.key] = session
                        } else {
                            netSessionsByKey[info.key] = AppNetSession(
                                info: info,
                                pids: [row.pid],
                                sessionDownBytes: deltaIn,
                                sessionUpBytes: deltaOut,
                                liveDownBps: downBps,
                                liveUpBps: upBps
                            )
                        }
                    }
                }
            }
            prevNetByPid = nextNetByPid
            hasNetBaseline = true
        }

        // 3. Per-app CPU & RAM via ps (single lightweight call)
        var cpuByKey: [String: (info: ResolvedAppInfo, pids: Set<Int32>, cpu: Double)] = [:]
        var ramByKey: [String: (info: ResolvedAppInfo, pids: Set<Int32>, ram: UInt64)] = [:]

        if let psOutput = Self.runCommand("/bin/ps", arguments: ["-axo", "pid=,pcpu=,rss=,comm="]) {
            let psRows = Self.parsePsOutput(psOutput)
            for row in psRows {
                activePids.insert(row.pid)
                let info = resolver.resolve(pid: row.pid, rawName: row.comm)

                if row.cpuPercent > 0.05 {
                    if var existing = cpuByKey[info.key] {
                        existing.pids.insert(row.pid)
                        existing.cpu += row.cpuPercent
                        cpuByKey[info.key] = existing
                    } else {
                        cpuByKey[info.key] = (info: info, pids: [row.pid], cpu: row.cpuPercent)
                    }
                }

                if row.ramBytes > 0 {
                    if var existing = ramByKey[info.key] {
                        existing.pids.insert(row.pid)
                        existing.ram &+= row.ramBytes
                        ramByKey[info.key] = existing
                    } else {
                        ramByKey[info.key] = (info: info, pids: [row.pid], ram: row.ramBytes)
                    }
                }
            }
        }

        resolver.prune(keeping: activePids)

        // Update peaks & sort lists descending
        for (key, entry) in cpuByKey {
            peakCpuByKey[key] = max(peakCpuByKey[key] ?? 0, entry.cpu)
        }
        for (key, entry) in ramByKey {
            peakRamByKey[key] = max(peakRamByKey[key] ?? 0, entry.ram)
        }

        let sortedNetwork = netSessionsByKey.values
            .filter { $0.sessionDownBytes + $0.sessionUpBytes > 0 }
            .map { s in
                AppNetworkEntry(
                    target: AppTarget(
                        key: s.info.key,
                        displayName: s.info.displayName,
                        bundlePath: s.info.bundlePath,
                        pids: Array(s.pids)
                    ),
                    liveDownBps: s.liveDownBps,
                    liveUpBps: s.liveUpBps,
                    sessionDownBytes: s.sessionDownBytes,
                    sessionUpBytes: s.sessionUpBytes
                )
            }
            .sorted { lhs, rhs in
                if lhs.sessionTotalBytes != rhs.sessionTotalBytes {
                    return lhs.sessionTotalBytes > rhs.sessionTotalBytes
                }
                return lhs.liveTotalBps > rhs.liveTotalBps
            }

        let sortedCPU = cpuByKey.values
            .map { entry in
                AppCPUEntry(
                    target: AppTarget(
                        key: entry.info.key,
                        displayName: entry.info.displayName,
                        bundlePath: entry.info.bundlePath,
                        pids: Array(entry.pids)
                    ),
                    currentPercent: entry.cpu,
                    peakPercent: peakCpuByKey[entry.info.key] ?? entry.cpu
                )
            }
            .sorted { lhs, rhs in
                if lhs.currentPercent != rhs.currentPercent {
                    return lhs.currentPercent > rhs.currentPercent
                }
                return lhs.peakPercent > rhs.peakPercent
            }

        let sortedRAM = ramByKey.values
            .map { entry in
                AppRAMEntry(
                    target: AppTarget(
                        key: entry.info.key,
                        displayName: entry.info.displayName,
                        bundlePath: entry.info.bundlePath,
                        pids: Array(entry.pids)
                    ),
                    currentBytes: entry.ram,
                    peakBytes: peakRamByKey[entry.info.key] ?? entry.ram
                )
            }
            .sorted { lhs, rhs in
                if lhs.currentBytes != rhs.currentBytes {
                    return lhs.currentBytes > rhs.currentBytes
                }
                return lhs.peakBytes > rhs.peakBytes
            }

        lock.lock()
        guard isActive else {
            lock.unlock()
            return
        }
        sessionSysDownBytes &+= sysNet.deltaInBytes
        sessionSysUpBytes &+= sysNet.deltaOutBytes
        liveSysDownBps = sysNet.downloadBytesPerSec
        liveSysUpBps = sysNet.uploadBytesPerSec
        liveSysCpu = sysCpu
        peakSysCpu = max(peakSysCpu, sysCpu)
        liveSysRamUsed = sysRam.usedBytes
        liveSysRamTotal = sysRam.totalBytes
        peakSysRam = max(peakSysRam, sysRam.usedBytes)
        latestNetworkApps = Array(sortedNetwork.prefix(40))
        latestCpuApps = Array(sortedCPU.prefix(40))
        latestRamApps = Array(sortedRAM.prefix(40))
        hasInitialized = true
        lock.unlock()

        DispatchQueue.main.async(execute: onUpdate)
    }

    static func runCommand(_ path: String, arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func parseNettopOutput(_ output: String) -> [NettopRow] {
        let lines = output.components(separatedBy: .newlines)
        var inFromEnd: Int?
        var outFromEnd: Int?
        var procColIndex = 1
        var rows: [NettopRow] = []

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .newlines)
            if line.isEmpty { continue }

            var fields = line.split(separator: ",", omittingEmptySubsequences: false).map { String($0) }
            if fields.last == "" {
                fields.removeLast()
            }

            if inFromEnd == nil {
                let lowered = fields.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                if let inIdx = lowered.firstIndex(of: "bytes_in"),
                   let outIdx = lowered.firstIndex(of: "bytes_out") {
                    inFromEnd = fields.count - 1 - inIdx
                    outFromEnd = fields.count - 1 - outIdx
                    procColIndex = (lowered.first == "time") ? 1 : 0
                }
                continue
            }

            guard let inOffset = inFromEnd, let outOffset = outFromEnd else { continue }
            let minCols = max(inOffset, outOffset) + 1 + procColIndex
            if fields.count <= minCols { continue }

            let inIdx = fields.count - 1 - inOffset
            let outIdx = fields.count - 1 - outOffset
            guard inIdx > procColIndex, outIdx > procColIndex else { continue }

            guard let bytesIn = UInt64(fields[inIdx].trimmingCharacters(in: .whitespaces)),
                  let bytesOut = UInt64(fields[outIdx].trimmingCharacters(in: .whitespaces)) else {
                continue
            }

            let procEndIdx = min(inIdx, outIdx)
            let procField = fields[procColIndex..<procEndIdx].joined(separator: ",").trimmingCharacters(in: .whitespaces)
            guard !procField.isEmpty, let lastDot = procField.lastIndex(of: ".") else { continue }

            let pidStr = String(procField[procField.index(after: lastDot)...])
            let nameStr = String(procField[..<lastDot]).trimmingCharacters(in: .whitespaces)
            guard let pid = Int32(pidStr), pid > 0, !nameStr.isEmpty else { continue }

            rows.append(NettopRow(pid: pid, rawName: nameStr, bytesIn: bytesIn, bytesOut: bytesOut))
        }
        return rows
    }

    static func parsePsOutput(_ output: String) -> [PsRow] {
        var rows: [PsRow] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count >= 4 else { continue }

            guard let pid = Int32(parts[0]), pid > 0 else { continue }
            let cpuStr = String(parts[1]).replacingOccurrences(of: ",", with: ".")
            let cpu = Double(cpuStr) ?? 0.0
            let rssKB = UInt64(parts[2]) ?? 0
            let comm = String(parts[3]).trimmingCharacters(in: .whitespaces)
            rows.append(PsRow(pid: pid, cpuPercent: cpu, ramBytes: rssKB &* 1024, comm: comm))
        }
        return rows
    }
}

// MARK: - Menu Bar Renderer

struct StatusBarRenderer {
    static func makeImage(
        uploadBps: Double,
        downloadBps: Double,
        showUpload: Bool,
        showDownload: Bool,
        hideArrows: Bool,
        hideUnit: Bool,
        unit: SpeedUnit
    ) -> NSImage {
        let barHeight: CGFloat = 22.0

        if !showUpload && !showDownload {
            if let symbol = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: "MacNetspeed") {
                symbol.isTemplate = true
                return symbol
            }
        }

        let upVal = SpeedFormatter.menuBarValue(bytesPerSec: uploadBps, unit: unit, hideUnit: hideUnit)
        let downVal = SpeedFormatter.menuBarValue(bytesPerSec: downloadBps, unit: unit, hideUnit: hideUnit)

        let isTwoLine = showUpload && showDownload
        let fontSize: CGFloat = isTwoLine ? 9.5 : 12.0
        let textFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        let arrowFont = NSFont.systemFont(ofSize: fontSize, weight: .bold)

        func makeLine(arrow: String, value: String) -> NSAttributedString {
            let result = NSMutableAttributedString()
            if !hideArrows {
                result.append(NSAttributedString(
                    string: "\(arrow) ",
                    attributes: [.font: arrowFont, .foregroundColor: NSColor.black]
                ))
            }
            result.append(NSAttributedString(
                string: value,
                attributes: [.font: textFont, .foregroundColor: NSColor.black]
            ))
            return result
        }

        let lines: [NSAttributedString]
        if isTwoLine {
            lines = [
                makeLine(arrow: "↑", value: upVal),
                makeLine(arrow: "↓", value: downVal)
            ]
        } else if showUpload {
            lines = [makeLine(arrow: "↑", value: upVal)]
        } else {
            lines = [makeLine(arrow: "↓", value: downVal)]
        }

        let sampleMinStr = makeLine(
            arrow: "↑",
            value: hideUnit ? "00.00" : "00.00 \(unit.rawValue)"
        )
        let maxLineWidth = lines.map { $0.size().width }.max() ?? 20.0
        let width = ceil(max(maxLineWidth, sampleMinStr.size().width)) + 4.0

        let image = NSImage(size: NSSize(width: width, height: barHeight), flipped: false) { _ in
            if lines.count == 2 {
                let topStr = lines[0]
                let bottomStr = lines[1]
                let topSize = topStr.size()
                let topY = barHeight - topSize.height - 0.5
                let bottomY: CGFloat = 0.5
                topStr.draw(at: NSPoint(x: 2.0, y: topY))
                bottomStr.draw(at: NSPoint(x: 2.0, y: bottomY))
            } else if let single = lines.first {
                let sz = single.size()
                let y = (barHeight - sz.height) / 2.0
                single.draw(at: NSPoint(x: 2.0, y: y))
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Borderless Floating Monitor Popup UI

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class HoverIconButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private let normalTint: NSColor
    private let hoverTint: NSColor
    private let hoverFill: NSColor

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
        wantsLayer = true
        layer?.cornerRadius = min(frame.width, frame.height) / 2.0
        layer?.backgroundColor = NSColor.clear.cgColor
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        title = ""
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            image = sym.withSymbolConfiguration(cfg) ?? sym
        }
        contentTintColor = normalTint
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        contentTintColor = hoverTint
        layer?.backgroundColor = hoverFill.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        contentTintColor = normalTint
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

final class TabPillButton: NSButton {
    var isSelectedTab = false {
        didSet { updateAppearance() }
    }

    private let symbolName: String

    init(frame: NSRect, title: String, symbolName: String, tag: Int) {
        self.symbolName = symbolName
        super.init(frame: frame)
        self.tag = tag
        wantsLayer = true
        layer?.cornerRadius = 8
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageLeading
        imageHugsTitle = true
        font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        self.title = " \(title)"
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTabTitle(_ newTitle: String) {
        title = " \(newTitle)"
        updateAppearance()
    }

    func updateAppearance() {
        let tint: NSColor = isSelectedTab ? .controlAccentColor : .secondaryLabelColor
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
            image = sym.withSymbolConfiguration(cfg) ?? sym
        }
        contentTintColor = tint
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: isSelectedTab ? .semibold : .medium),
                .foregroundColor: isSelectedTab ? NSColor.labelColor : NSColor.secondaryLabelColor
            ]
        )
        layer?.backgroundColor = isSelectedTab
            ? NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
            : NSColor.clear.cgColor
    }
}

final class MonitorAppRowView: NSView {
    private var trackingArea: NSTrackingArea?
    private let targetApp: AppTarget
    private let onQuickClose: (AppTarget, Bool) -> Void

    init(
        width: CGFloat,
        target: AppTarget,
        subtitle: String,
        primaryTop: String,
        primaryBottom: String?,
        progressFraction: Double,
        accentColor: NSColor,
        onQuickClose: @escaping (AppTarget, Bool) -> Void
    ) {
        self.targetApp = target
        self.onQuickClose = onQuickClose
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 48))

        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = NSColor.clear.cgColor

        let iconView = NSImageView(frame: NSRect(x: 10, y: 12, width: 24, height: 24))
        iconView.image = AppIconCache.shared.icon(key: target.key, bundlePath: target.bundlePath)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        let closeSize: CGFloat = 22
        let closeX = width - closeSize - 8
        if target.canQuickClose {
            let closeBtn = HoverIconButton(
                frame: NSRect(x: closeX, y: 13, width: closeSize, height: closeSize),
                symbolName: "xmark.circle.fill",
                pointSize: 13.5,
                normalTint: .tertiaryLabelColor,
                hoverTint: .systemRed,
                hoverFill: NSColor.systemRed.withAlphaComponent(0.12)
            )
            closeBtn.toolTip = L10n.s(.closeAppTooltip)
            closeBtn.target = self
            closeBtn.action = #selector(handleClose)
            addSubview(closeBtn)
        }

        let metricWidth: CGFloat = 104
        let metricX = closeX - metricWidth - 6

        if let bottomText = primaryBottom {
            let topLabel = NSTextField(labelWithString: primaryTop)
            topLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            topLabel.textColor = .labelColor
            topLabel.alignment = .right
            topLabel.frame = NSRect(x: metricX, y: 24, width: metricWidth, height: 15)
            addSubview(topLabel)

            let bottomLabel = NSTextField(labelWithString: bottomText)
            bottomLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            bottomLabel.textColor = .secondaryLabelColor
            bottomLabel.alignment = .right
            bottomLabel.frame = NSRect(x: metricX, y: 9, width: metricWidth, height: 14)
            addSubview(bottomLabel)
        } else {
            let singleLabel = NSTextField(labelWithString: primaryTop)
            singleLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
            singleLabel.textColor = .labelColor
            singleLabel.alignment = .right
            singleLabel.frame = NSRect(x: metricX, y: 16, width: metricWidth, height: 17)
            addSubview(singleLabel)
        }

        let textX: CGFloat = 42
        let textWidth = max(90, metricX - textX - 8)

        let nameLabel = NSTextField(labelWithString: target.displayName)
        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: textX, y: 25, width: textWidth, height: 16)
        addSubview(nameLabel)

        let subLabel = NSTextField(labelWithString: subtitle)
        subLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        subLabel.textColor = .secondaryLabelColor
        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.frame = NSRect(x: textX, y: 10, width: textWidth, height: 14)
        addSubview(subLabel)

        // Subtle thin relative bar along bottom
        let trackFrame = NSRect(x: textX, y: 3, width: textWidth + metricWidth + 6, height: 2.5)
        let trackView = NSView(frame: trackFrame)
        trackView.wantsLayer = true
        trackView.layer?.cornerRadius = 1.25
        trackView.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor
        addSubview(trackView)

        let clamped = max(0.02, min(1.0, progressFraction))
        let fillView = NSView(frame: NSRect(x: 0, y: 0, width: trackFrame.width * CGFloat(clamped), height: trackFrame.height))
        fillView.wantsLayer = true
        fillView.layer?.cornerRadius = 1.25
        fillView.layer?.backgroundColor = accentColor.withAlphaComponent(0.75).cgColor
        trackView.addSubview(fillView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @objc private func handleClose() {
        let force = NSEvent.modifierFlags.contains(.option)
        onQuickClose(targetApp, force)
    }
}

final class FloatingMonitorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class MonitorPopupController: NSObject {
    private let panelWidth: CGFloat = 432
    private let panelHeight: CGFloat = 480

    private let panel: FloatingMonitorPanel
    private let surfaceView: NSVisualEffectView
    private let titleLabel = NSTextField(labelWithString: "MacNetspeed")
    private let liveDot = NSView()
    private let timerPill = NSTextField(labelWithString: "00:00")
    private var resetButton: HoverIconButton!
    private var closeButton: HoverIconButton!

    private let tabContainer = NSView()
    private var tabButtons: [TabPillButton] = []

    private let leftCardTitle = NSTextField(labelWithString: "")
    private let leftCardValue = NSTextField(labelWithString: "")
    private let leftCardSub = NSTextField(labelWithString: "")

    private let rightCardTitle = NSTextField(labelWithString: "")
    private let rightCardValue = NSTextField(labelWithString: "")
    private let rightCardSub = NSTextField(labelWithString: "")

    private let scrollView = NSScrollView()
    private let listDocument = FlippedView()
    private let emptyLabel = NSTextField(labelWithString: "")

    private let statusLeftLabel = NSTextField(labelWithString: "")
    private let statusRightLabel = NSTextField(labelWithString: "")

    private let sessionEngine: SessionMonitorEngine
    private var activeTab: MonitorTab = .network
    private var pollTimer: Timer?
    private var clockTimer: Timer?
    private var hasPositionedOnce = false

    var isVisible: Bool { panel.isVisible }

    init(sessionEngine: SessionMonitorEngine) {
        self.sessionEngine = sessionEngine

        let rect = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        panel = FloatingMonitorPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false

        surfaceView = NSVisualEffectView(frame: rect)
        surfaceView.material = .popover
        surfaceView.blendingMode = .behindWindow
        surfaceView.state = .active
        surfaceView.wantsLayer = true
        surfaceView.layer?.cornerRadius = 16
        surfaceView.layer?.masksToBounds = true
        surfaceView.layer?.borderWidth = 0.75
        surfaceView.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor

        super.init()
        panel.contentView = surfaceView
        buildLayout()
        applyLocalization()
    }

    private func buildLayout() {
        let pad: CGFloat = 14

        // 1. Unified borderless header bar (top)
        let headerY = panelHeight - 42

        let badgeView = NSImageView(frame: NSRect(x: pad, y: headerY + 4, width: 20, height: 20))
        if let sym = NSImage(systemSymbolName: "arrow.up.arrow.down.circle.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            badgeView.image = sym.withSymbolConfiguration(cfg) ?? sym
            badgeView.contentTintColor = .controlAccentColor
        }
        surfaceView.addSubview(badgeView)

        titleLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.frame = NSRect(x: pad + 26, y: headerY + 5, width: 120, height: 18)
        surfaceView.addSubview(titleLabel)

        liveDot.frame = NSRect(x: pad + 148, y: headerY + 11, width: 6, height: 6)
        liveDot.wantsLayer = true
        liveDot.layer?.cornerRadius = 3
        liveDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
        surfaceView.addSubview(liveDot)

        timerPill.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        timerPill.textColor = .secondaryLabelColor
        timerPill.frame = NSRect(x: pad + 159, y: headerY + 6, width: 70, height: 15)
        surfaceView.addSubview(timerPill)

        closeButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 24, y: headerY + 2, width: 24, height: 24),
            symbolName: "xmark",
            pointSize: 11.5,
            normalTint: .secondaryLabelColor,
            hoverTint: .systemRed,
            hoverFill: NSColor.systemRed.withAlphaComponent(0.14)
        )
        closeButton.target = self
        closeButton.action = #selector(closePopup)
        surfaceView.addSubview(closeButton)

        resetButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 54, y: headerY + 2, width: 24, height: 24),
            symbolName: "arrow.counterclockwise",
            pointSize: 11.5,
            normalTint: .secondaryLabelColor,
            hoverTint: .labelColor,
            hoverFill: NSColor.labelColor.withAlphaComponent(0.1)
        )
        resetButton.target = self
        resetButton.action = #selector(resetSession)
        surfaceView.addSubview(resetButton)

        // 2. Segmented Tab Bar (Network / CPU / RAM)
        let tabY = headerY - 38
        let tabW = panelWidth - pad * 2
        tabContainer.frame = NSRect(x: pad, y: tabY, width: tabW, height: 32)
        tabContainer.wantsLayer = true
        tabContainer.layer?.cornerRadius = 10
        tabContainer.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        surfaceView.addSubview(tabContainer)

        let tabSpecs: [(MonitorTab, String, L10nKey)] = [
            (.network, "arrow.up.arrow.down", .tabNetwork),
            (.cpu, "cpu", .tabCPU),
            (.ram, "memorychip", .tabRAM)
        ]
        let innerPad: CGFloat = 3
        let eachW = (tabW - innerPad * 2) / 3.0
        for (idx, spec) in tabSpecs.enumerated() {
            let btn = TabPillButton(
                frame: NSRect(x: innerPad + CGFloat(idx) * eachW, y: innerPad, width: eachW, height: 26),
                title: L10n.s(spec.2),
                symbolName: spec.1,
                tag: spec.0.rawValue
            )
            btn.isSelectedTab = (spec.0 == activeTab)
            btn.target = self
            btn.action = #selector(selectTab(_:))
            tabContainer.addSubview(btn)
            tabButtons.append(btn)
        }

        // 3. Summary Cards Strip (2 balanced translucent cards on same surface)
        let cardY = tabY - 68
        let cardGap: CGFloat = 10
        let cardW = (tabW - cardGap) / 2.0
        let cardH: CGFloat = 58

        func makeCard(x: CGFloat, titleLbl: NSTextField, valLbl: NSTextField, subLbl: NSTextField) {
            let card = NSView(frame: NSRect(x: x, y: cardY, width: cardW, height: cardH))
            card.wantsLayer = true
            card.layer?.cornerRadius = 11
            card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
            surfaceView.addSubview(card)

            titleLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            titleLbl.textColor = .secondaryLabelColor
            titleLbl.frame = NSRect(x: 10, y: 39, width: cardW - 20, height: 13)
            card.addSubview(titleLbl)

            valLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
            valLbl.textColor = .labelColor
            valLbl.lineBreakMode = .byTruncatingTail
            valLbl.frame = NSRect(x: 10, y: 20, width: cardW - 20, height: 18)
            card.addSubview(valLbl)

            subLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            subLbl.textColor = .secondaryLabelColor
            subLbl.lineBreakMode = .byTruncatingTail
            subLbl.frame = NSRect(x: 10, y: 5, width: cardW - 20, height: 14)
            card.addSubview(subLbl)
        }

        makeCard(x: pad, titleLbl: leftCardTitle, valLbl: leftCardValue, subLbl: leftCardSub)
        makeCard(x: pad + cardW + cardGap, titleLbl: rightCardTitle, valLbl: rightCardValue, subLbl: rightCardSub)

        // Subtle divider above list
        let topDiv = NSView(frame: NSRect(x: pad, y: cardY - 9, width: tabW, height: 0.5))
        topDiv.wantsLayer = true
        topDiv.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.3).cgColor
        surfaceView.addSubview(topDiv)

        // 4. Scrollable App List
        let footerH: CGFloat = 32
        let listBottom = footerH + 4
        let listTop = cardY - 12
        let listHeight = max(120, listTop - listBottom)

        scrollView.frame = NSRect(x: pad - 4, y: listBottom, width: tabW + 8, height: listHeight)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        listDocument.frame = NSRect(x: 0, y: 0, width: tabW + 8, height: listHeight)
        scrollView.documentView = listDocument
        surfaceView.addSubview(scrollView)

        emptyLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.frame = NSRect(x: pad, y: listBottom + listHeight / 2.0 - 10, width: tabW, height: 20)
        surfaceView.addSubview(emptyLabel)

        // 5. Uniform-color Bottom Status Bar (same surface, hairline divider only)
        let botDiv = NSView(frame: NSRect(x: pad, y: footerH, width: tabW, height: 0.5))
        botDiv.wantsLayer = true
        botDiv.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.3).cgColor
        surfaceView.addSubview(botDiv)

        statusLeftLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        statusLeftLabel.textColor = .secondaryLabelColor
        statusLeftLabel.frame = NSRect(x: pad, y: 9, width: 240, height: 15)
        surfaceView.addSubview(statusLeftLabel)

        statusRightLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        statusRightLabel.textColor = .tertiaryLabelColor
        statusRightLabel.alignment = .right
        statusRightLabel.frame = NSRect(x: panelWidth - pad - 150, y: 9, width: 150, height: 15)
        surfaceView.addSubview(statusRightLabel)
    }

    func open(anchorWindowFrame: NSRect?) {
        if panel.isVisible {
            panel.orderFrontRegardless()
            return
        }

        if !hasPositionedOnce {
            positionPanel(anchorWindowFrame: anchorWindowFrame)
            hasPositionedOnce = true
        }

        panel.orderFrontRegardless()
        applyLocalization()

        // Start a fresh session from the moment the user clicks to open!
        sessionEngine.startOrResetSession { [weak self] in
            self?.renderSnapshot()
        }
        renderSnapshot()

        stopTimers()
        let pTimer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.sessionEngine.pollIfActive { [weak self] in
                self?.renderSnapshot()
            }
        }
        RunLoop.main.add(pTimer, forMode: .common)
        pollTimer = pTimer

        let cTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateElapsedClock()
        }
        RunLoop.main.add(cTimer, forMode: .common)
        clockTimer = cTimer
    }

    @objc func closePopup() {
        stopTimers()
        sessionEngine.stopSession()
        panel.orderOut(nil)
    }

    @objc private func resetSession() {
        sessionEngine.startOrResetSession { [weak self] in
            self?.renderSnapshot()
        }
        renderSnapshot()
    }

    @objc private func selectTab(_ sender: TabPillButton) {
        guard let tab = MonitorTab(rawValue: sender.tag) else { return }
        activeTab = tab
        for btn in tabButtons {
            btn.isSelectedTab = (btn.tag == tab.rawValue)
        }
        renderSnapshot()
    }

    private func stopTimers() {
        pollTimer?.invalidate()
        pollTimer = nil
        clockTimer?.invalidate()
        clockTimer = nil
    }

    private func positionPanel(anchorWindowFrame: NSRect?) {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = screenFrame.maxX - panelWidth - 16
        var y = screenFrame.maxY - panelHeight - 10

        if let anchor = anchorWindowFrame {
            x = anchor.midX - panelWidth / 2.0
            y = anchor.minY - panelHeight - 8
        }

        x = max(screenFrame.minX + 10, min(x, screenFrame.maxX - panelWidth - 10))
        y = max(screenFrame.minY + 10, min(y, screenFrame.maxY - panelHeight - 10))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func applyLocalization() {
        resetButton.toolTip = L10n.s(.resetTooltip)
        closeButton.toolTip = L10n.s(.closeWindowTooltip)
        statusRightLabel.stringValue = L10n.s(.forceQuitHint)

        let keys: [L10nKey] = [.tabNetwork, .tabCPU, .tabRAM]
        for (idx, btn) in tabButtons.enumerated() where idx < keys.count {
            btn.setTabTitle(L10n.s(keys[idx]))
        }
        if isVisible {
            renderSnapshot()
        }
    }

    private func updateElapsedClock() {
        guard isVisible else { return }
        let snap = sessionEngine.snapshot()
        timerPill.stringValue = SpeedFormatter.duration(Date().timeIntervalSince(snap.startTime))
    }

    func renderSnapshot() {
        guard isVisible else { return }
        let snap = sessionEngine.snapshot()
        let unit = Settings.shared.unit
        let elapsed = SpeedFormatter.duration(Date().timeIntervalSince(snap.startTime))
        timerPill.stringValue = elapsed

        let rowWidth = scrollView.bounds.width - 6
        var rowViews: [NSView] = []

        switch activeTab {
        case .network:
            leftCardTitle.stringValue = L10n.s(.liveSpeed)
            leftCardValue.stringValue = "↓ \(SpeedFormatter.appRate(bytesPerSec: snap.systemDownBps, unit: unit))"
            leftCardSub.stringValue = "↑ \(SpeedFormatter.appRate(bytesPerSec: snap.systemUpBps, unit: unit))"

            let totalBytes = snap.sessionTotalDownBytes &+ snap.sessionTotalUpBytes
            rightCardTitle.stringValue = L10n.s(.sessionTotal)
            rightCardValue.stringValue = SpeedFormatter.dataSize(bytes: totalBytes)
            rightCardSub.stringValue = "↓ \(SpeedFormatter.dataSize(bytes: snap.sessionTotalDownBytes))  ↑ \(SpeedFormatter.dataSize(bytes: snap.sessionTotalUpBytes))"

            let maxBytes = max(1, snap.networkApps.first?.sessionTotalBytes ?? 1)
            for app in snap.networkApps {
                let sub = "\(L10n.s(.totalPrefix)): \(SpeedFormatter.dataSize(bytes: app.sessionTotalBytes))  (↓ \(SpeedFormatter.dataSize(bytes: app.sessionDownBytes)) · ↑ \(SpeedFormatter.dataSize(bytes: app.sessionUpBytes)))"
                let row = MonitorAppRowView(
                    width: rowWidth,
                    target: app.target,
                    subtitle: sub,
                    primaryTop: "↓ \(SpeedFormatter.appRate(bytesPerSec: app.liveDownBps, unit: unit))",
                    primaryBottom: "↑ \(SpeedFormatter.appRate(bytesPerSec: app.liveUpBps, unit: unit))",
                    progressFraction: Double(app.sessionTotalBytes) / Double(maxBytes),
                    accentColor: .controlAccentColor
                ) { [weak self] target, force in
                    self?.handleQuickClose(target, force: force)
                }
                rowViews.append(row)
            }
            emptyLabel.stringValue = snap.hasInitialized ? L10n.s(.noNetworkApps) : L10n.s(.measuring)
            statusLeftLabel.stringValue = "\(L10n.s(.monitoring)) · \(L10n.appsCount(snap.networkApps.count))"

        case .cpu:
            leftCardTitle.stringValue = L10n.s(.systemCPU)
            leftCardValue.stringValue = String(format: "%.1f%%", snap.systemCPUPercent)
            leftCardSub.stringValue = "\(ProcessInfo.processInfo.activeProcessorCount) cores"

            rightCardTitle.stringValue = L10n.s(.peak)
            rightCardValue.stringValue = String(format: "%.1f%%", snap.peakSystemCPUPercent)
            rightCardSub.stringValue = "\(L10n.s(.monitoring)) · \(elapsed)"

            let maxCpu = max(1.0, snap.cpuApps.first?.currentPercent ?? 1.0)
            for app in snap.cpuApps {
                let sub = "\(L10n.s(.peak)): \(String(format: "%.1f%%", app.peakPercent))"
                let row = MonitorAppRowView(
                    width: rowWidth,
                    target: app.target,
                    subtitle: sub,
                    primaryTop: String(format: "%.1f%%", app.currentPercent),
                    primaryBottom: nil,
                    progressFraction: app.currentPercent / maxCpu,
                    accentColor: .systemOrange
                ) { [weak self] target, force in
                    self?.handleQuickClose(target, force: force)
                }
                rowViews.append(row)
            }
            emptyLabel.stringValue = L10n.s(.measuring)
            statusLeftLabel.stringValue = "\(L10n.s(.monitoring)) · \(L10n.appsCount(snap.cpuApps.count))"

        case .ram:
            let pct = snap.systemRAMTotalBytes > 0
                ? (Double(snap.systemRAMUsedBytes) / Double(snap.systemRAMTotalBytes)) * 100.0
                : 0
            leftCardTitle.stringValue = L10n.s(.systemRAM)
            leftCardValue.stringValue = SpeedFormatter.dataSize(bytes: snap.systemRAMUsedBytes)
            leftCardSub.stringValue = "/ \(SpeedFormatter.dataSize(bytes: snap.systemRAMTotalBytes)) (\(String(format: "%.0f%%", pct)))"

            rightCardTitle.stringValue = L10n.s(.peak)
            rightCardValue.stringValue = SpeedFormatter.dataSize(bytes: snap.peakSystemRAMBytes)
            rightCardSub.stringValue = "\(L10n.s(.monitoring)) · \(elapsed)"

            let maxRam = max(1, snap.ramApps.first?.currentBytes ?? 1)
            for app in snap.ramApps {
                let sub = "\(L10n.s(.peak)): \(SpeedFormatter.dataSize(bytes: app.peakBytes))"
                let row = MonitorAppRowView(
                    width: rowWidth,
                    target: app.target,
                    subtitle: sub,
                    primaryTop: SpeedFormatter.dataSize(bytes: app.currentBytes),
                    primaryBottom: nil,
                    progressFraction: Double(app.currentBytes) / Double(maxRam),
                    accentColor: .systemPurple
                ) { [weak self] target, force in
                    self?.handleQuickClose(target, force: force)
                }
                rowViews.append(row)
            }
            emptyLabel.stringValue = L10n.s(.measuring)
            statusLeftLabel.stringValue = "\(L10n.s(.monitoring)) · \(L10n.appsCount(snap.ramApps.count))"
        }

        // Preserve scroll offset while updating rows
        let currentScrollY = scrollView.contentView.bounds.origin.y
        listDocument.subviews.forEach { $0.removeFromSuperview() }

        emptyLabel.isHidden = !rowViews.isEmpty
        var y: CGFloat = 2
        for row in rowViews {
            row.frame.origin = NSPoint(x: 3, y: y)
            listDocument.addSubview(row)
            y += row.frame.height + 3
        }
        let docHeight = max(scrollView.bounds.height, y + 4)
        listDocument.frame = NSRect(x: 0, y: 0, width: scrollView.bounds.width, height: docHeight)

        let maxScrollY = max(0, docHeight - scrollView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(currentScrollY, maxScrollY)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func handleQuickClose(_ target: AppTarget, force: Bool) {
        AppTerminator.terminate(target: target, force: force)
        sessionEngine.removeClosedApp(key: target.key)
        renderSnapshot()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            self?.sessionEngine.pollIfActive { [weak self] in
                self?.renderSnapshot()
            }
        }
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let mainMenu = NSMenu()
    private let languageSubmenu = NSMenu()

    private let systemMonitor = SystemNetworkMonitor()
    private let sessionEngine = SessionMonitorEngine()
    private var monitorPopup: MonitorPopupController!

    private var speedTimer: Timer?
    private var latestDownloadBps: Double = 0
    private var latestUploadBps: Double = 0

    // Menu items
    private let showUploadItem = NSMenuItem()
    private let showDownloadItem = NSMenuItem()
    private let hideArrowsItem = NSMenuItem()
    private let hideUnitItem = NSMenuItem()
    private let unitMbpsItem = NSMenuItem()
    private let unitMBsItem = NSMenuItem()
    private let openMonitorItem = NSMenuItem()
    private let languageItem = NSMenuItem()
    private var languageItems: [AppLanguage: NSMenuItem] = [:]
    private let launchAtLoginItem = NSMenuItem()
    private let quitItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        monitorPopup = MonitorPopupController(sessionEngine: sessionEngine)
        setupMenus()
        updateStatusBarImage()

        _ = systemMonitor.sample()

        let sTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickSystemSpeed()
        }
        RunLoop.main.add(sTimer, forMode: .common)
        speedTimer = sTimer
    }

    private func setupMenus() {
        mainMenu.delegate = self

        showUploadItem.target = self
        showUploadItem.action = #selector(toggleShowUpload)

        showDownloadItem.target = self
        showDownloadItem.action = #selector(toggleShowDownload)

        hideArrowsItem.target = self
        hideArrowsItem.action = #selector(toggleHideArrows)

        hideUnitItem.target = self
        hideUnitItem.action = #selector(toggleHideUnit)

        unitMbpsItem.target = self
        unitMbpsItem.action = #selector(selectMbps)

        unitMBsItem.target = self
        unitMBsItem.action = #selector(selectMBs)

        openMonitorItem.target = self
        openMonitorItem.action = #selector(openMonitorPopup)

        for lang in AppLanguage.allCases {
            let item = NSMenuItem(title: lang.nativeName, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            languageSubmenu.addItem(item)
            languageItems[lang] = item
        }
        languageItem.submenu = languageSubmenu

        launchAtLoginItem.target = self
        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)

        quitItem.target = self
        quitItem.action = #selector(quitApp)
        quitItem.keyEquivalent = "q"
        quitItem.keyEquivalentModifierMask = .command

        mainMenu.addItem(showUploadItem)
        mainMenu.addItem(showDownloadItem)
        mainMenu.addItem(hideArrowsItem)
        mainMenu.addItem(hideUnitItem)
        mainMenu.addItem(.separator())
        mainMenu.addItem(unitMbpsItem)
        mainMenu.addItem(unitMBsItem)
        mainMenu.addItem(.separator())
        mainMenu.addItem(openMonitorItem)
        mainMenu.addItem(.separator())
        mainMenu.addItem(languageItem)
        mainMenu.addItem(.separator())
        mainMenu.addItem(launchAtLoginItem)
        mainMenu.addItem(.separator())
        mainMenu.addItem(quitItem)

        refreshMenuTitlesAndStates()
        statusItem.menu = mainMenu
    }

    private func refreshMenuTitlesAndStates() {
        let s = Settings.shared

        showUploadItem.title = L10n.s(.showUpload)
        showUploadItem.state = s.showUpload ? .on : .off

        showDownloadItem.title = L10n.s(.showDownload)
        showDownloadItem.state = s.showDownload ? .on : .off

        hideArrowsItem.title = L10n.s(.hideArrows)
        hideArrowsItem.state = s.hideArrows ? .on : .off

        hideUnitItem.title = L10n.s(.hideUnit)
        hideUnitItem.state = s.hideUnit ? .on : .off

        unitMbpsItem.title = L10n.s(.unitMbps)
        unitMbpsItem.state = s.unit == .mbps ? .on : .off

        unitMBsItem.title = L10n.s(.unitMBs)
        unitMBsItem.state = s.unit == .mbs ? .on : .off

        openMonitorItem.title = L10n.s(.openMonitor)
        languageItem.title = L10n.s(.language)

        for (lang, item) in languageItems {
            item.state = (s.language == lang) ? .on : .off
        }

        launchAtLoginItem.title = L10n.s(.launchAtLogin)
        launchAtLoginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off

        quitItem.title = L10n.s(.quit)
    }

    private func tickSystemSpeed() {
        let speed = systemMonitor.sample()
        latestDownloadBps = speed.downloadBytesPerSec
        latestUploadBps = speed.uploadBytesPerSec
        updateStatusBarImage()
    }

    private func updateStatusBarImage() {
        guard let button = statusItem.button else { return }
        let s = Settings.shared
        button.image = StatusBarRenderer.makeImage(
            uploadBps: latestUploadBps,
            downloadBps: latestDownloadBps,
            showUpload: s.showUpload,
            showDownload: s.showDownload,
            hideArrows: s.hideArrows,
            hideUnit: s.hideUnit,
            unit: s.unit
        )
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        if menu === mainMenu {
            refreshMenuTitlesAndStates()
        }
    }

    // MARK: - Actions

    @objc private func toggleShowUpload() {
        Settings.shared.showUpload.toggle()
        refreshMenuTitlesAndStates()
        updateStatusBarImage()
    }

    @objc private func toggleShowDownload() {
        Settings.shared.showDownload.toggle()
        refreshMenuTitlesAndStates()
        updateStatusBarImage()
    }

    @objc private func toggleHideArrows() {
        Settings.shared.hideArrows.toggle()
        refreshMenuTitlesAndStates()
        updateStatusBarImage()
    }

    @objc private func toggleHideUnit() {
        Settings.shared.hideUnit.toggle()
        refreshMenuTitlesAndStates()
        updateStatusBarImage()
    }

    @objc private func selectMbps() {
        Settings.shared.unit = .mbps
        refreshMenuTitlesAndStates()
        updateStatusBarImage()
        if monitorPopup.isVisible { monitorPopup.renderSnapshot() }
    }

    @objc private func selectMBs() {
        Settings.shared.unit = .mbs
        refreshMenuTitlesAndStates()
        updateStatusBarImage()
        if monitorPopup.isVisible { monitorPopup.renderSnapshot() }
    }

    @objc private func openMonitorPopup() {
        let anchor = statusItem.button?.window?.frame
        monitorPopup.open(anchorWindowFrame: anchor)
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = AppLanguage(rawValue: raw) else { return }
        Settings.shared.language = lang
        refreshMenuTitlesAndStates()
        monitorPopup.applyLocalization()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("MacNetspeed: Launch at login toggle failed: \(error.localizedDescription)")
        }
        refreshMenuTitlesAndStates()
    }

    @objc private func quitApp() {
        monitorPopup.closePopup()
        NSApp.terminate(nil)
    }
}

// MARK: - Self-Test for CI

func runSelfTest() -> Int32 {
    // 1. Speed & size formatting
    guard SpeedFormatter.menuBarValue(bytesPerSec: 37_500, unit: .mbps, hideUnit: false) == "0.30 Mbps",
          SpeedFormatter.menuBarValue(bytesPerSec: 37_500, unit: .mbps, hideUnit: true) == "0.30",
          SpeedFormatter.menuBarValue(bytesPerSec: 250_000, unit: .mbs, hideUnit: false) == "0.25 MB/s",
          SpeedFormatter.menuBarValue(bytesPerSec: 250_000, unit: .mbs, hideUnit: true) == "0.25",
          SpeedFormatter.dataSize(bytes: 1_572_864) == "1.50 MB",
          SpeedFormatter.duration(65) == "01:05" else {
        fputs("FAIL: SpeedFormatter checks failed\n", stderr)
        return 1
    }

    // 2. All 11 languages must have non-empty strings
    for lang in AppLanguage.allCases {
        guard !L10n.s(.openMonitor, lang: lang).isEmpty,
              !L10n.s(.tabNetwork, lang: lang).isEmpty,
              !L10n.s(.tabCPU, lang: lang).isEmpty,
              !L10n.s(.tabRAM, lang: lang).isEmpty else {
            fputs("FAIL: Missing translation for \(lang.rawValue)\n", stderr)
            return 1
        }
    }

    // 3. System network, CPU, and RAM samplers
    let sysNet = SystemNetworkMonitor()
    _ = sysNet.sample()
    let netSample = sysNet.sample()
    guard netSample.downloadBytesPerSec >= 0 && netSample.uploadBytesPerSec >= 0 else {
        fputs("FAIL: SystemNetworkMonitor negative\n", stderr)
        return 1
    }

    let resSampler = SystemResourceSampler()
    _ = resSampler.sampleCPUUsagePercent()
    let cpuPct = resSampler.sampleCPUUsagePercent()
    let mem = resSampler.sampleMemory()
    guard cpuPct >= 0 && mem.totalBytes > 0 && mem.usedBytes <= mem.totalBytes else {
        fputs("FAIL: SystemResourceSampler invalid cpu=\(cpuPct) mem=\(mem)\n", stderr)
        return 1
    }

    // 4. Nettop & ps parsers
    let syntheticNettop = """
    time,,bytes_in,bytes_out,
    07:55:00.000,Google Chrome H.1234,1048576,262144,
    07:55:00.000,Safari.5678,5242880,102400,
    """
    let netRows = SessionMonitorEngine.parseNettopOutput(syntheticNettop)
    guard netRows.count == 2 && netRows[0].pid == 1234 && netRows[1].bytesIn == 5242880 else {
        fputs("FAIL: Nettop parser failed\n", stderr)
        return 1
    }

    let syntheticPs = """
      1234  12.5  262144 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
      5678   0.4   65536 /usr/bin/curl
    """
    let psRows = SessionMonitorEngine.parsePsOutput(syntheticPs)
    guard psRows.count == 2 && psRows[0].pid == 1234 && psRows[0].cpuPercent == 12.5 && psRows[0].ramBytes == 262144 * 1024 else {
        fputs("FAIL: ps parser failed\n", stderr)
        return 1
    }

    if let livePs = SessionMonitorEngine.runCommand("/bin/ps", arguments: ["-axo", "pid=,pcpu=,rss=,comm="]) {
        let parsedLivePs = SessionMonitorEngine.parsePsOutput(livePs)
        guard !parsedLivePs.isEmpty else {
            fputs("FAIL: live ps returned 0 rows\n", stderr)
            return 1
        }
        print("SELFTEST: live ps parsed \(parsedLivePs.count) processes")
    }

    // 5. Self-protection guard
    let selfTarget = AppTarget(key: "self", displayName: "MacNetspeed", bundlePath: nil, pids: [ProcessInfo.processInfo.processIdentifier])
    let otherTarget = AppTarget(key: "other", displayName: "Chrome", bundlePath: "/Applications/Google Chrome.app", pids: [99999])
    guard !selfTarget.canQuickClose && otherTarget.canQuickClose else {
        fputs("FAIL: canQuickClose guard failed\n", stderr)
        return 1
    }

    // 6. StatusBarRenderer all combinations
    for showUp in [true, false] {
        for showDown in [true, false] {
            for hideArrows in [true, false] {
                for hideUnit in [true, false] {
                    let img = StatusBarRenderer.makeImage(
                        uploadBps: 21_250,
                        downloadBps: 37_500,
                        showUpload: showUp,
                        showDownload: showDown,
                        hideArrows: hideArrows,
                        hideUnit: hideUnit,
                        unit: .mbps
                    )
                    guard img.size.width > 0 && img.size.height > 0 else {
                        fputs("FAIL: StatusBarRenderer zero size\n", stderr)
                        return 1
                    }
                }
            }
        }
    }

    print("SELFTEST_OK")
    return 0
}

// MARK: - Entry Point

if CommandLine.arguments.contains("--selftest") {
    exit(runSelfTest())
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
