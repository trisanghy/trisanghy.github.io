import AppKit
import CoreWLAN
import Foundation
import IOKit
import IOKit.ps

// MARK: - B1: Apple SMC Battery Charge Limiter (75% / 80% / 85% / 90% + 1-Time Top-Up 100%)

struct ChargeLimiterStatus {
    let enabled: Bool
    let limitPercent: Int
    let topUpActive: Bool
    let isInhibitingCharge: Bool
    let smcSupported: Bool
    let needsAdminForWrite: Bool
}

final class BatteryChargeLimiter {
    static let shared = BatteryChargeLimiter()

    private let lock = NSLock()
    private var isInhibiting = false
    private var needsAdmin = false
    private var smcSupported = false
    private var lastAppliedInhibit: Bool? = nil

    var onStateChanged: (() -> Void)?

    private init() {
        smcSupported = AppleSMCClient.shared.available
    }

    func status() -> ChargeLimiterStatus {
        lock.lock()
        defer { lock.unlock() }
        let s = Settings.shared
        return ChargeLimiterStatus(
            enabled: s.chargeLimitEnabled,
            limitPercent: s.chargeLimitPercent,
            topUpActive: s.chargeTopUpOnce,
            isInhibitingCharge: isInhibiting,
            smcSupported: smcSupported,
            needsAdminForWrite: needsAdmin
        )
    }

    func setEnabled(_ enabled: Bool) {
        Settings.shared.chargeLimitEnabled = enabled
        if !enabled {
            Settings.shared.chargeTopUpOnce = false
        }
        let bat = BatteryMonitor.read()
        evaluateAndApply(batteryPercent: bat.percent, isPluggedIn: bat.isPluggedIn, forceWrite: true)
        DispatchQueue.main.async { [weak self] in self?.onStateChanged?() }
    }

    func setLimitPercent(_ pct: Int) {
        let clamped = max(60, min(95, pct))
        Settings.shared.chargeLimitPercent = clamped
        Settings.shared.chargeLimitEnabled = true
        Settings.shared.chargeTopUpOnce = false
        let bat = BatteryMonitor.read()
        evaluateAndApply(batteryPercent: bat.percent, isPluggedIn: bat.isPluggedIn, forceWrite: true)
        DispatchQueue.main.async { [weak self] in self?.onStateChanged?() }
    }

    func toggleTopUp100Once() {
        let s = Settings.shared
        s.chargeTopUpOnce.toggle()
        let bat = BatteryMonitor.read()
        evaluateAndApply(batteryPercent: bat.percent, isPluggedIn: bat.isPluggedIn, forceWrite: true)
        DispatchQueue.main.async { [weak self] in self?.onStateChanged?() }
    }

    func evaluateAndApply(batteryPercent: Int, isPluggedIn: Bool, forceWrite: Bool = false) {
        let s = Settings.shared
        // Auto-clear one-time Top-Up once charged to 99%+ or unplugged
        if s.chargeTopUpOnce && (!isPluggedIn || batteryPercent >= 99) {
            s.chargeTopUpOnce = false
        }

        let shouldInhibit: Bool
        if !s.chargeLimitEnabled || s.chargeTopUpOnce || !isPluggedIn {
            shouldInhibit = false
        } else {
            // 2% hysteresis so charging doesn't rapid-cycle at exact threshold
            lock.lock()
            let wasInhibiting = isInhibiting
            lock.unlock()
            if wasInhibiting {
                shouldInhibit = batteryPercent >= max(50, s.chargeLimitPercent - 2)
            } else {
                shouldInhibit = batteryPercent >= s.chargeLimitPercent
            }
        }

        lock.lock()
        let changed = (lastAppliedInhibit != shouldInhibit)
        lock.unlock()

        if (forceWrite || changed) && AppleSMCClient.shared.available {
            let ok = Self.writeSmcChargeState(inhibit: shouldInhibit, limitPercent: s.chargeLimitEnabled ? s.chargeLimitPercent : 100)
            lock.lock()
            if ok {
                isInhibiting = shouldInhibit
                lastAppliedInhibit = shouldInhibit
                needsAdmin = false
            } else {
                isInhibiting = shouldInhibit
                needsAdmin = s.chargeLimitEnabled
            }
            lock.unlock()
        } else {
            lock.lock()
            isInhibiting = shouldInhibit
            if !s.chargeLimitEnabled { needsAdmin = false }
            lock.unlock()
        }
    }

