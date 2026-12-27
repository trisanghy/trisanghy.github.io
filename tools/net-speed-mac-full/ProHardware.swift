import AppKit
import Foundation
import IOKit

// MARK: - Native macOS GPU Monitor (IOKit IOAccelerator: Apple Silicon AGX + Intel/AMD)

struct MacGpuSnapshot {
    let modelName: String
    let utilizationPercent: Double
    let rendererPercent: Double?
    let tilerPercent: Double?
    let vramUsedBytes: UInt64
    let vramTotalBytes: UInt64

    static let empty = MacGpuSnapshot(
        modelName: "Apple / System GPU",
        utilizationPercent: 0,
        rendererPercent: nil,
        tilerPercent: nil,
        vramUsedBytes: 0,
        vramTotalBytes: 0
    )
}

final class MacGpuMonitor {
    static let shared = MacGpuMonitor()
    private init() {}

    func sample() -> MacGpuSnapshot {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return .empty
        }
        defer { IOObjectRelease(iterator) }

        var bestModel = "Apple / System GPU"
        var bestUtil: Double = 0
        var bestRenderer: Double?
        var bestTiler: Double?
        var bestUsed: UInt64 = 0
        var bestTotal: UInt64 = 0

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            if let m = dict["model"] as? String, !m.isEmpty {
                bestModel = m
            } else if let m = dict["IONameMatched"] as? String, !m.isEmpty, bestModel == "Apple / System GPU" {
                bestModel = m
            }

            if let stats = dict["PerformanceStatistics"] as? [String: Any] {
                let util = Self.doubleVal(stats["Device Utilization %"])
                    ?? Self.doubleVal(stats["GPU Activity(%)"])
                    ?? 0
                let ren = Self.doubleVal(stats["Renderer Utilization %"])
                let til = Self.doubleVal(stats["Tiler Utilization %"])
                let used = Self.uint64Val(stats["In use system memory"])
                    ?? Self.uint64Val(stats["vramUsedBytes"])
                    ?? 0
                let alloc = Self.uint64Val(stats["Alloc system memory"])
                    ?? Self.uint64Val(stats["vramFreeBytes"]).map { $0 &+ used }
                    ?? 0

                if util >= bestUtil || bestUsed == 0 {
                    bestUtil = max(0, min(100, util))
                    bestRenderer = ren
                    bestTiler = til
                    bestUsed = used
                    bestTotal = max(used, alloc)
                }
            }
        }

        if bestTotal == 0 {
            // Unified memory Macs share physical RAM as GPU pool
            bestTotal = ProcessInfo.processInfo.physicalMemory
        }

        return MacGpuSnapshot(
            modelName: bestModel,
            utilizationPercent: bestUtil,
            rendererPercent: bestRenderer,
            tilerPercent: bestTiler,
            vramUsedBytes: bestUsed,
            vramTotalBytes: bestTotal
        )
    }

    private static func doubleVal(_ any: Any?) -> Double? {
        if let n = any as? NSNumber { return n.doubleValue }
        return nil
    }

    private static func uint64Val(_ any: Any?) -> UInt64? {
        if let n = any as? NSNumber { return n.uint64Value }
        return nil
    }
}

// MARK: - Native macOS Disk Throughput & Volume Monitor (IOBlockStorageDriver + FileManager)

struct MacVolumeInfo {
    let name: String
    let path: String
    let totalBytes: UInt64
    let usedBytes: UInt64

    var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100.0))
    }
}

struct MacDiskSnapshot {
    let readMBps: Double
    let writeMBps: Double
    let volumes: [MacVolumeInfo]

    static let empty = MacDiskSnapshot(readMBps: 0, writeMBps: 0, volumes: [])
}

final class MacDiskMonitor {
    static let shared = MacDiskMonitor()
    private let lock = NSLock()
    private var prevReadBytes: UInt64 = 0
    private var prevWriteBytes: UInt64 = 0
    private var prevTime: CFAbsoluteTime = 0

    private init() {}

    func sample() -> MacDiskSnapshot {
        let (curRead, curWrite) = readTotalBlockIO()
        let now = CFAbsoluteTimeGetCurrent()

        var readMBps: Double = 0
        var writeMBps: Double = 0

        lock.lock()
        if prevTime > 0 && now > prevTime {
            let dt = now - prevTime
            let dr = curRead >= prevReadBytes ? (curRead - prevReadBytes) : 0
            let dw = curWrite >= prevWriteBytes ? (curWrite - prevWriteBytes) : 0
            readMBps = Double(dr) / (1_048_576.0 * dt)
            writeMBps = Double(dw) / (1_048_576.0 * dt)
        }
        prevReadBytes = curRead
        prevWriteBytes = curWrite
        prevTime = now
        lock.unlock()

        let volumes = readMountedVolumes()
        return MacDiskSnapshot(readMBps: max(0, readMBps), writeMBps: max(0, writeMBps), volumes: volumes)
    }

