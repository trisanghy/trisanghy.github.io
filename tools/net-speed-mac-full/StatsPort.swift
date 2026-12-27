import AppKit
import CoreWLAN
import Foundation
import IOKit
import IOKit.storage
import SystemConfiguration

// MARK: - P0 #2: Apple IOReport Power (CPU/GPU/ANE/RAM/PCI W) & P/E-Core Frequency (GHz) — ZERO ROOT

struct IOReportPowerAndFreq {
    let cpuPowerW: Double
    let gpuPowerW: Double
    let anePowerW: Double
    let ramPowerW: Double
    let pciPowerW: Double
    let pCoreFreqMHz: Double?
    let eCoreFreqMHz: Double?
    let overallFreqMHz: Double?
    let available: Bool

    var totalSocPowerW: Double { cpuPowerW + gpuPowerW + anePowerW + ramPowerW + pciPowerW }

    static let empty = IOReportPowerAndFreq(
        cpuPowerW: 0, gpuPowerW: 0, anePowerW: 0, ramPowerW: 0, pciPowerW: 0,
        pCoreFreqMHz: nil, eCoreFreqMHz: nil, overallFreqMHz: nil, available: false
    )
}

final class IOReportTelemetryEngine {
    static let shared = IOReportTelemetryEngine()

    private let lock = NSLock()
    private var channels: CFMutableDictionary?
    private var subscription: IOReportSubscriptionRef?
    private var prevSample: CFDictionary?
    private var prevTime: CFAbsoluteTime = 0
    private var pCoreFreqTable: [Int32] = []
    private var eCoreFreqTable: [Int32] = []
    private var latest: IOReportPowerAndFreq = .empty

    private init() {
        #if arch(arm64)
        loadCoreFrequencyTables()
        setupChannels()
        #endif
    }