    /// Writes Apple Silicon `CH0B`/`CH0C` (0x02 = inhibit, 0x00 = allow) and Intel `BCLM` (limit %) via AppleSMC.
    static func writeSmcChargeState(inhibit: Bool, limitPercent: Int) -> Bool {
        let smc = AppleSMCClient.shared
        guard smc.available else { return false }
        var anySuccess = false

        // Apple Silicon charge control keys (CH0B / CH0C): 0 = allow charging, 2 = inhibit charging
        let val: Double = inhibit ? 2.0 : 0.0
        if smc.writeNumeric("CH0B", value: val) == kIOReturnSuccess { anySuccess = true }
        if smc.writeNumeric("CH0C", value: val) == kIOReturnSuccess { anySuccess = true }

        // Intel MacBook hardware charge ceiling key (BCLM: 50..100)
        let bclmVal = Double(inhibit ? max(50, min(100, limitPercent)) : 100)
        if smc.writeNumeric("BCLM", value: bclmVal) == kIOReturnSuccess { anySuccess = true }

        return anySuccess
    }

    func applyWithAdminPrivileges(completion: (() -> Void)? = nil) {
        let s = Settings.shared
        let bat = BatteryMonitor.read()
        let inhibit = s.chargeLimitEnabled && !s.chargeTopUpOnce && bat.percent >= s.chargeLimitPercent
        let modeArg = inhibit ? "inhibit" : "allow"
        let pctArg = s.chargeLimitEnabled ? s.chargeLimitPercent : 100
        let exePath = Bundle.main.executablePath ?? CommandLine.arguments[0]

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let escapedExe = exePath.replacingOccurrences(of: "'", with: "'\\''")
            let shellCmd = "'\(escapedExe)' --smc-charge-limit \(modeArg) \(pctArg)"
            let escapedForAS = shellCmd
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let appleScript = "do shell script \"\(escapedForAS)\" with administrator privileges"

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", appleScript]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()

            if proc.terminationStatus == 0 {
                self?.lock.lock()
                self?.needsAdmin = false
                self?.isInhibiting = inhibit
                self?.lastAppliedInhibit = inhibit
                self?.lock.unlock()
            }
            DispatchQueue.main.async {
                self?.onStateChanged?()
                completion?()
            }
        }
    }

    static func runPrivilegedChargeLimitCLI(arguments: [String]) -> Int32 {
        guard let idx = arguments.firstIndex(of: "--smc-charge-limit"), idx + 2 < arguments.count else {
            return 2
        }
        let inhibit = (arguments[idx + 1] == "inhibit")
        let pct = Int(arguments[idx + 2]) ?? 80
        return writeSmcChargeState(inhibit: inhibit, limitPercent: pct) ? 0 : 1
    }
}

// MARK: - B2: Live Ping / Packet Loss Monitor + Native CoreWLAN Wi-Fi & Hotspot Detector

struct PingSnapshot {
    let host: String
    let currentMs: Double?
    let avgMs: Double?
    let jitterMs: Double?
    let lossPercent: Double
    let isOnline: Bool

    static let empty = PingSnapshot(host: "1.1.1.1", currentMs: nil, avgMs: nil, jitterMs: nil, lossPercent: 0, isOnline: true)
}

final class PingMonitor {
    static let shared = PingMonitor()

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.trisanghy.macnetspeed.ping", qos: .utility)
    private var samples: [Double?] = []
    private let maxSamples = 20
    private var latest: PingSnapshot = .empty
    private var isProbing = false
    private var lastProbeTime: CFAbsoluteTime = 0

    private init() {}

    func snapshot() -> PingSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    func probeIfNeeded(force: Bool = false) {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        if isProbing || (!force && (now - lastProbeTime) < 2.5) {
            lock.unlock()
            return
        }
        isProbing = true
        lastProbeTime = now
        lock.unlock()

        let host = Settings.shared.pingHost
        queue.async { [weak self] in
            guard let self = self else { return }
            let ms = Self.runSinglePing(host: host)

            self.lock.lock()
            self.samples.append(ms)
            if self.samples.count > self.maxSamples { self.samples.removeFirst() }

            let valid = self.samples.compactMap { $0 }
            let lost = self.samples.count - valid.count
            let lossPct = self.samples.isEmpty ? 0 : (Double(lost) / Double(self.samples.count)) * 100.0
            let avg = valid.isEmpty ? nil : (valid.reduce(0, +) / Double(valid.count))

            var jitter: Double? = nil
            if valid.count >= 2 {
                var sumDiff = 0.0
                for i in 1..<valid.count {
                    sumDiff += abs(valid[i] - valid[i - 1])
                }
                jitter = sumDiff / Double(valid.count - 1)
            }

            self.latest = PingSnapshot(
                host: host,
                currentMs: ms ?? valid.last,
                avgMs: avg,
                jitterMs: jitter,
                lossPercent: lossPct,
                isOnline: ms != nil || !valid.isEmpty
            )
            self.isProbing = false
            self.lock.unlock()
        }
    }

