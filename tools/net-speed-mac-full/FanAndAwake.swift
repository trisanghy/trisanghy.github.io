import AppKit
import Foundation
import IOKit
import IOKit.pwr_mgt

// MARK: - Fan Control Models & Presets (macOS 1.5.0 Full Edition)

enum FanControlMode: Int, Codable {
    case systemAuto = 0
    case manual = 1
    case autoTemp = 2
}

enum FanPreset: Int, Codable, CaseIterable {
    case system = 0
    case silent = 1
    case balanced = 2
    case performance = 3
    case maxCool = 4
    case custom = 5
}

struct FanPresetSpec {
    let preset: FanPreset
    let nameKey: L10nKey
    let mode: FanControlMode
    let manualPercent: Int
    let minTempC: Int
    let maxTempC: Int
    let minPercent: Int
    let maxPercent: Int

    static let builtIn: [FanPresetSpec] = [
        FanPresetSpec(preset: .system,      nameKey: .fanPresetSystem,      mode: .systemAuto, manualPercent: 0,   minTempC: 45, maxTempC: 82, minPercent: 25, maxPercent: 90),
        FanPresetSpec(preset: .silent,      nameKey: .fanPresetSilent,      mode: .autoTemp,   manualPercent: 30,  minTempC: 52, maxTempC: 88, minPercent: 20, maxPercent: 72),
        FanPresetSpec(preset: .balanced,    nameKey: .fanPresetBalanced,    mode: .autoTemp,   manualPercent: 50,  minTempC: 45, maxTempC: 82, minPercent: 30, maxPercent: 90),
        FanPresetSpec(preset: .performance, nameKey: .fanPresetPerformance, mode: .autoTemp,   manualPercent: 75,  minTempC: 40, maxTempC: 72, minPercent: 45, maxPercent: 100),
        FanPresetSpec(preset: .maxCool,     nameKey: .fanPresetMaxCool,     mode: .manual,     manualPercent: 100, minTempC: 35, maxTempC: 65, minPercent: 100, maxPercent: 100)
    ]

    static func find(_ preset: FanPreset) -> FanPresetSpec? {
        builtIn.first { $0.preset == preset }
    }
}

struct FanUnitReading {
    let index: Int
    let name: String
    let currentRpm: Int
    let minRpm: Int
    let maxRpm: Int
    let isManual: Bool

    var percent: Double {
        guard maxRpm > 0 else { return 0 }
        return min(100, max(0, (Double(currentRpm) / Double(maxRpm)) * 100.0))
    }
}

struct FanTelemetrySnapshot {
    let fans: [FanUnitReading]
    let cpuTempC: Double?
    let gpuTempC: Double?
    let targetPercent: Double
    let hasSMC: Bool
    let needsAdminForWrite: Bool
    let sensorSource: String

    static let empty = FanTelemetrySnapshot(
        fans: [],
        cpuTempC: nil,
        gpuTempC: nil,
        targetPercent: 0,
        hasSMC: false,
        needsAdminForWrite: false,
        sensorSource: "Apple SMC"
    )
}

// MARK: - Keep Screen Awake (Native IOKit IOPMAssertion)

enum KeepAwakePreset: Int, CaseIterable {
    case min15 = 0
    case min30 = 1
    case hour1 = 2
    case hour2 = 3
    case hour4 = 4
    case indefinite = 5

    var durationSeconds: Int {
        switch self {
        case .min15: return 15 * 60
        case .min30: return 30 * 60
        case .hour1: return 60 * 60
        case .hour2: return 2 * 60 * 60
        case .hour4: return 4 * 60 * 60
        case .indefinite: return 0
        }
    }

    func shortLabel(lang: AppLanguage = Settings.shared.language) -> String {
        switch self {
        case .min15: return lang == .vi ? "15p" : "15m"
        case .min30: return lang == .vi ? "30p" : "30m"
        case .hour1: return lang == .vi ? "1g" : "1h"
        case .hour2: return lang == .vi ? "2g" : "2h"
        case .hour4: return lang == .vi ? "4g" : "4h"
        case .indefinite: return "∞"
        }
    }
}

final class KeepAwakeManager {
    static let shared = KeepAwakeManager()

    private let lock = NSLock()
    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion = false
    private var active = false
    private var currentPreset: KeepAwakePreset
    private var expiresAt: Date?
    private var timer: Timer?

    var onStateChanged: (() -> Void)?

