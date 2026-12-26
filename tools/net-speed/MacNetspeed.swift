import AppKit
import Darwin
import Foundation
import ServiceManagement

// MARK: - Settings & Localization

enum SpeedUnit: String {
    case mbps = "Mbps"
    case mbs = "MB/s"
}

enum AppLanguage: String {
    case vi = "vi"
    case en = "en"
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

struct L10n {
    static func text(_ vi: String, _ en: String, lang: AppLanguage = Settings.shared.language) -> String {
        return lang == .vi ? vi : en
    }

    static var showUpload: String { text("Hiển thị Tốc độ Upload", "Show Upload Speed") }
    static var showDownload: String { text("Hiển thị Tốc độ Download", "Show Download Speed") }
    static var hideArrows: String { text("Ẩn biểu tượng mũi tên", "Hide Arrow Icons") }
    static var hideUnit: String { text("Ẩn đơn vị", "Hide Unit") }
    static var unitMbps: String { text("Đơn vị: Mbps", "Unit: Mbps") }
    static var unitMBs: String { text("Đơn vị: MB/s", "Unit: MB/s") }
    static var activeApps: String { text("Ứng dụng đang sử dụng mạng", "Apps Using Network") }
    static var language: String { text("Ngôn ngữ", "Language") }
    static var launchAtLogin: String { text("Khởi động cùng máy", "Launch at Login") }
    static var quit: String { text("Thoát", "Quit") }
    static var appsHeaderLeft: String { text("Ứng dụng (nhiều → ít)", "Application (high → low)") }
    static var appsHeaderRight: String { text("Tải xuống / Tải lên", "Down / Up") }
    static var noActiveApps: String { text("Không có ứng dụng nào đang dùng mạng", "No apps currently using network") }
    static var measuringApps: String { text("Đang đo lưu lượng mạng...", "Measuring network traffic...") }
    static var closeAppTooltip: String { text("Đóng nhanh ứng dụng (giữ ⌥ để buộc thoát)", "Quick close app (hold ⌥ to force quit)") }
}

// MARK: - Speed Formatting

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

    static func appRowValue(bytesPerSec: Double, unit: SpeedUnit) -> String {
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
                if kbps >= 1.0 {
                    return String(format: "%.0f Kbps", kbps)
                }
                return "0 Kbps"
            }
        case .mbs:
            let mbs = bps / 1_000_000.0
            if mbs >= 100.0 {
                return String(format: "%.1f MB/s", mbs)
            } else if mbs >= 0.01 {
                return String(format: "%.2f MB/s", mbs)
            } else {
                let kbs = bps / 1_000.0
                if kbs >= 1.0 {
                    return String(format: "%.0f KB/s", kbs)
                }
                return "0 KB/s"
            }
        }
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

    func sample() -> (downloadBytesPerSec: Double, uploadBytesPerSec: Double) {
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
            return (0, 0)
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

        return (Double(totalDeltaIn) / elapsed, Double(totalDeltaOut) / elapsed)
    }
}

// MARK: - Per-App Network Usage Monitor (nettop)

struct NettopRow {
    let pid: Int32
    let rawName: String
    let bytesIn: UInt64
    let bytesOut: UInt64
}

struct AppNetworkUsage {
    let key: String
    let displayName: String
    let bundlePath: String?
    let pids: [Int32]
    let downloadBytesPerSec: Double
    let uploadBytesPerSec: Double

    var totalBytesPerSec: Double {
        downloadBytesPerSec + uploadBytesPerSec
    }

    var canQuickClose: Bool {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        return pids.contains { $0 > 1 && $0 != selfPid }
    }
}

final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage] = [:]

    func icon(for app: AppNetworkUsage) -> NSImage {
        if let cached = cache[app.key] {
            return cached
        }
        let raw: NSImage
        if let bundlePath = app.bundlePath {
            raw = NSWorkspace.shared.icon(forFile: bundlePath)
        } else if let symbol = NSImage(systemSymbolName: "network", accessibilityDescription: nil) {
            raw = symbol
        } else {
            raw = NSWorkspace.shared.icon(forFile: "/usr/bin/nettop")
        }
        let resized = (raw.copy() as? NSImage) ?? raw
        resized.size = NSSize(width: 16, height: 16)
        cache[app.key] = resized
        return resized
    }
}