    func snapshot() -> IOReportPowerAndFreq {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    private func loadCoreFrequencyTables() {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceNameMatching("pmgr"), &iter) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iter) }

        let service = IOIteratorNext(iter)
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }

        func parseVoltageStates(_ key: String) -> [Int32] {
            guard let ref = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let data = ref as? Data, data.count >= 8 else { return [] }
            var freqs: [Int32] = []
            // Entries are 8-byte pairs: [UInt32 freqHz, UInt32 voltageMv]
            let count = data.count / 8
            data.withUnsafeBytes { raw in
                for i in 0..<count {
                    let hz = raw.load(fromByteOffset: i * 8, as: UInt32.self)
                    let mhz = Int32(hz / 1_000_000)
                    if mhz > 100 && mhz < 9000 { freqs.append(mhz) }
                }
            }
            return freqs
        }

        eCoreFreqTable = parseVoltageStates("voltage-states1-sram")
        pCoreFreqTable = parseVoltageStates("voltage-states5-sram")
    }

    private func setupChannels() {
        let pairs: [(String, String?)] = [
            ("Energy Model", nil),
            ("CPU Stats", "CPU Complex Performance States"),
            ("CPU Stats", "CPU Core Performance States")
        ]
        var list: [CFDictionary] = []
        for (g, s) in pairs {
            if let ch = IOReportCopyChannelsInGroup(g as CFString, s as CFString?, 0, 0, 0)?.takeRetainedValue() {
                list.append(ch)
            }
        }
        guard let first = list.first else { return }
        for i in 1..<list.count {
            IOReportMergeChannels(first, list[i], nil)
        }
        let sz = CFDictionaryGetCount(first)
        guard let mutable = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, sz, first) else { return }
        var subDict: Unmanaged<CFMutableDictionary>?
        guard let sub = IOReportCreateSubscription(nil, mutable, &subDict, 0, nil) else { return }
        subDict?.release()

        channels = mutable
        subscription = sub
        prevSample = IOReportCreateSamples(sub, mutable, nil)?.takeRetainedValue()
        prevTime = CFAbsoluteTimeGetCurrent()
    }

    func sample() -> IOReportPowerAndFreq {
        #if arch(arm64)
        lock.lock()
        defer { lock.unlock() }
        guard let sub = subscription, let ch = channels else { return latest }
        guard let nextSample = IOReportCreateSamples(sub, ch, nil)?.takeRetainedValue() else { return latest }
        let now = CFAbsoluteTimeGetCurrent()
        defer {
            prevSample = nextSample
            prevTime = now
        }
        guard let prev = prevSample, now > prevTime else { return latest }
        let dt = max(0.2, now - prevTime)
        guard let delta = IOReportCreateSamplesDelta(prev, nextSample, nil)?.takeRetainedValue() as? [String: Any],
              let arr = delta["IOReportChannels"] as? NSArray else {
            return latest
        }

        var cpuW = 0.0, gpuW = 0.0, aneW = 0.0, ramW = 0.0, pciW = 0.0
        var pFreqs: [Double] = []
        var eFreqs: [Double] = []

        let cfArr = arr as CFArray
        for idx in 0..<CFArrayGetCount(cfArr) {
            let ptr = CFArrayGetValueAtIndex(cfArr, idx)
            let item = unsafeBitCast(ptr, to: CFDictionary.self)
            let group = (IOReportChannelGetGroup(item)?.takeUnretainedValue() as? String) ?? ""
            let chan = (IOReportChannelGetChannelName(item)?.takeUnretainedValue() as? String) ?? ""
            let unit = (IOReportChannelGetUnitLabel(item)?.takeUnretainedValue() as? String) ?? ""

            if group == "Energy Model" {
                let raw = Double(IOReportSimpleGetIntegerValue(item, 0))
                let joules = Self.energyToJoules(raw, unit: unit)
                let watts = max(0, joules / dt)
                if chan.hasSuffix("CPU Energy") { cpuW += watts }
                else if chan.hasSuffix("GPU Energy") { gpuW += watts }
                else if chan.hasPrefix("ANE") { aneW += watts }
                else if chan.hasPrefix("DRAM") { ramW += watts }
                else if chan.hasPrefix("PCI") && chan.hasSuffix("Energy") { pciW += watts }
            } else if group == "CPU Stats" {
                if chan.contains("ECPU"), let f = Self.weightedFreqMHz(item: item, table: eCoreFreqTable) {
                    eFreqs.append(f)
                } else if chan.contains("PCPU"), let f = Self.weightedFreqMHz(item: item, table: pCoreFreqTable) {
                    pFreqs.append(f)
                }
            }
        }

        let pAvg = pFreqs.isEmpty ? nil : (pFreqs.reduce(0, +) / Double(pFreqs.count))
        let eAvg = eFreqs.isEmpty ? nil : (eFreqs.reduce(0, +) / Double(eFreqs.count))
        let overall: Double?
        if let p = pAvg, let e = eAvg { overall = (p + e) / 2.0 }
        else { overall = pAvg ?? eAvg }

        latest = IOReportPowerAndFreq(
            cpuPowerW: cpuW, gpuPowerW: gpuW, anePowerW: aneW, ramPowerW: ramW, pciPowerW: pciW,
            pCoreFreqMHz: pAvg, eCoreFreqMHz: eAvg, overallFreqMHz: overall,
            available: (cpuW + gpuW + ramW) > 0.001 || overall != nil
        )
        return latest
        #else
        return .empty
        #endif
    }

    private static func energyToJoules(_ val: Double, unit: String) -> Double {
        let u = unit.trimmingCharacters(in: .whitespaces)
        if u == "nJ" { return val / 1_000_000_000.0 }
        if u == "uJ" { return val / 1_000_000.0 }
        if u == "mJ" { return val / 1_000.0 }
        return val
    }

    private static func weightedFreqMHz(item: CFDictionary, table: [Int32]) -> Double? {
        guard !table.isEmpty else { return nil }
        let count = Int(IOReportStateGetCount(item))
        guard count > 0 else { return nil }
        var states: [(String, Int64)] = []
        for i in 0..<count {
            let name = (IOReportStateGetNameForIndex(item, Int32(i))?.takeUnretainedValue() as? String) ?? ""
            let res = IOReportStateGetResidency(item, Int32(i))
            states.append((name, res))
        }
        guard let offset = states.firstIndex(where: { $0.0 != "IDLE" && $0.0 != "DOWN" && $0.0 != "OFF" }),
              states.count - offset == table.count else { return nil }
        let total = states.dropFirst(offset).reduce(0.0) { $0 + Double($1.1) }
        guard total > 0 else { return Double(table.first ?? 0) }
        var freq = 0.0
        for i in 0..<table.count {
            freq += (Double(states[offset + i].1) / total) * Double(table[i])
        }
        return freq
    }
}

// MARK: - P0 #3: Real Apple Silicon NVMe SMART (IONVMeSMARTInterface COM) + Top Disk Apps (proc_pid_rusage)