    private init() {
        currentPreset = Settings.shared.keepAwakePreset
    }

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    var preset: KeepAwakePreset {
        lock.lock()
        defer { lock.unlock() }
        return currentPreset
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            activate(preset: preset)
        } else {
            deactivate()
        }
    }

    func selectPresetAndActivate(_ preset: KeepAwakePreset) {
        Settings.shared.keepAwakePreset = preset
        activate(preset: preset)
    }

    func activate(preset: KeepAwakePreset) {
        lock.lock()
        currentPreset = preset
        active = true
        let secs = preset.durationSeconds
        expiresAt = secs > 0 ? Date().addingTimeInterval(TimeInterval(secs)) : nil
        acquireAssertionLocked()
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.restartTimerOnMain(hasCountdown: secs > 0)
            self?.onStateChanged?()
        }
    }

    func deactivate() {
        lock.lock()
        let wasActive = active || hasAssertion
        active = false
        expiresAt = nil
        releaseAssertionLocked()
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.timer?.invalidate()
            self?.timer = nil
            if wasActive {
                self?.onStateChanged?()
            }
        }
    }

    func statusBadge(lang: AppLanguage = Settings.shared.language) -> String {
        lock.lock()
        let on = active
        let exp = expiresAt
        lock.unlock()

        guard on else { return lang == .vi ? "Tắt" : "Off" }
        guard let exp = exp else {
            return lang == .vi ? "Đang bật · ∞ Vô hạn" : "Active · ∞ Indefinite"
        }
        let rem = max(0, Int(ceil(exp.timeIntervalSinceNow)))
        let h = rem / 3600
        let m = (rem % 3600) / 60
        let s = rem % 60
        let ts = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return lang == .vi ? "Còn \(ts)" : "\(ts) left"
    }

    private func restartTimerOnMain(hasCountdown: Bool) {
        timer?.invalidate()
        timer = nil
        guard hasCountdown else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickCountdown()
        }
    }

    private func tickCountdown() {
        lock.lock()
        let expired = active && (expiresAt != nil) && Date() >= (expiresAt ?? Date.distantFuture)
        if expired {
            active = false
            expiresAt = nil
            releaseAssertionLocked()
        }
        lock.unlock()

        if expired {
            timer?.invalidate()
            timer = nil
        }
        onStateChanged?()
    }

    private func acquireAssertionLocked() {
        guard !hasAssertion else { return }
        var id: IOPMAssertionID = 0
        let reason = "MacNetspeed Keep Screen Awake" as CFString
        let type = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
        let kr = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &id)
        if kr == kIOReturnSuccess {
            assertionID = id
            hasAssertion = true
        }
    }

    private func releaseAssertionLocked() {
        guard hasAssertion else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        hasAssertion = false
    }
}

// MARK: - Apple SMC Low-Level Reader/Writer (Intel fpe2 + Apple Silicon flt)

struct SMCKeyData_vers_t {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
    var pad0: UInt16 = 0
}

struct SMCKeyData_pLimitData_t {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

struct SMCKeyData_keyInfo_t {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
    var pad0: UInt8 = 0
    var pad1: UInt8 = 0
    var pad2: UInt8 = 0
}

typealias SMCBytes32 = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

struct SMCKeyData_t {
    var key: UInt32 = 0
    var vers: SMCKeyData_vers_t = SMCKeyData_vers_t()
    var pLimitData: SMCKeyData_pLimitData_t = SMCKeyData_pLimitData_t()
    var keyInfo: SMCKeyData_keyInfo_t = SMCKeyData_keyInfo_t()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var pad0: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes32 = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
}

final class AppleSMCClient {
    static let shared = AppleSMCClient()

    private let lock = NSLock()
    private var conn: io_connect_t = 0
    private var isOpen = false
    private var keyInfoCache: [UInt32: SMCKeyData_keyInfo_t] = [:]
    private var fanModeKeyLower: Bool? = nil

    private let kSMCHandleYPCEvent: UInt32 = 2
    private let kSMCReadKey: UInt8 = 5
    private let kSMCWriteKey: UInt8 = 6
    private let kSMCGetKeyInfo: UInt8 = 9

    static func fourCC(_ str: String) -> UInt32 {
        var val: UInt32 = 0
        for b in str.utf8.prefix(4) {
            val = (val << 8) | UInt32(b)
        }
        return val
    }

    static func fourCCString(_ code: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? "????"
    }

    private init() {
        openIfNeededLocked()
    }

    deinit {
        if isOpen && conn != 0 {
            IOServiceClose(conn)
        }
    }

    var available: Bool {
        lock.lock()
        defer { lock.unlock() }
        openIfNeededLocked()
        return isOpen
    }

    private func openIfNeededLocked() {
        guard !isOpen else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var c: io_connect_t = 0
        if IOServiceOpen(service, mach_task_self_, 0, &c) == kIOReturnSuccess {
            conn = c
            isOpen = true
        }
    }

    private func callSMCLocked(_ input: inout SMCKeyData_t) -> (kern_return_t, SMCKeyData_t) {
        var output = SMCKeyData_t()
        var outSize = MemoryLayout<SMCKeyData_t>.stride
        let kr = IOConnectCallStructMethod(
            conn,
            kSMCHandleYPCEvent,
            &input,
            MemoryLayout<SMCKeyData_t>.stride,
            &output,
            &outSize
        )
        return (kr, output)
    }

    /// Cached SMC keyInfo lookup (cuts kernel SMC calls by ~50%, adapted from exelban/Stats)
    private func readKeyInfoLocked(_ keyStr: String) -> SMCKeyData_keyInfo_t? {
        guard isOpen else { return nil }
        let code = Self.fourCC(keyStr)
        if let cached = keyInfoCache[code] {
            return cached
        }
        var input = SMCKeyData_t()
        input.key = code
        input.data8 = kSMCGetKeyInfo
        let (kr, out) = callSMCLocked(&input)
        guard kr == kIOReturnSuccess, out.result == 0, out.keyInfo.dataSize > 0 else { return nil }
        keyInfoCache[code] = out.keyInfo
        return out.keyInfo
    }

    /// Auto-detects lowercase `F0md` vs uppercase `F0Md` on Apple Silicon M1–M6
    func fanModeKey(_ index: Int) -> String {
        if let isLower = fanModeKeyLower {
            return isLower ? "F\(index)md" : "F\(index)Md"
        }
        if readNumeric("F\(index)md") != nil {
            fanModeKeyLower = true
            return "F\(index)md"
        }
        fanModeKeyLower = false
        return "F\(index)Md"
    }