enum AppTerminator {
    static func terminate(app: AppNetworkUsage, force: Bool) {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        var handledByWorkspace = false

        if let bundlePath = app.bundlePath {
            let matchingApps = NSWorkspace.shared.runningApplications.filter { running in
                running.processIdentifier != selfPid && running.bundleURL?.path == bundlePath
            }
            for running in matchingApps {
                let ok = force ? running.forceTerminate() : running.terminate()
                if ok {
                    handledByWorkspace = true
                }
            }
        }

        if !handledByWorkspace {
            for pid in app.pids where pid > 1 && pid != selfPid {
                if let running = NSRunningApplication(processIdentifier: pid) {
                    let ok = force ? running.forceTerminate() : running.terminate()
                    if ok { continue }
                }
                _ = Darwin.kill(pid, force ? SIGKILL : SIGTERM)
            }
        }
    }
}

final class ProcessNetworkMonitor {
    private struct PidSnapshot {
        let rawName: String
        let bytesIn: UInt64
        let bytesOut: UInt64
        let timestamp: CFAbsoluteTime
    }

    private struct ResolvedApp {
        let key: String
        let displayName: String
        let bundlePath: String?
    }

    private let queue = DispatchQueue(label: "com.trisanghy.macnetspeed.nettop", qos: .utility)
    private let lock = NSLock()
    private var previousByPid: [Int32: PidSnapshot] = [:]
    private var resolvedCache: [Int32: ResolvedApp] = [:]
    private var latestApps: [AppNetworkUsage] = []
    private var hasCompletedBaseline = false
    private var isPolling = false

    func currentSnapshot() -> (apps: [AppNetworkUsage], hasBaseline: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (latestApps, hasCompletedBaseline)
    }

    func removeAppFromSnapshot(key: String) {
        lock.lock()
        latestApps.removeAll { $0.key == key }
        lock.unlock()
    }