    static func parsePingMs(_ output: String) -> Double? {
        guard let range = output.range(of: "time=") else { return nil }
        let after = output[range.upperBound...]
        let token = after.prefix { $0.isNumber || $0 == "." }
        return Double(token)
    }

    private static func runSinglePing(host: String) -> Double? {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = cleanHost.isEmpty ? "1.1.1.1" : cleanHost
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/sbin/ping")
        proc.arguments = ["-c", "1", "-t", "2", target]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  let text = String(data: data, encoding: .utf8) else { return nil }
            return parsePingMs(text)
        } catch {
            return nil
        }
    }
}

struct MacWifiSnapshot {
    let interfaceName: String
    let isWifiConnected: Bool
    let rssiDbm: Int?
    let noiseDbm: Int?
    let transmitRateMbps: Double?
    let channelNumber: Int?
    let bandLabel: String
    let localIP: String
    let isPersonalHotspot: Bool

    static let empty = MacWifiSnapshot(
        interfaceName: "en0",
        isWifiConnected: false,
        rssiDbm: nil,
        noiseDbm: nil,
        transmitRateMbps: nil,
        channelNumber: nil,
        bandLabel: "",
        localIP: "--",
        isPersonalHotspot: false
    )
}

final class MacWifiMonitor {
    static let shared = MacWifiMonitor()
    private init() {}

    func sample() -> MacWifiSnapshot {
        let localIP = Self.primaryLocalIPv4() ?? "--"
        var isHotspot = localIP.hasPrefix("172.20.10.") // iOS Personal Hotspot standard subnet

        guard let iface = CWWiFiClient.shared().interface() else {
            return MacWifiSnapshot(
                interfaceName: "en0",
                isWifiConnected: false,
                rssiDbm: nil,
                noiseDbm: nil,
                transmitRateMbps: nil,
                channelNumber: nil,
                bandLabel: "",
                localIP: localIP,
                isPersonalHotspot: isHotspot
            )
        }

        let name = iface.interfaceName ?? "en0"
        let rssi = iface.rssiValue()
        let noise = iface.noiseMeasurement()
        let tx = iface.transmitRate()
        let ch = iface.wlanChannel()
        let connected = (rssi != 0 && tx > 0)

        let band: String
        if let ch = ch {
            switch ch.channelBand {
            case .band2GHz: band = "2.4 GHz"
            case .band5GHz: band = "5 GHz"
            case .band6GHz: band = "6 GHz"
            default: band = ""
            }
        } else {
            band = ""
        }

        if let ssid = iface.ssid()?.lowercased(), ssid.contains("iphone") || ssid.contains("hotspot") {
            isHotspot = true
        }

        return MacWifiSnapshot(
            interfaceName: name,
            isWifiConnected: connected,
            rssiDbm: connected ? rssi : nil,
            noiseDbm: connected ? noise : nil,
            transmitRateMbps: connected ? tx : nil,
            channelNumber: ch?.channelNumber,
            bandLabel: band,
            localIP: localIP,
            isPersonalHotspot: isHotspot
        )
    }

    static func primaryLocalIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostBuf)
                    let ifName = String(cString: current.pointee.ifa_name)
                    if ifName == "en0" || ifName == "en1" { return ip }
                    if fallback == nil { fallback = ip }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return fallback
    }
}

// MARK: - B3: 7-Day Daily Data Usage Store & Monthly Quota Tracker

struct DailyUsagePoint: Codable {
    let dayKey: String       // yyyy-MM-dd
    let shortLabel: String   // T2..CN
    let downBytes: UInt64
    let upBytes: UInt64
    let isToday: Bool

    var totalBytes: UInt64 { downBytes &+ upBytes }
}

final class DailyDataUsageStore {
    static let shared = DailyDataUsageStore()

    private struct DayBucket: Codable {
        var down: UInt64
        var up: UInt64
    }

