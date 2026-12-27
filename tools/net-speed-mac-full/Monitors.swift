import AppKit
import Darwin
import Foundation
import IOKit
import IOKit.ps

// MARK: - Real macOS Battery Telemetry (IOKit AppleSmartBattery)

struct BatteryStatus {
    let hasBattery: Bool
    let percent: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let isFullyCharged: Bool
    let powerWatts: Double          // battery pack power: positive = into battery (+W), negative = discharging (-W)
    let batteryVoltageV: Double     // battery pack voltage (V), e.g. 12.14V
    let batteryAmps: Double         // battery pack current (A), signed (+ charging / - discharging)
    let adapterInputWatts: Double?  // real-time USB-C wall input power (PowerTelemetryData.SystemPowerIn), e.g. 54.4W
    let adapterInputVoltageV: Double? // real-time USB-C input voltage (V), e.g. 20.0V
    let adapterInputAmps: Double?   // real-time USB-C input current (A), e.g. 2.72A
    let systemLoadWatts: Double?    // real-time Mac system load (PowerTelemetryData.SystemLoad), e.g. 14.6W
    let adapterWatts: Int?          // negotiated max adapter wattage, e.g. 60W / 67W
    let healthPercent: Int?
    let cycleCount: Int?
    let temperatureC: Double?
    let minutesRemaining: Int?      // estimated usage time when unplugged
    let minutesToFull: Int?         // estimated time to 100% when charging

    /// Primary display power: when plugged in, prefer real USB-C adapter input watts (matches cable wattmeter); when unplugged, battery draw.
    var primaryPowerWatts: Double {
        if isPluggedIn, let inputW = adapterInputWatts, inputW > 0.1 {
            return inputW
        }
        return powerWatts
    }

    static let desktopAC = BatteryStatus(
        hasBattery: false,
        percent: 100,
        isCharging: false,
        isPluggedIn: true,
        isFullyCharged: true,
        powerWatts: 0,
        batteryVoltageV: 0,
        batteryAmps: 0,
        adapterInputWatts: nil,
        adapterInputVoltageV: nil,
        adapterInputAmps: nil,
        systemLoadWatts: nil,
        adapterWatts: nil,
        healthPercent: nil,
        cycleCount: nil,
        temperatureC: nil,
        minutesRemaining: nil,
        minutesToFull: nil
    )
}

enum BatteryMonitor {
    private static func signedInt64(_ raw: Any?) -> Int64? {
        if let num = raw as? NSNumber {
            return num.int64Value
        }
        return nil
    }

    private static func positiveDouble(_ raw: Any?) -> Double? {
        guard let num = raw as? NSNumber else { return nil }
        let v = num.doubleValue
        return v > 0 ? v : nil
    }