    static func parseNettopOutput(_ output: String) -> [NettopRow] {
        let lines = output.components(separatedBy: .newlines)
        var inFromEnd: Int?
        var outFromEnd: Int?
        var procColIndex: Int = 1
        var rows: [NettopRow] = []

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: CharacterSet.newlines)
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
                    if let first = lowered.first, first == "time" {
                        procColIndex = 1
                    } else {
                        procColIndex = 0
                    }
                }
                continue
            }

            guard let inOffset = inFromEnd,
                  let outOffset = outFromEnd else {
                continue
            }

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
            guard !procField.isEmpty,
                  let lastDot = procField.lastIndex(of: ".") else {
                continue
            }

            let pidStr = String(procField[procField.index(after: lastDot)...])
            let nameStr = String(procField[..<lastDot]).trimmingCharacters(in: .whitespaces)
            guard let pid = Int32(pidStr), pid > 0, !nameStr.isEmpty else {
                continue
            }

            rows.append(NettopRow(pid: pid, rawName: nameStr, bytesIn: bytesIn, bytesOut: bytesOut))
        }

        return rows
    }

    static func runNettopOnce() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-L", "1", "-J", "bytes_in,bytes_out", "-x", "-n"]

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

    private func resolveApp(pid: Int32, rawName: String) -> ResolvedApp {
        if let cached = resolvedCache[pid] {
            return cached
        }

        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        var resolved: ResolvedApp?

        if pathLen > 0 {
            let fullPath = String(cString: pathBuffer)
            if let appRange = fullPath.range(of: ".app/") {
                let bundlePath = String(fullPath[..<appRange.upperBound].dropLast())
                let bundleURL = URL(fileURLWithPath: bundlePath)
                let bundleName = FileManager.default.displayName(atPath: bundlePath)
                    .replacingOccurrences(of: ".app", with: "")
                let finalName = bundleName.isEmpty ? bundleURL.deletingPathExtension().lastPathComponent : bundleName
                resolved = ResolvedApp(key: bundlePath, displayName: finalName, bundlePath: bundlePath)
            } else {
                let execName = URL(fileURLWithPath: fullPath).lastPathComponent
                let display = execName.isEmpty ? rawName : execName
                resolved = ResolvedApp(key: "proc:\(display)", displayName: display, bundlePath: nil)
            }
        }

        if resolved == nil {
            if let running = NSRunningApplication(processIdentifier: pid) {
                if let bundleURL = running.bundleURL {
                    let name = running.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
                    resolved = ResolvedApp(key: bundleURL.path, displayName: name, bundlePath: bundleURL.path)
                } else if let name = running.localizedName, !name.isEmpty {
                    resolved = ResolvedApp(key: "proc:\(name)", displayName: name, bundlePath: nil)
                }
            }
        }

        let finalResolved = resolved ?? ResolvedApp(key: "proc:\(rawName)", displayName: rawName, bundlePath: nil)
        resolvedCache[pid] = finalResolved
        return finalResolved
    }

    func refreshAsync(completion: (() -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            if self.isPolling {
                self.lock.unlock()
                return
            }
            self.isPolling = true
            self.lock.unlock()

            defer {
                self.lock.lock()
                self.isPolling = false
                self.lock.unlock()
            }

            let now = CFAbsoluteTimeGetCurrent()
            guard let output = Self.runNettopOnce() else {
                if let completion = completion {
                    DispatchQueue.main.async(execute: completion)
                }
                return
            }

            let rows = Self.parseNettopOutput(output)
            var nextByPid: [Int32: PidSnapshot] = [:]
            nextByPid.reserveCapacity(rows.count)

            var aggregated: [String: (app: ResolvedApp, pids: Set<Int32>, downBps: Double, upBps: Double)] = [:]
            let hadBaseline = !self.previousByPid.isEmpty

            for row in rows {
                nextByPid[row.pid] = PidSnapshot(
                    rawName: row.rawName,
                    bytesIn: row.bytesIn,
                    bytesOut: row.bytesOut,
                    timestamp: now
                )

                guard let prev = self.previousByPid[row.pid] else { continue }
                let dt = max(0.2, now - prev.timestamp)
                let deltaIn = row.bytesIn >= prev.bytesIn ? Double(row.bytesIn - prev.bytesIn) : 0
                let deltaOut = row.bytesOut >= prev.bytesOut ? Double(row.bytesOut - prev.bytesOut) : 0

                let downBps = deltaIn / dt
                let upBps = deltaOut / dt
                if downBps + upBps < 64.0 {
                    continue
                }

                let app = self.resolveApp(pid: row.pid, rawName: row.rawName)
                if var existing = aggregated[app.key] {
                    existing.pids.insert(row.pid)
                    existing.downBps += downBps
                    existing.upBps += upBps
                    aggregated[app.key] = existing
                } else {
                    aggregated[app.key] = (app: app, pids: [row.pid], downBps: downBps, upBps: upBps)
                }
            }

            let activePids = Set(nextByPid.keys)
            for pid in self.resolvedCache.keys where !activePids.contains(pid) {
                self.resolvedCache.removeValue(forKey: pid)
            }
            self.previousByPid = nextByPid

            var sortedApps = aggregated.values.map { entry in
                AppNetworkUsage(
                    key: entry.app.key,
                    displayName: entry.app.displayName,
                    bundlePath: entry.app.bundlePath,
                    pids: Array(entry.pids),
                    downloadBytesPerSec: entry.downBps,
                    uploadBytesPerSec: entry.upBps
                )
            }
            sortedApps.sort { lhs, rhs in
                if lhs.totalBytesPerSec != rhs.totalBytesPerSec {
                    return lhs.totalBytesPerSec > rhs.totalBytesPerSec
                }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }

            self.lock.lock()
            self.latestApps = Array(sortedApps.prefix(25))
            if hadBaseline {
                self.hasCompletedBaseline = true
            }
            self.lock.unlock()

            if let completion = completion {
                DispatchQueue.main.async(execute: completion)
            }
        }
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

// MARK: - Custom App Usage Row View with Quick-Close Button

final class QuickCloseButton: NSButton {
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        title = ""
        if let sym = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            image = sym.withSymbolConfiguration(cfg) ?? sym
        } else {
            title = "×"
            font = NSFont.systemFont(ofSize: 13, weight: .bold)
        }
        contentTintColor = .tertiaryLabelColor
        toolTip = L10n.closeAppTooltip
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea {
            removeTrackingArea(area)
        }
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
        contentTintColor = .systemRed
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        contentTintColor = .tertiaryLabelColor
    }
}