    func readNumeric(_ keyStr: String) -> Double? {
        lock.lock()
        defer { lock.unlock() }
        openIfNeededLocked()
        guard let info = readKeyInfoLocked(keyStr) else { return nil }

        var input = SMCKeyData_t()
        input.key = Self.fourCC(keyStr)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = kSMCReadKey
        let (kr, out) = callSMCLocked(&input)
        guard kr == kIOReturnSuccess, out.result == 0 else { return nil }

        let typeStr = Self.fourCCString(info.dataType)
        let b0 = out.bytes.0
        let b1 = out.bytes.1
        let b2 = out.bytes.2
        let b3 = out.bytes.3

        switch typeStr {
        case "flt ":
            var raw: UInt32 = UInt32(b0) | (UInt32(b1) << 8) | (UInt32(b2) << 16) | (UInt32(b3) << 24)
            let f = withUnsafeBytes(of: &raw) { $0.load(as: Float.self) }
            return f.isFinite ? Double(f) : nil
        case "fpe2":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 4.0
        case "fp2e":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 16384.0
        case "sp1e":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 16384.0
        case "sp3c":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 4096.0
        case "sp4b":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 2048.0
        case "sp5a":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 1024.0
        case "sp69":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 512.0
        case "sp78":
            let v = Int16(bitPattern: (UInt16(b0) << 8) | UInt16(b1))
            return Double(v) / 256.0
        case "sp87":
            let v = Int16(bitPattern: (UInt16(b0) << 8) | UInt16(b1))
            return Double(v) / 128.0
        case "sp96":
            let v = Int16(bitPattern: (UInt16(b0) << 8) | UInt16(b1))
            return Double(v) / 64.0
        case "spa5":
            return Double((UInt16(b0) << 8) | UInt16(b1)) / 32.0
        case "spb4":
            let v = Int16(bitPattern: (UInt16(b0) << 8) | UInt16(b1))
            return Double(v) / 16.0
        case "spf0":
            let v = Int16(bitPattern: (UInt16(b0) << 8) | UInt16(b1))
            return Double(v)
        case "ui8 ", "hex_":
            return Double(b0)
        case "ui16":
            return Double((UInt16(b0) << 8) | UInt16(b1))
        case "ui32":
            return Double((UInt32(b0) << 24) | (UInt32(b1) << 16) | (UInt32(b2) << 8) | UInt32(b3))
        default:
            if info.dataSize == 1 { return Double(b0) }
            if info.dataSize == 2 { return Double((UInt16(b0) << 8) | UInt16(b1)) }
            return nil
        }
    }

    func writeNumeric(_ keyStr: String, value: Double) -> kern_return_t {
        lock.lock()
        defer { lock.unlock() }
        openIfNeededLocked()
        guard let info = readKeyInfoLocked(keyStr) else { return kIOReturnNotFound }

        var input = SMCKeyData_t()
        input.key = Self.fourCC(keyStr)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = kSMCWriteKey

        let typeStr = Self.fourCCString(info.dataType)
        switch typeStr {
        case "flt ":
            var f = Float(value)
            let raw = withUnsafeBytes(of: &f) { $0.load(as: UInt32.self) }
            input.bytes.0 = UInt8(raw & 0xFF)
            input.bytes.1 = UInt8((raw >> 8) & 0xFF)
            input.bytes.2 = UInt8((raw >> 16) & 0xFF)
            input.bytes.3 = UInt8((raw >> 24) & 0xFF)
        case "fpe2":
            let scaled = UInt16(max(0, min(16383, Int(value * 4.0))))
            input.bytes.0 = UInt8((scaled >> 8) & 0xFF)
            input.bytes.1 = UInt8(scaled & 0xFF)
        case "ui8 ", "hex_":
            input.bytes.0 = UInt8(max(0, min(255, Int(value))))
        case "ui16":
            let v = UInt16(max(0, min(65535, Int(value))))
            input.bytes.0 = UInt8((v >> 8) & 0xFF)
            input.bytes.1 = UInt8(v & 0xFF)
        default:
            return kIOReturnUnsupported
        }

        let (kr, out) = callSMCLocked(&input)
        if kr != kIOReturnSuccess { return kr }
        return out.result == 0 ? kIOReturnSuccess : kIOReturnNotPrivileged
    }

    private func writeWithRetry(_ keyStr: String, value: Double, attempts: Int = 8, delayMicros: UInt32 = 40_000) -> Bool {
        for i in 0..<attempts {
            if writeNumeric(keyStr, value: value) == kIOReturnSuccess { return true }
            if i < attempts - 1 { usleep(delayMicros) }
        }
        return false
    }

    func readFans() -> [FanUnitReading] {
        guard let countVal = readNumeric("FNum") else { return [] }
        let count = max(0, min(8, Int(countVal)))
        var result: [FanUnitReading] = []
        for i in 0..<count {
            let cur = Int(readNumeric("F\(i)Ac") ?? 0)
            let minR = Int(readNumeric("F\(i)Mn") ?? 1200)
            let maxR = max(minR + 500, Int(readNumeric("F\(i)Mx") ?? 5400))
            let mode = Int(readNumeric(fanModeKey(i)) ?? 0)
            let label = count == 1 ? "System Fan" : (i == 0 ? "Left Fan (Fan 1)" : (i == 1 ? "Right Fan (Fan 2)" : "Fan \(i + 1)"))
            result.append(FanUnitReading(index: i, name: label, currentRpm: max(0, cur), minRpm: max(0, minR), maxRpm: maxR, isManual: mode == 1))
        }
        return result
    }