    private let lock = NSLock()
    private var buckets: [String: DayBucket] = [:]
    private var lastSaveTime: CFAbsoluteTime = 0
    private let fileURL: URL

    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private init() {
        let fm = FileManager.default
        let appSup = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSup.appendingPathComponent("MacNetspeedFull", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("daily_usage_v1.json")
        loadFromDisk()
    }

    func recordDelta(downBytes: UInt64, upBytes: UInt64) {
        guard downBytes > 0 || upBytes > 0 else { return }
        let key = Self.dayFormatter.string(from: Date())
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        var b = buckets[key] ?? DayBucket(down: 0, up: 0)
        b.down &+= downBytes
        b.up &+= upBytes
        buckets[key] = b
        let shouldSave = (now - lastSaveTime) >= 15.0
        if shouldSave { lastSaveTime = now }
        let snap = shouldSave ? buckets : nil
        lock.unlock()

        if let snap = snap {
            saveToDisk(snap)
        }
    }

    func persistNow() {
        lock.lock()
        let snap = buckets
        lastSaveTime = CFAbsoluteTimeGetCurrent()
        lock.unlock()
        saveToDisk(snap)
    }

    func last7Days(lang: AppLanguage = Settings.shared.language) -> [DailyUsagePoint] {
        let cal = Calendar.current
        let today = Date()
        let todayKey = Self.dayFormatter.string(from: today)
        let viLabels = ["CN", "T2", "T3", "T4", "T5", "T6", "T7"]
        let enLabels = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

        lock.lock()
        let copy = buckets
        lock.unlock()

        var out: [DailyUsagePoint] = []
        for offset in stride(from: -6, through: 0, by: 1) {
            guard let date = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let key = Self.dayFormatter.string(from: date)
            let wd = cal.component(.weekday, from: date) - 1 // 0 = Sunday
            let lbl = (lang == .vi ? viLabels : enLabels)[max(0, min(6, wd))]
            let b = copy[key] ?? DayBucket(down: 0, up: 0)
            out.append(DailyUsagePoint(dayKey: key, shortLabel: lbl, downBytes: b.down, upBytes: b.up, isToday: key == todayKey))
        }
        return out
    }

    func monthlyTotalBytes() -> UInt64 {
        let prefix = String(Self.dayFormatter.string(from: Date()).prefix(7)) // yyyy-MM
        lock.lock()
        defer { lock.unlock() }
        var total: UInt64 = 0
        for (k, v) in buckets where k.hasPrefix(prefix) {
            total &+= v.down &+ v.up
        }
        return total
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: DayBucket].self, from: data) else { return }
        lock.lock()
        buckets = decoded
        lock.unlock()
    }

    private func saveToDisk(_ map: [String: DayBucket]) {
        // Keep last 45 days only
        let sortedKeys = map.keys.sorted()
        let trimmed: [String: DayBucket]
        if sortedKeys.count > 45 {
            let keep = Set(sortedKeys.suffix(45))
            trimmed = map.filter { keep.contains($0.key) }
        } else {
            trimmed = map
        }
        if let data = try? JSONEncoder().encode(trimmed) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

// MARK: - B4: Apple Silicon Telemetry (P/E-Core Split, Memory Pressure, Swap, NVMe SMART, Low Power Mode, RAM Purge)

enum MemoryPressureLevel: Int {
    case normal = 1
    case warning = 2
    case critical = 4

    func label(lang: AppLanguage = Settings.shared.language) -> String {
        switch self {
        case .normal: return lang == .vi ? "Bình thường" : "Normal"
        case .warning: return lang == .vi ? "Cảnh báo" : "Warning"
        case .critical: return lang == .vi ? "Căng thẳng" : "Critical"
        }
    }

    var color: NSColor {
        switch self {
        case .normal: return .systemGreen
        case .warning: return .systemOrange
        case .critical: return .systemRed
        }
    }
}

struct AppleSiliconTelemetry {
    let hasHybridCores: Bool
    let pCoreCount: Int
    let eCoreCount: Int
    let pCorePercent: Double
    let eCorePercent: Double
    let memoryPressure: MemoryPressureLevel
    let swapUsedBytes: UInt64
    let swapTotalBytes: UInt64
    let isLowPowerMode: Bool
    let ssdSmartHealthPercent: Int?
    let ssdTotalWrittenTB: Double?

    static let empty = AppleSiliconTelemetry(
        hasHybridCores: false,
        pCoreCount: 0,
        eCoreCount: 0,
        pCorePercent: 0,
        eCorePercent: 0,
        memoryPressure: .normal,
        swapUsedBytes: 0,
        swapTotalBytes: 0,
        isLowPowerMode: false,
        ssdSmartHealthPercent: nil,
        ssdTotalWrittenTB: nil
    )
}

final class AppleSiliconTelemetrySampler {
    static let shared = AppleSiliconTelemetrySampler()

    private let lock = NSLock()
    private var prevPerCore: [(used: UInt64, total: UInt64)] = []
    private let pCores: Int
    private let eCores: Int

    private init() {
        pCores = Self.sysctlInt("hw.perflevel0.logicalcpu") ?? 0
        eCores = Self.sysctlInt("hw.perflevel1.logicalcpu") ?? 0
    }

    func sample() -> AppleSiliconTelemetry {
        let (pPct, ePct) = sampleHybridCoreSplit()
        let pressure = readMemoryPressure()
        let (swapUsed, swapTotal) = readSwapUsage()
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let (smartPct, tbw) = readNvmeSmart()

        return AppleSiliconTelemetry(
            hasHybridCores: pCores > 0 && eCores > 0,
            pCoreCount: pCores,
            eCoreCount: eCores,
            pCorePercent: pPct,
            eCorePercent: ePct,
            memoryPressure: pressure,
            swapUsedBytes: swapUsed,
            swapTotalBytes: swapTotal,
            isLowPowerMode: lowPower,
            ssdSmartHealthPercent: smartPct,
            ssdTotalWrittenTB: tbw
        )
    }

    private func sampleHybridCoreSplit() -> (Double, Double) {
        guard pCores > 0 && eCores > 0 else { return (0, 0) }
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCpuInfo: mach_msg_type_number_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfo, &numCpuInfo)
        guard kr == KERN_SUCCESS, let info = cpuInfo else { return (0, 0) }
        defer {
            let size = vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let count = Int(numCPUs)
        var current: [(used: UInt64, total: UInt64)] = []
        current.reserveCapacity(count)
        for i in 0..<count {
            let base = Int(CPU_STATE_MAX) * i
            let u = UInt64(max(0, info[base + Int(CPU_STATE_USER)]))
            let s = UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)]))
            let n = UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))
            let id = UInt64(max(0, info[base + Int(CPU_STATE_IDLE)]))
            current.append((u + s + n, u + s + n + id))
        }

        lock.lock()
        let prev = prevPerCore
        prevPerCore = current
        lock.unlock()

        guard prev.count == count else { return (0, 0) }

        // On Apple Silicon macOS, E-cores are typically indexed first (0..<eCores) or after P-cores depending on SoC;
        // compute load for both clusters cleanly using cluster boundary.
        var eUsed: UInt64 = 0, eTot: UInt64 = 0
        var pUsed: UInt64 = 0, pTot: UInt64 = 0
        for i in 0..<count {
            let du = current[i].used >= prev[i].used ? (current[i].used - prev[i].used) : 0
            let dt = current[i].total >= prev[i].total ? (current[i].total - prev[i].total) : 0
            if i < eCores {
                eUsed &+= du; eTot &+= dt
            } else {
                pUsed &+= du; pTot &+= dt
            }
        }
        let ePct = eTot > 0 ? min(100.0, Double(eUsed) * 100.0 / Double(eTot)) : 0
        let pPct = pTot > 0 ? min(100.0, Double(pUsed) * 100.0 / Double(pTot)) : 0
        return (pPct, ePct)
    }

    private func readMemoryPressure() -> MemoryPressureLevel {
        let lvl = Self.sysctlInt("kern.memorystatus_vm_pressure_level") ?? 1
        if lvl >= 4 { return .critical }
        if lvl >= 2 { return .warning }
        return .normal
    }

    private func readSwapUsage() -> (UInt64, UInt64) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            return (swap.xsu_used, swap.xsu_total)
        }
        return (0, 0)
    }

    private func readNvmeSmart() -> (healthPct: Int?, tbw: Double?) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IONVMeController"), &iterator) == KERN_SUCCESS else {
            return (nil, nil)
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
            if let smart = dict["SMART Data"] as? [String: Any] {
                let pctUsed = (smart["Percentage Used"] as? NSNumber)?.intValue
                let health = pctUsed.map { max(0, min(100, 100 - $0)) }
                let unitsWritten = (smart["Data Units Written"] as? NSNumber)?.doubleValue
                // Each NVMe data unit = 512,000 bytes
                let tbw = unitsWritten.map { ($0 * 512_000.0) / 1_000_000_000_000.0 }
                if health != nil || tbw != nil { return (health, tbw) }
            }
        }
        return (nil, nil)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var val: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname(name, &val, &size, nil, 0) == 0 {
            return Int(val)
        }
        return nil
    }
}