    static func read() -> BatteryStatus {
        let matching = IOServiceMatching("AppleSmartBattery")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            return .desktopAC
        }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        let kr = IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0)
        guard kr == KERN_SUCCESS,
              let props = propsRef?.takeRetainedValue() as? [String: Any] else {
            return .desktopAC
        }

        let currentCap = (props["CurrentCapacity"] as? NSNumber)?.intValue ?? 0
        let maxCap = max(1, (props["MaxCapacity"] as? NSNumber)?.intValue ?? 100)
        let pct = max(0, min(100, Int(round(Double(currentCap) / Double(maxCap) * 100.0))))

        let isCharging = (props["IsCharging"] as? NSNumber)?.boolValue ?? false
        let isPlugged = (props["ExternalConnected"] as? NSNumber)?.boolValue ?? false
        let isFull = (props["FullyCharged"] as? NSNumber)?.boolValue ?? (pct >= 100 && isPlugged)

        // Battery pack Voltage (mV -> V) and signed InstantAmperage (mA -> A)
        let voltageMV = Double((props["Voltage"] as? NSNumber)?.int64Value ?? 0)
        let rawAmp = signedInt64(props["InstantAmperage"]) ?? signedInt64(props["Amperage"]) ?? 0
        let batteryVoltageV = voltageMV / 1000.0
        let batteryAmps = Double(rawAmp) / 1000.0
        let powerWatts = (voltageMV * Double(rawAmp)) / 1_000_000.0

        // Negotiated USB-C Adapter max wattage
        var adapterWatts: Int? = nil
        var negotiatedAdapterV: Double? = nil
        if let adapter = props["AdapterDetails"] as? [String: Any] {
            if let watts = (adapter["Watts"] as? NSNumber)?.intValue, watts > 0 {
                adapterWatts = watts
            }
            if let mv = positiveDouble(adapter["AdapterVoltage"]) {
                negotiatedAdapterV = mv / 1000.0
            }
        }

        // Real-time USB-C input telemetry (PowerTelemetryData — matches external USB-C wattmeter!)
        var adapterInputW: Double? = nil
        var adapterInputV: Double? = nil
        var adapterInputA: Double? = nil
        var systemLoadW: Double? = nil

        if let telemetry = props["PowerTelemetryData"] as? [String: Any] {
            if let mv = positiveDouble(telemetry["SystemVoltageIn"]) {
                adapterInputV = mv / 1000.0
            }
            if let ma = positiveDouble(telemetry["SystemCurrentIn"]) {
                adapterInputA = ma / 1000.0
            }
            if let mw = positiveDouble(telemetry["SystemPowerIn"]) {
                adapterInputW = mw / 1000.0
            } else if let v = adapterInputV, let a = adapterInputA {
                adapterInputW = v * a
            }
            if let loadMw = positiveDouble(telemetry["SystemLoad"]) {
                systemLoadW = loadMw / 1000.0
            }
        }

        // Fallback if PowerTelemetryData omitted V or A while SystemPowerIn & AdapterVoltage exist
        if adapterInputV == nil, isPlugged, let v = negotiatedAdapterV {
            adapterInputV = v
        }
        if adapterInputA == nil, let w = adapterInputW, let v = adapterInputV, v > 1.0 {
            adapterInputA = w / v
        }
        if systemLoadW == nil {
            if !isPlugged {
                systemLoadW = abs(powerWatts)
            } else if let inW = adapterInputW {
                systemLoadW = max(0, inW - max(0, powerWatts))
            }
        }

        let designCap = (props["DesignCapacity"] as? NSNumber)?.doubleValue ?? 0
        let nominalCap = (props["NominalChargeCapacity"] as? NSNumber)?.doubleValue
            ?? (props["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
            ?? 0
        var healthPct: Int? = nil
        if designCap > 0 && nominalCap > 0 {
            healthPct = max(1, min(100, Int(round((nominalCap / designCap) * 100.0))))
        }

        let cycleCount = (props["CycleCount"] as? NSNumber)?.intValue
        var tempC: Double? = nil
        if let rawTemp = (props["Temperature"] as? NSNumber)?.doubleValue, rawTemp > 0 {
            tempC = rawTemp / 100.0
        }

        // Time estimates (minutes) from IOKit with smart mAh / mA fallback
        let rawCurrentMah = (props["AppleRawCurrentCapacity"] as? NSNumber)?.doubleValue ?? Double(currentCap)
        let rawMaxMah = (props["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue ?? Double(maxCap)

        var minsRemaining: Int? = nil
        if !isPlugged {
            let ioEmpty = (props["AvgTimeToEmpty"] as? NSNumber)?.intValue
                ?? (props["TimeRemaining"] as? NSNumber)?.intValue
                ?? -1
            if ioEmpty > 0 && ioEmpty < 65535 {
                minsRemaining = ioEmpty
            } else if rawAmp < -50 && rawCurrentMah > 0 {
                let hrs = rawCurrentMah / Double(-rawAmp)
                minsRemaining = max(1, min(2400, Int(round(hrs * 60.0))))
            }
        }

        var minsToFull: Int? = nil
        if isPlugged && !isFull {
            let ioFull = (props["AvgTimeToFull"] as? NSNumber)?.intValue ?? -1
            if ioFull > 0 && ioFull < 65535 {
                minsToFull = ioFull
            } else if rawAmp > 50 && rawMaxMah > rawCurrentMah {
                let hrs = (rawMaxMah - rawCurrentMah) / Double(rawAmp)
                minsToFull = max(1, min(1200, Int(round(hrs * 60.0))))
            }
        }

        return BatteryStatus(
            hasBattery: true,
            percent: pct,
            isCharging: isCharging,
            isPluggedIn: isPlugged,
            isFullyCharged: isFull,
            powerWatts: powerWatts,
            batteryVoltageV: batteryVoltageV,
            batteryAmps: batteryAmps,
            adapterInputWatts: adapterInputW,
            adapterInputVoltageV: adapterInputV,
            adapterInputAmps: adapterInputA,
            systemLoadWatts: systemLoadW,
            adapterWatts: adapterWatts,
            healthPercent: healthPct,
            cycleCount: cycleCount,
            temperatureC: tempC,
            minutesRemaining: minsRemaining,
            minutesToFull: minsToFull
        )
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
        "lo", "utun", "tun", "tap", "ppp", "ipsec", "wg",
        "awdl", "llw", "ap", "gif", "stf", "bridge", "anpi",
        "XHC", "iptap", "pktap", "feth", "vmenet"
    ]

    private static func shouldIncludeInterface(name: String, flags: Int32) -> Bool {
        guard (flags & IFF_UP) != 0,
              (flags & IFF_RUNNING) != 0,
              (flags & IFF_LOOPBACK) == 0 else {
            return false
        }
        for prefix in excludedPrefixes {
            if name.hasPrefix(prefix) { return false }
        }
        return true
    }

    private static func delta32(current: UInt64, previous: UInt64) -> UInt64 {
        if current >= previous { return current - previous }
        return (UInt64(UInt32.max) - previous) + current + 1
    }

    func reset() {
        previousCounters.removeAll()
        lastSampleTime = nil
    }

    func readInterfaceCounters() -> [String: (inBytes: UInt64, outBytes: UInt64)] {
        var result: [String: (UInt64, UInt64)] = [:]
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else { return result }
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

        guard let prevTime = lastSampleTime else { return (0, 0, 0, 0) }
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

    func reset() { hasCpuBaseline = false }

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
        guard kr == KERN_SUCCESS, let info = cpuInfo else { return 0 }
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
        guard kr == KERN_SUCCESS else { return (0, total) }

        let usedPages = UInt64(stats.active_count)
            + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        return (min(total, usedPages * UInt64(pageSize)), total)
    }
}

// MARK: - Critical macOS System Safety Guard

enum SystemSafetyGuard {
    private static let criticalProcessNames: Set<String> = [
        "kernel_task", "launchd", "windowserver", "loginwindow", "dock", "finder",
        "systemuiserver", "controlcenter", "notificationcenter", "coreaudiod",
        "bluetoothd", "airportd", "configd", "mdnsresponder", "opendirectoryd",
        "securityd", "syspolicyd", "trustd", "tccd", "diskarbitrationd",
        "fseventsd", "logd", "powerd", "thermald", "hidd", "distnoted",
        "cfprefsd", "usereventagent", "apsd", "usbmuxd", "runningboardd",
        "dasd", "notifyd", "coreservicesuiagent", "mds", "mds_stores",
        "spotlight", "watchdogd", "kernelmanagerd", "endpointsecurityd",
        "amfid", "authd", "coreduetd", "wifid", "nesessionmanager", "nehelper",
        "syslogd", "aslmanager", "auditd", "sandboxd", "reportcrash",
        "macnetspeed"
    ]

    static func isProtectedSystemTarget(
        displayName: String,
        bundlePath: String?,
        execPath: String?,
        pids: [Int32]
    ) -> Bool {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        if pids.contains(selfPid) { return true }
        if pids.contains(where: { $0 <= 1 }) { return true }

        let lowerName = displayName.trimmingCharacters(in: .whitespaces).lowercased()
        if criticalProcessNames.contains(lowerName) { return true }

        if let bp = bundlePath {
            if bp.hasPrefix("/System/Library/CoreServices/") { return true }
            if bp.hasPrefix("/System/Library/PrivateFrameworks/") { return true }
            if bp.hasPrefix("/System/Library/Frameworks/") { return true }
            // Normal user-facing apps in /System/Applications/ (Safari, Music, Notes, etc.) are allowed
            return false
        }

        if let ep = execPath {
            if ep.hasPrefix("/System/Library/") || ep.hasPrefix("/usr/libexec/")
                || ep.hasPrefix("/sbin/") || ep.hasPrefix("/usr/sbin/") {
                return true
            }
        }

        return false
    }
}

// MARK: - App Identity, Icon Cache & Thorough Process Killer

struct ResolvedAppInfo {
    let key: String
    let displayName: String
    let bundlePath: String?
    let execPath: String?
}

final class AppIdentityResolver {
    private var cache: [Int32: ResolvedAppInfo] = [:]

    static func pidPath(_ pid: Int32) -> String? {
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        guard pathLen > 0 else { return nil }
        return String(cString: pathBuffer)
    }

    func resolve(pid: Int32, rawName: String) -> ResolvedAppInfo {
        if let cached = cache[pid] { return cached }

        let fullPath = Self.pidPath(pid)
        var resolved: ResolvedAppInfo?

        if let fullPath = fullPath {
            if let appRange = fullPath.range(of: ".app/") {
                let bundlePath = String(fullPath[..<appRange.upperBound].dropLast())
                let bundleURL = URL(fileURLWithPath: bundlePath)
                let bundleName = FileManager.default.displayName(atPath: bundlePath)
                    .replacingOccurrences(of: ".app", with: "")
                let finalName = bundleName.isEmpty ? bundleURL.deletingPathExtension().lastPathComponent : bundleName
                resolved = ResolvedAppInfo(
                    key: bundlePath,
                    displayName: finalName,
                    bundlePath: bundlePath,
                    execPath: fullPath
                )
            } else {
                let execName = URL(fileURLWithPath: fullPath).lastPathComponent
                let display = execName.isEmpty ? rawName : execName
                resolved = ResolvedAppInfo(
                    key: "proc:\(fullPath)",
                    displayName: display,
                    bundlePath: nil,
                    execPath: fullPath
                )
            }
        }

        if resolved == nil {
            if let running = NSRunningApplication(processIdentifier: pid) {
                if let bundleURL = running.bundleURL {
                    let name = running.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
                    resolved = ResolvedAppInfo(
                        key: bundleURL.path,
                        displayName: name,
                        bundlePath: bundleURL.path,
                        execPath: running.executableURL?.path
                    )
                } else if let name = running.localizedName, !name.isEmpty {
                    resolved = ResolvedAppInfo(
                        key: "proc:\(name)",
                        displayName: name,
                        bundlePath: nil,
                        execPath: running.executableURL?.path
                    )
                }
            }
        }

        let cleanRaw = URL(fileURLWithPath: rawName).lastPathComponent
        let fallbackName = cleanRaw.isEmpty ? rawName : cleanRaw
        let finalInfo = resolved ?? ResolvedAppInfo(
            key: "proc:\(fallbackName)",
            displayName: fallbackName,
            bundlePath: nil,
            execPath: fullPath
        )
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

    private static let avatarColors: [NSColor] = [
        NSColor(calibratedRed: 0.23, green: 0.51, blue: 0.96, alpha: 1.0),
        NSColor(calibratedRed: 0.06, green: 0.73, blue: 0.51, alpha: 1.0),
        NSColor(calibratedRed: 0.55, green: 0.36, blue: 0.96, alpha: 1.0),
        NSColor(calibratedRed: 0.98, green: 0.45, blue: 0.09, alpha: 1.0),
        NSColor(calibratedRed: 0.08, green: 0.72, blue: 0.65, alpha: 1.0),
        NSColor(calibratedRed: 0.93, green: 0.28, blue: 0.60, alpha: 1.0)
    ]

    func icon(key: String, bundlePath: String?, size: CGFloat = 24, displayName: String? = nil) -> NSImage {
        let label = (displayName ?? URL(fileURLWithPath: key).lastPathComponent).trimmingCharacters(in: .whitespacesAndNewlines)
        let cacheKey = "\(key)|\(label)@\(Int(size))"
        if let cached = cache[cacheKey] { return cached }

        let img: NSImage
        if let bundlePath = bundlePath, FileManager.default.fileExists(atPath: bundlePath) {
            let raw = NSWorkspace.shared.icon(forFile: bundlePath)
            let resized = (raw.copy() as? NSImage) ?? raw
            resized.size = NSSize(width: size, height: size)
            img = resized
        } else {
            img = Self.makeInitialsAvatar(name: label.isEmpty ? "?" : label, size: size)
        }
        cache[cacheKey] = img
        return img
    }

    private static func makeInitialsAvatar(name: String, size: CGFloat) -> NSImage {
        let parts = name.components(separatedBy: CharacterSet(charactersIn: " -_.")).filter { !$0.isEmpty }
        let initials: String
        if parts.count >= 2, let c1 = parts[0].first, let c2 = parts[1].first {
            initials = "\(c1)\(c2)".uppercased()
        } else if let c1 = name.first {
            initials = String(c1).uppercased()
        } else {
            initials = "?"
        }

        var hash: UInt32 = 2166136261
        for b in name.lowercased().utf8 {
            hash ^= UInt32(b)
            hash = hash &* 16777619
        }
        let hue = avatarColors[Int(hash) % avatarColors.count]

        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        let rect = NSRect(x: 0.5, y: 0.5, width: size - 1, height: size - 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6.5, yRadius: 6.5)
        hue.withAlphaComponent(0.20).setFill()
        path.fill()
        hue.withAlphaComponent(0.36).setStroke()
        path.lineWidth = 1.0
        path.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: initials.count > 1 ? size * 0.39 : size * 0.46, weight: .semibold),
            .foregroundColor: hue
        ]
        let str = NSAttributedString(string: initials, attributes: attrs)
        let strSize = str.size()
        str.draw(at: NSPoint(x: (size - strSize.width) / 2.0, y: (size - strSize.height) / 2.0))
        image.unlockFocus()
        return image
    }
}

struct AppTarget {
    let key: String
    let displayName: String
    let bundlePath: String?
    let execPath: String?
    let pids: [Int32]

    var isProtectedSystem: Bool {
        SystemSafetyGuard.isProtectedSystemTarget(
            displayName: displayName,
            bundlePath: bundlePath,
            execPath: execPath,
            pids: pids
        )
    }

    var canBlock: Bool {
        !isProtectedSystem && (bundlePath != nil || execPath != nil || !pids.isEmpty)
    }

    var canClose: Bool {
        !isProtectedSystem && !pids.isEmpty
    }

    var canControl: Bool {
        canBlock || canClose
    }
}

enum AppTerminator {
    /// Finds EVERY running PID belonging to this app (main app + all helpers/renderers/subprocesses).
    static func collectAllMatchingPIDs(bundlePath: String?, execPath: String?, displayName: String, seedPids: [Int32]) -> Set<Int32> {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        var matched = Set<Int32>()

        for pid in seedPids where pid > 1 && pid != selfPid {
            matched.insert(pid)
        }

        if let bp = bundlePath {
            for running in NSWorkspace.shared.runningApplications {
                let pid = running.processIdentifier
                if pid <= 1 || pid == selfPid { continue }
                if running.bundleURL?.path == bp {
                    matched.insert(pid)
                } else if let exec = running.executableURL?.path, exec.hasPrefix(bp + "/") {
                    matched.insert(pid)
                }
            }
        }

        if let psOut = SessionMonitorEngine.runCommand("/bin/ps", arguments: ["-axo", "pid=,comm="]) {
            let bundlePrefix = bundlePath.map { $0 + "/" }
            for rawLine in psOut.components(separatedBy: .newlines) {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }
                let parts = trimmed.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
                guard parts.count >= 2, let pid = Int32(parts[0]), pid > 1, pid != selfPid else { continue }

                let comm = String(parts[1]).trimmingCharacters(in: .whitespaces)
                let resolvedPath = AppIdentityResolver.pidPath(pid) ?? comm

                if let bp = bundlePath, let prefix = bundlePrefix {
                    if resolvedPath.hasPrefix(prefix) || comm.hasPrefix(prefix) || resolvedPath == bp {
                        matched.insert(pid)
                    }
                } else if let ep = execPath, !ep.isEmpty {
                    if resolvedPath == ep {
                        matched.insert(pid)
                    }
                } else {
                    let base = URL(fileURLWithPath: resolvedPath).lastPathComponent
                    if base == displayName {
                        matched.insert(pid)
                    }
                }
            }
        }

        return matched
    }

    /// Thoroughly terminates ALL processes of an app (graceful SIGTERM first, then automatic SIGKILL escalation for stubborn apps like Zalo/Electron).
    static func terminateAll(
        bundlePath: String?,
        execPath: String?,
        displayName: String,
        seedPids: [Int32],
        completion: (() -> Void)? = nil
    ) {
        guard !SystemSafetyGuard.isProtectedSystemTarget(
            displayName: displayName,
            bundlePath: bundlePath,
            execPath: execPath,
            pids: seedPids
        ) else {
            completion?()
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let pids = collectAllMatchingPIDs(
                bundlePath: bundlePath,
                execPath: execPath,
                displayName: displayName,
                seedPids: seedPids
            )

            // Phase 1: Graceful termination via NSRunningApplication + SIGTERM on all PIDs
            for pid in pids {
                if let running = NSRunningApplication(processIdentifier: pid) {
                    running.terminate()
                }
                _ = Darwin.kill(pid, SIGTERM)
            }

            // Wait briefly for clean exit, then force-kill ANY surviving process (solves Zalo/Electron minimize-on-quit & stubborn helpers)
            usleep(350_000)

            let surviving = collectAllMatchingPIDs(
                bundlePath: bundlePath,
                execPath: execPath,
                displayName: displayName,
                seedPids: Array(pids)
            )
            for pid in surviving {
                if Darwin.kill(pid, 0) == 0 {
                    if let running = NSRunningApplication(processIdentifier: pid) {
                        running.forceTerminate()
                    }
                    _ = Darwin.kill(pid, SIGKILL)
                }
            }

            usleep(120_000)
            if let completion = completion {
                DispatchQueue.main.async(execute: completion)
            }
        }
    }
}