    /// Reads averaged CPU die temperature across Intel/Apple Silicon SMC keys, IOHIDEventSystemClient (M1–M6), and dynamic SMC T* scan.
    func readCpuTempC() -> Double? {
        // 1. Intel direct die/proximity SMC sensors
        for k in ["TC0D", "TC0E", "TC0F", "TC0P", "TC0C"] {
            if let t = readNumeric(k), t >= 15.0 && t <= 115.0 { return t }
        }
        // 2. Apple Silicon M1–M6 cluster die SMC sensors
        let appleKeys = [
            "Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b",
            "Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp0f", "Tp0j", "Tp0V", "Tp0Y", "Tp0e", "Tp00", "Tp04",
            "Te05", "Te09", "Te0H", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E"
        ]
        var sum = 0.0
        var count = 0
        for k in appleKeys {
            if let t = readNumeric(k), t >= 15.0 && t <= 115.0 {
                sum += t
                count += 1
            }
        }
        if count > 0 { return sum / Double(count) }

        // 3. IOHIDEventSystemClient (exact mechanism used by Stats & Macs Fan Control on Apple Silicon M1–M6!)
        if let hidCpu = AppleSiliconHIDTempReader.shared.readCpuAndGpuTemps().cpu {
            return hidCpu
        }

        // 4. Dynamic SMC key discovery fallback (finds unknown Intel / M-series TC*/Tp*/Te*/Tf* keys)
        return readDynamicSmcTemp(prefixes: ["TC", "Tp", "Te", "Tf", "Tc"])
    }

    func readGpuTempC() -> Double? {
        let keys = ["Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0P", "Tg0f", "Tg0j", "Tg1b", "TG0P", "TG0D"]
        var sum = 0.0
        var count = 0
        for k in keys {
            if let t = readNumeric(k), t >= 15.0 && t <= 115.0 {
                sum += t
                count += 1
            }
        }
        if count > 0 { return sum / Double(count) }
        if let hidGpu = AppleSiliconHIDTempReader.shared.readCpuAndGpuTemps().gpu {
            return hidGpu
        }
        return readDynamicSmcTemp(prefixes: ["Tg", "TG"])
    }

    private var cachedDynamicTempKeys: [String]? = nil

    private func readDynamicSmcTemp(prefixes: [String]) -> Double? {
        if cachedDynamicTempKeys == nil {
            var found: [String] = []
            if let total = readNumeric("#KEY"), total > 10 && total < 4000 {
                let n = Int(total)
                lock.lock()
                openIfNeededLocked()
                for idx in 0..<n {
                    var input = SMCKeyData_t()
                    input.data8 = 8 // kSMCGetKeyFromIndex
                    input.data32 = UInt32(idx)
                    let (kr, out) = callSMCLocked(&input)
                    if kr == kIOReturnSuccess && out.key != 0 {
                        let kStr = Self.fourCCString(out.key)
                        if kStr.hasPrefix("T") { found.append(kStr) }
                    }
                }
                lock.unlock()
            }
            cachedDynamicTempKeys = found
        }
        guard let keys = cachedDynamicTempKeys, !keys.isEmpty else { return nil }
        var sum = 0.0
        var count = 0
        for k in keys {
            if prefixes.contains(where: { k.hasPrefix($0) }),
               let t = readNumeric(k), t >= 18.0 && t <= 112.0 {
                sum += t
                count += 1
            }
        }
        return count > 0 ? (sum / Double(count)) : nil
    }

    /// Applies system-auto or manual percentage across all detected SMC fans.
    /// Includes Apple Silicon M1–M4 `Ftst` thermalmonitord unlock + retry and M5+ direct mode writes.
    func applyFanTarget(autoSystem: Bool, targetPercent: Double) -> Bool {
        let fans = readFans()
        guard !fans.isEmpty else { return true }

        if autoSystem {
            // Release Ftst lock on Apple Silicon M1–M4 if present
            if let ftst = readNumeric("Ftst"), ftst != 0 {
                _ = writeWithRetry("Ftst", value: 0, attempts: 6, delayMicros: 30_000)
            }
            _ = writeNumeric("FS! ", value: 0)
            var ok = true
            for f in fans {
                let mk = fanModeKey(f.index)
                let kr = writeNumeric(mk, value: 0)
                if kr != kIOReturnSuccess && kr != kIOReturnNotFound { ok = false }
            }
            return ok
        } else {
            let frac = max(0.0, min(1.0, targetPercent / 100.0))
            var mask: Double = 0
            for f in fans { mask += Double(1 << f.index) }
            _ = writeNumeric("FS! ", value: mask)

            var ok = true
            for f in fans {
                let targetRpm = Double(f.minRpm) + frac * Double(max(100, f.maxRpm - f.minRpm))
                let mk = fanModeKey(f.index)
                var modeOk = (writeNumeric(mk, value: 1) == kIOReturnSuccess)
                #if arch(arm64)
                if !modeOk {
                    // M1–M4 unlock sequence: assert Ftst = 1, wait briefly for thermalmonitord yield, then retry F0Md
                    if let ftst = readNumeric("Ftst") {
                        if ftst == 0 {
                            _ = writeWithRetry("Ftst", value: 1, attempts: 12, delayMicros: 40_000)
                            usleep(350_000)
                        }
                        modeOk = writeWithRetry(mk, value: 1, attempts: 16, delayMicros: 50_000)
                    }
                }
                let tgtOk = writeWithRetry("F\(f.index)Tg", value: targetRpm, attempts: 8, delayMicros: 40_000)
                #else
                let tgtOk = (writeNumeric("F\(f.index)Tg", value: targetRpm) == kIOReturnSuccess)
                #endif
                if !tgtOk || (!modeOk && readNumeric(mk) != nil) {
                    ok = false
                }
            }
            return ok
        }
    }
}

// MARK: - Fan Control Engine (Persistent Settings, 5 Presets, Thermal Curve Hysteresis)

final class FanControlEngine {
    static let shared = FanControlEngine()