struct NvmeSmartDetails {
    let healthPercent: Int
    let temperatureC: Int
    let totalReadTB: Double
    let totalWrittenTB: Double
    let powerOnHours: Int
    let powerCycles: Int
    let availableSparePercent: Int
}

enum MacNvmeSmartReader {
    private static let kNVMeUserClientType = CFUUIDGetConstantUUIDWithBytes(
        nil, 0xAA, 0x0F, 0xA6, 0xF9, 0xC2, 0xD6, 0x45, 0x7F, 0xB1, 0x0B, 0x59, 0xA1, 0x32, 0x53, 0x29, 0x2F
    )
    private static let kNVMeInterfaceID = CFUUIDGetConstantUUIDWithBytes(
        nil, 0xCC, 0xD1, 0xDB, 0x19, 0xFD, 0x9A, 0x4D, 0xAF, 0xBF, 0x95, 0x12, 0x45, 0x4B, 0x23, 0x0A, 0xB6
    )
    private static let kPlugInInterfaceID = CFUUIDGetConstantUUIDWithBytes(
        nil, 0xC2, 0x44, 0xE8, 0x58, 0x10, 0x9C, 0x11, 0xD4, 0x91, 0xD4, 0x00, 0x50, 0xE4, 0xC6, 0x42, 0x6F
    )

    static func readPrimary() -> NvmeSmartDetails? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDevice"), &iter) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iter) }

        var service = IOIteratorNext(iter)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iter)
            }
            guard let raw = IORegistryEntryCreateCFProperty(service, "NVMe SMART Capable" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let capable = raw as? Bool, capable else {
                continue
            }

            var plugin: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
            var smart: UnsafeMutablePointer<UnsafeMutablePointer<IONVMeSMARTInterface>?>?
            var score: Int32 = 0
            guard IOCreatePlugInInterfaceForService(service, kNVMeUserClientType, kPlugInInterfaceID, &plugin, &score) == kIOReturnSuccess,
                  let p = plugin else {
                continue
            }
            defer { IODestroyPlugInInterface(p) }

            let qr = withUnsafeMutablePointer(to: &smart) { smartPtr in
                smartPtr.withMemoryRebound(to: Optional<LPVOID>.self, capacity: 1) { lpv in
                    p.pointee?.pointee.QueryInterface(p, CFUUIDGetUUIDBytes(kNVMeInterfaceID), lpv) ?? KERN_NOT_FOUND
                }
            }
            guard qr == kIOReturnSuccess, let s = smart, let vtable = s.pointee else { continue }
            defer { _ = vtable.pointee.Release(s) }

            var log = nvme_smart_log()
            guard vtable.pointee.SMARTReadData(s, &log) == kIOReturnSuccess else { continue }

            let tempK = Int(UInt16(log.temperature.0) | (UInt16(log.temperature.1) << 8))
            let tempC = max(0, min(110, tempK - 273))
            let health = max(0, min(100, 100 - Int(log.percent_used)))
            let readUnits = withUnsafeBytes(of: log.data_units_read) { $0.load(as: UInt64.self) }
            let writeUnits = withUnsafeBytes(of: log.data_units_written) { $0.load(as: UInt64.self) }
            let readTB = (Double(readUnits) * 512_000.0) / 1_000_000_000_000.0
            let writeTB = (Double(writeUnits) * 512_000.0) / 1_000_000_000_000.0
            let poh = Int(log.power_on_hours.0)
            let cycles = Int(log.power_cycles.0)
            let spare = Int(log.avail_spare)

            return NvmeSmartDetails(
                healthPercent: health,
                temperatureC: tempC,
                totalReadTB: readTB,
                totalWrittenTB: writeTB,
                powerOnHours: poh,
                powerCycles: cycles,
                availableSparePercent: spare
            )
        }
        return nil
    }
}

struct AppDiskEntry {
    let pid: Int32
    let appName: String
    let readBytesPerSec: Double
    let writeBytesPerSec: Double

    var totalBytesPerSec: Double { readBytesPerSec + writeBytesPerSec }
}

final class DiskProcessMonitor {
    static let shared = DiskProcessMonitor()

    private let lock = NSLock()
    private var prevByPid: [Int32: (read: UInt64, write: UInt64)] = [:]
    private var prevTime: CFAbsoluteTime = 0

    private init() {}