final class AppUsageRowView: NSView {
    private let appUsage: AppNetworkUsage
    private let onQuickClose: (AppNetworkUsage, Bool) -> Void

    init(
        app: AppNetworkUsage,
        unit: SpeedUnit,
        width: CGFloat = 368,
        onQuickClose: @escaping (AppNetworkUsage, Bool) -> Void
    ) {
        self.appUsage = app
        self.onQuickClose = onQuickClose
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 28))

        let iconView = NSImageView(frame: NSRect(x: 12, y: 6, width: 16, height: 16))
        iconView.image = AppIconCache.shared.icon(for: app)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        let closeSize: CGFloat = 20
        let closeRightMargin: CGFloat = 10
        let closeX = width - closeRightMargin - closeSize
        if app.canQuickClose {
            let closeBtn = QuickCloseButton(frame: NSRect(x: closeX, y: 4, width: closeSize, height: closeSize))
            closeBtn.target = self
            closeBtn.action = #selector(handleCloseClick)
            addSubview(closeBtn)
        }

        let speedText = "↓ \(SpeedFormatter.appRowValue(bytesPerSec: app.downloadBytesPerSec, unit: unit))   ↑ \(SpeedFormatter.appRowValue(bytesPerSec: app.uploadBytesPerSec, unit: unit))"
        let speedLabel = NSTextField(labelWithString: speedText)
        speedLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        speedLabel.textColor = .secondaryLabelColor
        speedLabel.alignment = .right
        speedLabel.sizeToFit()
        let speedWidth = max(142, ceil(speedLabel.frame.width) + 4)
        let speedX = closeX - speedWidth - 8
        speedLabel.frame = NSRect(x: speedX, y: 6, width: speedWidth, height: 16)
        addSubview(speedLabel)

        let nameX: CGFloat = 34
        let nameWidth = max(84, speedX - nameX - 10)
        let nameLabel = NSTextField(labelWithString: app.displayName)
        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: nameX, y: 6, width: nameWidth, height: 16)
        addSubview(nameLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleCloseClick() {
        let force = NSEvent.modifierFlags.contains(.option)
        onQuickClose(appUsage, force)
    }
}