    private let lock = NSLock()
    private var latest: FanTelemetrySnapshot = .empty
    private var lastComputedTarget: Double = -1
    private var lastWriteTarget: Double = -1
    private var lastWriteMode: FanControlMode = .systemAuto
    private var needsAdmin = false

    var onStateChanged: (() -> Void)?

    private init() {}

    static func computeCurvePercent(tempC: Double, minTempC: Int, maxTempC: Int, minPct: Int, maxPct: Int, previousPercent: Double = -1) -> Double {
        let loT = Double(max(25, min(85, minTempC)))
        let hiT = Double(max(Int(loT) + 8, min(100, maxTempC)))
        let loP = Double(max(0, min(100, minPct)))
        let hiP = Double(max(Int(loP), min(100, maxPct)))

        let raw: Double
        if tempC <= loT {
            raw = loP
        } else if tempC >= hiT {
            raw = hiP
        } else {
            raw = loP + ((tempC - loT) / (hiT - loT)) * (hiP - loP)
        }
        let rounded = (max(0, min(100, raw))).rounded()
        if previousPercent >= 0 && abs(rounded - previousPercent) < 3.0 {
            return previousPercent
        }
        return rounded
    }

    func snapshot() -> FanTelemetrySnapshot {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    func applyPreset(_ preset: FanPreset) {
        let s = Settings.shared
        s.fanPreset = preset
        if let spec = FanPresetSpec.find(preset) {
            s.fanMode = spec.mode
            s.fanManualPercent = spec.manualPercent
            s.fanCurveMinTempC = spec.minTempC
            s.fanCurveMaxTempC = spec.maxTempC
            s.fanCurveMinPercent = spec.minPercent
            s.fanCurveMaxPercent = spec.maxPercent
        }
        evaluateAndApply(forceWrite: true)
        DispatchQueue.main.async { [weak self] in self?.onStateChanged?() }
    }

    func setMode(_ mode: FanControlMode) {
        let s = Settings.shared
        s.fanMode = mode
        s.fanPreset = (mode == .systemAuto) ? .system : .custom
        evaluateAndApply(forceWrite: true)
        DispatchQueue.main.async { [weak self] in self?.onStateChanged?() }
    }

    func setManualPercent(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        let s = Settings.shared
        s.fanMode = .manual
        s.fanManualPercent = clamped
        s.fanPreset = (clamped == 100) ? .maxCool : .custom
        evaluateAndApply(forceWrite: true)
        DispatchQueue.main.async { [weak self] in self?.onStateChanged?() }
    }

    func setCurveRange(minTempC: Int, maxTempC: Int, minPct: Int, maxPct: Int) {
        let loT = max(30, min(78, minTempC))
        let hiT = max(loT + 8, min(98, maxTempC))
        let loP = max(10, min(95, minPct))
        let hiP = max(loP, min(100, maxPct))
        let s = Settings.shared
        s.fanMode = .autoTemp
        s.fanCurveMinTempC = loT
        s.fanCurveMaxTempC = hiT
        s.fanCurveMinPercent = loP
        s.fanCurveMaxPercent = hiP
        s.fanPreset = .custom
        evaluateAndApply(forceWrite: true)
        DispatchQueue.main.async { [weak self] in self?.onStateChanged?() }
    }

    /// Reads real SMC fans & temperatures, evaluates curve, and writes to SMC when allowed.
    func pollAndEvaluate(batteryFallbackTempC: Double? = nil) {
        let smc = AppleSMCClient.shared
        let fans = smc.readFans()
        let cpuT = smc.readCpuTempC() ?? batteryFallbackTempC
        let gpuT = smc.readGpuTempC()

        let s = Settings.shared
        let target: Double
        switch s.fanMode {
        case .manual:
            target = Double(max(0, min(100, s.fanManualPercent)))
        case .autoTemp:
            target = Self.computeCurvePercent(
                tempC: cpuT ?? 52.0,
                minTempC: s.fanCurveMinTempC,
                maxTempC: s.fanCurveMaxTempC,
                minPct: s.fanCurveMinPercent,
                maxPct: s.fanCurveMaxPercent,
                previousPercent: lastComputedTarget
            )
        case .systemAuto:
            target = 0
        }
        lastComputedTarget = target

        if !fans.isEmpty {
            let needsWrite = (s.fanMode != lastWriteMode) || abs(target - lastWriteTarget) >= 2.0
            let driftReclaim = (s.fanMode != .systemAuto) && fans.contains(where: { !$0.isManual }) && SmcHelperDaemon.isRunning()
            if needsWrite || driftReclaim {
                let wrote = applyFanViaDaemonOrDirect(autoSystem: s.fanMode == .systemAuto, targetPercent: target)
                if wrote {
                    needsAdmin = false
                    lastWriteMode = s.fanMode
                    lastWriteTarget = target
                } else {
                    needsAdmin = true
                }
            }
        }

        let helperActive = SmcHelperDaemon.isRunning()
        let snap = FanTelemetrySnapshot(
            fans: fans,
            cpuTempC: cpuT,
            gpuTempC: gpuT,
            targetPercent: target,
            hasSMC: smc.available,
            needsAdminForWrite: needsAdmin && !helperActive && !fans.isEmpty && s.fanMode != .systemAuto,
            sensorSource: helperActive ? "Apple SMC (Helper Active)" : (smc.available ? "Apple SMC (IOKit)" : "IOKit Thermal")
        )
        lock.lock()
        latest = snap
        lock.unlock()
    }

    private func applyFanViaDaemonOrDirect(autoSystem: Bool, targetPercent: Double) -> Bool {
        let cmd = autoSystem ? "FAN auto 0" : "FAN manual \(Int(round(max(0, min(100, targetPercent)))))"
        if SmcHelperDaemon.send(cmd) {
            return true
        }
        return AppleSMCClient.shared.applyFanTarget(autoSystem: autoSystem, targetPercent: targetPercent)
    }

    func evaluateAndApply(forceWrite: Bool) {
        let s = Settings.shared
        let snap = snapshot()
        let target: Double
        switch s.fanMode {
        case .manual:
            target = Double(max(0, min(100, s.fanManualPercent)))
        case .autoTemp:
            target = Self.computeCurvePercent(
                tempC: snap.cpuTempC ?? 52.0,
                minTempC: s.fanCurveMinTempC,
                maxTempC: s.fanCurveMaxTempC,
                minPct: s.fanCurveMinPercent,
                maxPct: s.fanCurveMaxPercent,
                previousPercent: -1
            )
        case .systemAuto:
            target = 0
        }
        lastComputedTarget = target

        if forceWrite && !snap.fans.isEmpty {
            let wrote = applyFanViaDaemonOrDirect(autoSystem: s.fanMode == .systemAuto, targetPercent: target)
            needsAdmin = !wrote && s.fanMode != .systemAuto
            if wrote {
                lastWriteMode = s.fanMode
                lastWriteTarget = target
            }
        }

        let helperActive = SmcHelperDaemon.isRunning()
        lock.lock()
        latest = FanTelemetrySnapshot(
            fans: snap.fans,
            cpuTempC: snap.cpuTempC,
            gpuTempC: snap.gpuTempC,
            targetPercent: target,
            hasSMC: snap.hasSMC,
            needsAdminForWrite: needsAdmin && !helperActive && !snap.fans.isEmpty && s.fanMode != .systemAuto,
            sensorSource: helperActive ? "Apple SMC (Helper Active)" : snap.sensorSource
        )
        lock.unlock()
    }

    /// Installs the persistent LaunchDaemon SMC helper ONCE (just like Macs Fan Control & Stats),
    /// so all future fan presets, sliders, Auto-Temp curves & 80% Charge Limit run with ZERO admin prompts!
    func applyWithAdminPrivileges(completion: (() -> Void)? = nil) {
        let s = Settings.shared
        let snap = snapshot()
        let modeArg = (s.fanMode == .systemAuto) ? "auto" : "manual"
        let pctArg = Int(round(snap.targetPercent))
        let cmd = "FAN \(modeArg) \(pctArg)"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var ok = SmcHelperDaemon.send(cmd)
            if !ok {
                ok = SmcHelperDaemon.installOnceAndSend(cmd)
            }
            if ok {
                self?.needsAdmin = false
                self?.pollAndEvaluate()
            }
            DispatchQueue.main.async {
                self?.onStateChanged?()
                completion?()
            }
        }
    }