    /// Pure Darwin `proc_listallpids` + `proc_pid_rusage(RUSAGE_INFO_V4)` — ZERO CLI spawning!
    func sampleTopApps(limit: Int = 8) -> [AppDiskEntry] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let bytes = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard bytes > 0 else { return [] }
        let actualCount = Int(bytes) / MemoryLayout<pid_t>.stride

        let now = CFAbsoluteTimeGetCurrent()
        var current: [Int32: (read: UInt64, write: UInt64)] = [:]
        current.reserveCapacity(actualCount)

        lock.lock()
        let prev = prevByPid
        let dt = prevTime > 0 ? max(0.3, now - prevTime) : 1.0
        lock.unlock()

        var entries: [AppDiskEntry] = []
        for i in 0..<actualCount {
            let pid = pids[i]
            guard pid > 0 else { continue }
            var rusage = rusage_info_v4()
            let kr = withUnsafeMutablePointer(to: &rusage) { ptr -> Int32 in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard kr == 0 else { continue }
            let r = rusage.ri_diskio_bytesread
            let w = rusage.ri_diskio_byteswritten
            current[pid] = (r, w)

            if let p = prev[pid] {
                let dr = r >= p.read ? (r - p.read) : 0
                let dw = w >= p.write ? (w - p.write) : 0
                if dr > 1024 || dw > 1024 {
                    let name: String
                    if let app = NSRunningApplication(processIdentifier: pid), let loc = app.localizedName, !loc.isEmpty {
                        name = loc
                    } else {
                        var nameBuf = [CChar](repeating: 0, count: 256)
                        let nLen = proc_name(pid, &nameBuf, UInt32(nameBuf.count))
                        name = nLen > 0 ? String(cString: nameBuf) : "PID \(pid)"
                    }
                    entries.append(AppDiskEntry(
                        pid: pid,
                        appName: name,
                        readBytesPerSec: Double(dr) / dt,
                        writeBytesPerSec: Double(dw) / dt
                    ))
                }
            }
        }

        lock.lock()
        prevByPid = current
        prevTime = now
        lock.unlock()

        return Array(entries.sorted { $0.totalBytesPerSec > $1.totalBytesPerSec }.prefix(limit))
    }
}

// MARK: - P0 #4: Native BSD Unprivileged ICMP Socket Ping (Zero Fork) + HTTP Fallback + VPN/Wi-Fi Pro

enum NativeIcmpProber {
    private static var seqCounter: UInt16 = 1

    /// Pure Darwin `SOCK_DGRAM` + `IPPROTO_ICMP` ping (no root, no `/sbin/ping` fork!)
    static func pingIcmp(host: String, timeoutSec: Double = 1.8) -> Double? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &res) == 0, let info = res else { return nil }
        defer { freeaddrinfo(res) }

        let sock = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard sock >= 0 else { return nil }
        defer { Darwin.close(sock) }

        var tv = timeval(tv_sec: Int(timeoutSec), tv_usec: Int32((timeoutSec - floor(timeoutSec)) * 1_000_000))
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        seqCounter &+= 1
        let seq = seqCounter
        let ident = UInt16(truncatingIfNeeded: getpid())

        // 8-byte ICMP Echo Request header
        var pkt = [UInt8](repeating: 0, count: 16)
        pkt[0] = 8 // Echo Request
        pkt[1] = 0
        pkt[4] = UInt8(ident >> 8); pkt[5] = UInt8(ident & 0xFF)
        pkt[6] = UInt8(seq >> 8);   pkt[7] = UInt8(seq & 0xFF)
        let csum = icmpChecksum(pkt)
        pkt[2] = UInt8(csum >> 8);  pkt[3] = UInt8(csum & 0xFF)

        let start = DispatchTime.now().uptimeNanoseconds
        let sent = pkt.withUnsafeBytes { buf in
            Darwin.sendto(sock, buf.baseAddress, buf.count, 0, info.pointee.ai_addr, info.pointee.ai_addrlen)
        }
        guard sent == pkt.count else { return nil }

        var recvBuf = [UInt8](repeating: 0, count: 128)
        let n = recvBuf.withUnsafeMutableBytes { buf in
            Darwin.recv(sock, buf.baseAddress, buf.count, 0)
        }
        guard n >= 8 else { return nil }
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
        return elapsedMs >= 0 && elapsedMs < 5000 ? elapsedMs : nil
    }

    /// HTTP HEAD fallback when corporate/public Wi-Fi drops ICMP packets
    static func pingHttpFallback(host: String, timeoutSec: Double = 2.0) -> Double? {
        guard let url = URL(string: "https://\(host)") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeoutSec)
        req.httpMethod = "HEAD"
        let sem = DispatchSemaphore(value: 0)
        var rtt: Double? = nil
        let start = DispatchTime.now().uptimeNanoseconds
        let task = URLSession.shared.dataTask(with: req) { _, resp, err in
            if err == nil, resp is HTTPURLResponse {
                rtt = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            }
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + timeoutSec + 0.3)
        return rtt
    }

    private static func icmpChecksum(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < data.count {
            sum += (UInt32(data[i]) << 8) | UInt32(data[i + 1])
            i += 2
        }
        if i < data.count { sum += UInt32(data[i]) << 8 }
        while (sum >> 16) != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return ~UInt16(sum & 0xFFFF)
    }
}