    private func readTotalBlockIO() -> (UInt64, UInt64) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any],
                  let stats = dict["Statistics"] as? [String: Any] else {
                continue
            }
            if let r = stats["Bytes (Read)"] as? NSNumber { totalRead &+= r.uint64Value }
            if let w = stats["Bytes (Write)"] as? NSNumber { totalWrite &+= w.uint64Value }
        }
        return (totalRead, totalWrite)
    }

    private func readMountedVolumes() -> [MacVolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsBrowsableKey]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) else {
            return []
        }
        var list: [MacVolumeInfo] = []
        var seenPaths = Set<String>()
        for url in urls {
            let p = url.path
            if seenPaths.contains(p) { continue }
            seenPaths.insert(p)
            guard let vals = try? url.resourceValues(forKeys: Set(keys)),
                  let total = vals.volumeTotalCapacity, total > 0 else {
                continue
            }
            let avail = vals.volumeAvailableCapacityForImportantUsage ?? Int64(vals.volumeAvailableCapacity ?? 0)
            let totalU = UInt64(total)
            let availU = UInt64(max(0, avail))
            let usedU = totalU >= availU ? (totalU - availU) : 0
            let name = vals.volumeName ?? (p == "/" ? "Macintosh HD" : url.lastPathComponent)
            list.append(MacVolumeInfo(name: name, path: p, totalBytes: totalU, usedBytes: usedU))
        }
        return list.sorted { lhs, rhs in
            if lhs.path == "/" { return true }
            if rhs.path == "/" { return false }
            return lhs.totalBytes > rhs.totalBytes
        }
    }
}

// MARK: - Multi-Zone Thermal Aggregator (Apple SMC + Battery IOKit)

struct MacThermalZoneItem {
    let zone: String
    let name: String
    let tempC: Double
    let peakTempC: Double
}

final class MacThermalAggregator {
    static let shared = MacThermalAggregator()
    private let lock = NSLock()
    private var peakByKey: [String: Double] = [:]

    private init() {}

    func sample(batteryTempC: Double?) -> [MacThermalZoneItem] {
        let smc = AppleSMCClient.shared
        let candidates: [(key: String, zone: String, name: String)] = [
            ("Tp09", "SoC", "Apple Silicon Performance Core"),
            ("Tp01", "SoC", "Apple Silicon Efficiency Core"),
            ("TC0P", "CPU", "CPU Proximity"),
            ("TC0C", "CPU", "CPU Core Package"),
            ("Tg05", "GPU", "GPU Core Die"),
            ("TG0P", "GPU", "GPU Proximity"),
            ("TH0a", "SSD", "NVMe NAND Flash A"),
            ("TH0b", "SSD", "NVMe NAND Flash B"),
            ("TM0P", "RAM", "Memory Proximity"),
            ("Ts0P", "Chassis", "Palm Rest / Enclosure")
        ]

        var items: [MacThermalZoneItem] = []
        var seenZones = Set<String>()

        lock.lock()
        for c in candidates {
            if let t = smc.readNumeric(c.key), t > 12.0 && t < 120.0 {
                let id = "\(c.zone):\(c.name)"
                if seenZones.contains(id) { continue }
                seenZones.insert(id)
                let pk = max(peakByKey[id] ?? t, t)
                peakByKey[id] = pk
                items.append(MacThermalZoneItem(zone: c.zone, name: c.name, tempC: t, peakTempC: pk))
            }
        }
        if items.count < 3 {
            for s in AppleSiliconHIDTempReader.shared.readAllSensors() {
                let low = s.name.lowercased()
                let zone: String
                if low.contains("gpu") { zone = "GPU" }
                else if low.contains("nand") || low.contains("ssd") { zone = "SSD" }
                else if low.contains("tdie") || low.contains("pacc") || low.contains("eacc") || low.contains("soc") || low.contains("cpu") { zone = "SoC" }
                else { continue }
                let id = "\(zone):\(s.name)"
                if seenZones.contains(id) { continue }
                seenZones.insert(id)
                let pk = max(peakByKey[id] ?? s.tempC, s.tempC)
                peakByKey[id] = pk
                items.append(MacThermalZoneItem(zone: zone, name: s.name, tempC: s.tempC, peakTempC: pk))
                if items.count >= 10 { break }
            }
        }
        if let bt = batteryTempC, bt > 5.0 && bt < 90.0 {
            let id = "Battery:SmartBattery"
            let pk = max(peakByKey[id] ?? bt, bt)
            peakByKey[id] = pk
            items.append(MacThermalZoneItem(zone: "Battery", name: "AppleSmartBattery", tempC: bt, peakTempC: pk))
        }
        lock.unlock()

        return items.sorted { $0.tempC > $1.tempC }
    }
}