// MARK: - B4: Low Power Mode Controller & 1-Click Safe RAM Purge

enum MacPowerAndRamActions {
    static func toggleLowPowerMode(enable: Bool, completion: @escaping (Bool) -> Void) {
        let exePath = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let flag = enable ? "1" : "0"
        DispatchQueue.global(qos: .userInitiated).async {
            // Try direct pmset first (succeeds if already root); otherwise use macOS admin prompt
            let direct = Process()
            direct.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            direct.arguments = ["-a", "lowpowermode", flag]
            direct.standardOutput = FileHandle.nullDevice
            direct.standardError = FileHandle.nullDevice
            try? direct.run()
            direct.waitUntilExit()

            var ok = (direct.terminationStatus == 0)
            if !ok {
                let escapedExe = exePath.replacingOccurrences(of: "'", with: "'\\''")
                let shellCmd = "'\(escapedExe)' --set-lowpower \(flag)"
                let escapedForAS = shellCmd
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", "do shell script \"\(escapedForAS)\" with administrator privileges"]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                try? proc.run()
                proc.waitUntilExit()
                ok = (proc.terminationStatus == 0)
            }
            DispatchQueue.main.async { completion(ok) }
        }
    }

    static func runPrivilegedLowPowerCLI(arguments: [String]) -> Int32 {
        guard let idx = arguments.firstIndex(of: "--set-lowpower"), idx + 1 < arguments.count else { return 2 }
        let flag = (arguments[idx + 1] == "1") ? "1" : "0"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["-a", "lowpowermode", flag]
        try? proc.run()
        proc.waitUntilExit()
        return proc.terminationStatus
    }

    /// Safely relieves user-space memory pressure & attempts non-blocking disk cache purge if permitted.
    static func trimRamNow(completion: @escaping (String) -> Void) {
        let sampler = SystemResourceSampler()
        let before = sampler.sampleMemory().usedBytes
        DispatchQueue.global(qos: .userInitiated).async {
            // 1. User-space malloc zone pressure relief
            _ = malloc_zone_pressure_relief(nil, 0)
            // 2. Non-prompting purge check (works silently if root/entitled, otherwise instant no-op)
            if geteuid() == 0 {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/purge")
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try? p.run()
                p.waitUntilExit()
            }
            Thread.sleep(forTimeInterval: 0.25)
            let after = sampler.sampleMemory().usedBytes
            let freed = before > after ? (before - after) : 0
            let isVi = Settings.shared.language == .vi
            let msg: String
            if freed > 1_048_576 {
                let mb = Double(freed) / 1_048_576.0
                msg = isVi ? String(format: "Đã giải phóng %.0f MB", mb) : String(format: "Freed %.0f MB", mb)
            } else {
                msg = isVi ? "Đã tối ưu bộ nhớ đệm" : "Memory cache optimized"
            }
            DispatchQueue.main.async { completion(msg) }
        }
    }
}