struct VpnAndWifiExtras {
    let isVpnActive: Bool
    let wifiPhyLabel: String     // e.g. "Wi-Fi 6E", "Wi-Fi 7", "802.11ax"
    let channelWidthMHz: String  // e.g. "160 MHz"
    let securityLabel: String    // e.g. "WPA3"
    let publicIP: String?

    static let empty = VpnAndWifiExtras(isVpnActive: false, wifiPhyLabel: "", channelWidthMHz: "", securityLabel: "", publicIP: nil)
}

final class VpnAndWifiProMonitor {
    static let shared = VpnAndWifiProMonitor()

    private let lock = NSLock()
    private var cachedPublicIP: String? = nil
    private var lastPublicIPFetch: CFAbsoluteTime = 0
    private var isFetchingPublicIP = false

    private init() {}

    func sample() -> VpnAndWifiExtras {
        let vpn = Self.detectVpnActive()
        var phy = ""
        var width = ""
        var sec = ""

        if let iface = CWWiFiClient.shared().interface() {
            switch iface.activePHYMode() {
            case .mode11ax: phy = (iface.wlanChannel()?.channelBand == .band6GHz) ? "Wi-Fi 6E" : "Wi-Fi 6"
            case .mode11ac: phy = "Wi-Fi 5"
            case .mode11n:  phy = "Wi-Fi 4"
            default:
                if iface.activePHYMode().rawValue == 7 { phy = "Wi-Fi 7" }
            }
            if let ch = iface.wlanChannel() {
                switch ch.channelWidth {
                case .width20MHz:  width = "20 MHz"
                case .width40MHz:  width = "40 MHz"
                case .width80MHz:  width = "80 MHz"
                case .width160MHz: width = "160 MHz"
                default: break
                }
            }
            switch iface.security() {
            case .wpa3Personal, .wpa3Enterprise, .wpa3Transition: sec = "WPA3"
            case .wpa2Personal, .wpa2Enterprise, .personal:       sec = "WPA2"
            default: break
            }
        }

        refreshPublicIPIfNeeded()
        lock.lock()
        let pub = cachedPublicIP
        lock.unlock()

        return VpnAndWifiExtras(isVpnActive: vpn, wifiPhyLabel: phy, channelWidthMHz: width, securityLabel: sec, publicIP: pub)
    }

    static func detectVpnActive() -> Bool {
        guard let settings = SCDynamicStoreCopyProxies(nil) as? [String: Any],
              let scopes = settings["__SCOPED__"] as? [String: Any] else { return false }
        return scopes.keys.contains { k in
            k.contains("utun") || k.contains("tun") || k.contains("tap") || k.contains("ppp") || k.contains("ipsec") || k.contains("wg")
        }
    }

    private func refreshPublicIPIfNeeded() {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        if isFetchingPublicIP || (lastPublicIPFetch > 0 && (now - lastPublicIPFetch) < 600) {
            lock.unlock()
            return
        }
        isFetchingPublicIP = true
        lastPublicIPFetch = now
        lock.unlock()

        guard let url = URL(string: "https://api.ipify.org") else { return }
        let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 4)
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            let ip = data.flatMap { String(data: $0, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            self?.lock.lock()
            if let ip = ip, ip.count >= 7 && ip.count <= 45 { self?.cachedPublicIP = ip }
            self?.isFetchingPublicIP = false
            self?.lock.unlock()
        }.resume()
    }
}

// MARK: - P1 #5: Bluetooth Peripheral Battery Monitor (AirPods, Magic Mouse/Keyboard, UE BOOM)