final class AppUsageHeaderView: NSView {
    init(leftTitle: String, rightTitle: String, width: CGFloat = 368) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 22))

        let leftLabel = NSTextField(labelWithString: leftTitle)
        leftLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        leftLabel.textColor = .secondaryLabelColor
        leftLabel.frame = NSRect(x: 12, y: 3, width: 170, height: 15)
        addSubview(leftLabel)

        let rightLabel = NSTextField(labelWithString: rightTitle)
        rightLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        rightLabel.textColor = .secondaryLabelColor
        rightLabel.alignment = .right
        rightLabel.frame = NSRect(x: width - 180, y: 3, width: 142, height: 15)
        addSubview(rightLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let mainMenu = NSMenu()
    private let appsSubmenu = NSMenu()
    private let languageSubmenu = NSMenu()

    private let systemMonitor = SystemNetworkMonitor()
    private let processMonitor = ProcessNetworkMonitor()

    private var speedTimer: Timer?
    private var processTimer: Timer?
    private var isAppsMenuOpen = false

    private var latestDownloadBps: Double = 0
    private var latestUploadBps: Double = 0

    // Menu items
    private let showUploadItem = NSMenuItem()
    private let showDownloadItem = NSMenuItem()
    private let hideArrowsItem = NSMenuItem()
    private let hideUnitItem = NSMenuItem()
    private let unitMbpsItem = NSMenuItem()
    private let unitMBsItem = NSMenuItem()
    private let activeAppsItem = NSMenuItem()
    private let languageItem = NSMenuItem()
    private let langViItem = NSMenuItem()
    private let langEnItem = NSMenuItem()
    private let launchAtLoginItem = NSMenuItem()
    private let quitItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setupMenus()
        updateStatusBarImage()

        _ = systemMonitor.sample()
        processMonitor.refreshAsync()

        let sTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickSystemSpeed()
        }
        RunLoop.main.add(sTimer, forMode: .common)
        speedTimer = sTimer

        let pTimer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.tickProcessUsage()
        }
        RunLoop.main.add(pTimer, forMode: .common)
        processTimer = pTimer
    }

    private func setupMenus() {
        mainMenu.delegate = self
        appsSubmenu.delegate = self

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

        activeAppsItem.submenu = appsSubmenu

        langViItem.title = "Tiếng Việt"
        langViItem.target = self
        langViItem.action = #selector(selectVietnamese)

        langEnItem.title = "English"
        langEnItem.target = self
        langEnItem.action = #selector(selectEnglish)

        languageSubmenu.addItem(langViItem)
        languageSubmenu.addItem(langEnItem)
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
        mainMenu.addItem(activeAppsItem)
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

        showUploadItem.title = L10n.showUpload
        showUploadItem.state = s.showUpload ? .on : .off

        showDownloadItem.title = L10n.showDownload
        showDownloadItem.state = s.showDownload ? .on : .off

        hideArrowsItem.title = L10n.hideArrows
        hideArrowsItem.state = s.hideArrows ? .on : .off

        hideUnitItem.title = L10n.hideUnit
        hideUnitItem.state = s.hideUnit ? .on : .off

        unitMbpsItem.title = L10n.unitMbps
        unitMbpsItem.state = s.unit == .mbps ? .on : .off

        unitMBsItem.title = L10n.unitMBs
        unitMBsItem.state = s.unit == .mbs ? .on : .off

        activeAppsItem.title = L10n.activeApps
        languageItem.title = L10n.language
        langViItem.state = s.language == .vi ? .on : .off
        langEnItem.state = s.language == .en ? .on : .off

        launchAtLoginItem.title = L10n.launchAtLogin
        launchAtLoginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off

        quitItem.title = L10n.quit
    }

    private func rebuildAppsSubmenu() {
        appsSubmenu.removeAllItems()
        let snapshot = processMonitor.currentSnapshot()
        let unit = Settings.shared.unit

        let headerItem = NSMenuItem()
        headerItem.isEnabled = false
        headerItem.view = AppUsageHeaderView(
            leftTitle: L10n.appsHeaderLeft,
            rightTitle: L10n.appsHeaderRight
        )
        appsSubmenu.addItem(headerItem)
        appsSubmenu.addItem(.separator())

        if !snapshot.hasBaseline && snapshot.apps.isEmpty {
            let loadingItem = NSMenuItem(title: L10n.measuringApps, action: nil, keyEquivalent: "")
            loadingItem.isEnabled = false
            appsSubmenu.addItem(loadingItem)
            return
        }

        if snapshot.apps.isEmpty {
            let emptyItem = NSMenuItem(title: L10n.noActiveApps, action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            appsSubmenu.addItem(emptyItem)
            return
        }

        for app in snapshot.apps {
            let item = NSMenuItem()
            item.view = AppUsageRowView(app: app, unit: unit) { [weak self] targetApp, force in
                self?.handleQuickClose(targetApp, force: force)
            }
            appsSubmenu.addItem(item)
        }
    }

    private func handleQuickClose(_ app: AppNetworkUsage, force: Bool) {
        AppTerminator.terminate(app: app, force: force)
        processMonitor.removeAppFromSnapshot(key: app.key)
        if isAppsMenuOpen {
            rebuildAppsSubmenu()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            self?.processMonitor.refreshAsync {
                guard let self = self, self.isAppsMenuOpen else { return }
                self.rebuildAppsSubmenu()
            }
        }
    }

    private func tickSystemSpeed() {
        let speed = systemMonitor.sample()
        latestDownloadBps = speed.downloadBytesPerSec
        latestUploadBps = speed.uploadBytesPerSec
        updateStatusBarImage()
    }

    private func tickProcessUsage() {
        processMonitor.refreshAsync { [weak self] in
            guard let self = self, self.isAppsMenuOpen else { return }
            self.rebuildAppsSubmenu()
        }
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
            processMonitor.refreshAsync()
        } else if menu === appsSubmenu {
            isAppsMenuOpen = true
            rebuildAppsSubmenu()
            processMonitor.refreshAsync { [weak self] in
                guard let self = self, self.isAppsMenuOpen else { return }
                self.rebuildAppsSubmenu()
            }
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === appsSubmenu {
            isAppsMenuOpen = false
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
    }

    @objc private func selectMBs() {
        Settings.shared.unit = .mbs
        refreshMenuTitlesAndStates()
        updateStatusBarImage()
    }

    @objc private func selectVietnamese() {
        Settings.shared.language = .vi
        refreshMenuTitlesAndStates()
    }

    @objc private func selectEnglish() {
        Settings.shared.language = .en
        refreshMenuTitlesAndStates()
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
        NSApp.terminate(nil)
    }
}

// MARK: - Self-Test for CI

func runSelfTest() -> Int32 {
    let mbpsWithUnit = SpeedFormatter.menuBarValue(bytesPerSec: 37_500, unit: .mbps, hideUnit: false)
    let mbpsNoUnit = SpeedFormatter.menuBarValue(bytesPerSec: 37_500, unit: .mbps, hideUnit: true)
    let mbsWithUnit = SpeedFormatter.menuBarValue(bytesPerSec: 250_000, unit: .mbs, hideUnit: false)
    let mbsNoUnit = SpeedFormatter.menuBarValue(bytesPerSec: 250_000, unit: .mbs, hideUnit: true)
    guard mbpsWithUnit == "0.30 Mbps",
          mbpsNoUnit == "0.30",
          mbsWithUnit == "0.25 MB/s",
          mbsNoUnit == "0.25" else {
        fputs("FAIL: SpeedFormatter mismatch: \(mbpsWithUnit), \(mbpsNoUnit), \(mbsWithUnit), \(mbsNoUnit)\n", stderr)
        return 1
    }

    let sysMon = SystemNetworkMonitor()
    _ = sysMon.sample()
    let sample = sysMon.sample()
    guard sample.downloadBytesPerSec >= 0 && sample.uploadBytesPerSec >= 0 else {
        fputs("FAIL: SystemNetworkMonitor negative speed\n", stderr)
        return 1
    }

    let syntheticCSV = """
    time,,bytes_in,bytes_out,
    07:55:00.000,Google Chrome H.1234,1048576,262144,
    07:55:00.000,Safari.5678,5242880,102400,
    07:55:00.000,curl.9999,2048,512,
    """
    let parsed = ProcessNetworkMonitor.parseNettopOutput(syntheticCSV)
    guard parsed.count == 3,
          parsed[0].pid == 1234 && parsed[0].bytesIn == 1048576 && parsed[0].bytesOut == 262144,
          parsed[1].pid == 5678 && parsed[1].bytesIn == 5242880 else {
        fputs("FAIL: Nettop synthetic parse failed: count=\(parsed.count)\n", stderr)
        return 1
    }

    // Verify self-protection in canQuickClose
    let selfApp = AppNetworkUsage(
        key: "self",
        displayName: "MacNetspeed",
        bundlePath: nil,
        pids: [ProcessInfo.processInfo.processIdentifier],
        downloadBytesPerSec: 100,
        uploadBytesPerSec: 100
    )
    let otherApp = AppNetworkUsage(
        key: "other",
        displayName: "Chrome",
        bundlePath: "/Applications/Google Chrome.app",
        pids: [99999],
        downloadBytesPerSec: 1000,
        uploadBytesPerSec: 500
    )
    guard !selfApp.canQuickClose && otherApp.canQuickClose else {
        fputs("FAIL: canQuickClose guard failed\n", stderr)
        return 1
    }

    if let liveOutput = ProcessNetworkMonitor.runNettopOnce() {
        let liveRows = ProcessNetworkMonitor.parseNettopOutput(liveOutput)
        print("SELFTEST: live nettop parsed \(liveRows.count) process rows")
    } else {
        print("SELFTEST: live nettop unavailable in runner environment (non-fatal)")
    }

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
                        fputs("FAIL: StatusBarRenderer zero size image\n", stderr)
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