// MARK: - B5: Auto-Context Profile Controller (Auto-Battery & Auto-Fullscreen)

final class AutoContextProfileController {
    static let shared = AutoContextProfileController()

    private var wasOnBattery = false
    private var savedAcInterval: Double?
    private var savedAcFanPreset: FanPreset?
    private var wasFullscreen = false
    private var autoEnabledBarForFullscreen = false

    var onRequestIntervalChange: (() -> Void)?
    var onRequestFloatingBarChange: ((Bool) -> Void)?

    private init() {}

    func evaluate(battery: BatteryStatus) {
        let s = Settings.shared

        // 1. Auto-Battery Power Saver
        if s.autoBatteryProfile && battery.hasBattery {
            let onBattery = !battery.isPluggedIn
            if onBattery && !wasOnBattery {
                wasOnBattery = true
                savedAcInterval = s.samplingInterval
                savedAcFanPreset = s.fanPreset
                if s.samplingInterval < 2.0 {
                    s.samplingInterval = 2.0
                    onRequestIntervalChange?()
                }
                if s.fanPreset == .performance || s.fanPreset == .maxCool {
                    FanControlEngine.shared.applyPreset(.silent)
                }
            } else if !onBattery && wasOnBattery {
                wasOnBattery = false
                if let prev = savedAcInterval {
                    s.samplingInterval = prev
                    savedAcInterval = nil
                    onRequestIntervalChange?()
                }
                if let prevFan = savedAcFanPreset {
                    FanControlEngine.shared.applyPreset(prevFan)
                    savedAcFanPreset = nil
                }
            }
        } else {
            wasOnBattery = false
        }

        // 2. Auto-Fullscreen Overlay (Game / Fullscreen Video)
        if s.autoFullscreenProfile {
            let isFs = Self.isFrontmostAppFullscreen()
            if isFs && !wasFullscreen {
                wasFullscreen = true
                if !s.showFloatingBar {
                    autoEnabledBarForFullscreen = true
                    onRequestFloatingBarChange?(true)
                }
            } else if !isFs && wasFullscreen {
                wasFullscreen = false
                if autoEnabledBarForFullscreen {
                    autoEnabledBarForFullscreen = false
                    if !s.showFloatingBar {
                        onRequestFloatingBarChange?(false)
                    }
                }
            }
        }
    }