struct BluetoothBatteryItem {
    let name: String
    let detail: String        // e.g. "L 90% · R 85% · Case 100%" or "78%"
    let primaryPercent: Int   // 0..100
    let symbolName: String
}

final class BluetoothBatteryMonitor {
    static let shared = BluetoothBatteryMonitor()

    private let lock = NSLock()
    private var cached: [BluetoothBatteryItem] = []
    private var lastFetch: CFAbsoluteTime = 0
    private var isFetching = false

    private init() {}

    func snapshot() -> [BluetoothBatteryItem] {
        lock.lock()
        defer { lock.unlock() }
        return cached
    }

    func pollIfNeeded(force: Bool = false) {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        if isFetching || (!force && lastFetch > 0 && (now - lastFetch) < 20.0) {
            lock.unlock()
            return
        }
        isFetching = true
        lastFetch = now
        lock.unlock()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let items = Self.readConnectedBluetoothBatteries()
            self?.lock.lock()
            self?.cached = items
            self?.isFetching = false
            self?.lock.unlock()
        }
    }

    private static func readConnectedBluetoothBatteries() -> [BluetoothBatteryItem] {
        var byName: [String: BluetoothBatteryItem] = [:]

        // 1. Fast native IOKit HID battery devices (Magic Mouse, Magic Keyboard, Trackpad, headphones)
        var iter: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iter) == KERN_SUCCESS {
            defer { IOObjectRelease(iter) }
            var svc = IOIteratorNext(iter)
            while svc != 0 {
                defer { IOObjectRelease(svc); svc = IOIteratorNext(iter) }
                var props: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = props?.takeRetainedValue() as? [String: Any],
                      let pct = (dict["BatteryPercent"] as? NSNumber)?.intValue,
                      let name = dict["Product"] as? String, !name.isEmpty else { continue }
                let clamped = max(0, min(100, pct))
                byName[name] = BluetoothBatteryItem(name: name, detail: "\(clamped)%", primaryPercent: clamped, symbolName: symbolForDevice(name))
            }
        }

        // 2. system_profiler SPBluetoothDataType -json (AirPods Left/Right/Case, UE BOOM, Sony/Bose)
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        proc.arguments = ["SPBluetoothDataType", "-json"]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        if (try? proc.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            if let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let arr = root["SPBluetoothDataType"] as? [[String: Any]],
               let first = arr.first,
               let connected = first["device_connected"] as? [[String: [String: Any]]] {
                for entry in connected {
                    for (devName, info) in entry {
                        func parsePct(_ k: String) -> Int? {
                            guard let s = info[k] as? String else { return nil }
                            return Int(s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
                        }
                        var parts: [String] = []
                        var vals: [Int] = []
                        if let l = parsePct("device_batteryLevelLeft") { parts.append("L \(l)%"); vals.append(l) }
                        if let r = parsePct("device_batteryLevelRight") { parts.append("R \(r)%"); vals.append(r) }
                        if let c = parsePct("device_batteryLevelCase") { parts.append("Case \(c)%"); vals.append(c) }
                        if let m = parsePct("device_batteryLevelMain") { parts.append("\(m)%"); vals.append(m) }
                        if !vals.isEmpty {
                            let low = vals.min() ?? 100
                            byName[devName] = BluetoothBatteryItem(
                                name: devName,
                                detail: parts.joined(separator: " · "),
                                primaryPercent: max(0, min(100, low)),
                                symbolName: symbolForDevice(devName)
                            )
                        }
                    }
                }
            }
        }

        return byName.values.sorted { $0.primaryPercent < $1.primaryPercent }
    }

    static func symbolForDevice(_ name: String) -> String {
        let low = name.lowercased()
        if low.contains("airpods") { return "airpodspro" }
        if low.contains("boom") || low.contains("speaker") || low.contains("jbl") { return "hifispeaker.fill" }
        if low.contains("mouse") { return "magicmouse.fill" }
        if low.contains("keyboard") { return "keyboard.fill" }
        if low.contains("trackpad") { return "rectangle.and.hand.point.up.left.filled" }
        return "headphones"
    }
}

// MARK: - P1 #6: Thermal Throttling Reader (`pmset -g therm`) & Rate-Limited macOS Notifications

struct ThermalThrottleStatus {
    let cpuSpeedLimit: Int   // 100 = normal, <100 = thermally throttled!
    let schedulerLimit: Int
    var isThrottling: Bool { cpuSpeedLimit < 100 || schedulerLimit < 100 }