// MARK: - Thorough App Network Blocker (Kernel Seatbelt IP/DNS Isolation + Fail-Closed Strict Enforcement)

enum BlockEnforcementMode: String, Codable {
    case sandboxIPDeny = "sandbox"
    case proxyFirewallFallback = "restricted" // Legacy persisted value from 1.4.1; auto-migrated on load
    case strictProcessBlock = "strict"
}

struct BlockedAppRecord: Codable, Equatable {
    let key: String
    let displayName: String
    let bundlePath: String?
    let execPath: String?
    let blockedAt: Date
    var mode: BlockEnforcementMode
}

private struct SandboxedPidToken: Codable, Hashable {
    let pid: Int32
    let startSec: Int64
}

final class AppNetworkBlocker {
    static let shared = AppNetworkBlocker()

    /// Kernel Seatbelt profile that denies 100% of external IPv4/IPv6 TCP/UDP/QUIC traffic and
    /// system DNS (`mDNSResponder`), while keeping Unix/XPC and loopback (`localhost:*`) IPC working
    /// so offline GUI apps don't crash. Verified directly by `--selftest` on macOS.
    static let ipDenySandboxProfile = """
    (version 1)
    (allow default)
    (deny network-outbound (remote ip))
    (deny network-inbound (local ip))
    (deny network-bind (local ip))
    (deny network-outbound (literal "/private/var/run/mDNSResponder"))
    (allow network-outbound (remote ip "localhost:*"))
    (allow network-inbound (local ip "localhost:*"))
    (allow network-bind (local ip "localhost:*"))
    """

    /// Extra proxy env hints (defense-in-depth alongside kernel Seatbelt IP deny; NEVER relied on alone).
    static let blackholeProxyEnv: [String: String] = [
        "http_proxy": "http://127.0.0.1:9",
        "https_proxy": "http://127.0.0.1:9",
        "HTTP_PROXY": "http://127.0.0.1:9",
        "HTTPS_PROXY": "http://127.0.0.1:9",
        "ALL_PROXY": "socks5://127.0.0.1:9",
        "all_proxy": "socks5://127.0.0.1:9",
        "NO_PROXY": "localhost,127.0.0.1,::1",
        "no_proxy": "localhost,127.0.0.1,::1"
    ]

    private static let persistedPidsKey = "MacNetspeed.sandboxedPidTokens.v1"

    private let lock = NSLock()
    private var records: [String: BlockedAppRecord] = [:]
    private var sandboxedTokens: [Int32: Int64] = [:] // pid -> process start timestamp (sec)
    private var swappingKeys: Set<String> = []
    private var launchObserver: NSObjectProtocol?
    var onBlockedListChanged: (() -> Void)?

    func setDebugRecordsForCapture(_ list: [BlockedAppRecord]) {
        lock.lock()
        records.removeAll()
        for item in list { records[item.key] = item }
        lock.unlock()
    }

    private init() {
        loadPersistedSandboxedPids()
        loadFromSettings()
    }