// MARK: - Live TCP/UDP Socket Inspector (lsof)

struct MacConnectionEntry {
    let pid: Int32
    let appName: String
    let proto: String
    let endpoint: String
    let remoteIp: String
    let state: String
}

final class MacConnectionInspector {
    static let shared = MacConnectionInspector()
    private init() {}

    func sample(limit: Int = 36) -> [MacConnectionEntry] {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-i", "-n", "-P", "-F", "pcnPT"]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return [] }
            return Self.parseLsof(text, limit: limit)
        } catch {
            return []
        }
    }

    static func parseLsof(_ text: String, limit: Int = 36) -> [MacConnectionEntry] {
        var curPid: Int32 = 0
        var curCmd = "Process"
        var curProto = "TCP"
        var curName = ""
        var curState = ""
        var out: [MacConnectionEntry] = []

        func flush() {
            guard !curName.isEmpty else { return }
            var remote = curName
            if let arrow = curName.range(of: "->") {
                remote = String(curName[arrow.upperBound...])
            }
            var ipOnly = remote
            if remote.hasPrefix("["), let close = remote.firstIndex(of: "]") {
                ipOnly = String(remote[remote.index(after: remote.startIndex)..<close])
            } else if let colon = remote.lastIndex(of: ":") {
                ipOnly = String(remote[..<colon])
            }
            let st = curState.isEmpty ? (curProto == "UDP" ? "UDP" : "OPEN") : curState
            out.append(MacConnectionEntry(pid: curPid, appName: curCmd, proto: curProto, endpoint: remote, remoteIp: ipOnly, state: st))
            curName = ""
            curState = ""
        }

        for rawLine in text.split(separator: "\n") {
            guard let first = rawLine.first else { continue }
            let val = String(rawLine.dropFirst())
            switch first {
            case "p":
                flush()
                curPid = Int32(val) ?? 0
            case "c":
                curCmd = val
            case "P":
                flush()
                curProto = val
            case "n":
                if !curName.isEmpty { flush() }
                curName = val
            case "T":
                if val.hasPrefix("ST=") {
                    curState = String(val.dropFirst(3))
                }
            default:
                break
            }
        }
        flush()

        let prioritized = out.sorted { lhs, rhs in
            let lEst = lhs.state == "ESTABLISHED" ? 1 : 0
            let rEst = rhs.state == "ESTABLISHED" ? 1 : 0
            if lEst != rEst { return lEst > rEst }
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
        return Array(prioritized.prefix(limit))
    }
}

// MARK: - 1-Click CSV Session Exporter

enum SessionCsvExporter {
    static func export(snapshot: SessionMonitorSnapshot) -> URL? {
        let fm = FileManager.default
        guard let dlDir = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return nil }
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        let url = dlDir.appendingPathComponent("MacNetspeedFull_\(df.string(from: Date())).csv")

        var lines: [String] = []
        lines.append("Category,Name,Metric1,Metric2,Metric3")
        lines.append("System,Network,\"Down \(Int(snapshot.systemDownBps)) B/s\",\"Up \(Int(snapshot.systemUpBps)) B/s\",\"Total \(snapshot.sessionTotalDownBytes &+ snapshot.sessionTotalUpBytes) B\"")
        lines.append("System,CPU,\"Live \(String(format: "%.1f%%", snapshot.systemCPUPercent))\",\"Peak \(String(format: "%.1f%%", snapshot.peakSystemCPUPercent))\",\"\"")
        lines.append("System,GPU,\"\(snapshot.gpu.modelName)\",\"Util \(String(format: "%.1f%%", snapshot.gpu.utilizationPercent))\",\"VRAM \(SpeedFormatter.dataSize(bytes: snapshot.gpu.vramUsedBytes))\"")
        lines.append("System,Disk,\"Read \(String(format: "%.2f", snapshot.disk.readMBps)) MB/s\",\"Write \(String(format: "%.2f", snapshot.disk.writeMBps)) MB/s\",\"Volumes \(snapshot.disk.volumes.count)\"")
        for app in snapshot.networkApps.prefix(30) {
            let cleanName = app.target.displayName.replacingOccurrences(of: "\"", with: "'")
            lines.append("AppNetwork,\"\(cleanName)\",\"Down \(app.sessionDownBytes) B\",\"Up \(app.sessionUpBytes) B\",\"Total \(app.sessionTotalBytes) B\"")
        }
        for t in snapshot.thermals {
            lines.append("Thermal,\"\(t.zone) - \(t.name)\",\"\(String(format: "%.1fC", t.tempC))\",\"Peak \(String(format: "%.1fC", t.peakTempC))\",\"\"")
        }

        let csv = lines.joined(separator: "\n") + "\n"
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return url
        } catch {
            return nil
        }
    }
}