    static let normal = ThermalThrottleStatus(cpuSpeedLimit: 100, schedulerLimit: 100)
}

final class ThermalThrottleMonitor {
    static let shared = ThermalThrottleMonitor()

    private let lock = NSLock()
    private var latest: ThermalThrottleStatus = .normal
    private var lastPoll: CFAbsoluteTime = 0

    private init() {}

    func sampleIfNeeded() -> ThermalThrottleStatus {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        if lastPoll > 0 && (now - lastPoll) < 10.0 {
            let cur = latest
            lock.unlock()
            return cur
        }
        lastPoll = now
        lock.unlock()

        let parsed = Self.readPmsetTherm()
        lock.lock()
        latest = parsed
        lock.unlock()
        return parsed
    }

    static func parsePmsetTherm(_ text: String) -> ThermalThrottleStatus {
        var speed = 100
        var sched = 100
        for line in text.split(separator: "\n") {
            let digits = line.filter { $0.isNumber }
            guard let v = Int(digits) else { continue }
            if line.contains("CPU_Speed_Limit") { speed = min(100, max(10, v)) }
            else if line.contains("CPU_Scheduler_Limit") { sched = min(100, max(10, v)) }
        }
        return ThermalThrottleStatus(cpuSpeedLimit: speed, schedulerLimit: sched)
    }

    private static func readPmsetTherm() -> ThermalThrottleStatus {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["-g", "therm"]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return .normal }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let str = String(data: data, encoding: .utf8) else { return .normal }
        return parsePmsetTherm(str)
    }
}

final class SmartNotificationManager {
    static let shared = SmartNotificationManager()

    private var lastSentByCategory: [String: CFAbsoluteTime] = [:]
    private let cooldownSec: CFAbsoluteTime = 300 // 5 min per alert type

    private init() {}

    func evaluate(snapshot: SessionMonitorSnapshot) {
        let s = Settings.shared
        guard s.enableNotifications else { return }
        let isVi = s.language == .vi

        if let ct = snapshot.fan.cpuTempC, ct >= Double(s.thermalAlertTempC) {
            send(
                category: "overheat",
                title: isVi ? "Cảnh báo quá nhiệt CPU" : "CPU Overheat Alert",
                body: isVi
                    ? String(format: "Nhiệt độ CPU đạt %.0f°C (ngưỡng %d°C).", ct, s.thermalAlertTempC)
                    : String(format: "CPU temperature reached %.0f°C (threshold %d°C).", ct, s.thermalAlertTempC)
            )
        }
        if snapshot.battery.hasBattery && !snapshot.battery.isPluggedIn && snapshot.battery.percent <= 20 && snapshot.battery.percent > 0 {
            send(
                category: "lowbat",
                title: isVi ? "Pin MacBook yếu (\(snapshot.battery.percent)%)" : "Low MacBook Battery (\(snapshot.battery.percent)%)",
                body: isVi ? "Nên cắm sạc hoặc bật Chế độ Nguồn điện thấp." : "Consider plugging in or enabling Low Power Mode."
            )
        }
        if s.monthlyDataQuotaGB > 0 {
            let usedGB = Double(snapshot.monthlyUsedBytes) / 1_073_741_824.0
            if usedGB >= Double(s.monthlyDataQuotaGB) {
                send(
                    category: "quota",
                    title: isVi ? "Vượt hạn mức Data tháng" : "Monthly Data Quota Reached",
                    body: String(format: "%.1f / %d GB", usedGB, s.monthlyDataQuotaGB)
                )
            }
        }
    }

    private func send(category: String, title: String, body: String) {
        let now = CFAbsoluteTimeGetCurrent()
        if let prev = lastSentByCategory[category], (now - prev) < cooldownSec { return }
        lastSentByCategory[category] = now

        let safeTitle = title.replacingOccurrences(of: "\"", with: "'")
        let safeBody = body.replacingOccurrences(of: "\"", with: "'")
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "display notification \"\(safeBody)\" with title \"MacNetspeed Full\" subtitle \"\(safeTitle)\""]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
        }
    }
}

// MARK: - P0/P1 UI Cards: IOReport Power & Frequency Card + Bluetooth Battery Card