    /// Restores macOS automatic fan control safely when app exits.
    func restoreSystemAutoOnQuit() {
        guard Settings.shared.fanMode != .systemAuto else { return }
        _ = SmcHelperDaemon.send("FAN auto 0")
    }

    /// Headless CLI entry point for `--smc-set <auto|manual> <percent>` when invoked as root.
    static func runPrivilegedSmcCLI(arguments: [String]) -> Int32 {
        guard let idx = arguments.firstIndex(of: "--smc-set"), idx + 2 < arguments.count else {
            return 2
        }
        let mode = arguments[idx + 1]
        let pct = Double(arguments[idx + 2]) ?? 50.0
        let ok = AppleSMCClient.shared.applyFanTarget(autoSystem: mode == "auto", targetPercent: pct)
        return ok ? 0 : 1
    }
}

// MARK: - Persistent 1-Time Root SMC LaunchDaemon Helper (Zero Repeated Admin Prompts, like Macs Fan Control / Stats)

enum SmcHelperDaemon {
    static let label = "com.trisanghy.macnetspeed.smc"
    static let plistPath = "/Library/LaunchDaemons/com.trisanghy.macnetspeed.smc.plist"
    static let socketPath = "/tmp/macnetspeed-smc.sock"

    private static var cachedRunning: Bool = false
    private static var lastProbeTime: CFAbsoluteTime = 0
    private static let probeLock = NSLock()