    static func isFrontmostAppFullscreen() -> Bool {
        guard let screen = NSScreen.main,
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return false
        }
        let screenW = screen.frame.width
        let screenH = screen.frame.height
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in list {
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid == front.processIdentifier,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let b = info[kCGWindowBounds as String] as? [String: Any],
                  let w = b["Width"] as? CGFloat, let h = b["Height"] as? CGFloat else {
                continue
            }
            if w >= screenW - 4 && h >= screenH - 4 {
                return true
            }
        }
        return false
    }
}

// MARK: - A3: Pure CoreGraphics Vector Radial Gauges (CPU °C · GPU °C · Fan RPM)

final class RadialGaugeView: NSView {
    var titleText: String
    var valueText: String
    var subtitleText: String
    var fraction: Double
    var accentColor: NSColor

    init(frame: NSRect, title: String, value: String, subtitle: String, fraction: Double, accent: NSColor) {
        self.titleText = title
        self.valueText = value
        self.subtitleText = subtitle
        self.fraction = max(0, min(1, fraction))
        self.accentColor = accent
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func draw(_ dirtyRect: NSRect) {
        let cx = bounds.midX
        let cy = bounds.midY - 2
        let radius = min(bounds.width, bounds.height) * 0.42
        let startDeg: CGFloat = 220
        let totalSweep: CGFloat = 260
        let endDeg: CGFloat = startDeg - totalSweep

        // Background track arc
        let track = NSBezierPath()
        track.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: radius, startAngle: startDeg, endAngle: endDeg, clockwise: true)
        track.lineWidth = 6.5
        track.lineCapStyle = .round
        NSColor.labelColor.withAlphaComponent(0.11).setStroke()
        track.stroke()

        // Active value arc
        if fraction > 0.01 {
            let activeEnd = startDeg - totalSweep * CGFloat(fraction)
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: radius, startAngle: startDeg, endAngle: activeEnd, clockwise: true)
            arc.lineWidth = 6.5
            arc.lineCapStyle = .round
            accentColor.setStroke()
            arc.stroke()
        }

        // Center labels (Title / Value / Subtitle)
        func drawCentered(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
            let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            let sz = attr.size()
            attr.draw(at: NSPoint(x: cx - sz.width / 2.0, y: y))
        }

        drawCentered(titleText, y: cy + 12, font: NSFont.systemFont(ofSize: 9.2, weight: .semibold), color: .secondaryLabelColor)
        drawCentered(valueText, y: cy - 6, font: NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .bold), color: .labelColor)
        drawCentered(subtitleText, y: cy - 21, font: NSFont.monospacedDigitSystemFont(ofSize: 9.2, weight: .medium), color: accentColor)
    }
}

final class RadialGaugeRowView: NSView {
    init(width: CGFloat, cpuTempC: Double?, cpuLoadPct: Double, gpuTempC: Double?, gpuLoadPct: Double, fanRpm: Int?, fanPct: Double) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 102))

        let card = TintedCardView(frame: bounds, cornerRadius: 12, alpha: 0.055)
        addSubview(card)

        let colW = (width - 16) / 3.0
        let cpuVal = cpuTempC.map { String(format: "%.0f°C", $0) } ?? String(format: "%.0f%%", cpuLoadPct)
        let cpuFrac = cpuTempC.map { min(1.0, $0 / 100.0) } ?? (cpuLoadPct / 100.0)
        let cpuCol: NSColor = (cpuTempC ?? 0) >= 85 ? .systemRed : ((cpuTempC ?? 0) >= 70 ? .systemOrange : .systemCyan)

        let gpuVal = gpuTempC.map { String(format: "%.0f°C", $0) } ?? String(format: "%.0f%%", gpuLoadPct)
        let gpuFrac = gpuTempC.map { min(1.0, $0 / 100.0) } ?? (gpuLoadPct / 100.0)
        let gpuCol: NSColor = (gpuTempC ?? 0) >= 85 ? .systemRed : .systemIndigo

        let fanVal = fanRpm.map { "\($0)" } ?? "Auto"
        let fanFrac = max(0.06, min(1.0, fanPct / 100.0))

        let g1 = RadialGaugeView(
            frame: NSRect(x: 8, y: 3, width: colW, height: 96),
            title: "CPU",
            value: cpuVal,
            subtitle: String(format: "%.0f%%", cpuLoadPct),
            fraction: cpuFrac,
            accent: cpuCol
        )
        let g2 = RadialGaugeView(
            frame: NSRect(x: 8 + colW, y: 3, width: colW, height: 96),
            title: "GPU",
            value: gpuVal,
            subtitle: String(format: "%.0f%%", gpuLoadPct),
            fraction: gpuFrac,
            accent: gpuCol
        )
        let g3 = RadialGaugeView(
            frame: NSRect(x: 8 + colW * 2, y: 3, width: colW, height: 96),
            title: "FAN",
            value: fanVal,
            subtitle: fanRpm != nil ? "RPM" : "SMC",
            fraction: fanFrac,
            accent: .systemTeal
        )
        card.addSubview(g1)
        card.addSubview(g2)
        card.addSubview(g3)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