    func startLaunchGuard() {
        guard launchObserver == nil else { return }
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self.handleLaunchedApp(app)
        }
    }

    func blockedRecords() -> [BlockedAppRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records.values.sorted { $0.blockedAt > $1.blockedAt }
    }

    func isBlocked(key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if records[key] != nil { return true }
        let stdKey = Self.normalizePath(key)
        return records.values.contains { rec in
            Self.normalizePath(rec.key) == stdKey
                || (rec.bundlePath != nil && Self.normalizePath(rec.bundlePath!) == stdKey)
        }
    }

    private static func normalizePath(_ path: String) -> String {
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path).standardizedFileURL.path
        }
        return path
    }

    /// Detects apps signed with `com.apple.security.app-sandbox = true` (e.g. Mac App Store apps).
    /// macOS kernel forbids nesting `sandbox-exec` inside Apple App Sandbox, so those apps must
    /// fail closed to strict process blocking rather than silently running with full internet.
    static func hasAppleAppSandbox(bundlePath: String) -> Bool {
        let proc = Process()
        let outPipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = ["-d", "--entitlements", "-", "--xml", bundlePath]
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let xml = String(data: data, encoding: .utf8),
                  let range = xml.range(of: "com.apple.security.app-sandbox") else {
                return false
            }
            let tail = xml[range.upperBound...].prefix(96)
            return tail.contains("<true/>") || tail.contains("<true />")
        } catch {
            return false
        }
    }

    /// Detects Electron / Chromium-based apps whose internal helper sandbox conflicts with outer `sandbox-exec`.
    /// Passing `--no-sandbox` disables Chromium's nested inner sandbox while keeping our outer Seatbelt
    /// kernel IP/DNS deny sandbox strictly enforced across the entire process tree.
    static func extraOfflineLaunchArgs(bundlePath: String) -> [String] {
        let frameworksDir = (bundlePath as NSString).appendingPathComponent("Contents/Frameworks")
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: frameworksDir) else {
            return []
        }
        let lowered = items.map { $0.lowercased() }
        let isChromiumOrElectron = lowered.contains { name in
            name.contains("electron framework")
                || name.contains("chromium framework")
                || name.contains("chrome framework")
                || name.contains("brave browser framework")
                || name.contains("edge framework")
                || name.contains("opera framework")
        }
        return isChromiumOrElectron ? ["--no-sandbox"] : []
    }

    private static func bsdInfo(of pid: Int32) -> proc_bsdinfo? {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let res = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        return res == size ? info : nil
    }

    private static func parentPid(of pid: Int32) -> Int32 {
        guard let info = bsdInfo(of: pid) else { return 0 }
        return Int32(info.pbi_ppid)
    }

    private static func startSec(of pid: Int32) -> Int64? {
        guard let info = bsdInfo(of: pid) else { return nil }
        return Int64(info.pbi_start_tvsec)
    }

    /// Returns true ONLY if `pid` was spawned inside our Seatbelt IP-deny sandbox (or is a direct
    /// descendant of one of our sandboxed PIDs or currently spawned directly by MacNetspeed).
    private func isProcessInOurSandboxLocked(_ pid: Int32) -> Bool {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        var cur = pid
        for _ in 0..<16 {
            if cur <= 1 { return false }
            if let expectedStart = sandboxedTokens[cur] {
                if let actualStart = Self.startSec(of: cur), actualStart == expectedStart {
                    return true
                } else {
                    sandboxedTokens.removeValue(forKey: cur)
                }
            }
            guard let info = Self.bsdInfo(of: cur) else { return false }
            let ppid = Int32(info.pbi_ppid)
            if ppid == selfPid { return true }
            if ppid == cur { return false }
            cur = ppid
        }
        return false
    }

    private func registerSandboxedPidLocked(_ pid: Int32) {
        if let st = Self.startSec(of: pid) {
            sandboxedTokens[pid] = st
            persistSandboxedPidsLocked()
        }
    }

    private func pruneDeadSandboxedPidsLocked() {
        var changed = false
        for (pid, expectedStart) in Array(sandboxedTokens) {
            if let actualStart = Self.startSec(of: pid), actualStart == expectedStart {
                continue
            }
            sandboxedTokens.removeValue(forKey: pid)
            changed = true
        }
        if changed {
            persistSandboxedPidsLocked()
        }
    }

    private func persistSandboxedPidsLocked() {
        let tokens = sandboxedTokens.map { SandboxedPidToken(pid: $0.key, startSec: $0.value) }
        if let data = try? JSONEncoder().encode(tokens) {
            UserDefaults.standard.set(data, forKey: Self.persistedPidsKey)
        }
    }

    private func loadPersistedSandboxedPids() {
        guard let data = UserDefaults.standard.data(forKey: Self.persistedPidsKey),
              let tokens = try? JSONDecoder().decode([SandboxedPidToken].self, from: data) else {
            return
        }
        for tok in tokens {
            if let actualStart = Self.startSec(of: tok.pid), actualStart == tok.startSec {
                sandboxedTokens[tok.pid] = tok.startSec
            }
        }
    }

    private static func mergedBlackholeEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        for (k, v) in blackholeProxyEnv { env[k] = v }
        return env
    }

    private func findBlockedRecordLocked(bundlePath: String) -> BlockedAppRecord? {
        let norm = Self.normalizePath(bundlePath)
        if let direct = records[norm] { return direct }
        if let directRaw = records[bundlePath] { return directRaw }
        return records.values.first { rec in
            if let bp = rec.bundlePath, Self.normalizePath(bp) == norm { return true }
            return Self.normalizePath(rec.key) == norm
        }
    }

    func block(target: AppTarget, completion: (() -> Void)? = nil) {
        guard !target.isProtectedSystem else {
            completion?()
            return
        }

        let initialMode: BlockEnforcementMode
        if let bp = target.bundlePath, !Self.hasAppleAppSandbox(bundlePath: bp) {
            initialMode = .sandboxIPDeny
        } else {
            // Non-GUI daemons and Apple-App-Sandboxed apps fail closed to strict process blocking (0 B/s guaranteed)
            initialMode = .strictProcessBlock
        }

        let record = BlockedAppRecord(
            key: target.key,
            displayName: target.displayName,
            bundlePath: target.bundlePath,
            execPath: target.execPath,
            blockedAt: Date(),
            mode: initialMode
        )

        lock.lock()
        records[target.key] = record
        swappingKeys.insert(target.key)
        lock.unlock()
        saveToSettings()
        notifyChanged()

        // 1. Thoroughly terminate ALL existing unrestricted instances first
        AppTerminator.terminateAll(
            bundlePath: target.bundlePath,
            execPath: target.execPath,
            displayName: target.displayName,
            seedPids: target.pids
        ) { [weak self] in
            guard let self = self else { return }
            if initialMode == .sandboxIPDeny, let bp = target.bundlePath {
                // 2. Relaunch inside kernel Seatbelt IP/DNS-denied sandbox (fails closed to strictProcessBlock on error)
                self.launchAppInNetworkDeniedSandbox(bundlePath: bp, key: target.key, activate: false) {
                    self.lock.lock()
                    self.swappingKeys.remove(target.key)
                    self.lock.unlock()
                    completion?()
                }
            } else {
                self.lock.lock()
                self.swappingKeys.remove(target.key)
                self.lock.unlock()
                completion?()
            }
        }
    }

    /// Explicitly opens a Seatbelt-isolated GUI app in offline mode (keeps kernel IP/DNS block active).
    func openOffline(key: String, completion: (() -> Void)? = nil) {
        lock.lock()
        let rec = records[key]
        lock.unlock()
        guard let rec = rec, rec.mode == .sandboxIPDeny, let bp = rec.bundlePath else {
            completion?()
            return
        }

        // If already running inside our Seatbelt sandbox, just bring it to front.
        let normBP = Self.normalizePath(bp)
        for app in NSWorkspace.shared.runningApplications {
            if let appPath = app.bundleURL?.path, Self.normalizePath(appPath) == normBP {
                lock.lock()
                let isSandboxed = isProcessInOurSandboxLocked(app.processIdentifier)
                lock.unlock()
                if isSandboxed {
                    DispatchQueue.main.async {
                        app.activate(options: [.activateIgnoringOtherApps])
                        completion?()
                    }
                    return
                }
            }
        }

        lock.lock()
        swappingKeys.insert(rec.key)
        lock.unlock()
        launchAppInNetworkDeniedSandbox(bundlePath: bp, key: rec.key, activate: true) { [weak self] in
            self?.lock.lock()
            self?.swappingKeys.remove(rec.key)
            self?.lock.unlock()
            completion?()
        }
    }

    func unblock(key: String, completion: (() -> Void)? = nil) {
        lock.lock()
        guard let removed = records.removeValue(forKey: key) else {
            lock.unlock()
            completion?()
            return
        }
        swappingKeys.remove(key)
        lock.unlock()
        saveToSettings()
        notifyChanged()

        // Terminate sandboxed/blocked instance and relaunch normally with full network restored
        AppTerminator.terminateAll(
            bundlePath: removed.bundlePath,
            execPath: removed.execPath,
            displayName: removed.displayName,
            seedPids: []
        ) { [weak self] in
            if let self = self {
                self.lock.lock()
                self.pruneDeadSandboxedPidsLocked()
                self.lock.unlock()
            }
            if let bp = removed.bundlePath {
                let url = URL(fileURLWithPath: bp)
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in
                    DispatchQueue.main.async { completion?() }
                }
            } else {
                completion?()
            }
        }
    }

    /// Continuous enforcement on every poll tick: catches ALL unsandboxed PIDs of ANY blocked app
    /// (including background helpers, LaunchAgents, and apps already running before MacNetspeed started).
    /// Sandboxed GUI instances launched by MacNetspeed remain untouched and usable offline.
    func enforceStrictBlocksIfNeeded() {
        lock.lock()
        pruneDeadSandboxedPidsLocked()
        let allRecords = Array(records.values)
        let activeSwaps = swappingKeys
        lock.unlock()
        guard !allRecords.isEmpty else { return }

        for rec in allRecords {
            if activeSwaps.contains(rec.key) { continue }

            let livePids = AppTerminator.collectAllMatchingPIDs(
                bundlePath: rec.bundlePath,
                execPath: rec.execPath,
                displayName: rec.displayName,
                seedPids: []
            )
            if livePids.isEmpty { continue }

            var unsandboxedPids: [Int32] = []
            lock.lock()
            for pid in livePids {
                if rec.mode == .sandboxIPDeny && isProcessInOurSandboxLocked(pid) {
                    continue
                }
                unsandboxedPids.append(pid)
            }
            lock.unlock()

            guard !unsandboxedPids.isEmpty else { continue }

            if rec.mode == .sandboxIPDeny, let bp = rec.bundlePath {
                // Swap leaked/unsandboxed instance into kernel Seatbelt IP-deny sandbox
                lock.lock()
                if swappingKeys.contains(rec.key) {
                    lock.unlock()
                    continue
                }
                swappingKeys.insert(rec.key)
                lock.unlock()

                AppTerminator.terminateAll(
                    bundlePath: rec.bundlePath,
                    execPath: rec.execPath,
                    displayName: rec.displayName,
                    seedPids: unsandboxedPids
                ) { [weak self] in
                    guard let self = self else { return }
                    self.launchAppInNetworkDeniedSandbox(bundlePath: bp, key: rec.key, activate: false) {
                        self.lock.lock()
                        self.swappingKeys.remove(rec.key)
                        self.lock.unlock()
                    }
                }
            } else {
                // Strict process block: terminate all matching PIDs immediately
                for pid in unsandboxedPids {
                    if let running = NSRunningApplication(processIdentifier: pid) {
                        running.terminate()
                    }
                    _ = Darwin.kill(pid, SIGTERM)
                }
                usleep(200_000)
                for pid in unsandboxedPids where Darwin.kill(pid, 0) == 0 {
                    if let running = NSRunningApplication(processIdentifier: pid) {
                        running.forceTerminate()
                    }
                    _ = Darwin.kill(pid, SIGKILL)
                }
            }
        }
    }

    private func handleLaunchedApp(_ app: NSRunningApplication) {
        guard let bundlePath = app.bundleURL?.path else { return }
        let pid = app.processIdentifier

        lock.lock()
        guard let blockedRecord = findBlockedRecordLocked(bundlePath: bundlePath) else {
            lock.unlock()
            return
        }
        if blockedRecord.mode == .sandboxIPDeny && isProcessInOurSandboxLocked(pid) {
            registerSandboxedPidLocked(pid)
            lock.unlock()
            return
        }
        if swappingKeys.contains(blockedRecord.key) {
            lock.unlock()
            return
        }
        swappingKeys.insert(blockedRecord.key)
        lock.unlock()

        if blockedRecord.mode == .strictProcessBlock {
            // Strict block (e.g. Apple-Sandboxed app): terminate cleanly without spawning nested sandbox crash
            app.terminate()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                usleep(300_000)
                if Darwin.kill(pid, 0) == 0 {
                    app.forceTerminate()
                    _ = Darwin.kill(pid, SIGKILL)
                }
                self?.lock.lock()
                self?.swappingKeys.remove(blockedRecord.key)
                self?.lock.unlock()
            }
            return
        }

        // User reopened an IP-blocked app normally from Finder/Dock/Spotlight — swap into kernel IP-deny sandbox
        AppTerminator.terminateAll(
            bundlePath: bundlePath,
            execPath: blockedRecord.execPath,
            displayName: blockedRecord.displayName,
            seedPids: [pid]
        ) { [weak self] in
            guard let self = self else { return }
            self.launchAppInNetworkDeniedSandbox(bundlePath: bundlePath, key: blockedRecord.key, activate: true) {
                self.lock.lock()
                self.swappingKeys.remove(blockedRecord.key)
                self.lock.unlock()
            }
        }
    }

    private func launchAppInNetworkDeniedSandbox(bundlePath: String, key: String, activate: Bool, completion: (() -> Void)?) {
        guard let bundle = Bundle(path: bundlePath),
              let execURL = bundle.executableURL else {
            markMode(.strictProcessBlock, forKey: key)
            completion?()
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            // Wait up to 1.2s for any lingering old PIDs of this bundle to fully exit before spawning
            for _ in 0..<8 {
                let remaining = AppTerminator.collectAllMatchingPIDs(
                    bundlePath: bundlePath,
                    execPath: execURL.path,
                    displayName: bundle.bundleURL.deletingPathExtension().lastPathComponent,
                    seedPids: []
                )
                if remaining.isEmpty { break }
                usleep(150_000)
            }

            let extraArgs = Self.extraOfflineLaunchArgs(bundlePath: bundlePath)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            proc.arguments = ["-p", Self.ipDenySandboxProfile, execURL.path] + extraArgs
            proc.environment = Self.mergedBlackholeEnvironment()
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice

            var launchedOK = false
            do {
                try proc.run()
                let pid = proc.processIdentifier
                self.lock.lock()
                self.registerSandboxedPidLocked(pid)
                self.lock.unlock()

                // Verify the sandboxed process didn't immediately crash or exit with error
                usleep(700_000)
                if proc.isRunning {
                    launchedOK = true
                    if activate {
                        DispatchQueue.main.async {
                            NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateIgnoringOtherApps])
                        }
                    }
                } else if proc.terminationStatus == 0 {
                    // Check if a sandboxed child survived (some launchers fork & exit 0)
                    let survivors = AppTerminator.collectAllMatchingPIDs(
                        bundlePath: bundlePath,
                        execPath: execURL.path,
                        displayName: bundle.bundleURL.deletingPathExtension().lastPathComponent,
                        seedPids: []
                    )
                    self.lock.lock()
                    launchedOK = survivors.contains { self.isProcessInOurSandboxLocked($0) }
                    self.lock.unlock()
                }
            } catch {
                launchedOK = false
            }

            if !launchedOK {
                // FAIL CLOSED: never reopen unsandboxed with full internet! Keep app strictly blocked (0 B/s).
                self.markMode(.strictProcessBlock, forKey: key)
                AppTerminator.terminateAll(
                    bundlePath: bundlePath,
                    execPath: execURL.path,
                    displayName: bundle.bundleURL.deletingPathExtension().lastPathComponent,
                    seedPids: [],
                    completion: completion
                )
                return
            }

            if let completion = completion {
                DispatchQueue.main.async(execute: completion)
            }
        }
    }

    private func markMode(_ mode: BlockEnforcementMode, forKey key: String) {
        lock.lock()
        if var rec = records[key] {
            rec.mode = mode
            records[key] = rec
        }
        lock.unlock()
        saveToSettings()
        notifyChanged()
    }

    private func notifyChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.onBlockedListChanged?()
        }
    }

    private func loadFromSettings() {
        guard let data = Settings.shared.loadBlockedAppsData(),
              let list = try? JSONDecoder().decode([BlockedAppRecord].self, from: data) else {
            return
        }
        var migrated = false
        for var item in list {
            // Migrate legacy ineffective 1.4.1 `proxyFirewallFallback` ("restricted") records to real blocking
            if item.mode == .proxyFirewallFallback {
                if let bp = item.bundlePath, !Self.hasAppleAppSandbox(bundlePath: bp) {
                    item.mode = .sandboxIPDeny
                } else {
                    item.mode = .strictProcessBlock
                }
                migrated = true
            }
            records[item.key] = item
        }
        if migrated {
            saveToSettings()
        }
    }

    private func saveToSettings() {
        lock.lock()
        let list = Array(records.values)
        lock.unlock()
        if let data = try? JSONEncoder().encode(list) {
            Settings.shared.saveBlockedAppsData(data)
        }
    }
}