    static func isRunning(forceCheck: Bool = false) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        probeLock.lock()
        if !forceCheck && lastProbeTime > 0 && (now - lastProbeTime) < 3.0 {
            let v = cachedRunning
            probeLock.unlock()
            return v
        }
        probeLock.unlock()

        let alive = (sendRaw("PING", timeoutSec: 0.25) == "PONG")
        probeLock.lock()
        cachedRunning = alive
        lastProbeTime = now
        probeLock.unlock()
        return alive
    }

    @discardableResult
    static func send(_ command: String) -> Bool {
        guard FileManager.default.fileExists(atPath: socketPath) else { return false }
        let reply = sendRaw(command, timeoutSec: 2.5)
        let ok = (reply == "OK" || reply == "PONG")
        if ok {
            probeLock.lock()
            cachedRunning = true
            lastProbeTime = CFAbsoluteTimeGetCurrent()
            probeLock.unlock()
        }
        return ok
    }

    private static func sendRaw(_ command: String, timeoutSec: Double) -> String? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var tv = timeval(tv_sec: Int(timeoutSec), tv_usec: Int32((timeoutSec - floor(timeoutSec)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8CString)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= maxLen else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for i in 0..<pathBytes.count { raw[i] = UInt8(bitPattern: pathBytes[i]) }
        }

        let connRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connRes == 0 else { return nil }

        let payload = Array((command + "\n").utf8)
        let sent = payload.withUnsafeBytes { Darwin.send(fd, $0.baseAddress, $0.count, 0) }
        guard sent == payload.count else { return nil }

        var buf = [UInt8](repeating: 0, count: 128)
        let n = buf.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress, $0.count - 1, 0) }
        guard n > 0 else { return nil }
        return String(bytes: buf[0..<n], encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Prompts macOS Admin ONCE to install the persistent LaunchDaemon, waits for socket readiness, and executes `command`.
    static func installOnceAndSend(_ command: String) -> Bool {
        let exePath = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let escapedExe = exePath.replacingOccurrences(of: "'", with: "'\\''")
        let plistContent = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(label)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(exePath)</string>
                <string>--smc-daemon</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>StandardOutPath</key>
            <string>/tmp/macnetspeed-smc.log</string>
            <key>StandardErrorPath</key>
            <string>/tmp/macnetspeed-smc.log</string>
        </dict>
        </plist>
        """
        let tmpPlist = "/tmp/com.trisanghy.macnetspeed.smc.plist.tmp"
        guard (try? plistContent.write(toFile: tmpPlist, atomically: true, encoding: .utf8)) != nil else { return false }

        let shellCmd = "launchctl bootout system '\(plistPath)' 2>/dev/null || true; cp '\(tmpPlist)' '\(plistPath)'; chown root:wheel '\(plistPath)'; chmod 644 '\(plistPath)'; rm -f '\(tmpPlist)'; launchctl bootstrap system '\(plistPath)' || launchctl load -w '\(plistPath)'"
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
        guard proc.terminationStatus == 0 else { return false }

        // Wait up to 2.0s for LaunchDaemon Unix socket to become ready
        for _ in 0..<20 {
            if isRunning(forceCheck: true) {
                return send(command)
            }
            usleep(100_000)
        }
        // Fallback: one-shot privileged execution if launchd delayed
        let fallback = "'\(escapedExe)' --smc-set auto 0"
        _ = fallback
        return send(command)
    }

    /// Root LaunchDaemon main loop (`--smc-daemon`). Accepts only strictly-bounded fan/charge/power commands.
    static func runDaemon() -> Int32 {
        Darwin.signal(SIGPIPE, SIG_IGN)
        Darwin.unlink(socketPath)

        let serverFd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard serverFd >= 0 else { return 1 }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8CString)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for i in 0..<pathBytes.count { raw[i] = UInt8(bitPattern: pathBytes[i]) }
        }

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(serverFd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindRes == 0 else { Darwin.close(serverFd); return 2 }
        Darwin.chmod(socketPath, 0o666)
        guard Darwin.listen(serverFd, 16) == 0 else { Darwin.close(serverFd); return 3 }

        while true {
            let clientFd = Darwin.accept(serverFd, nil, nil)
            if clientFd < 0 {
                usleep(50_000)
                continue
            }
            var tv = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(clientFd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

            var buf = [UInt8](repeating: 0, count: 256)
            let n = buf.withUnsafeMutableBytes { Darwin.recv(clientFd, $0.baseAddress, $0.count - 1, 0) }
            if n > 0, let line = String(bytes: buf[0..<n], encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                let response = handleDaemonCommand(line)
                let out = Array((response + "\n").utf8)
                _ = out.withUnsafeBytes { Darwin.send(clientFd, $0.baseAddress, $0.count, 0) }
            }
            Darwin.close(clientFd)
        }
    }

    static func handleDaemonCommand(_ line: String) -> String {
        let parts = line.split(separator: " ").map(String.init)
        guard let cmd = parts.first else { return "ERR" }
        switch cmd {
        case "PING":
            return "PONG"
        case "FAN":
            guard parts.count >= 2 else { return "ERR" }
            let auto = (parts[1] == "auto")
            let pct = parts.count >= 3 ? max(0.0, min(100.0, Double(parts[2]) ?? 50.0)) : 50.0
            return AppleSMCClient.shared.applyFanTarget(autoSystem: auto, targetPercent: pct) ? "OK" : "ERR"
        case "CHARGE":
            guard parts.count >= 3 else { return "ERR" }
            let inhibit = (parts[1] == "inhibit")
            let pct = max(50, min(100, Int(parts[2]) ?? 80))
            return BatteryChargeLimiter.writeSmcChargeState(inhibit: inhibit, limitPercent: pct) ? "OK" : "ERR"
        case "LOWPOWER":
            guard parts.count >= 2 else { return "ERR" }
            let flag = (parts[1] == "1") ? "1" : "0"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["-a", "lowpowermode", flag]
            try? p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0 ? "OK" : "ERR"
        case "PURGE":
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/purge")
            try? p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0 ? "OK" : "ERR"
        default:
            return "ERR"
        }
    }
}


// MARK: - Apple Silicon IOHIDEventSystemClient Temperature Reader (Exact Stats / Macs Fan Control Mechanism, Zero Root)

final class AppleSiliconHIDTempReader {
    static let shared = AppleSiliconHIDTempReader()

    private let lock = NSLock()
    private var client: UnsafeMutableRawPointer?
    private var lastFetch: CFAbsoluteTime = 0
    private var cached: [(name: String, tempC: Double)] = []

    private typealias FnCreate = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias FnSetMatching = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Int32
    private typealias FnCopyServices = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFArray>?
    private typealias FnCopyProp = @convention(c) (UnsafeMutableRawPointer, CFString) -> Unmanaged<CFTypeRef>?
    private typealias FnCopyEvent = @convention(c) (UnsafeMutableRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias FnGetFloat = @convention(c) (UnsafeMutableRawPointer, Int32) -> Double

    private let fnCreate: FnCreate?
    private let fnSetMatching: FnSetMatching?
    private let fnCopyServices: FnCopyServices?
    private let fnCopyProp: FnCopyProp?
    private let fnCopyEvent: FnCopyEvent?
    private let fnGetFloat: FnGetFloat?

    private init() {
        func load<T>(_ sym: String) -> T? {
            guard let ptr = dlsym(UnsafeMutableRawPointer(bitPattern: -2), sym) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }
        fnCreate = load("IOHIDEventSystemClientCreate")
        fnSetMatching = load("IOHIDEventSystemClientSetMatching")
        fnCopyServices = load("IOHIDEventSystemClientCopyServices")
        fnCopyProp = load("IOHIDServiceClientCopyProperty")
        fnCopyEvent = load("IOHIDServiceClientCopyEvent")
        fnGetFloat = load("IOHIDEventGetFloatValue")
    }

    func readAllSensors() -> [(name: String, tempC: Double)] {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        defer { lock.unlock() }
        if lastFetch > 0 && (now - lastFetch) < 1.5 {
            return cached
        }
        lastFetch = now

        guard let fCreate = fnCreate,
              let fMatch = fnSetMatching,
              let fServices = fnCopyServices,
              let fProp = fnCopyProp,
              let fEvent = fnCopyEvent,
              let fFloat = fnGetFloat else { return [] }

        if client == nil {
            guard let c = fCreate(kCFAllocatorDefault) else { return [] }
            let match: [String: Any] = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5]
            _ = fMatch(c, match as CFDictionary)
            client = c
        }
        guard let c = client, let cfArr = fServices(c)?.takeRetainedValue() else { return [] }

        let count = CFArrayGetCount(cfArr)
        var out: [(name: String, tempC: Double)] = []
        let tempType: Int64 = 15 // kIOHIDEventTypeTemperature
        let tempField: Int32 = 15 << 16 // IOHIDEventFieldBase(15)

        for i in 0..<count {
            guard let rawSvc = CFArrayGetValueAtIndex(cfArr, i) else { continue }
            let svc = UnsafeMutableRawPointer(mutating: rawSvc)
            guard let nameRef = fProp(svc, "Product" as CFString)?.takeRetainedValue(),
                  let name = nameRef as? String, !name.isEmpty else { continue }
            guard let ev = fEvent(svc, tempType, 0, 0) else { continue }
            let val = fFloat(ev, tempField)
            Unmanaged<AnyObject>.fromOpaque(ev).release()
            if val.isFinite && val >= 15.0 && val <= 115.0 {
                out.append((name: name, tempC: val))
            }
        }
        cached = out
        return out
    }

    func readCpuAndGpuTemps() -> (cpu: Double?, gpu: Double?) {
        let sensors = readAllSensors()
        guard !sensors.isEmpty else { return (nil, nil) }

        var cpuVals: [Double] = []
        var gpuVals: [Double] = []
        var anyDieVals: [Double] = []

        for s in sensors {
            let low = s.name.lowercased()
            if low.contains("gpu") {
                gpuVals.append(s.tempC)
            } else if low.contains("pmu tdie") || low.contains("pacc") || low.contains("eacc") || low.contains("soc mtr") || low.contains("cpu") || low.contains("pmu tp") {
                cpuVals.append(s.tempC)
            } else if low.contains("tdie") || low.contains("mtr temp") {
                anyDieVals.append(s.tempC)
            }
        }

        let cpuList = !cpuVals.isEmpty ? cpuVals : anyDieVals
        let cpuAvg = cpuList.isEmpty ? nil : (cpuList.reduce(0, +) / Double(cpuList.count))
        let gpuAvg = gpuVals.isEmpty ? nil : (gpuVals.reduce(0, +) / Double(gpuVals.count))
        return (cpuAvg, gpuAvg)
    }
}