final class PowerAndFreqCardView: NSView {
    init(width: CGFloat, ioReport: IOReportPowerAndFreq, throttle: ThermalThrottleStatus) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 48))
        let card = TintedCardView(frame: bounds, cornerRadius: 10, alpha: 0.055)
        addSubview(card)

        let isVi = Settings.shared.language == .vi
        let pFreq = ioReport.pCoreFreqMHz.map { String(format: "P %.2f GHz", $0 / 1000.0) } ?? ""
        let eFreq = ioReport.eCoreFreqMHz.map { String(format: "E %.2f GHz", $0 / 1000.0) } ?? ""
        let freqLine = [pFreq, eFreq].filter { !$0.isEmpty }.joined(separator: " · ")

        let topLeft = NSTextField(labelWithString: freqLine.isEmpty ? (isVi ? "Công suất SoC (IOReport)" : "SoC Power (IOReport)") : "\(isVi ? "Xung nhịp" : "Clock"): \(freqLine)")
        topLeft.font = NSFont.monospacedDigitSystemFont(ofSize: 10.6, weight: .semibold)
        topLeft.textColor = .labelColor
        topLeft.frame = NSRect(x: 10, y: 26, width: width - 115, height: 15)
        card.addSubview(topLeft)

        let throttleText = throttle.isThrottling
            ? "⚠ Throttle \(throttle.cpuSpeedLimit)%"
            : String(format: "SoC %.1f W", ioReport.totalSocPowerW)
        let topRight = NSTextField(labelWithString: throttleText)
        topRight.font = NSFont.monospacedDigitSystemFont(ofSize: 10.6, weight: .bold)
        topRight.textColor = throttle.isThrottling ? .systemRed : .systemTeal
        topRight.alignment = .right
        topRight.frame = NSRect(x: width - 108, y: 26, width: 98, height: 15)
        card.addSubview(topRight)

        let breakdown = String(
            format: "CPU %.1fW  ·  GPU %.1fW  ·  ANE %.1fW  ·  RAM %.1fW",
            ioReport.cpuPowerW, ioReport.gpuPowerW, ioReport.anePowerW, ioReport.ramPowerW
        )
        let subLbl = NSTextField(labelWithString: breakdown)
        subLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .regular)
        subLbl.textColor = .secondaryLabelColor
        subLbl.frame = NSRect(x: 10, y: 8, width: width - 20, height: 14)
        card.addSubview(subLbl)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

final class BluetoothBatteriesCardView: NSView {
    init(width: CGFloat, devices: [BluetoothBatteryItem]) {
        let count = min(4, devices.count)
        let h: CGFloat = 26 + CGFloat(count) * 24 + 6
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))
        let card = TintedCardView(frame: bounds, cornerRadius: 11, alpha: 0.055)
        addSubview(card)

        let isVi = Settings.shared.language == .vi
        let hdr = NSTextField(labelWithString: isVi ? "PIN THIẾT BỊ BLUETOOTH" : "BLUETOOTH DEVICE BATTERIES")
        hdr.font = NSFont.systemFont(ofSize: 9.8, weight: .bold)
        hdr.textColor = .secondaryLabelColor
        hdr.frame = NSRect(x: 10, y: h - 20, width: width - 20, height: 13)
        card.addSubview(hdr)

        var cy = h - 42
        for dev in devices.prefix(4) {
            let col: NSColor = dev.primaryPercent <= 20 ? .systemRed : (dev.primaryPercent <= 40 ? .systemOrange : .systemGreen)
            if let sym = NSImage(systemSymbolName: dev.symbolName, accessibilityDescription: nil) {
                let iv = NSImageView(frame: NSRect(x: 10, y: cy + 2, width: 15, height: 15))
                iv.image = sym.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)) ?? sym
                iv.contentTintColor = col
                card.addSubview(iv)
            }
            let nLbl = NSTextField(labelWithString: dev.name)
            nLbl.font = NSFont.systemFont(ofSize: 11.0, weight: .semibold)
            nLbl.textColor = .labelColor
            nLbl.lineBreakMode = .byTruncatingTail
            nLbl.frame = NSRect(x: 30, y: cy + 2, width: width - 170, height: 15)
            card.addSubview(nLbl)

            let dLbl = NSTextField(labelWithString: dev.detail)
            dLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.6, weight: .bold)
            dLbl.textColor = col
            dLbl.alignment = .right
            dLbl.frame = NSRect(x: width - 138, y: cy + 2, width: 128, height: 15)
            card.addSubview(dLbl)

            cy -= 24
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}