// MARK: - Session Monitor Models & Engine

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

struct AppEnergyEntry {
    let target: AppTarget
    let energyImpact: Double
    let peakImpact: Double
    let cpuPercent: Double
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
    let battery: BatteryStatus
    let fan: FanTelemetrySnapshot
    let gpu: MacGpuSnapshot
    let disk: MacDiskSnapshot
    let thermals: [MacThermalZoneItem]
    let connections: [MacConnectionEntry]
    let netSparkline: [Double]
    let cpuSparkline: [Double]
    let gpuSparkline: [Double]
    let ramSparkline: [Double]
    let diskReadSparkline: [Double]
    let diskWriteSparkline: [Double]
    let batteryPercentHistory: [Double]
    let batteryWattsHistory: [Double]
    let fanRpmHistory: [Double]
    let cpuTempHistory: [Double]
    let networkApps: [AppNetworkEntry]
    let cpuApps: [AppCPUEntry]
    let ramApps: [AppRAMEntry]
    let energyApps: [AppEnergyEntry]
    let ping: PingSnapshot
    let wifi: MacWifiSnapshot
    let dailyUsage: [DailyUsagePoint]
    let monthlyUsedBytes: UInt64
    let appleSilicon: AppleSiliconTelemetry
    let ioReport: IOReportPowerAndFreq
    let nvmeSmart: NvmeSmartDetails?
    let diskApps: [AppDiskEntry]
    let vpnWifi: VpnAndWifiExtras
    let bluetoothBatteries: [BluetoothBatteryItem]
    let thermalThrottle: ThermalThrottleStatus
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

    private let maxSparklinePoints = 36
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
    private var peakEnergyByKey: [String: Double] = [:]

    private var sessionSysDownBytes: UInt64 = 0
    private var sessionSysUpBytes: UInt64 = 0
    private var liveSysDownBps: Double = 0
    private var liveSysUpBps: Double = 0
    private var liveSysCpu: Double = 0
    private var peakSysCpu: Double = 0
    private var liveSysRamUsed: UInt64 = 0
    private var liveSysRamTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    private var peakSysRam: UInt64 = 0
    private var latestBattery: BatteryStatus = BatteryMonitor.read()

    private var netHistory: [Double] = Array(repeating: 0, count: 2)
    private var cpuHistory: [Double] = Array(repeating: 0, count: 2)
    private var ramHistory: [Double] = Array(repeating: 0, count: 2)
    private var batteryPctHistory: [Double] = []
    private var batteryWattHistory: [Double] = []
    private var fanRpmHistory: [Double] = [0, 0]
    private var cpuTempHistory: [Double] = [0, 0]
    private var gpuHistory: [Double] = [0, 0]
    private var diskReadHistory: [Double] = [0, 0]
    private var diskWriteHistory: [Double] = [0, 0]
    private var latestGpu: MacGpuSnapshot = .empty
    private var latestDisk: MacDiskSnapshot = .empty
    private var latestThermals: [MacThermalZoneItem] = []
    private var latestConnections: [MacConnectionEntry] = []
    private var lastConnectionsPoll: CFAbsoluteTime = 0
    private var latestWifi: MacWifiSnapshot = .empty
    private var latestAppleSilicon: AppleSiliconTelemetry = .empty
    private var latestIOReport: IOReportPowerAndFreq = .empty
    private var latestNvmeSmart: NvmeSmartDetails? = nil
    private var lastNvmePoll: CFAbsoluteTime = 0
    private var latestDiskApps: [AppDiskEntry] = []
    private var latestVpnWifi: VpnAndWifiExtras = .empty
    private var latestThermalThrottle: ThermalThrottleStatus = .normal
    private var lastWifiPoll: CFAbsoluteTime = 0

    private var latestNetworkApps: [AppNetworkEntry] = []
    private var latestCpuApps: [AppCPUEntry] = []
    private var latestRamApps: [AppRAMEntry] = []
    private var latestEnergyApps: [AppEnergyEntry] = []

    private struct PersistedAppNet: Codable {
        let key: String
        let displayName: String
        let bundlePath: String?
        let execPath: String?
        let sessionDownBytes: UInt64
        let sessionUpBytes: UInt64
    }