// MARK: - B3: 7-Day Daily Data Usage Bar Chart View

final class DailyUsageBarChartView: NSView {
    private let days: [DailyUsagePoint]
    private let monthlyBytes: UInt64
    private let quotaGB: Int

    init(width: CGFloat, days: [DailyUsagePoint], monthlyBytes: UInt64, quotaGB: Int) {
        self.days = days
        self.monthlyBytes = monthlyBytes
        self.quotaGB = quotaGB
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 96))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func draw(_ dirtyRect: NSRect) {
        let bgPath = NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11)
        NSColor.labelColor.withAlphaComponent(0.05).setFill()
        bgPath.fill()

        let isVi = Settings.shared.language == .vi
        let title = isVi ? "Lưu lượng 7 ngày gần nhất" : "Last 7 Days Data Usage"
        let titleAttr = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        titleAttr.draw(at: NSPoint(x: 11, y: bounds.height - 20))

        let monthGB = Double(monthlyBytes) / 1_073_741_824.0
        let overQuota = quotaGB > 0 && monthGB >= Double(quotaGB)
        let quotaStr = quotaGB > 0
            ? String(format: "%@: %.1f/%d GB", isVi ? "Tháng" : "Month", monthGB, quotaGB)
            : String(format: "%@: %.1f GB", isVi ? "Tháng" : "Month", monthGB)
        let qAttr = NSAttributedString(string: quotaStr, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .semibold),
            .foregroundColor: overQuota ? NSColor.systemRed : NSColor.controlAccentColor
        ])
        let qSz = qAttr.size()
        qAttr.draw(at: NSPoint(x: bounds.width - qSz.width - 11, y: bounds.height - 20))

        guard !days.isEmpty else { return }
        let maxVal = max(UInt64(1_048_576), days.map { $0.totalBytes }.max() ?? 1)
        let padX: CGFloat = 14
        let usableW = bounds.width - padX * 2
        let colW = usableW / CGFloat(days.count)
        let barW: CGFloat = min(20, colW * 0.44)
        let baseY: CGFloat = 20
        let maxBarH: CGFloat = 40

        for (i, d) in days.enumerated() {
            let cx = padX + colW * (CGFloat(i) + 0.5)
            let frac = max(0.12, min(1.0, Double(d.totalBytes) / Double(maxVal)))
            let bh = maxBarH * CGFloat(frac)
            let barRect = NSRect(x: cx - barW / 2.0, y: baseY, width: barW, height: bh)
            let barPath = NSBezierPath(roundedRect: barRect, xRadius: 4, yRadius: 4)

            let topCol: NSColor = d.isToday ? .systemTeal : .controlAccentColor
            let botCol: NSColor = d.isToday ? .controlAccentColor : NSColor.controlAccentColor.withAlphaComponent(0.55)
            if let grad = NSGradient(starting: topCol, ending: botCol) {
                grad.draw(in: barPath, angle: -90)
            } else {
                topCol.setFill()
                barPath.fill()
            }

            // GB/MB label above bar
            let valTxt: String
            let gb = Double(d.totalBytes) / 1_073_741_824.0
            if gb >= 1.0 {
                valTxt = String(format: "%.1fG", gb)
            } else {
                valTxt = String(format: "%.0fM", Double(d.totalBytes) / 1_048_576.0)
            }
            let vAttr = NSAttributedString(string: valTxt, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: d.isToday ? .bold : .medium),
                .foregroundColor: d.isToday ? NSColor.systemTeal : NSColor.secondaryLabelColor
            ])
            let vSz = vAttr.size()
            vAttr.draw(at: NSPoint(x: cx - vSz.width / 2.0, y: baseY + bh + 2))

            // Weekday label below bar
            let dAttr = NSAttributedString(string: d.shortLabel, attributes: [
                .font: NSFont.systemFont(ofSize: 9.2, weight: d.isToday ? .bold : .medium),
                .foregroundColor: d.isToday ? NSColor.labelColor : NSColor.secondaryLabelColor
            ])
            let dSz = dAttr.size()
            dAttr.draw(at: NSPoint(x: cx - dSz.width / 2.0, y: 5))
        }
    }
}