    private struct PersistedSessionLog: Codable {
        let startTime: Date
        let sessionSysDownBytes: UInt64
        let sessionSysUpBytes: UInt64
        let peakSysCpu: Double
        let peakSysRam: UInt64
        let peakCpuByKey: [String: Double]
        let peakRamByKey: [String: UInt64]
        let netApps: [PersistedAppNet]
    }

    private var lastPersistTime: CFAbsoluteTime = 0

    private static var logFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("MacNetspeed", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("session_log.json")
    }

    var active: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isActive
    }

    /// Starts session; if `restorePersisted` is true (e.g. "Since app launch" mode), reloads non-expired log from disk.
    func startOrResetSession(restorePersisted: Bool = false, clearDisk: Bool = false, onUpdate: @escaping () -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            if clearDisk {
                try? FileManager.default.removeItem(at: Self.logFileURL)
            }

            var restored: PersistedSessionLog? = nil
            if restorePersisted, !clearDisk,
               let data = try? Data(contentsOf: Self.logFileURL),
               let decoded = try? JSONDecoder().decode(PersistedSessionLog.self, from: data) {
                let retention = Settings.shared.logRetention.seconds
                if retention == 0 || Date().timeIntervalSince(decoded.startTime) < retention {
                    restored = decoded
                } else {
                    try? FileManager.default.removeItem(at: Self.logFileURL)
                }
            }

            self.lock.lock()
            self.isActive = true
            self.hasNetBaseline = false
            self.hasInitialized = false
            self.prevNetByPid.removeAll()
            self.netSessionsByKey.removeAll()
            self.peakCpuByKey.removeAll()
            self.peakRamByKey.removeAll()
            self.liveSysDownBps = 0
            self.liveSysUpBps = 0
            self.liveSysCpu = 0
            self.netHistory = [0, 0]
            self.cpuHistory = [0, 0]
            self.ramHistory = [0, 0]
            self.latestNetworkApps.removeAll()
            self.latestCpuApps.removeAll()
            self.latestRamApps.removeAll()

            if let r = restored {
                self.sessionStartTime = r.startTime
                self.sessionSysDownBytes = r.sessionSysDownBytes
                self.sessionSysUpBytes = r.sessionSysUpBytes
                self.peakSysCpu = r.peakSysCpu
                self.peakSysRam = r.peakSysRam
                self.peakCpuByKey = r.peakCpuByKey
                self.peakRamByKey = r.peakRamByKey
                for item in r.netApps {
                    let info = ResolvedAppInfo(
                        key: item.key,
                        displayName: item.displayName,
                        bundlePath: item.bundlePath,
                        execPath: item.execPath
                    )
                    self.netSessionsByKey[item.key] = AppNetSession(
                        info: info,
                        pids: [],
                        sessionDownBytes: item.sessionDownBytes,
                        sessionUpBytes: item.sessionUpBytes,
                        liveDownBps: 0,
                        liveUpBps: 0
                    )
                }
            } else {
                self.sessionStartTime = Date()
                self.sessionSysDownBytes = 0
                self.sessionSysUpBytes = 0
                self.peakSysCpu = 0
                self.peakSysRam = 0
            }
            self.lock.unlock()

            self.resourceSampler.reset()
            self.sysNetSessionSampler.reset()
            _ = self.resourceSampler.sampleCPUUsagePercent()
            _ = self.sysNetSessionSampler.sample()
            self.pollNowInternal(onUpdate: onUpdate)
        }
    }

    func persistNowIfNeeded(force: Bool = false) {
        guard Settings.shared.trackingMode == .sinceAppLaunch else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastPersistTime) < 25.0 { return }
        lastPersistTime = now

        lock.lock()
        let payload = PersistedSessionLog(
            startTime: sessionStartTime,
            sessionSysDownBytes: sessionSysDownBytes,
            sessionSysUpBytes: sessionSysUpBytes,
            peakSysCpu: peakSysCpu,
            peakSysRam: peakSysRam,
            peakCpuByKey: peakCpuByKey,
            peakRamByKey: peakRamByKey,
            netApps: netSessionsByKey.values.map { s in
                PersistedAppNet(
                    key: s.info.key,
                    displayName: s.info.displayName,
                    bundlePath: s.info.bundlePath,
                    execPath: s.info.execPath,
                    sessionDownBytes: s.sessionDownBytes,
                    sessionUpBytes: s.sessionUpBytes
                )
            }
        )
        lock.unlock()

        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: Self.logFileURL, options: .atomic)
        }
    }

    func checkLogRetentionExpiry() {
        let retention = Settings.shared.logRetention.seconds
        guard retention > 0 else { return }
        lock.lock()
        let expired = Date().timeIntervalSince(sessionStartTime) >= retention
        if expired {
            sessionStartTime = Date()
            sessionSysDownBytes = 0
            sessionSysUpBytes = 0
            peakSysCpu = 0
            peakSysRam = 0
            netSessionsByKey.removeAll()
            peakCpuByKey.removeAll()
            peakRamByKey.removeAll()
            latestNetworkApps.removeAll()
            netHistory = [0, 0]
            cpuHistory = [0, 0]
            ramHistory = [0, 0]
        }
        lock.unlock()
        if expired {
            try? FileManager.default.removeItem(at: Self.logFileURL)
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
            let running = self.isActive
            let busy = self.isPolling
            if !running || busy {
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
        latestEnergyApps.removeAll { $0.target.key == key }
        lock.unlock()
    }

    var debugOverrideSnapshot: SessionMonitorSnapshot?

    func snapshot() -> SessionMonitorSnapshot {
        lock.lock()
        defer { lock.unlock() }
        if let overrideSnap = debugOverrideSnapshot {
            return overrideSnap
        }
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
            battery: latestBattery,
            fan: FanControlEngine.shared.snapshot(),
            gpu: latestGpu,
            disk: latestDisk,
            thermals: latestThermals,
            connections: latestConnections,
            netSparkline: netHistory,
            cpuSparkline: cpuHistory,
            gpuSparkline: gpuHistory,
            ramSparkline: ramHistory,
            diskReadSparkline: diskReadHistory,
            diskWriteSparkline: diskWriteHistory,
            batteryPercentHistory: batteryPctHistory,
            batteryWattsHistory: batteryWattHistory,
            fanRpmHistory: fanRpmHistory,
            cpuTempHistory: cpuTempHistory,
            networkApps: latestNetworkApps,
            cpuApps: latestCpuApps,
            ramApps: latestRamApps,
            energyApps: latestEnergyApps,
            ping: PingMonitor.shared.snapshot(),
            wifi: latestWifi,
            dailyUsage: DailyDataUsageStore.shared.last7Days(),
            monthlyUsedBytes: DailyDataUsageStore.shared.monthlyTotalBytes(),
            appleSilicon: latestAppleSilicon,
            ioReport: latestIOReport,
            nvmeSmart: latestNvmeSmart,
            diskApps: latestDiskApps,
            vpnWifi: latestVpnWifi,
            bluetoothBatteries: BluetoothBatteryMonitor.shared.snapshot(),
            thermalThrottle: latestThermalThrottle
        )
    }

    private func pollNowInternal(onUpdate: @escaping () -> Void) {
        defer {
            lock.lock()
            isPolling = false
            lock.unlock()
        }

        // Check automatic log retention expiry & enforce strict blocks
        checkLogRetentionExpiry()
        AppNetworkBlocker.shared.enforceStrictBlocksIfNeeded()

        let now = CFAbsoluteTimeGetCurrent()
        let sysNet = sysNetSessionSampler.sample()
        let sysCpu = resourceSampler.sampleCPUUsagePercent()
        let sysRam = resourceSampler.sampleMemory()

        // 1. Per-app network via nettop
        let netOutput = Self.runCommand("/usr/bin/nettop", arguments: ["-P", "-L", "1", "-J", "bytes_in,bytes_out", "-x", "-n"])
        var nextNetByPid: [Int32: PidNetSnapshot] = [:]
        var activePids = Set<Int32>()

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
                        deltaIn = row.bytesIn
                        deltaOut = row.bytesOut
                        dt = max(0.5, Settings.shared.samplingInterval)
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

        // 2. Per-app CPU & RAM via ps
        var cpuByKey: [String: (info: ResolvedAppInfo, pids: Set<Int32>, cpu: Double)] = [:]
        var ramByKey: [String: (info: ResolvedAppInfo, pids: Set<Int32>, ram: UInt64)] = [:]
        var livePidsByKey: [String: Set<Int32>] = [:]

        if let psOutput = Self.runCommand("/bin/ps", arguments: ["-axo", "pid=,pcpu=,rss=,comm="]) {
            let psRows = Self.parsePsOutput(psOutput)
            for row in psRows {
                activePids.insert(row.pid)
                let info = resolver.resolve(pid: row.pid, rawName: row.comm)
                livePidsByKey[info.key, default: []].insert(row.pid)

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

        for running in NSWorkspace.shared.runningApplications {
            let pid = running.processIdentifier
            if pid > 1, let bp = running.bundleURL?.path {
                livePidsByKey[bp, default: []].insert(pid)
            }
        }

        resolver.prune(keeping: activePids)

        for (key, entry) in cpuByKey {
            peakCpuByKey[key] = max(peakCpuByKey[key] ?? 0, entry.cpu)
        }
        for (key, entry) in ramByKey {
            peakRamByKey[key] = max(peakRamByKey[key] ?? 0, entry.ram)
        }

        // Keep netSessionsByKey PIDs synced with live running processes (fixes restored & idle apps)
        for key in Array(netSessionsByKey.keys) {
            if var s = netSessionsByKey[key] {
                var merged = livePidsByKey[key] ?? []
                if let bp = s.info.bundlePath, let bpPids = livePidsByKey[bp] {
                    merged.formUnion(bpPids)
                }
                s.pids = merged
                netSessionsByKey[key] = s
            }
        }

        let sortedNetwork = netSessionsByKey.values
            .filter { $0.sessionDownBytes + $0.sessionUpBytes > 0 }
            .map { s in
                AppNetworkEntry(
                    target: AppTarget(
                        key: s.info.key,
                        displayName: s.info.displayName,
                        bundlePath: s.info.bundlePath,
                        execPath: s.info.execPath,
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
                        execPath: entry.info.execPath,
                        pids: Array(entry.pids)
                    ),
                    currentPercent: entry.cpu,
                    peakPercent: peakCpuByKey[entry.info.key] ?? entry.cpu
                )
            }
            .sorted { lhs, rhs in
                if lhs.currentPercent != rhs.currentPercent { return lhs.currentPercent > rhs.currentPercent }
                return lhs.peakPercent > rhs.peakPercent
            }

        let sortedRAM = ramByKey.values
            .map { entry in
                AppRAMEntry(
                    target: AppTarget(
                        key: entry.info.key,
                        displayName: entry.info.displayName,
                        bundlePath: entry.info.bundlePath,
                        execPath: entry.info.execPath,
                        pids: Array(entry.pids)
                    ),
                    currentBytes: entry.ram,
                    peakBytes: peakRamByKey[entry.info.key] ?? entry.ram
                )
            }
            .sorted { lhs, rhs in
                if lhs.currentBytes != rhs.currentBytes { return lhs.currentBytes > rhs.currentBytes }
                return lhs.peakBytes > rhs.peakBytes
            }

        // 3. Per-app Energy Impact (weighted CPU + active network + memory footprint)
        let batStatus = BatteryMonitor.read()
        BatteryChargeLimiter.shared.evaluateAndApply(batteryPercent: batStatus.percent, isPluggedIn: batStatus.isPluggedIn)
        FanControlEngine.shared.pollAndEvaluate(batteryFallbackTempC: batStatus.temperatureC)
        PingMonitor.shared.probeIfNeeded()
        DailyDataUsageStore.shared.recordDelta(downBytes: sysNet.deltaInBytes, upBytes: sysNet.deltaOutBytes)
        let fanSnap = FanControlEngine.shared.snapshot()
        let gpuSnap = MacGpuMonitor.shared.sample()
        let diskSnap = MacDiskMonitor.shared.sample()
        let thermalList = MacThermalAggregator.shared.sample(batteryTempC: batStatus.temperatureC)
        let appleSiSnap = AppleSiliconTelemetrySampler.shared.sample()
        let ioRepSnap = IOReportTelemetryEngine.shared.sample()
        let diskAppList = DiskProcessMonitor.shared.sampleTopApps(limit: 6)
        BluetoothBatteryMonitor.shared.pollIfNeeded()
        let throttleSnap = ThermalThrottleMonitor.shared.sampleIfNeeded()
        var nvmeSnap: NvmeSmartDetails? = nil
        if lastNvmePoll == 0 || (now - lastNvmePoll) >= 60.0 {
            lastNvmePoll = now
            nvmeSnap = MacNvmeSmartReader.readPrimary()
        }
        var wifiSnap: MacWifiSnapshot? = nil
        var vpnWifiSnap: VpnAndWifiExtras? = nil
        if now - lastWifiPoll >= 5.0 {
            lastWifiPoll = now
            wifiSnap = MacWifiMonitor.shared.sample()
            vpnWifiSnap = VpnAndWifiProMonitor.shared.sample()
        }
        var connList: [MacConnectionEntry]? = nil
        if now - lastConnectionsPoll >= 4.0 {
            lastConnectionsPoll = now
            connList = MacConnectionInspector.shared.sample(limit: 36)
        }
        var energyByKey: [String: (info: ResolvedAppInfo, pids: Set<Int32>, cpu: Double, impact: Double)] = [:]
        for (key, entry) in cpuByKey {
            let ramGB = Double(ramByKey[key]?.ram ?? 0) / 1_073_741_824.0
            let netMBps = ((netSessionsByKey[key]?.liveDownBps ?? 0) + (netSessionsByKey[key]?.liveUpBps ?? 0)) / 1_048_576.0
            let impact = entry.cpu + netMBps * 2.5 + ramGB * 0.45
            if impact >= 0.1 {
                energyByKey[key] = (info: entry.info, pids: entry.pids, cpu: entry.cpu, impact: impact)
            }
        }
        for (key, entry) in energyByKey {
            peakEnergyByKey[key] = max(peakEnergyByKey[key] ?? 0, entry.impact)
        }
        let sortedEnergy = energyByKey.values
            .map { entry in
                AppEnergyEntry(
                    target: AppTarget(
                        key: entry.info.key,
                        displayName: entry.info.displayName,
                        bundlePath: entry.info.bundlePath,
                        execPath: entry.info.execPath,
                        pids: Array(entry.pids)
                    ),
                    energyImpact: entry.impact,
                    peakImpact: peakEnergyByKey[entry.info.key] ?? entry.impact,
                    cpuPercent: entry.cpu
                )
            }
            .sorted { lhs, rhs in
                if lhs.energyImpact != rhs.energyImpact { return lhs.energyImpact > rhs.energyImpact }
                return lhs.peakImpact > rhs.peakImpact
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
        latestBattery = batStatus
        latestAppleSilicon = appleSiSnap
        latestIOReport = ioRepSnap
        if let nv = nvmeSnap { latestNvmeSmart = nv }
        latestDiskApps = diskAppList
        latestThermalThrottle = throttleSnap
        if let w = wifiSnap { latestWifi = w }
        if let vw = vpnWifiSnap { latestVpnWifi = vw }

        netHistory.append(sysNet.downloadBytesPerSec + sysNet.uploadBytesPerSec)
        if netHistory.count > maxSparklinePoints { netHistory.removeFirst() }

        cpuHistory.append(sysCpu)
        if cpuHistory.count > maxSparklinePoints { cpuHistory.removeFirst() }

        let ramPct = sysRam.totalBytes > 0 ? (Double(sysRam.usedBytes) / Double(sysRam.totalBytes)) * 100.0 : 0
        ramHistory.append(ramPct)
        if ramHistory.count > maxSparklinePoints { ramHistory.removeFirst() }

        if batStatus.hasBattery {
            let pctVal = Double(batStatus.percent)
            let wattVal = abs(batStatus.primaryPowerWatts)
            if batteryPctHistory.isEmpty {
                batteryPctHistory = [pctVal, pctVal]
                batteryWattHistory = [wattVal, wattVal]
            } else {
                batteryPctHistory.append(pctVal)
                batteryWattHistory.append(wattVal)
                if batteryPctHistory.count > maxSparklinePoints { batteryPctHistory.removeFirst() }
                if batteryWattHistory.count > maxSparklinePoints { batteryWattHistory.removeFirst() }
            }
        }

        let fanRpmVal = Double(fanSnap.fans.map { $0.currentRpm }.max() ?? Int(fanSnap.targetPercent * 45.0))
        fanRpmHistory.append(fanRpmVal)
        if fanRpmHistory.count > maxSparklinePoints { fanRpmHistory.removeFirst() }

        let tempVal = fanSnap.cpuTempC ?? 0
        cpuTempHistory.append(tempVal)
        if cpuTempHistory.count > maxSparklinePoints { cpuTempHistory.removeFirst() }

        latestGpu = gpuSnap
        latestDisk = diskSnap
        latestThermals = thermalList
        if let cl = connList { latestConnections = cl }

        gpuHistory.append(gpuSnap.utilizationPercent)
        if gpuHistory.count > maxSparklinePoints { gpuHistory.removeFirst() }
        diskReadHistory.append(diskSnap.readMBps)
        if diskReadHistory.count > maxSparklinePoints { diskReadHistory.removeFirst() }
        diskWriteHistory.append(diskSnap.writeMBps)
        if diskWriteHistory.count > maxSparklinePoints { diskWriteHistory.removeFirst() }

        latestNetworkApps = Array(sortedNetwork.prefix(40))
        latestCpuApps = Array(sortedCPU.prefix(40))
        latestRamApps = Array(sortedRAM.prefix(40))
        latestEnergyApps = Array(sortedEnergy.prefix(40))
        hasInitialized = true
        lock.unlock()

        persistNowIfNeeded()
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
        guard process.terminationStatus == 0 else { return nil }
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
            if fields.last == "" { fields.removeLast() }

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
            guard parts.count >= 4, let pid = Int32(parts[0]), pid > 0 else { continue }

            let cpuStr = String(parts[1]).replacingOccurrences(of: ",", with: ".")
            let cpu = Double(cpuStr) ?? 0.0
            let rssKB = UInt64(parts[2]) ?? 0
            let comm = String(parts[3]).trimmingCharacters(in: .whitespaces)
            rows.append(PsRow(pid: pid, cpuPercent: cpu, ramBytes: rssKB &* 1024, comm: comm))
        }
        return rows
    }
}

// MARK: - In-App Verified Updater (GitHub Releases + SHA-256 + Bundle Identity)

struct UpdateReleaseInfo {
    let version: String
    let tagName: String
    let dmgURL: URL
    let dmgFileName: String
    let sha256URL: URL?
    let releasePageURL: URL
}

enum UpdateState {
    case idle
    case checking
    case upToDate(current: String)
    case available(UpdateReleaseInfo)
    case downloading
    case installing
    case failed(String)
}

final class AppUpdater {
    static let shared = AppUpdater()

    static var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.2.2"
    }

    private(set) var state: UpdateState = .idle
    var onStateChanged: ((UpdateState) -> Void)?

    static func compareVersions(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(pa.count, pb.count)
        for i in 0..<count {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va > vb ? 1 : -1 }
        }
        return 0
    }

    private func setState(_ newState: UpdateState) {
        DispatchQueue.main.async { [weak self] in
            self?.state = newState
            self?.onStateChanged?(newState)
        }
    }

    func checkForUpdates() {
        setState(.checking)
        let ts = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=50&_t=\(ts)") else {
            setState(.failed("Invalid URL"))
            return
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MacNetspeed/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            if let error = error {
                self.setState(.failed(error.localizedDescription))
                return
            }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let releases = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                self.setState(.failed("HTTP error"))
                return
            }

            var best: UpdateReleaseInfo? = nil
            for rel in releases {
                if (rel["draft"] as? Bool) == true { continue }
                guard let tag = rel["tag_name"] as? String,
                      tag.hasPrefix("macnetspeed-full-v"),
                      let htmlStr = rel["html_url"] as? String,
                      let htmlURL = URL(string: htmlStr),
                      let assets = rel["assets"] as? [[String: Any]] else { continue }

                let ver = String(tag.dropFirst("macnetspeed-full-v".count))
                var dmgURL: URL? = nil
                var dmgName = ""
                var shaURL: URL? = nil

                for asset in assets {
                    guard let name = asset["name"] as? String,
                          let dlStr = asset["browser_download_url"] as? String,
                          let dlURL = URL(string: dlStr) else { continue }
                    if name.hasSuffix("universal.dmg") {
                        dmgURL = dlURL
                        dmgName = name
                    } else if name == "SHA256SUMS" {
                        shaURL = dlURL
                    }
                }

                guard let finalDmgURL = dmgURL else { continue }
                let candidate = UpdateReleaseInfo(
                    version: ver,
                    tagName: tag,
                    dmgURL: finalDmgURL,
                    dmgFileName: dmgName,
                    sha256URL: shaURL,
                    releasePageURL: htmlURL
                )
                if let currentBest = best {
                    if Self.compareVersions(candidate.version, currentBest.version) > 0 {
                        best = candidate
                    }
                } else {
                    best = candidate
                }
            }

            guard let newest = best else {
                self.setState(.upToDate(current: Self.currentVersion))
                return
            }

            if Self.compareVersions(newest.version, Self.currentVersion) > 0 {
                self.setState(.available(newest))
            } else {
                self.setState(.upToDate(current: Self.currentVersion))
            }
        }.resume()
    }

    func downloadAndInstall(_ info: UpdateReleaseInfo) {
        setState(.downloading)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("MacNetspeed-update-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                let dmgPath = tmpDir.appendingPathComponent(info.dmgFileName)

                // 1. Download DMG
                let dmgData = try Data(contentsOf: info.dmgURL)
                try dmgData.write(to: dmgPath)

                // 2. Verify SHA-256 against SHA256SUMS if present
                if let shaURL = info.sha256URL,
                   let shaText = try? String(contentsOf: shaURL, encoding: .utf8) {
                    let expectedLine = shaText.components(separatedBy: .newlines)
                        .first { $0.contains(info.dmgFileName) }
                    if let expectedHash = expectedLine?.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) {
                        let actualOut = SessionMonitorEngine.runCommand("/usr/bin/shasum", arguments: ["-a", "256", dmgPath.path])
                        let actualHash = actualOut?.split(whereSeparator: { $0.isWhitespace }).first.map(String.init)
                        guard actualHash?.lowercased() == expectedHash.lowercased() else {
                            try? FileManager.default.removeItem(at: tmpDir)
                            self.setState(.failed("SHA-256 mismatch"))
                            return
                        }
                    }
                }

                // 3. Mount DMG, verify .app bundle ID & code signature
                let mountDir = tmpDir.appendingPathComponent("mnt", isDirectory: true)
                try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)
                guard SessionMonitorEngine.runCommand("/usr/bin/hdiutil", arguments: [
                    "attach", dmgPath.path, "-nobrowse", "-quiet", "-mountpoint", mountDir.path
                ]) != nil else {
                    try? FileManager.default.removeItem(at: tmpDir)
                    self.setState(.failed("Mount failed"))
                    return
                }

                let newAppPath = mountDir.appendingPathComponent("MacNetspeedFull.app").path
                guard let newBundle = Bundle(path: newAppPath),
                      newBundle.bundleIdentifier == "com.trisanghy.macnetspeed.full",
                      SessionMonitorEngine.runCommand("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", newAppPath]) != nil else {
                    _ = SessionMonitorEngine.runCommand("/usr/bin/hdiutil", arguments: ["detach", mountDir.path, "-quiet"])
                    try? FileManager.default.removeItem(at: tmpDir)
                    self.setState(.failed("Verify failed"))
                    return
                }

                // 4. Spawn detached installer script to replace app after exit and relaunch cleanly
                self.setState(.installing)
                let currentBundlePath = Bundle.main.bundlePath
                let targetAppPath: String
                if currentBundlePath.hasSuffix(".app") && FileManager.default.isWritableFile(atPath: (currentBundlePath as NSString).deletingLastPathComponent) {
                    targetAppPath = currentBundlePath
                } else if FileManager.default.isWritableFile(atPath: "/Applications") {
                    targetAppPath = "/Applications/MacNetspeedFull.app"
                } else {
                    let userApps = (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
                    try? FileManager.default.createDirectory(atPath: userApps, withIntermediateDirectories: true)
                    targetAppPath = (userApps as NSString).appendingPathComponent("MacNetspeedFull.app")
                }

                let pid = ProcessInfo.processInfo.processIdentifier
                let script = """
                while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
                rm -rf "$1"
                ditto "$2" "$1"
                xattr -dr com.apple.quarantine "$1" 2>/dev/null || true
                hdiutil detach "$3" -quiet 2>/dev/null || true
                rm -rf "$4"
                open "$1"
                """
                let helper = Process()
                helper.executableURL = URL(fileURLWithPath: "/bin/bash")
                helper.arguments = ["-c", script, "_", targetAppPath, newAppPath, mountDir.path, tmpDir.path]
                helper.standardInput = FileHandle.nullDevice
                helper.standardOutput = FileHandle.nullDevice
                helper.standardError = FileHandle.nullDevice
                try helper.run()

                DispatchQueue.main.async {
                    NSApp.terminate(nil)
                }
            } catch {
                try? FileManager.default.removeItem(at: tmpDir)
                self.setState(.failed(error.localizedDescription))
            }
        }
    }
}

// MARK: - Other Apps by trisanghy (Credits & Showcase)

struct ShowcaseApp {
    let name: String
    let symbol: String
    let accent: NSColor
    let subtitleVi: String
    let subtitleEn: String
    let url: String

    func subtitle(lang: AppLanguage = Settings.shared.language) -> String {
        lang == .vi ? subtitleVi : subtitleEn
    }

    static let catalog: [ShowcaseApp] = [
        ShowcaseApp(
            name: "Open Clipboard Pro",
            symbol: "doc.on.clipboard.fill",
            accent: .controlAccentColor,
            subtitleVi: "Quản lý lịch sử clipboard, ghim & ghi chú nổi (macOS / Win)",
            subtitleEn: "Native clipboard manager, pinned items & floating notes",
            url: "https://github.com/trisanghy/open-clipboard-pro"
        ),
        ShowcaseApp(
            name: "Keep Screen On & Schedule",
            symbol: "sun.max.fill",
            accent: .systemOrange,
            subtitleVi: "Giữ sáng màn hình & hẹn giờ app, nguồn (macOS / Win)",
            subtitleEn: "Screen awake & app/power task scheduler (macOS / Win)",
            url: "https://github.com/trisanghy/keep-screen-on-apps-schedule"
        ),
        ShowcaseApp(
            name: "Open Media Player",
            symbol: "play.circle.fill",
            accent: .systemPurple,
            subtitleVi: "Trình phát nhạc, video, ảnh và IPTV đa năng",
            subtitleEn: "All-in-one music, video, photos & IPTV player",
            url: "https://github.com/trisanghy/open-media-player"
        ),
        ShowcaseApp(
            name: "Open IPTV Pro",
            symbol: "tv.fill",
            accent: .systemTeal,
            subtitleVi: "Xem IPTV chuyên nghiệp: EPG, Timeshift, DVR, MultiView, AirPlay",
            subtitleEn: "Pro IPTV player with EPG, Timeshift, DVR, MultiView & AirPlay",
            url: "https://github.com/trisanghy/open-iptv-pro"
        ),
        ShowcaseApp(
            name: "UE BOOM Control",
            symbol: "hifispeaker.fill",
            accent: .systemGreen,
            subtitleVi: "Điều khiển loa Ultimate Ears BOOM 3 native trên macOS",
            subtitleEn: "Native macOS controller for Ultimate Ears BOOM 3",
            url: "https://github.com/trisanghy/ue-boom-control"
        )
    ]
}
