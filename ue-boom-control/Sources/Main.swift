import SwiftUI
import CoreBluetooth
import AppKit
import Combine
import IOBluetooth
import CoreAudio
import AudioToolbox
import CoreGraphics
import ApplicationServices
import UniformTypeIdentifiers
import ImageIO
import ServiceManagement

private let languageKey = "uiLanguage.v1"
private let startHiddenKey = "startHidden.v1"
private let menuBarIconKey = "showMenuBarIcon.v1"
private let hideDockIconKey = "hideDockIcon.v1"
private let defaultSpeakerFinish = "tropical"
private var vietnamese: Bool { (captureMode ? captureArg("--language") : UserDefaults.standard.string(forKey: languageKey)) == "vi" }
private func L(_ vi: String, _ en: String) -> String { vietnamese ? vi : en }
private let captureArgs = ProcessInfo.processInfo.arguments
private var captureMode: Bool { captureArgs.contains("--capture-ui") }
private func captureArg(_ key: String) -> String? {
    guard let i = captureArgs.firstIndex(of: key), i + 1 < captureArgs.count else { return nil }; return captureArgs[i+1]
}

struct Speaker: Identifiable {
    let id: UUID
    var name: String
    var rssi: Int?
    var hint: Bool = false
    var detail: String = L("Đã lưu", "Saved")
}
struct ClassicSpeaker: Identifiable, Equatable {
    let id: String
    let name: String
    let connected: Bool
}

struct BluetoothAudioOutput: Equatable {
    let name: String
    let uid: String
}

// Only match Bluetooth output endpoints which HAL reports alive. Prefer the MAC in
// the endpoint UID; use the exact name only if it is unambiguous on both sides.
struct AudioMatchPolicy {
    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
    static func uidMatches(_ uid: String, mac: String) -> Bool {
        let compact = mac.lowercased().filter { $0 != ":" && $0 != "-" }
        guard compact.count == 12, compact.allSatisfy({ "0123456789abcdef".contains($0) }) else { return false }
        let pairs = stride(from: 0, to: 12, by: 2).map { i -> String in
            let a = compact.index(compact.startIndex, offsetBy: i)
            return String(compact[a..<compact.index(a, offsetBy: 2)])
        }
        let variants = [compact, pairs.joined(separator: ":"), pairs.joined(separator: "-"), pairs.joined(separator: "_")]
        // MAC tokens are ASCII; use literal UTF-8 matching with the same
        // hexadecimal boundaries as the former regex, without compiling regexes.
        let bytes = Array(uid.lowercased().utf8)
        func hex(_ byte: UInt8) -> Bool { (48...57).contains(byte) || (97...102).contains(byte) }
        return variants.contains { value in
            let token = Array(value.utf8)
            guard bytes.count >= token.count else { return false }
            for start in 0...(bytes.count - token.count) {
                let end = start + token.count
                guard (start == 0 || !hex(bytes[start - 1])),
                      (end == bytes.count || !hex(bytes[end])),
                      bytes[start..<end].elementsEqual(token) else { continue }
                return true
            }
            return false
        }
    }
    static func matches(_ speaker: ClassicSpeaker, outputs: [BluetoothAudioOutput], paired: [ClassicSpeaker]) -> Bool {
        if outputs.contains(where: { uidMatches($0.uid, mac: speaker.id) }) { return true }
        let name = key(speaker.name)
        guard !name.isEmpty, name != "không tên", name != "unknown", name != "unnamed", name != "unnamed device",
              paired.filter({ key($0.name) == name }).count == 1 else { return false }
        let candidates = outputs.filter { key($0.name) == name }
        guard candidates.count == 1, let output = candidates.first else { return false }
        // A UID that explicitly identifies another paired device wins over the name.
        return !paired.contains { $0.id != speaker.id && uidMatches(output.uid, mac: $0.id) }
    }
}

struct AudioOutputReader {
    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var a = address(selector); var value: UInt32 = 0; var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == 0 else { return nil }
        return value
    }
    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var a = address(selector); var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == 0 else { return nil }
        return value as String
    }
    static func outputs() -> [BluetoothAudioOutput] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var a = address(kAudioHardwarePropertyDevices); var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == 0, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: count)
        let result = ids.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let ptr = buffer.baseAddress else { return -1 }
            return AudioObjectGetPropertyData(system, &a, 0, nil, &size, ptr)
        }
        guard result == 0 else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size).compactMap { id in
            guard let transport = number(id, kAudioDevicePropertyTransportType),
                  transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE,
                  number(id, kAudioDevicePropertyDeviceIsAlive) == 1 else { return nil }
            var streamAddress = address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddress, 0, nil, &streamSize) == 0, streamSize > 0,
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            return BluetoothAudioOutput(name: name, uid: string(id, kAudioDevicePropertyDeviceUID) ?? "")
        }
    }
}

enum Command: String {
    case on = "Bật", off = "Tắt", battery = "Đọc pin"
    var displayName: String {
        switch self { case .on: return L("Bật", "Power on"); case .off: return L("Tắt", "Power off"); case .battery: return L("Đọc pin", "Read battery") }
    }
}

// Establish the Classic baseband before SDP; reuse a known service record when available.
// Transport success is not a firmware acknowledgement of the setting.
struct ClassicTransaction {
    enum Phase: Equatable { case idle, connecting, sdp, opening, waiting, finished }
    private(set) var phase = Phase.idle
    mutating func move(from: Phase, to: Phase) -> Bool {
        guard phase == from, phase != .finished else { return false }
        phase = to; return true
    }
    mutating func finish() -> Bool {
        guard phase != .finished else { return false }; phase = .finished; return true
    }
}
struct SoundCommandPlan {
    static let test: [UInt8] = [0x04, 0x01, 0x6C, 0x60, 0xC0]
    static func setting(_ enabled: Bool) -> [UInt8] { [0x03, 0x01, 0x65, enabled ? 0x01 : 0x00] }
    static func followUp(_ enabled: Bool) -> [UInt8]? { enabled ? test : nil }
    static func label(_ sent: Bool?) -> String {
        guard let sent = sent else { return L("Chưa rõ", "Unknown") }
        return sent ? L("Đã gửi bật", "Enable sent") : L("Đã gửi tắt", "Disable sent")
    }
}
final class ClassicCommandSession: NSObject {
    private let device: IOBluetoothDevice
    private var packet: [UInt8]
    private var followUpPacket: [UInt8]?
    private var firstSent = false
    private var testSent = false
    private let report: (String) -> Void
    private var completion: ((Bool, String) -> Void)?
    private var channel: IOBluetoothRFCOMMChannel?
    private var state = ClassicTransaction()
    private var deadline: DispatchWorkItem?
    private var rxCount = 0
    init(device: IOBluetoothDevice, packet: [UInt8], followUp: [UInt8]? = nil, report: @escaping (String) -> Void, completion: @escaping (Bool, String) -> Void) {
        self.device = device; self.packet = packet; self.followUpPacket = followUp; self.report = report; self.completion = completion
        super.init()
    }
    private func hex(_ code: IOReturn) -> String { String(format: "0x%08X (%d)", UInt32(bitPattern: code), code) }
    private func arm(_ seconds: Double, _ action: @escaping () -> Void) {
        deadline?.cancel(); let work = DispatchWorkItem(block: action); deadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    func start() {
        guard state.move(from: .idle, to: .connecting) else { return }
        report(L("Classic trước lệnh=\(device.isConnected()).", "Classic connected before command=\(device.isConnected())."))
        if device.isConnected() { prepareService(); return }
        report(L("Mở Classic trước SDP; chờ connectionComplete.", "Open Classic before SDP; wait for connectionComplete."))
        arm(20) { [weak self] in
            guard let self = self, self.state.phase == .connecting else { return }
            if self.device.isConnected() { self.report(L("Classic đã nối, callback chưa tới; tiếp tục.", "Classic connected; callback not received yet. Continuing.")); self.prepareService() }
            else { self.finish(false, L("Classic hết thời gian (20s), chưa gửi TX. Kết nối loa trong Bluetooth macOS rồi thử lại.", "Classic timed out (20s); no TX. Connect the speaker in macOS Bluetooth and retry.")) }
        }
        let result = device.openConnection(self)
        report("openConnection: \(hex(result))")
        if result != 0 {
            if device.isConnected() { prepareService() }
            else { finish(false, L("Mở Classic lỗi: \(hex(result)); chưa gửi TX.", "Classic open failed: \(hex(result)); no TX.")) }
        }
    }
    @objc(connectionComplete:status:)
    func connectionComplete(_ sender: IOBluetoothDevice, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard state.phase == .connecting else { return }
            report("connectionComplete: \(hex(status)); Classic=\(device.isConnected()).")
            guard status == 0 || device.isConnected() else { finish(false, L("Classic callback lỗi: \(hex(status)); chưa gửi TX.", "Classic callback failed: \(hex(status)); no TX.")); return }
            prepareService()
        }
    }
    private func serviceChannel() -> BluetoothRFCOMMChannelID? {
        var records = device.services as? [IOBluetoothSDPServiceRecord] ?? []
        if let spp = device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: 0x1101)) { records.append(spp) }
        let preferred = records.filter { ($0.getServiceName() ?? "").localizedCaseInsensitiveContains("LWACP") }
        let standard = device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: 0x1101)).map { [$0] } ?? []
        for record in preferred + standard {
            var channelID: BluetoothRFCOMMChannelID = 0
            if record.getRFCOMMChannelID(&channelID) == 0, channelID > 0 {
                report(L("Dịch vụ \(record.getServiceName() ?? "SPP") / RFCOMM \(channelID)", "Service \(record.getServiceName() ?? "SPP") / RFCOMM \(channelID)"))
                return channelID
            }
        }
        return nil
    }
    private func prepareService() {
        guard state.phase == .connecting else { return }
        deadline?.cancel(); deadline = nil
        if let cached = serviceChannel() {
            report(L("Dùng dịch vụ SDP đã lưu, không truy vấn lại.", "Using cached SDP service; no new query."))
            openChannel(cached, from: .connecting); return
        }
        guard state.move(from: .connecting, to: .sdp) else { return }
        report(L("Không có dịch vụ đã lưu; truy vấn SDP sau khi Classic đã kết nối.", "No cached service; querying SDP after Classic connection."))
        arm(15) { [weak self] in
            guard let self = self, self.state.phase == .sdp else { return }
            if let cached = self.serviceChannel() { self.openChannel(cached, from: .sdp) }
            else { self.finish(false, L("SDP hết thời gian (15s), không có LWACP/SPP; chưa gửi TX.", "SDP timed out (15s), no LWACP/SPP; no TX.")) }
        }
        let result = device.performSDPQuery(self)
        if result != 0 { finish(false, L("Không khởi tạo được SDP: \(hex(result))", "Could not start SDP: \(hex(result))")) }
    }
    @objc(sdpQueryComplete:status:)
    func sdpQueryComplete(_ sender: IOBluetoothDevice, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard state.phase == .sdp else { return }
            report("SDP callback: \(hex(status))")
            guard status == 0, let channelID = serviceChannel() else { finish(false, L("SDP không có LWACP/SPP hoặc lỗi: \(hex(status)); chưa gửi TX.", "No LWACP/SPP service or SDP error: \(hex(status)); no TX.")); return }
            openChannel(channelID, from: .sdp)
        }
    }
    private func openChannel(_ channelID: BluetoothRFCOMMChannelID, from phase: ClassicTransaction.Phase) {
        guard state.move(from: phase, to: .opening) else { return }
        report(L("Mở RFCOMM \(channelID) có delegate nhận dữ liệu.", "Opening RFCOMM \(channelID) with receive delegate."))
        arm(15) { [weak self] in self?.finish(false, L("RFCOMM hết thời gian mở kênh (15s); chưa gửi TX.", "RFCOMM channel open timed out (15s); no TX.")) }
        var opened: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&opened, withChannelID: channelID, delegate: self)
        channel = opened
        if result != 0 { finish(false, L("RFCOMM mở kênh thất bại: \(hex(result)); chưa gửi TX.", "RFCOMM channel open failed: \(hex(result)); no TX.")) }
    }
    @objc(rfcommChannelOpenComplete:status:)
    func rfcommChannelOpenComplete(_ opened: IOBluetoothRFCOMMChannel, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard state.phase == .opening else { return }
            channel = opened
            guard status == 0 else { finish(false, L("RFCOMM callback lỗi: \(hex(status))", "RFCOMM callback error: \(hex(status))")); return }
            guard state.move(from: .opening, to: .waiting) else { return }
            report(L("RFCOMM đã mở; TX: ", "RFCOMM opened; TX: ") + packet.map { String(format: "%02X", $0) }.joined(separator: " "))
            let result = packet.withUnsafeMutableBytes { buf in opened.writeSync(buf.baseAddress!, length: UInt16(buf.count)) }
            guard result == 0 else { finish(false, L("RFCOMM ghi lỗi: \(hex(result))", "RFCOMM write error: \(hex(result))")); return }
            firstSent = true
            if followUpPacket != nil {
                report(L("Đã ghi lệnh bật âm báo; chờ 2 giây rồi gửi lệnh thử trên cùng kênh.", "Sound-enable command written; wait two seconds and send test on the same channel."))
                arm(2.0) { [weak self] in self?.sendFollowUp() }
            } else { waitForResponse() }
        }
    }
    private func sendFollowUp() {
        guard state.phase == .waiting, firstSent, let opened = channel, var bytes = followUpPacket else { return }
        followUpPacket = nil
        report(L("TX thử âm khởi động: ", "TX startup test sound: ") + bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
        let result = bytes.withUnsafeMutableBytes { buf in opened.writeSync(buf.baseAddress!, length: UInt16(buf.count)) }
        guard result == 0 else { finish(true, L("Đã ghi lệnh bật; gửi lệnh thử thất bại: \(hex(result)). Chưa xác nhận cài đặt.", "Enable written; test failed: \(hex(result)). Setting unconfirmed.")); return }
        testSent = true
        waitForResponse()
    }
    private func waitForResponse() {
        arm(3) { [weak self] in
            guard let self = self, self.state.phase == .waiting else { return }
            let prefix = self.testSent ? L("Đã gửi bật và thử âm; ", "Enable and test sent; ") : L("Đã gửi; ", "Sent; ")
            self.finish(true, prefix + (self.rxCount > 0 ? L("có RX, chưa giải mã xác nhận cài đặt.", "RX received; setting not independently verified.") : L("không có RX trong 3s. Chưa xác nhận cài đặt.", "no RX within 3s. Setting unconfirmed.")))
        }
    }
    @objc(rfcommChannelData:data:length:)
    func rfcommChannelData(_ source: IOBluetoothRFCOMMChannel, data: UnsafeMutableRawPointer, length: Int) {
        guard length > 0 else { return }
        let bytes = Data(bytes: data, count: min(length, 256))
        DispatchQueue.main.async { [self] in
            guard state.phase == .waiting else { return }
            rxCount += length
            report("RX (\(length) byte): " + bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
        }
    }
    @objc(rfcommChannelClosed:)
    func rfcommChannelClosed(_ source: IOBluetoothRFCOMMChannel) {
        DispatchQueue.main.async { [self] in
            guard state.phase != .finished else { return }
            let detail = testSent ? L("Đã gửi cả hai lệnh.", "Both commands sent.") : firstSent && followUpPacket != nil ? L("Đã gửi bật, chưa gửi thử âm.", "Enable sent, test not sent.") : firstSent ? L("Đã ghi lệnh.", "Command written.") : L("Chưa gửi được lệnh.", "Command not sent.")
            finish(firstSent, L("Loa đóng RFCOMM. ", "Speaker closed RFCOMM. ") + detail + L(" Chưa xác nhận cài đặt.", " Setting unconfirmed."))
        }
    }
    func cancel() { finish(false, L("Đã hủy phiên RFCOMM.", "RFCOMM session cancelled.")) }
    private func finish(_ sent: Bool, _ message: String) {
        guard state.finish() else { return }
        deadline?.cancel(); deadline = nil
        if let c = channel { _ = c.setDelegate(nil); _ = c.close() }; channel = nil
        let callback = completion; completion = nil; callback?(sent, message)
        // Keep the callback target alive briefly for any outstanding IOBluetooth event.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [self] in _ = self }
    }
}

enum DirectVolumeRequest {
    case read, set(Int), step(Int), mute, unmute(UInt8?)
    static let maxLevel: UInt8 = 31
    static func percent(_ level: UInt8) -> Int { Int((Double(level) * 100 / Double(maxLevel)).rounded()) }
    static func level(_ percent: Int) -> UInt8 { UInt8((Double(min(100, max(0, percent))) * Double(maxLevel) / 100).rounded()) }
    static func delta(_ percent: Int) -> Int { max(1, Int((Double(min(100, max(0, percent))) * Double(maxLevel) / 100).rounded())) }
    func desired(from old: UInt8) -> UInt8? {
        switch self {
        case .read: return nil
        case .set(let p): return Self.level(p)
        case .step(let n): return UInt8(min(Int(Self.maxLevel), max(0, Int(old) + min(31, max(-31, n)))))
        case .mute: return 0
        case .unmute(let previous): return old > 0 ? old : previous
        }
    }
}
final class DirectVolumeSession: NSObject {
    private let device: IOBluetoothDevice
    private let action: DirectVolumeRequest
    private let refreshService: Bool
    private let needsClassicHandshake: Bool
    private var channel: IOBluetoothRFCOMMChannel?
    private var state = ClassicTransaction()
    private var deadline: DispatchWorkItem?
    private let report: (String) -> Void
    private var completion: ((Bool, String, UInt8?, UInt8?) -> Void)?
    private var initial: UInt8?
    private var confirmed: UInt8?
    private var stage = 0 // 0 initial read, 1 set ACK, 2 readback, 3 settling
    private var requested: UInt8?
    private var writeAttempts = 0
    private var readRetries = 0
    private var legacyTried = false
    private var relativeMode = false
    private var relativeAttempts = 0
    private var relativeFrom: UInt8?
    private var relativeExpected: UInt8?
    private var relativeStalls = 0
    private var relativeUnavailable = false
    private var writeOpcode: UInt8 = 0x8D
    private var buffer = [UInt8]()
    init(device: IOBluetoothDevice, action: DirectVolumeRequest, refreshService: Bool = false, needsClassicHandshake: Bool = false, report: @escaping (String) -> Void, completion: @escaping (Bool, String, UInt8?, UInt8?) -> Void) {
        self.device = device; self.action = action; self.refreshService = refreshService; self.needsClassicHandshake = needsClassicHandshake; self.report = report; self.completion = completion
        super.init()
    }
    private func hex(_ code: IOReturn) -> String { String(format: "0x%08X (%d)", UInt32(bitPattern: code), code) }
    private func arm(_ seconds: Double, _ action: @escaping () -> Void) {
        deadline?.cancel(); let work = DispatchWorkItem(block: action); deadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    func start() {
        guard state.move(from: .idle, to: .connecting) else { return }
        report(L("Classic trước lệnh=\(device.isConnected()).", "Classic connected before command=\(device.isConnected())."))
        // The paired device can report Classic=false even while LWACP works.
        // Try the cached RFCOMM service directly on the fast path.
        if !refreshService, !needsClassicHandshake, let cached = serviceChannel() {
            report("Fast path: cached LWACP RFCOMM; skip redundant Classic connection.")
            openChannel(cached, from: .connecting); return
        }
        if device.isConnected() { prepareService(); return }
        report(L("Mở Classic trước SDP; chờ connectionComplete.", "Open Classic before SDP; wait for connectionComplete."))
        arm(1.2) { [weak self] in
            guard let self = self, self.state.phase == .connecting else { return }
            if self.device.isConnected() { self.report(L("Classic đã nối, callback chưa tới; tiếp tục.", "Classic connected; callback not received yet. Continuing.")); self.prepareService() }
            else { self.finish(false, L("Classic hết thời gian (1,2s), chưa gửi TX. Kết nối loa trong Bluetooth macOS rồi thử lại.", "Classic timed out (1.2s); no TX. Connect the speaker in macOS Bluetooth and retry.")) }
        }
        let result = device.openConnection(self)
        report("openConnection: \(hex(result))")
        if result != 0 {
            if device.isConnected() { prepareService() }
            else { finish(false, L("Mở Classic lỗi: \(hex(result)); chưa gửi TX.", "Classic open failed: \(hex(result)); no TX.")) }
        }
    }
    @objc(connectionComplete:status:)
    func connectionComplete(_ sender: IOBluetoothDevice, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard state.phase == .connecting else { return }
            report("connectionComplete: \(hex(status)); Classic=\(device.isConnected()).")
            guard status == 0 || device.isConnected() else { finish(false, L("Classic callback lỗi: \(hex(status)); chưa gửi TX.", "Classic callback failed: \(hex(status)); no TX.")); return }
            prepareService()
        }
    }
    private func serviceChannel() -> BluetoothRFCOMMChannelID? {
        var records = device.services as? [IOBluetoothSDPServiceRecord] ?? []
        if let spp = device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: 0x1101)) { records.append(spp) }
        let preferred = records.filter { ($0.getServiceName() ?? "").localizedCaseInsensitiveContains("LWACP") }
        let standard = device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: 0x1101)).map { [$0] } ?? []
        for record in preferred + standard {
            var channelID: BluetoothRFCOMMChannelID = 0
            if record.getRFCOMMChannelID(&channelID) == 0, channelID > 0 {
                report(L("Dịch vụ \(record.getServiceName() ?? "SPP") / RFCOMM \(channelID)", "Service \(record.getServiceName() ?? "SPP") / RFCOMM \(channelID)"))
                return channelID
            }
        }
        return nil
    }
    private func prepareService() {
        guard state.phase == .connecting else { return }
        deadline?.cancel(); deadline = nil
        if !refreshService, let cached = serviceChannel() {
            report(L("Dùng dịch vụ SDP đã lưu, không truy vấn lại.", "Using cached SDP service; no new query."))
            openChannel(cached, from: .connecting); return
        }
        guard state.move(from: .connecting, to: .sdp) else { return }
        report(L("Làm mới dịch vụ SDP cho phiên điều khiển.", "Refreshing SDP for control session."))
        arm(0.8) { [weak self] in
            guard let self = self, self.state.phase == .sdp else { return }
            if let cached = self.serviceChannel() { self.openChannel(cached, from: .sdp) }
            else { self.finish(false, L("SDP hết thời gian (0,8s), không có LWACP/SPP; chưa gửi TX.", "SDP timed out (0.8s), no LWACP/SPP; no TX.")) }
        }
        let result = device.performSDPQuery(self)
        if result != 0 { if let cached = serviceChannel() { openChannel(cached, from: .sdp) } else { finish(false, L("Không khởi tạo được SDP: \(hex(result))", "Could not start SDP: \(hex(result))")) } }
    }
    @objc(sdpQueryComplete:status:)
    func sdpQueryComplete(_ sender: IOBluetoothDevice, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard state.phase == .sdp else { return }
            report("SDP callback: \(hex(status))")
            guard let channelID = serviceChannel() else { finish(false, L("SDP không có LWACP/SPP hoặc lỗi: \(hex(status)); chưa gửi TX.", "No LWACP/SPP service or SDP error: \(hex(status)); no TX.")); return }
            openChannel(channelID, from: .sdp)
        }
    }
    private func openChannel(_ channelID: BluetoothRFCOMMChannelID, from phase: ClassicTransaction.Phase) {
        guard state.move(from: phase, to: .opening) else { return }
        report(L("Mở RFCOMM \(channelID) có delegate nhận dữ liệu.", "Opening RFCOMM \(channelID) with receive delegate."))
        let limit = (refreshService || needsClassicHandshake) ? 1.2 : 0.65
        arm(limit) { [weak self] in self?.finish(false, L("RFCOMM chưa mở; hết \(limit)s, chưa gửi TX.", "RFCOMM open timed out (\(limit)s); no TX.")) }
        var opened: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&opened, withChannelID: channelID, delegate: self)
        channel = opened
        if result != 0 { finish(false, L("RFCOMM mở kênh thất bại: \(hex(result)); chưa gửi TX.", "RFCOMM channel open failed: \(hex(result)); no TX.")) }
    }
    @objc(rfcommChannelOpenComplete:status:)
    func rfcommChannelOpenComplete(_ opened: IOBluetoothRFCOMMChannel, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard state.phase == .opening else {
                // A late successful open after timeout must not leave a stale channel.
                if state.phase == .finished { _ = opened.setDelegate(nil); _ = opened.close() }
                return
            }
            channel = opened
            guard status == 0 else { finish(false, L("RFCOMM callback lỗi: \(hex(status))", "RFCOMM callback error: \(hex(status))")); return }
            guard state.move(from: .opening, to: .waiting) else { return }
            report(L("RFCOMM đã mở; đọc mức âm lượng trước.", "RFCOMM opened; read initial volume first."))
            send([0x02, 0x01, 0x8E])
        }
    }
    private func send(_ packet: [UInt8]) {
        guard state.phase == .waiting, let opened = channel else { return }
        var bytes = packet
        report("TX: " + bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
        let result = bytes.withUnsafeMutableBytes { buf in opened.writeSync(buf.baseAddress!, length: UInt16(buf.count)) }
        guard result == 0 else { finish(false, L("Ghi RFCOMM lỗi: \(hex(result))", "RFCOMM write error: \(hex(result))")); return }
        arm(0.65) { [weak self] in
            guard let self = self else { return }
            self.handleResponseTimeout()
        }
    }
    private func writeRequested() {
        guard let target = requested, writeAttempts < 3, state.phase == .waiting else {
            finish(false, L("Chưa xác nhận âm lượng sau tối đa 3 lần ghi.", "Volume not confirmed after at most 3 writes.")); return
        }
        writeAttempts += 1; readRetries = 0; confirmed = nil; stage = 1; writeOpcode = 0x8D
        report("RFCOMM absolute volume attempt \(writeAttempts)/3")
        send([0x03, 0x01, 0x8D, target])
    }
    // Legacy UE master volume adjustment: 0 = master, 0 = increase, 1 = decrease.
    // Reference: countableSet/ue-boom-re (UESPPDevice increaseVolume/decreaseVolume).
    // This is a compatibility path, not a confirmed BOOM 3 capability.
    // Older UE firmware also implements 16-level absolute master volume.
    // Convert to that scale, but verify against the original 32-level reading.
    private func writeLegacy(from value: UInt8) {
        guard let target = requested, !legacyTried, state.phase == .waiting else { return }
        legacyTried = true; confirmed = nil; stage = 1; writeOpcode = 0x90; readRetries = 0
        let legacy = UInt8((Double(target) * 15 / 31).rounded())
        report("RFCOMM legacy absolute 16-level volume: \(legacy)/15; verify with 0x8E")
        send([0x03, 0x01, 0x90, legacy])
    }
    // New user targets replace old ones on the same channel. Never interrupt
    // a transmitted step; the next confirmed read determines its direction.
    func retarget(_ target: UInt8) -> Bool {
        guard case .set = action, state.phase == .waiting, relativeMode else { return false }
        requested = target
        report("RFCOMM updated latest target: \(target)/31")
        return true
    }
    private func writeRelative(from value: UInt8) {
        guard state.phase == .waiting, let target = requested, value != target,
              relativeAttempts < 62 else {
            finish(false, L("Không xác nhận được mức âm lượng; dừng điều chỉnh tương đối.", "Volume unconfirmed; relative adjustment stopped.")); return
        }
        relativeMode = true; relativeFrom = value; relativeAttempts += 1; relativeStalls = 0
        readRetries = 0; confirmed = nil; stage = 1; writeOpcode = 0xBB
        let direction: UInt8 = target > value ? 0 : 1
        relativeExpected = direction == 0 ? value + 1 : value - 1
        report("RFCOMM relative master volume step \(relativeAttempts)/62; from \(value) toward \(target)")
        send([0x04, 0x01, 0xBB, 0x00, direction])
    }
    private func requestReadback(delay: Double? = nil) {
        deadline?.cancel(); stage = 3
        // Fast path: the user's hardware confirms each 0xBB increment.
        // If the first read is stale, re-read rather than repeating the write.
        let wait = delay ?? (writeOpcode == 0xBB ? 0.015 : 0.20)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self = self, self.state.phase == .waiting, self.stage == 3 else { return }
            self.stage = 2
            self.send([0x02, 0x01, 0x8E])
        }
    }
    private func handleResponseTimeout() {
        guard state.phase == .waiting else { return }
        if stage == 1 {
            // Missing ACK: check actual volume before considering another write.
            report("ACK timeout; read back before retrying.")
            requestReadback(); return
        }
        if (stage == 0 || stage == 2) && readRetries < 1 {
            readRetries += 1
            send([0x02, 0x01, 0x8E]); return
        }
        // Do not replay blindly when the speaker no longer reports any level.
        finish(false, L("Không có phản hồi đọc lại; dừng, chưa xác nhận.", "No readback response; stopped, unconfirmed."))
    }
    private func describe(_ value: UInt8) -> String {
        "\(value)/31 (~\(Int((Double(value) * 100 / 31).rounded()))%)"
    }
    private func frame(_ bytes: [UInt8]) {
        guard state.phase == .waiting else { return }
        if (stage == 0 || stage == 2), bytes.count == 4, Array(bytes.prefix(3)) == [0x03, 0x01, 0x8F] {
            let value = bytes[3]
            guard value <= 31 else { finish(false, L("Giá trị ngoài thang thử nghiệm 0–31: \(value). Không gửi lệnh ghi.", "Value outside experimental 0–31 range: \(value). No write sent.")); return }
            confirmed = value
            if stage == 2 {
                report(L("Mức đọc lại từ loa: \(describe(value))", "Speaker readback: \(describe(value))"))
                if relativeMode {
                    guard let previous = relativeFrom, let expected = relativeExpected else {
                        finish(false, L("Thiếu mức xác nhận trước.", "Missing previous confirmed level.")); return
                    }
                    if value == previous {
                        if relativeStalls < 2 {
                            relativeStalls += 1
                            report("Relative step readback not updated yet; read again without another write.")
                            requestReadback(delay: relativeStalls == 1 ? 0.15 : 0.35)
                            return
                        }
                        if value == requested {
                            // The user may have returned to the old level while a step was in flight.
                            // Only accept the old level after the delayed readbacks above.
                            finish(true, L("XÁC NHẬN: mức đọc lại khớp mức yêu cầu.", "CONFIRMED: readback matches requested level."))
                        } else if relativeAttempts == 1 && writeAttempts == 0 {
                            relativeUnavailable = true; relativeMode = false
                            report("Relative command had no confirmed effect; trying absolute compatibility path.")
                            writeRequested()
                        } else {
                            finish(false, L("Loa chưa thay đổi sau lệnh; dừng, không gửi lặp.", "Speaker did not change after command; stopping without replay."))
                        }
                    } else if value == requested {
                        finish(true, L("XÁC NHẬN: mức đọc lại khớp mức yêu cầu.", "CONFIRMED: readback matches requested level."))
                    } else if value != expected {
                        finish(false, L("Âm lượng thay đổi ngoài bước dự kiến; dừng.", "Volume moved outside the expected step; stopping."))
                    } else {
                        writeRelative(from: value)
                    }
                } else if value == requested {
                    finish(true, L("XÁC NHẬN: mức đọc lại khớp mức yêu cầu.", "CONFIRMED: readback matches requested level."))
                } else if !legacyTried, value == initial {
                    writeLegacy(from: value)
                } else if !relativeUnavailable {
                    writeRelative(from: value)
                } else {
                    finish(false, L("Không xác nhận được mức yêu cầu.", "Requested level not confirmed."))
                }
                return
            }
            report(L("Mức hiện tại của loa: \(describe(value))", "Current speaker level: \(describe(value))"))
            initial = value
            if case .read = action { finish(true, L("Đọc âm lượng loa thành công.", "Speaker volume read successfully.")); return }
            guard let next = action.desired(from: value) else { finish(false, L("Chưa có mức trước khi tắt tiếng; chỉnh thanh âm lượng để bật lại.", "No saved level; move the slider to unmute.")); return }
            if next == value { finish(true, L("Đã ở mức yêu cầu hoặc chạm giới hạn.", "Already at requested level or limit.")); return }
            confirmed = nil // do not present the old read as verified after a write
            requested = next
            report(L("Mức yêu cầu: \(describe(next))", "Requested level: \(describe(next))"))
            // 0xBB verified by the actual speaker log; avoid ineffective 8D/90 probes.
            writeRelative(from: value)
        } else if bytes.count == 6, Array(bytes.prefix(5)) == [0x05, 0x00, 0x00, 0x01, stage == 1 ? writeOpcode : 0x8E] {
            let status = bytes[5]
            if status != 0 {
                if stage == 1 && (writeOpcode == 0x90 || writeOpcode == 0xBB) {
                    report("Volume command rejected; read actual level before choosing fallback.")
                    requestReadback(); return
                }
                finish(false, L("Loa trả mã trạng thái \(String(format: "%02X", status)); dừng thử.", "Speaker returned status \(String(format: "%02X", status)); stopping.")); return
            }
            if stage == 1 {
                report(L("ACK \(String(format: "%02X", writeOpcode)) 00: đã nhận lệnh; chờ đọc lại.", "ACK \(String(format: "%02X", writeOpcode)) 00: command received; awaiting readback."))
                requestReadback()
            }
        }
    }
    @objc(rfcommChannelData:data:length:)
    func rfcommChannelData(_ source: IOBluetoothRFCOMMChannel, data: UnsafeMutableRawPointer, length: Int) {
        guard length > 0 else { return }
        let bytes = Array(Data(bytes: data, count: length))
        DispatchQueue.main.async { [self] in
            guard state.phase == .waiting else { return }
            report("RX: " + bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
            buffer.append(contentsOf: bytes)
            while let head = buffer.first {
                if head == 0 { buffer.removeFirst(); continue }
                let n = Int(head) + 1
                guard buffer.count >= n else { break }
                let message = Array(buffer.prefix(n)); buffer.removeFirst(n)
                frame(message)
                if state.phase != .waiting { break }
            }
        }
    }
    @objc(rfcommChannelClosed:)
    func rfcommChannelClosed(_ source: IOBluetoothRFCOMMChannel) {
        DispatchQueue.main.async { [self] in
            guard state.phase != .finished else { return }
            finish(false, L("Loa đóng RFCOMM trước khi xác nhận kết quả.", "Speaker closed RFCOMM before confirmation."))
        }
    }
    func cancel() { finish(false, L("Đã hủy phiên RFCOMM.", "RFCOMM session cancelled.")) }
    func cancelPassiveReadIfSafe() {
        // Do not interrupt an asynchronous Classic/SDP/channel open or any write.
        guard case .read = action, state.phase == .waiting else { return }
        finish(false, L("Ưu tiên lệnh nguồn; dừng đọc nền.", "Power priority; background read stopped."))
    }
    private func finish(_ sent: Bool, _ message: String) {
        guard state.finish() else { return }
        deadline?.cancel(); deadline = nil
        if let c = channel { _ = c.setDelegate(nil); _ = c.close() }; channel = nil
        let callback = completion; completion = nil; callback?(sent, message, confirmed, initial)
        // Keep the callback target alive briefly for any outstanding IOBluetooth event.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [self] in _ = self }
    }
}

final class Controller: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var advanced = false
    @Published var scheduleOpen = false
    @Published var timerDraft = Date().addingTimeInterval(3600)
    @Published var scheduleAction = TimerAction.on
    @Published var scheduleDays = Set<Int>()
    @Published var scheduleAmount = 10
    @Published var editingSchedule: UUID?
    @Published var scheduleMessage = ""
    @Published var devices: [Speaker] = []
    @Published var selected: UUID? { didSet { if let selected = selected { UserDefaults.standard.set(selected.uuidString, forKey: "speaker") } } }
    @Published var mac = captureMode ? "02:00:00:00:00:02" : (UserDefaults.standard.string(forKey: "trustedMAC") ?? "") { didSet { UserDefaults.standard.set(mac, forKey: "trustedMAC") } }
    @Published var showAll = false
    @Published var soundRequest: Bool?
    private var queuedSound: (target: String, enabled: Bool, deadline: Date)?
    @Published var wakeSent = false
    @Published var powerEvidence: PowerEvidence = .unknown
    private var lastClassicConnected = false
    @Published private(set) var audioConnectedIDs = Set<String>()
    private var audioReadInProgress = false
    private var audioReadGeneration = UUID()
    private var lastAudioOutputs: [BluetoothAudioOutput]?
    private var lastAudioPaired: [ClassicSpeaker]?
    private var pairedSnapshot: [ClassicSpeaker] = []
    var pairedForVolume: [ClassicSpeaker] { pairedSnapshot }
    private var submittedPower = false
    private var wakeGeneration = UUID()
    @Published var autoConnect = UserDefaults.standard.object(forKey: "autoConnect") as? Bool ?? true { didSet { UserDefaults.standard.set(autoConnect, forKey: "autoConnect") } }
    @Published var schedules: [ScheduledJob] = captureMode ? [] : SchedulePolicy.load() {
        didSet { if !captureMode { SchedulePolicy.save(schedules) } }
    }
    var timerEnd: Date? { nextTimer?.due }
    var nextTimer: ScheduledJob? { schedules.filter { $0.enabled && ($0.target == classicSelected || $0.action.isMacVolume) }.min { $0.due < $1.due } }
    private var followup: DispatchWorkItem?
    @Published var wakeSearching = false
    private var wakeClassic = ""
    private var wakeMatches = Set<UUID>()
    @Published var classic: [ClassicSpeaker] = []
    @Published var otherAudio: [ClassicSpeaker] = []
    @Published var classicSelected: String = UserDefaults.standard.string(forKey: "classicSpeaker") ?? "" { didSet { if captureMode { return }; UserDefaults.standard.set(classicSelected, forKey: "classicSpeaker"); if oldValue != classicSelected { battery = nil; batteryUpdatedAt = nil; batteryPoll = BatteryPollPolicy(); soundRequest = nil; queuedSound = nil; wakeSent = false; powerEvidence = .unknown; lastClassicConnected = false; wakeGeneration = UUID(); resetScheduleDraft(); followup?.cancel() } } }
    @Published var classicBusy = false
    private var classicSession: ClassicCommandSession?
    private var volumeSession: DirectVolumeSession?
    private var audioVolumeCancelled = false
    private var volumeNeedsHandshake = Set<String>()
    private var retargetedVolume = false
    private var passiveVolumeRead = false
    @Published private var queuedPower: Bool?
    @Published private var powerOffPauseToken: UUID?
    var pauseMediaBeforePowerOff: ((@escaping () -> Void) -> Bool)?
    @Published private var classicPowerOff = false
    private var classicDevices: [String: IOBluetoothDevice] = [:]
    private var scanSeen = Set<UUID>()
    private var scanGeneration = UUID()
    private let fastPair = CBUUID(string: "FE9F")
    private let fastPairFull = CBUUID(string: "0000FE9F-0000-1000-8000-00805F9B34FB")
    private let scanServices = [CBUUID(string: "61FE"), CBUUID(string: "FE9F"), CBUUID(string: "180F")]
    var working: Bool { busy || classicBusy || drainingBLE != nil || powerOffPauseToken != nil }
    var activeClassic: ClassicSpeaker? { classic.first { $0.id == classicSelected } }
    var linkedID: UUID? { if captureMode { return UUID(uuidString: "00000000-0000-0000-0000-000000000001") }; return UserDefaults.standard.string(forKey: "verifiedBLE." + classicSelected).flatMap { UUID(uuidString: $0) } }
    var audioConnected: Bool { ready && activeClassic != nil && audioConnectedIDs.contains(classicSelected) }
    var classicConnected: Bool { ready && activeClassic?.connected == true }
    var confirmedConnected: Bool { classicConnected || audioConnected }
    func isConnected(_ speaker: ClassicSpeaker) -> Bool { ready && (speaker.connected || audioConnectedIDs.contains(speaker.id)) }
    var wantsOff: Bool { PowerPolicy.wantsOff(connected: confirmedConnected, evidence: powerEvidence) }
    // Appearance reflects connection evidence, never asserts an unverified physical power state.
    var grayscaleAppearance: Bool {
        PowerPolicy.grayscaleAppearance(connected: confirmedConnected, evidence: powerEvidence,
            turningOff: queuedPower == false || powerOffPauseToken != nil || classicPowerOff || (!verifyOnly && busy && command == .off))
    }
    var powerTransition: String? {
        if powerOffPauseToken != nil { return L("Đang tắt…", "Turning off…") }
        if let queued = queuedPower { return queued ? L("Đang bật…", "Turning on…") : L("Đang tắt…", "Turning off…") }
        if !verifyOnly && busy && command == .on || wakeSearching || wakeSent { return L("Đang bật…", "Turning on…") }
        if !verifyOnly && busy && command == .off || classicPowerOff || (powerEvidence == .offRequested && confirmedConnected) { return L("Đang tắt…", "Turning off…") }
        return nil
    }
    var powerStatus: String {
        powerTransition ?? PowerPolicy.status(connected: confirmedConnected, evidence: powerEvidence, waiting: wakeSent)
    }
    @Published var scanning = false
    @Published var busy = false
    @Published var ready = false
    @Published var status = L("Đang khởi tạo Bluetooth…", "Initializing Bluetooth…")
    @Published var battery: Int?
    @Published private(set) var batteryUpdatedAt: Date?
    private var batteryPoll = BatteryPollPolicy()
    private var ownsBLEConnection = false
    @Published private var drainingBLE: UUID?
    private var drainToken = UUID()
    @Published private(set) var logs: [String] = []
    @Published var diagnosticsEnabled = false {
        didSet {
            if diagnosticsEnabled != oldValue {
                logs.removeAll(keepingCapacity: false)
            }
        }
    }
    @Published var actionCooling = false
    private var actionGateReset: DispatchWorkItem?
    private var central: CBCentralManager!
    private var known: [UUID: CBPeripheral] = [:]
    private var current: CBPeripheral?
    private var command: Command?
    private var payload = Data()
    private var pending = Set<CBUUID>()
    private var operationID = UUID()
    private var timeout: DispatchWorkItem?
    private var scanTimeout: DispatchWorkItem?
    private var wrote = false
    private var verifyOnly = false
    private var bindingClassic = ""
    private var autoBinding = ""
    private let power = CBUUID(string: "C6D6DC0D-07F5-47EF-9B59-630622B01FD3")
    private let batt = CBUUID(string: "2A19")
    override init() {
        super.init()
        if captureMode {
            let sample = ClassicSpeaker(id: "02-00-00-00-00-01", name: "UE BOOM 3", connected: true)
            classic = [sample]; classicSelected = sample.id; ready = true; battery = 78
            status = L("Dữ liệu minh họa CI · không kết nối Bluetooth", "CI sample data · no Bluetooth connection")
            schedules = [ScheduledJob(id: UUID(), action: .volumeSet, due: Date().addingTimeInterval(3600), target: sample.id, targetName: sample.name, days: [2,3,4,5,6], hour: 20, minute: 0, amount: 40, enabled: true)]
            return
        }
        if let s = UserDefaults.standard.string(forKey: "speaker"), let id = UUID(uuidString: s) { selected = id; devices = [Speaker(id: id, name: UserDefaults.standard.string(forKey: "speakerName") ?? L("Loa đã lưu", "Saved speaker"), rssi: nil)] }
    }
    // Request Bluetooth only after a normal window can host the system prompt.
    func startBluetooth() {
        guard !captureMode, central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: true])
    }
    func requestBluetoothPermission() {
        guard !captureMode else { return }
        if CBManager.authorization == .denied || CBManager.authorization == .restricted {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                NSWorkspace.shared.open(url)
            }
        } else if central == nil {
            startBluetooth()
        } else if central.state == .poweredOff {
            if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) }
        } else if !ready {
            // An existing central manager owns the pending OS authorization.
            say(L("Đang chờ macOS cấp quyền Bluetooth.", "Waiting for macOS Bluetooth authorization."))
        }
    }
    @discardableResult
    private func beginUserAction(_ name: String, cooldown: Double = 0.55) -> Bool {
        if actionCooling {
            log(L("Bỏ qua thao tác quá nhanh: \(name).", "Ignored rapid repeat: \(name)."))
            return false
        }
        actionCooling = true
        actionGateReset?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.actionCooling = false }
        actionGateReset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + cooldown, execute: work)
        return true
    }
    private func endUserActionGate() {
        actionGateReset?.cancel()
        actionGateReset = nil
        actionCooling = false
    }
    var visible: [Speaker] { devices.filter { showAll || $0.id == selected || $0.hint || Self.isUE($0.name) }.sorted { a, b in
        let ap = a.hint || Self.isUE(a.name), bp = b.hint || Self.isUE(b.name)
        if ap != bp { return ap }; return (a.rssi ?? -999) > (b.rssi ?? -999)
    } }
    private let classicDiscoveryQueue = DispatchQueue(label: "local.ueboom.control.classic-discovery", qos: .utility)
    private var classicDiscoveryPending = false
    private var classicDiscoveryCallbacks: [() -> Void] = []
    func refreshClassic(quiet: Bool = false, completion: (() -> Void)? = nil) {
        guard !captureMode, ready, CBManager.authorization == .allowedAlways else { completion?(); return }
        if let completion { classicDiscoveryCallbacks.append(completion) }
        guard !classicDiscoveryPending else { return }
        classicDiscoveryPending = true
        classicDiscoveryQueue.async { [weak self] in
            let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
            let entries: [(ClassicSpeaker, IOBluetoothDevice)] = paired.compactMap { d in
                guard let address = d.addressString, Self.macBytes(address) != nil else { return nil }
                return (ClassicSpeaker(id: address, name: d.name ?? "Không tên", connected: d.isConnected()), d)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.classicDiscoveryPending = false
                let callbacks = self.classicDiscoveryCallbacks
                self.classicDiscoveryCallbacks.removeAll()
                defer { callbacks.forEach { $0() } }
                guard self.ready, CBManager.authorization == .allowedAlways else { return }
                var list: [ClassicSpeaker] = []; var other: [ClassicSpeaker] = []; var map: [String: IOBluetoothDevice] = [:]
                for (speaker, device) in entries {
                    if Self.isUE(speaker.name) || speaker.id == self.classicSelected {
                        if !quiet { self.log("Classic: \(speaker.name) | \(speaker.id) | connected=\(speaker.connected)") }
                        list.append(speaker); map[speaker.id] = device
                    } else if ["jbl", "harman", "sangean", "speaker", "soundbar"].contains(where: { speaker.name.lowercased().contains($0) }) {
                        other.append(speaker)
                    }
                }
                self.classicDevices = map
                if self.classic != list { self.classic = list }
                if self.otherAudio != other { self.otherAudio = other }
                self.pairedSnapshot = entries.map { $0.0 }
                // A transient empty snapshot must not erase a saved selection.
                if self.classicSelected.isEmpty, list.count == 1 { self.classicSelected = list[0].id }
                self.reconcileConnection()
                self.refreshAudioOutputs()
                if !quiet { self.log("Classic: \(entries.count) paired devices, \(list.count) UE name matches.") }
            }
        }
    }
    // Run HAL discovery off the main thread, publish results on the main queue.
    func refreshAudioOutputs() {
        guard ready, !audioReadInProgress else { return }
        audioReadInProgress = true; let generation = audioReadGeneration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let outputs = AudioOutputReader.outputs()
            DispatchQueue.main.async {
                guard let self = self, self.audioReadGeneration == generation else { return }
                self.audioReadInProgress = false
                guard self.ready else { return }
                let snapshot = self.pairedSnapshot
                if self.lastAudioOutputs == outputs && self.lastAudioPaired == snapshot {
                    self.reconcileConnection()
                    return
                }
                self.lastAudioOutputs = outputs
                self.lastAudioPaired = snapshot
                let ids = Set(snapshot.filter { AudioMatchPolicy.matches($0, outputs: outputs, paired: snapshot) }.map(\.id))
                if ids != self.audioConnectedIDs {
                    self.audioConnectedIDs = ids
                    let matched = snapshot.filter { ids.contains($0.id) }.map(\.name).joined(separator: ", ")
                    self.log("CoreAudio: \(matched.isEmpty ? L("không có loa Bluetooth đã ghép đôi đang là đầu ra", "no paired Bluetooth speaker is an output") : matched)")
                }
                self.reconcileConnection()
            }
        }
    }
    private func reconcileConnection() {
        let connected = confirmedConnected
        if connected {
            if wakeSent { wakeSent = false }
            if powerEvidence == .onRequested { powerEvidence = .unknown }
        } else if lastClassicConnected {
            volumeNeedsHandshake.remove(classicSelected)
            // Losing the Mac connection does not mean that the speaker is off.
            if powerEvidence != .offRequested && powerEvidence != .unknown { powerEvidence = .unknown }
            // Keep the last sent request; disconnect is not evidence of a sound-setting change.
            log(L("Mất kết nối Classic/CoreAudio; không suy ra loa đã tắt.", "Classic/CoreAudio disconnected; physical power unknown."))
        }
        lastClassicConnected = connected
    }
    func connectClassic() {
        guard beginUserAction(L("Kết nối Classic", "Classic connection")), !working, ready, let device = classicDevices[classicSelected] else { return }
        stopScan(); classicBusy = true; let target = classicSelected
        say(L("Đang kết nối loa qua Classic…", "Connecting via Classic…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let result = device.isConnected() ? 0 : device.openConnection()
            DispatchQueue.main.async {
                self.classicBusy = false
                self.endUserActionGate()
                guard self.classicSelected == target else { return }
                self.refreshClassic { [weak self] in
                    guard let self, self.classicSelected == target else { return }
                    self.say(self.classicConnected ? L("Classic: đã kết nối.", "Classic: connected.") : self.audioConnected ? L("CoreAudio: loa đang kết nối âm thanh.", "CoreAudio: speaker audio connected.") : L("Classic: chưa xác nhận kết nối (mã \(result)). Kiểm tra Bluetooth và đầu ra âm thanh macOS.", "Classic connection unconfirmed (code \(result)). Check macOS Bluetooth and audio output."))
                }
            }
        }
    }
    func offClassic() { classicWrite([0x02, 0x01, 0xB6], label: L("Tắt loa", "Power off")) { self.powerWasSent(.off) } }
    func setSpeakerSound(_ enabled: Bool) {
        guard ready, activeClassic != nil else { return }
        queuedSound = (classicSelected, enabled, Date().addingTimeInterval(15))
        if passiveVolumeRead { volumeSession?.cancelPassiveReadIfSafe() }
        pollQueuedSound()
    }
    func pollQueuedSound() {
        guard let request = queuedSound else { return }
        guard ready, request.target == classicSelected, request.deadline > Date(), activeClassic != nil else { queuedSound = nil; return }
        guard !working, !scanning, !wakeSent, !actionCooling, queuedPower == nil else { return }
        let enabled = request.enabled
        guard beginUserAction(enabled ? L("Bật âm báo loa", "Enable speaker sounds") : L("Tắt âm báo loa", "Disable speaker sounds")) else { return }
        queuedSound = nil
        // Preserve the last sent value while a new command is in progress.
        classicWrite(SoundCommandPlan.setting(enabled), followUp: SoundCommandPlan.followUp(enabled), label: enabled ? L("Bật và thử âm báo loa", "Enable and test sounds") : L("Tắt âm báo loa", "Disable speaker sounds")) { self.soundRequest = enabled }
    }
    func testSpeakerSound() { guard beginUserAction(L("Thử âm khởi động loa", "Test startup sound")) else { return }; classicWrite(SoundCommandPlan.test, label: L("Thử âm khởi động loa", "Test startup sound")) {} }
    func announceBattery() { guard beginUserAction(L("Đọc pin bằng loa", "Speak battery level")) else { return }; classicWrite([0x02, 0x01, 0x6B], label: L("Đọc pin bằng loa", "Speak battery level")) {} }
    private func classicWrite(_ packet: [UInt8], followUp: [UInt8]? = nil, label: String, sent: @escaping () -> Void) {
        guard !working, ready, let d = classicDevices[classicSelected] else { say(L("Chọn loa UE đã ghép đôi trước.", "Select a paired UE speaker first.")); return }
        stopScan(); classicPowerOff = packet == [0x02, 0x01, 0xB6]; classicBusy = true; say(L("\(label): đang chuẩn bị Classic/RFCOMM…", "\(label): preparing Classic/RFCOMM…"))
        let target = classicSelected
        let session = ClassicCommandSession(device: d, packet: packet, followUp: followUp, report: { [weak self] line in
            self?.log("\(label): \(line)")
        }, completion: { [weak self] success, message in
            guard let self = self else { return }
            self.classicBusy = false; self.classicSession = nil; self.classicPowerOff = false
            self.endUserActionGate()
            guard self.classicSelected == target else { return }
            if success { sent() }
            self.say("\(label): \(message)")
            self.refreshClassic()
        })
        classicSession = session; session.start()
    }
    func retargetDirectVolume(_ level: UInt8) -> Bool {
        guard queuedPower == nil, queuedSound == nil, volumeSession?.retarget(level) == true else { return false }
        retargetedVolume = true
        return true
    }
    var directVolumeReady: Bool { queuedPower == nil && queuedSound == nil && ready && !working && !scanning && !wakeSent && !actionCooling && confirmedConnected && activeClassic != nil }
    @discardableResult
    func runDirectVolume(_ request: DirectVolumeRequest, completion: @escaping (Bool, String, UInt8?, UInt8?) -> Void) -> Bool {
        guard directVolumeReady, let device = classicDevices[classicSelected] else { return false }
        let target = classicSelected
        var retriedOpen = false
        let isRead: Bool
        if case .read = request { isRead = true } else { isRead = false }
        passiveVolumeRead = isRead
        classicBusy = true
        audioVolumeCancelled = false
        retargetedVolume = false
        func finish(_ ok: Bool, _ message: String, _ level: UInt8?, _ initial: UInt8?) {
            self.classicBusy = false; self.volumeSession = nil; self.passiveVolumeRead = false
            guard self.classicSelected == target, self.ready else {
                self.queuedPower = nil
                completion(false, L("Đã đổi loa hoặc Bluetooth không còn sẵn sàng.", "Speaker changed or Bluetooth unavailable."), nil, nil); return
            }
            completion(ok, message, level, initial)
            if let on = self.queuedPower {
                self.queuedPower = nil
                self.performUserPower(on)
            }
        }
        // Physical speaker volume is always read and verified through LWACP.
        // macOS/HAL volume is a distinct quantity and cannot confirm firmware volume.
        func startRFCOMM() {
            guard self.ready, self.classicSelected == target, !self.audioVolumeCancelled else {
                finish(false, L("Kết nối đã thay đổi.", "Connection changed."), nil, nil); return
            }
            let refreshService = retriedOpen
            let needsHandshake = self.volumeNeedsHandshake.contains(target)
            let session = DirectVolumeSession(device: device, action: request, refreshService: refreshService, needsClassicHandshake: needsHandshake, report: { [weak self] line in
                self?.log(L("Âm lượng BOOM: \(line)", "BOOM volume: \(line)"))
            }, completion: { [weak self] ok, message, level, initial in
                guard let self = self else { return }
                self.volumeSession = nil
                if initial != nil && refreshService { self.volumeNeedsHandshake.insert(target) }
                if !ok, initial == nil, !retriedOpen,
                   self.ready, self.classicSelected == target, self.queuedPower == nil,
                   self.queuedSound == nil, !self.audioVolumeCancelled {
                    retriedOpen = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { startRFCOMM() }
                    return
                }
                finish(ok, message, level, initial)
            })
            self.volumeSession = session; session.start()
        }
        startRFCOMM()
        return true
    }
    func selectClassic(_ d: ClassicSpeaker) {
        guard !working, d.id != classicSelected else { return }; stopScan(); classicSelected = d.id
        selected = linkedID; battery = nil; say(L("Đã chọn \(d.name)", "Selected \(d.name)"))
    }
    // Power gets priority over passive reads; an actual write must finish first.
    var powerActionReady: Bool {
        ready && powerTransition == nil && (!working || volumeSession != nil) && !scanning && !wakeSent && !actionCooling && activeClassic != nil && queuedPower == nil
    }
    func togglePower() { forcePower(!wantsOff) }
    func forcePower(_ on: Bool) {
        guard powerActionReady else { return }
        if let session = volumeSession {
            queuedPower = on
            if passiveVolumeRead { session.cancelPassiveReadIfSafe() }
            return
        }
        performUserPower(on)
    }
    private func performUserPower(_ on: Bool) {
        guard ready, !working, !scanning, activeClassic != nil,
              beginUserAction(on ? L("Bật loa", "Power on") : L("Tắt loa", "Power off")) else { return }
        wakeSent = false; wakeGeneration = UUID(); followup?.cancel()
        if on { wake() } else { requestOff() }
    }
    func requestOff() {
        guard ready, !working, activeClassic != nil else { return }
        // Pause before disconnecting the Bluetooth audio route. Explicit pause
        // never resumes an already paused track. Never block the power command
        // indefinitely if the media helper is busy or unresponsive.
        if confirmedConnected, let pause = pauseMediaBeforePowerOff {
            let token = UUID(), target = classicSelected
            powerOffPauseToken = token
            let finish: () -> Void = { [weak self] in
                guard let self = self, self.powerOffPauseToken == token else { return }
                self.powerOffPauseToken = nil
                guard self.ready, self.classicSelected == target, !self.working else { return }
                self.sendPowerOff()
            }
            if pause(finish) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: finish)
            } else { finish() }
            return
        }
        sendPowerOff()
    }
    private func sendPowerOff() {
        guard ready, !working, activeClassic != nil else { return }
        if let id = linkedID, let p = known[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first {
            known[id] = p; selected = id; run(.off)
        } else if confirmedConnected { offClassic() }
        else { say(L("Chưa có BLE đã xác minh để tắt loa. Kết nối loa với Mac hoặc xác minh BLE trước.", "No verified BLE link for power-off. Connect to Mac or verify BLE first.")) }
    }
    var batteryReading: Bool { busy && command == .battery }
    func readLinkedBattery() {
        guard ready, !working, !scanning, !wakeSent else { return }
        guard let id = linkedID else { say(L("Cần xác minh BLE của loa trước khi đọc pin.", "Verify the speaker's BLE link before reading battery.")); return }
        guard beginUserAction(L("Đọc pin", "Read battery")) else { return }
        batteryPoll.markAttempt(target: classicSelected, now: Date())
        selected = id; run(.battery)
    }
    func pollBatteryIfDue(now: Date = Date()) {
        guard ready, !working, !scanning, !wakeSent, !actionCooling, confirmedConnected,
              powerEvidence != .offRequested, let id = linkedID,
              timerEnd.map({ $0.timeIntervalSince(now) > 25 }) ?? true,
              batteryPoll.isDue(target: classicSelected, now: now) else { return }
        batteryPoll.markAttempt(target: classicSelected, now: now)
        selected = id; run(.battery)
    }
    func powerWasSent(_ c: Command) {
        guard c != .battery, activeClassic != nil else { return }
        followup?.cancel(); wakeGeneration = UUID()
        let token = wakeGeneration
        powerEvidence = c == .on ? .onRequested : .offRequested
        wakeSent = c == .on
        let target = classicSelected
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self = self, self.classicSelected == target, self.wakeGeneration == token, self.wakeSent else { return }
            self.wakeSent = false
            self.log(L("Chưa xác nhận kết nối Classic/CoreAudio; tạm giữ trạng thái nguồn dự kiến.", "Classic/CoreAudio connection not confirmed; keeping requested power state temporarily."))
        }
        // An old command is not permanent evidence of the physical power state.
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in
            guard let self = self, self.classicSelected == target, self.wakeGeneration == token else { return }
            if self.powerEvidence != .unknown {
                self.powerEvidence = .unknown; self.wakeSent = false
                self.log(L("Hết hạn trạng thái lệnh nguồn; dùng kết nối hiện tại, không suy đoán nguồn vật lý.", "Power request expired; showing connection evidence, not guessing physical power."))
            }
        }
        if c == .on && autoConnect { scheduleClassicRetry(target: target, token: token, attempt: 1) }
    }
    private func scheduleClassicRetry(target: String, token: UUID, attempt: Int) {
        guard attempt <= 3 else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.classicSelected == target, self.wakeGeneration == token, self.autoConnect, self.ready, self.powerEvidence == .onRequested else { return }
            if self.working || self.scanning { self.scheduleClassicRetry(target: target, token: token, attempt: attempt); return }
            self.refreshClassic(quiet: true) { [weak self] in
            guard let self, self.ready, self.classicSelected == target, self.wakeGeneration == token,
                  self.autoConnect, self.powerEvidence == .onRequested, !self.working, !self.scanning,
                  !self.confirmedConnected, let d = self.classicDevices[target] else { return }
            self.classicBusy = true; self.say(L("Kết nối Classic sau bật loa (lần \(attempt)/3)…", "Connecting Classic after wake (attempt \(attempt)/3)…"))
            DispatchQueue.global(qos: .userInitiated).async {
                let result = d.openConnection()
                DispatchQueue.main.async {
                    self.classicBusy = false
                    guard self.classicSelected == target, self.wakeGeneration == token else { return }
                    self.refreshClassic { [weak self] in
                        guard let self, self.classicSelected == target, self.wakeGeneration == token else { return }
                        self.log(L("Classic lần \(attempt): openConnection=\(result), isConnected=\(self.activeClassic?.connected == true)", "Classic attempt \(attempt): openConnection=\(result), isConnected=\(self.activeClassic?.connected == true)"))
                        if !self.confirmedConnected { self.scheduleClassicRetry(target: target, token: token, attempt: attempt + 1) }
                    }
                }
            }
            }
        }
        followup = work; DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 1 ? 1.5 : 3), execute: work)
    }
    func resetScheduleDraft() {
        editingSchedule = nil; scheduleAction = .on; scheduleDays = []; scheduleAmount = 10
        timerDraft = Date().addingTimeInterval(3600); scheduleMessage = ""
    }
    func editSchedule(_ job: ScheduledJob) {
        guard job.action.isMacVolume || job.target == classicSelected else { return }
        editingSchedule = job.id; scheduleAction = job.action; scheduleDays = Set(job.days)
        scheduleAmount = job.amount; timerDraft = job.due; scheduleMessage = L("Đang sửa lịch.", "Editing schedule.")
    }
    func saveSchedule(now: Date = Date()) {
        guard scheduleAction.isMacVolume || activeClassic != nil else { scheduleMessage = L("Chọn loa UE trước.", "Select a UE speaker first."); return }
        let target = scheduleAction.isMacVolume ? "mac.system" : (activeClassic?.id ?? "")
        let targetName = scheduleAction.isMacVolume ? L("Âm lượng hệ thống Mac", "Mac system volume") : (activeClassic?.name ?? "")
        let calendar = Calendar.current
        let hm = calendar.dateComponents([.hour, .minute], from: timerDraft)
        var job = ScheduledJob(id: editingSchedule ?? UUID(), action: scheduleAction, due: timerDraft, target: target, targetName: targetName, days: scheduleDays.sorted(), hour: hm.hour ?? 0, minute: hm.minute ?? 0, amount: min(100, max(scheduleAction.isSetVolume ? 0 : 1, scheduleAmount)), enabled: true)
        if !job.days.isEmpty {
            guard let next = SchedulePolicy.next(job, after: now, calendar: calendar) else { scheduleMessage = L("Ngày lặp không hợp lệ.", "Invalid repeat days."); return }
            job.due = next
        } else {
            job.due = calendar.date(bySetting: .second, value: 0, of: timerDraft) ?? timerDraft
            guard job.due > now else { scheduleMessage = L("Chọn thời điểm trong tương lai.", "Choose a future time."); return }
        }
        if let index = schedules.firstIndex(where: { $0.id == job.id }) { schedules[index] = job }
        else { schedules.append(job) }
        resetScheduleDraft(); scheduleMessage = L("Đã lưu lịch.", "Schedule saved.")
        log(L("Đã lưu lịch \(job.action.rawValue) cho \(job.targetName).", "Saved schedule \(job.action.displayName) for \(job.targetName)."))
    }
    func removeSchedule(_ id: UUID) { schedules.removeAll { $0.id == id }; if editingSchedule == id { resetScheduleDraft() } }
    func setScheduleEnabled(_ id: UUID, _ enabled: Bool, now: Date = Date()) {
        guard let i = schedules.firstIndex(where: { $0.id == id }) else { return }
        var job = schedules[i]
        if enabled && job.due <= now {
            guard let next = SchedulePolicy.next(job, after: now) else { scheduleMessage = L("Lịch một lần đã qua; sửa thời gian để bật lại.", "One-time schedule is past; edit its time to enable it again."); return }
            job.due = next
        }
        job.enabled = enabled; schedules[i] = job
    }
    func pollSchedules(media: SystemMediaController, speakerVolume: DirectSpeakerVolumeController, macVolume: EndpointVolumeController, now: Date = Date()) {
        // A missed occurrence is never replayed in a burst after sleep/relaunch.
        for job in schedules where job.enabled && now.timeIntervalSince(job.due) > 300 {
            advanceSchedule(job, now: now, result: L("Bỏ qua: quá 5 phút", "Skipped: more than five minutes late"))
        }
        let speakerReady = ready && !working && !scanning && !wakeSent && !actionCooling && activeClassic != nil
        let eligible = schedules.filter { job in
            guard job.enabled, job.due <= now else { return false }
            if job.action.isMacVolume { return macVolume.available && macVolume.hasOutput }
            guard speakerReady, job.target == classicSelected else { return false }
            if job.action.isVolume { return speakerVolume.available && speakerVolume.hasOutput }
            if job.action.isPlayback { return confirmedConnected && media.scheduleAvailable }
            return true
        }
        guard let job = eligible.min(by: { $0.due < $1.due }) else { return }
        if job.action.isVolume {
            if !job.action.isMacVolume {
                guard ready, !working, !scanning, !wakeSent, !actionCooling, activeClassic?.id == job.target else { return }
            }
            let finish: (String) -> Void = { [weak self] result in
                self?.log(L("Lịch \(job.action.displayName): \(result)", "Schedule \(job.action.displayName): \(result)"))
                if let self = self, let i = self.schedules.firstIndex(where: { $0.id == job.id }) { self.schedules[i].lastResult = result }
            }
            let accepted = job.action.isMacVolume ? macVolume.execute(job.action, amount: job.amount, completion: finish) : speakerVolume.execute(job.action, amount: job.amount, completion: finish)
            if accepted { advanceSchedule(job, now: now, result: L("Đang xử lý", "Working")) }
            return
        }
        guard ready, !working, !scanning, !wakeSent, !actionCooling, let speaker = activeClassic else { return }
        if !job.action.isPower {
            guard confirmedConnected, media.scheduleAvailable else { return }
            let accepted = media.executeScheduled(job, speaker: speaker, paired: pairedSnapshot) { [weak self] result in
                self?.log(L("Lịch \(job.action.rawValue): \(result)", "Schedule \(job.action.displayName): \(result)"))
                if let self = self, let i = self.schedules.firstIndex(where: { $0.id == job.id }) { self.schedules[i].lastResult = result }
            }
            if accepted { advanceSchedule(job, now: now, result: L("Đang gửi lệnh", "Sending command")) }
            return
        }
        advanceSchedule(job, now: now, result: L("Đã yêu cầu lệnh nguồn; chưa xác nhận", "Power command requested; unconfirmed"))
        say(L("Đến giờ \(job.action.rawValue) · \(job.targetName)", "Due: \(job.action.displayName) · \(job.targetName)"))
        if job.action == .on { if !confirmedConnected { wake() } else { say(L("Hẹn bật: loa đã kết nối.", "Scheduled wake: speaker already connected.")) } }
        else { wakeGeneration = UUID(); followup?.cancel(); wakeSent = false; requestOff() }
    }
    private func advanceSchedule(_ job: ScheduledJob, now: Date, result: String) {
        guard let i = schedules.firstIndex(where: { $0.id == job.id && $0.due == job.due }) else { return }
        var updated = job; updated.lastResult = result
        if let next = SchedulePolicy.next(job, after: now) { updated.due = next }
        else { updated.enabled = false }
        schedules[i] = updated
        log(L("Lịch \(job.action.rawValue): \(result)", "Schedule \(job.action.displayName): \(result)"))
    }
    static func isUE(_ s: String) -> Bool { let n = s.lowercased(); return n.contains("boom") || n.contains("ultimate ears") || n.hasPrefix("ue ") || n.hasPrefix("ue-") || n.contains("hyperboom") }
    static func macBytes(_ s: String) -> [UInt8]? {
        let raw = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
        guard raw.count == 12, raw.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
        var out: [UInt8] = []; var i = raw.startIndex
        for _ in 0..<6 { let j = raw.index(i, offsetBy: 2); guard let v = UInt8(raw[i..<j], radix: 16) else { return nil }; out.append(v); i = j }
        return out
    }
    func log(_ text: @autoclosure () -> String) {
        guard diagnosticsEnabled else { return }
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        logs.append("[\(t)] \(text())")
        if logs.count > 300 { logs.removeFirst(logs.count - 300) }
    }
    func say(_ text: String) { status = text; log(text) }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        ready = central.state == .poweredOn
        switch central.state {
        case .poweredOn: say(L("Bluetooth sẵn sàng. Quét để tìm loa.", "Bluetooth ready. Scan for speakers.")); refreshClassic(); if mac.isEmpty { autoMAC() }
        case .poweredOff: say(L("Bluetooth đang tắt. Hãy bật trong Cài đặt hệ thống.", "Bluetooth is off. Enable it in System Settings."))
        case .unauthorized: say(L("Chưa cấp quyền Bluetooth. Mở Quyền riêng tư & Bảo mật.", "Bluetooth permission missing. Open Privacy & Security."))
        case .unsupported: say(L("Thiết bị không hỗ trợ Bluetooth LE.", "Bluetooth LE is not supported."))
        case .resetting: say(L("Bluetooth đang khởi động lại.", "Bluetooth is resetting."))
        default: say(L("Đang chờ Bluetooth…", "Waiting for Bluetooth…"))
        }
        if !ready { classicPowerOff = false; queuedPower = nil; powerOffPauseToken = nil; drainingBLE = nil; drainToken = UUID(); classicSession?.cancel(); volumeSession?.cancel(); audioReadGeneration = UUID(); audioReadInProgress = false; lastAudioOutputs = nil; lastAudioPaired = nil; audioConnectedIDs.removeAll(); followup?.cancel(); wakeGeneration = UUID(); wakeSent = false; powerEvidence = .unknown; lastClassicConnected = false; stopScan(); if busy { finish(L("Bluetooth không còn sẵn sàng.", "Bluetooth is no longer ready.")) } }
    }
    func scan() {
        guard ready, !working, !scanning else { return }
        if !wakeSearching && !beginUserAction(L("Quét BLE", "Scan BLE"), cooldown: 0.35) { return }
        refreshClassic(); scanSeen.removeAll(); scanning = true
        let generation = UUID(); scanGeneration = generation
        let cached = (wakeSearching ? linkedID : selected).map { central.retrievePeripherals(withIdentifiers: [$0]) } ?? []
        let connected = central.retrieveConnectedPeripherals(withServices: scanServices)
        for p in cached + connected {
            known[p.identifier] = p
            if !devices.contains(where: { $0.id == p.identifier }) {
                devices.append(Speaker(id: p.identifier, name: p.name ?? L("BLE đã lưu / kết nối", "Saved / connected BLE"), rssi: nil, hint: Self.isUE(p.name ?? ""), detail: L("Cache / kết nối BLE", "Cache / BLE connection")))
            }
        }
        log(L("BLE cache=\(cached.count), kết nối theo dịch vụ=\(connected.count)", "BLE cache=\(cached.count), connected by service=\(connected.count)"))
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]); say(wakeSearching ? L("Đang tìm BLE của loa đã chọn trong 60 giây…", "Searching selected speaker BLE for 60 seconds…") : L("Quét BLE toàn bộ trong 60 giây. Có thể bật/tắt loa bằng nút vật lý khi đang quét.", "Scanning BLE for 60 seconds. You may use the physical speaker power button during scanning."))
        let end = DispatchWorkItem { [weak self] in
            guard let self = self, self.scanning, self.scanGeneration == generation else { return }
            let auto = self.wakeSearching
            let ids = self.wakeMatches
            let classicID = self.wakeClassic
            let hits = self.devices.filter { self.scanSeen.contains($0.id) && ($0.hint || Self.isUE($0.name)) }.count
            self.stopScan()
            if auto, self.classicSelected == classicID, ids.count == 1, let id = ids.first, let d = self.devices.first(where: { $0.id == id }) {
                self.select(d); self.autoBinding = classicID; self.run(.on); if !self.busy { self.autoBinding = "" }; return
            }
            self.say(L("Quét xong: \(self.scanSeen.count) BLE, \(hits) ứng viên UE. ", "Scan complete: \(self.scanSeen.count) BLE, \(hits) UE candidates. ") + (auto ? L("Không xác định duy nhất loa. Bật Bluetooth Standby trong app UE trên điện thoại, rồi thử lại. Có thể chọn BLE thủ công nếu đã xác định đúng.", "Could not identify a unique speaker. Enable Bluetooth Standby in the UE phone app, then retry. Manually choose BLE only if identified.") : L("Chọn BLE của loa nếu cần kiểm tra GATT.", "Select speaker BLE to verify GATT if needed.")))
        }
        scanTimeout = end; DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: end)
    }
    func stopScan() { scanGeneration = UUID(); scanTimeout?.cancel(); scanTimeout = nil; if scanning { central.stopScan() }; scanning = false; wakeSearching = false; wakeMatches.removeAll() }
    func wake() {
        guard ready, !working, let d = classic.first(where: { $0.id == classicSelected }) else { say(L("Chọn loa đã ghép đôi trước.", "Select a paired speaker first.")); return }
        guard Self.macBytes(mac) != nil else { say(L("Chưa có MAC hợp lệ của Mac đã ghép đôi.", "Missing valid Bluetooth address of the paired Mac.")); return }
        stopScan()
        if let value = UserDefaults.standard.string(forKey: "verifiedBLE." + d.id), let id = UUID(uuidString: value), let p = known[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first {
            known[id] = p
            if !devices.contains(where: { $0.id == id }) { devices.append(Speaker(id: id, name: d.name, rssi: nil, hint: true, detail: L("GATT đã xác minh", "Verified GATT"))) }
            selected = id; say(L("Thử BLE đã xác minh của \(d.name)…", "Trying verified BLE for \(d.name)…")); run(.on); return
        }
        wakeClassic = d.id; wakeSearching = true; scan()
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanning else { return }
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? L("Thiết bị không tên", "Unnamed device")
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []) + (advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? []) + Array((advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]).keys)
        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let prefix = manufacturer.map { Array($0.prefix(2)) } ?? []
        let logitech = prefix == [0xE0, 0x00]
        let fe9f = services.contains(fastPair) || services.contains(fastPairFull)
        let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]
        let raw = ([manufacturer].compactMap { $0 } + Array(serviceData.values))
        let chosenClassic = classic.first(where: { $0.id == wakeClassic })
        let macMatch = chosenClassic.flatMap { Self.macBytes($0.id) }.map { bytes in raw.contains { blob in blob.range(of: Data(bytes)) != nil || blob.range(of: Data(bytes.reversed())) != nil } } ?? false
        let nameMatch = chosenClassic.map { $0.name.caseInsensitiveCompare(name) == .orderedSame } ?? false
        let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? true
        if wakeSearching && connectable && (nameMatch || macMatch) { wakeMatches.insert(peripheral.identifier) }
        let hint = Self.isUE(name) || logitech || fe9f || macMatch
        let markers = [logitech ? "Logitech 00E0" : nil, fe9f ? "FE9F Fast Pair" : nil].compactMap { $0 }.joined(separator: " / ")
        let detail = markers.isEmpty ? "BLE" : markers
        known[peripheral.identifier] = peripheral
        let d = Speaker(id: peripheral.identifier, name: name == L("Thiết bị không tên", "Unnamed device") && hint ? L("Ứng viên UE (không tên)", "UE candidate (unnamed)") : name, rssi: RSSI.intValue == 127 ? nil : RSSI.intValue, hint: hint, detail: detail)
        if scanSeen.insert(d.id).inserted { log("BLE: \(name) | \(d.id) | RSSI=\(RSSI) | UUID=\(services.map { $0.uuidString }.joined(separator: ",")) | MFR=\(manufacturer?.map { String(format: "%02X", $0) }.joined() ?? "") | connectable=\(advertisementData[CBAdvertisementDataIsConnectable] ?? "?")") }
        if let index = devices.firstIndex(where: { $0.id == d.id }) {
            var merged = d; let old = devices[index]
            if name == L("Thiết bị không tên", "Unnamed device") && old.name != L("Thiết bị không tên", "Unnamed device") { merged.name = old.name }
            merged.hint = d.hint || old.hint; if detail == "BLE" { merged.detail = old.detail }; devices[index] = merged
        } else { devices.append(d) }
    }
    func select(_ d: Speaker) { if selected != d.id { battery = nil }; selected = d.id; UserDefaults.standard.set(d.name, forKey: "speakerName"); log(L("Đã chọn \(d.name) • \(d.id)", "Selected \(d.name) • \(d.id)")) }
    func autoMAC() {
        log(L("Đang đọc địa chỉ Bluetooth của Mac…", "Reading Mac Bluetooth address…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler"); p.arguments = ["SPBluetoothDataType", "-json"]; let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            var value: String? = nil
            do { try p.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); if let obj = try? JSONSerialization.jsonObject(with: data) { value = Self.findAddress(obj) } } catch {}
            let found = value
            DispatchQueue.main.async { if let found = found { self.mac = found; self.say(L("Đã điền MAC Bluetooth của Mac. Loa phải từng ghép đôi với Mac này.", "Mac Bluetooth address filled in. The speaker must have been paired with this Mac.")) } else { self.say(L("Không đọc được MAC tự động. Nhập MAC Bluetooth của thiết bị đã ghép đôi.", "Cannot read MAC automatically. Enter the paired host's Bluetooth address.")) } }
        }
    }
    static func findAddress(_ obj: Any) -> String? {
        if let dict = obj as? [String: Any] {
            for key in ["controller_address", "device_address"] where key == "controller_address" { if let s = dict[key] as? String, macBytes(s) != nil { return s } }
            for (key, value) in dict where !key.lowercased().contains("device") { if let s = findAddress(value) { return s } }
        } else if let arr = obj as? [Any] { for item in arr { if let s = findAddress(item) { return s } } }
        return nil
    }
    func verifyLink() {
        guard beginUserAction(L("Xác minh BLE", "Verify BLE")), !working, selected != nil, !classicSelected.isEmpty else { return }
        verifyOnly = true; bindingClassic = classicSelected; run(.on)
        if !busy { verifyOnly = false; bindingClassic = "" }
    }
    func run(_ c: Command) {
        guard ready, !working, let id = selected else { return }
        if c != .battery && !verifyOnly { guard let b = Self.macBytes(mac) else { say(L("MAC không hợp lệ. Cần 6 byte, ví dụ AA:BB:CC:DD:EE:FF.", "Invalid MAC. Six bytes required, e.g. AA:BB:CC:DD:EE:FF.")); return }; payload = Data(b + [c == .on ? UInt8(1) : UInt8(2)]) }
        guard let peripheral = known[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else { say(L("Không tìm thấy loa đã lưu. Quét lại và chọn loa.", "Saved speaker not found. Scan again and select the speaker.")); return }
        stopScan(); current = peripheral; command = c; wrote = false; submittedPower = false; pending.removeAll(); busy = true; peripheral.delegate = self
        ownsBLEConnection = peripheral.state != .connected
        say(L("\(c.rawValue): đang kết nối BLE với \(peripheral.name ?? "loa")…", "\(c.displayName): connecting BLE to \(peripheral.name ?? "speaker")…"))
        let token = UUID(); operationID = token
        let item = DispatchWorkItem { [weak self] in guard let self = self, self.busy, self.operationID == token else { return }; if self.submittedPower, let c = self.command, c != .battery { self.powerWasSent(c) }; self.finish(L("Hết thời gian. Kiểm tra loa ở gần, standby và quyền Bluetooth.", "Timed out. Check speaker proximity, standby and Bluetooth permission.")) }; timeout = item; DispatchQueue.main.asyncAfter(deadline: .now() + (c == .battery ? 9 : 22), execute: item)
        if peripheral.state == .connected { peripheral.discoverServices(nil) } else { central.connect(peripheral, options: nil) }
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) { guard busy, current === peripheral else { central.cancelPeripheralConnection(peripheral); return }; log(L("BLE đã kết nối; tìm GATT.", "BLE connected; discovering GATT.")); peripheral.discoverServices(nil) }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) { if busy, current === peripheral { finish(L("Kết nối thất bại: \(error?.localizedDescription ?? "không rõ")", "Connection failed: \(error?.localizedDescription ?? "unknown")")) } }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if drainingBLE == peripheral.identifier { drainingBLE = nil; drainToken = UUID(); return }
        guard busy, current === peripheral else { return }
        if submittedPower, let c = command, c != .battery {
            powerWasSent(c)
            finish(L("BLE ngắt sau khi gửi lệnh \(c.rawValue); nguồn chưa xác nhận.", "BLE disconnected after \(c.displayName); power unconfirmed."))
        } else { finish(L("BLE đã ngắt: \(error?.localizedDescription ?? "không rõ")", "BLE disconnected: \(error?.localizedDescription ?? "unknown")")) }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard busy, current === peripheral else { return }
        guard error == nil, let services = peripheral.services, !services.isEmpty else { finish(L("Không đọc được dịch vụ BLE: \(error?.localizedDescription ?? "trống")", "Cannot discover BLE services: \(error?.localizedDescription ?? "empty")")); return }
        pending = Set(services.map { $0.uuid }); for service in services { peripheral.discoverCharacteristics(nil, for: service) }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard busy, current === peripheral, !wrote, let command = command else { return }
        pending.remove(service.uuid)
        if let error = error { log("GATT \(service.uuid): \(error.localizedDescription)") }
        let target = command == .battery ? batt : power
        if let characteristic = service.characteristics?.first(where: { $0.uuid == target }) {
            wrote = true
            if verifyOnly {
                guard characteristic.properties.contains(.write) || characteristic.properties.contains(.writeWithoutResponse) else { finish(L("GATT nguồn không ghi được.", "Power GATT not writable.")); return }
                UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: "verifiedBLE." + bindingClassic)
                finish(L("Đã tìm thấy GATT nguồn UE và lưu BLE cho loa Classic đã chọn. Chưa gửi lệnh nguồn. Bấm Bật loa để thử.", "Found UE power GATT and saved BLE link for selected Classic speaker. No power command sent. Try Power on.")); return
            }
            if command == .battery { guard characteristic.properties.contains(.read) else { finish(L("Không hỗ trợ đọc pin.", "Battery reading not supported.")); return }; peripheral.readValue(for: characteristic) }
            else {
                log(L("GATT nguồn properties=\(characteristic.properties.rawValue)", "Power GATT properties=\(characteristic.properties.rawValue)"))
                if characteristic.properties.contains(.write) { submittedPower = true; peripheral.writeValue(payload, for: characteristic, type: .withResponse) }
                else if characteristic.properties.contains(.writeWithoutResponse) {
                    guard peripheral.canSendWriteWithoutResponse else { finish(L("BLE chưa sẵn sàng ghi không phản hồi; thử lại.", "BLE not ready for write without response; retry.")); return }
                    submittedPower = true; peripheral.writeValue(payload, for: characteristic, type: .withoutResponse)
                    let token = operationID
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak peripheral] in
                        guard let self = self, let peripheral = peripheral, self.current === peripheral, self.busy, self.wrote, self.operationID == token else { return }; if !self.autoBinding.isEmpty { UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: "verifiedBLE." + self.autoBinding) }; self.powerWasSent(command); self.finish(L("Đã gửi GATT không phản hồi. Kiểm tra nguồn thực tế.", "GATT write without response sent. Verify actual power."))
                    }
                } else { finish(L("GATT nguồn không hỗ trợ ghi.", "Power GATT does not support write.")) }
            }
        } else if pending.isEmpty { finish(L("Không tìm thấy GATT \(target). Có thể model hoặc firmware không hỗ trợ.", "GATT \(target) not found. Model or firmware may not support it.")) }
    }
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard busy, current === peripheral, characteristic.uuid == power else { return }
        if let error = error { finish(L("GATT không xác nhận: \(error.localizedDescription). Hãy kiểm tra nguồn thực tế và MAC đã ghép đôi.", "GATT not acknowledged: \(error.localizedDescription). Check actual power and paired host address.")) }
        else { if !autoBinding.isEmpty { UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: "verifiedBLE." + autoBinding) }; if let c = command { powerWasSent(c) }; finish(L("Loa đã ACK lệnh \(command?.rawValue ?? "nguồn"). Kiểm tra nguồn thực tế.", "Speaker ACK for \(command?.displayName ?? "power"). Verify actual power.")) }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard busy, current === peripheral, characteristic.uuid == batt else { return }
        if let error = error { finish(L("Đọc pin lỗi: \(error.localizedDescription)", "Battery read error: \(error.localizedDescription)")) } else if let b = characteristic.value?.first, b <= 100 { battery = Int(b); batteryUpdatedAt = Date(); finish(L("Pin: \(b)%", "Battery: \(b)%")) } else { finish(L("Không nhận được giá trị pin hợp lệ.", "No valid battery value received.")) }
    }
    func finish(_ message: String) {
        operationID = UUID(); submittedPower = false; verifyOnly = false; bindingClassic = ""; autoBinding = ""
        timeout?.cancel(); timeout = nil
        let p = current; let shouldClose = ownsBLEConnection
        current = nil; command = nil; ownsBLEConnection = false; pending.removeAll()
        if let p = p, shouldClose, ready, p.state != .disconnected {
            drainingBLE = p.identifier; let token = UUID(); drainToken = token
            central.cancelPeripheralConnection(p)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self = self, self.drainToken == token else { return }
                self.drainingBLE = nil
            }
        }
        busy = false; say(message)
    }
    func cancelCurrent() {
        if scanning { stopScan(); say(L("Đã dừng quét.", "Scan stopped.")) }
        else if busy { finish(L("Đã hủy thao tác; lệnh đã gửi có thể vẫn được thực hiện.", "Operation cancelled; a sent command may still take effect.")) }
        else if let session = classicSession { session.cancel() }
        else if let session = volumeSession { audioVolumeCancelled = true; session.cancel() }
        else if classicBusy {
            audioVolumeCancelled = true
            say(L("Đã yêu cầu hủy; lệnh âm lượng đang gửi có thể vẫn có hiệu lực.", "Cancellation requested; an in-flight volume command may still take effect."))
        }
    }
    func copyLog() { guard diagnosticsEnabled, !logs.isEmpty else { return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(logs.joined(separator: "\n"), forType: .string) }
}


// The media bar operates on macOS's active media session and default audio output.
private struct OutputSnapshot: Equatable {
    let id: AudioDeviceID
    let name: String
    let uid: String
    let bluetooth: Bool
    let builtIn: Bool
    let volume: Double?
    let volumeWritable: Bool
    let mute: Bool?
    let muteWritable: Bool
}
private enum VolumeReadbackPolicy {
    static func confirmed(before: Double?, actual: Double, desired: Double) -> Bool {
        guard actual.isFinite, desired.isFinite else { return false }
        let tolerance = 0.04
        if abs(actual - desired) > tolerance { return false }
        if let before = before, abs(before - desired) > 0.005, abs(actual - before) < 0.0005 {
            return abs(before - desired) <= 0.01
        }
        return true
    }
}
private enum OutputControl {
    static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput, element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }
    static func currentID() -> AudioDeviceID? {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        var id: AudioDeviceID = 0; var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == 0, id != 0 else { return nil }
        return id
    }
    // Standard Additions is the same system volume interface verified in Terminal.
    // It controls the current output only. Never use it for an inactive endpoint.
    static func isDefaultEndpoint(_ id: AudioDeviceID, uid: String?) -> Bool {
        currentID() == id && isSameEndpoint(id, uid: uid)
    }
    static func systemScript(_ script: String, target: AudioDeviceID, uid: String?) -> String? {
        guard isDefaultEndpoint(target, uid: uid) else { return nil }
        let process = Process(); let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Called only on background audio queues, with short Standard Additions scripts.
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0, isDefaultEndpoint(target, uid: uid) else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func systemVolume(_ target: AudioDeviceID, uid: String?) -> Double? {
        guard let text = systemScript("output volume of (get volume settings)", target: target, uid: uid),
              let percent = Int(text), (0...100).contains(percent) else { return nil }
        return Double(percent) / 100
    }
    static func systemMute(_ target: AudioDeviceID, uid: String?) -> Bool? {
        guard let text = systemScript("output muted of (get volume settings)", target: target, uid: uid) else { return nil }
        if text == "true" { return true }; if text == "false" { return false }; return nil
    }
    static func writeSystemVolume(_ desired: Double, target: AudioDeviceID, uid: String?) -> (Bool, String) {
        guard let before = systemVolume(target, uid: uid), isDefaultEndpoint(target, uid: uid) else { return (false, L("Không đọc được âm lượng hệ thống hoặc đầu ra đã đổi.", "Cannot read system volume or output changed.")) }
        let percent = Int((desired * 100).rounded())
        guard systemScript("set volume output volume \(percent)", target: target, uid: uid) != nil else { return (false, L("Lệnh âm lượng macOS không thành công hoặc đầu ra đã đổi.", "macOS volume command failed or output changed.")) }
        for delay in [0.08, 0.18, 0.35] {
            Thread.sleep(forTimeInterval: delay)
            guard isDefaultEndpoint(target, uid: uid) else { return (false, L("Đầu ra đã đổi trong khi chỉnh âm lượng.", "Output changed during volume adjustment.")) }
            if let actual = systemVolume(target, uid: uid), VolumeReadbackPolicy.confirmed(before: before, actual: actual, desired: desired) {
                return (true, L("Đã đọc lại \(Int((actual * 100).rounded()))% · osascript (đầu ra hiện tại)", "Read back \(Int((actual * 100).rounded()))% · osascript (current output)"))
            }
        }
        return (false, L("Chưa xác nhận lệnh osascript \(percent)%.", "osascript \(percent)% not confirmed."))
    }
    static func writable(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector, element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Bool {
        var a = address(selector, element: element); var flag: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &a, &flag) == 0 && flag.boolValue
    }
    static func volumeValue(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector, element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Double? {
        var a = address(selector, element: element); var value: Float32 = 0; var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == 0, value.isFinite, value >= 0, value <= 1 else { return nil }
        return Double(value)
    }
    // HAL exposes volume on the main element for some devices, and on the
    // preferred stereo channels for others. Never switch the default output.
    static func channels(_ id: AudioDeviceID) -> [AudioObjectPropertyElement] {
        var a = address(kAudioDevicePropertyPreferredChannelsForStereo)
        var pair: [UInt32] = [0, 0]; var size = UInt32(MemoryLayout<UInt32>.size * 2)
        let status = pair.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(id, &a, 0, nil, &size, buffer.baseAddress!)
        }
        let chosen = status == 0 && pair.allSatisfy { $0 > 0 } ? pair : [1, 2]
        return Array(Set(chosen)).sorted()
    }
    static func volumeRoutes(_ id: AudioDeviceID) -> [(AudioObjectPropertySelector, [AudioObjectPropertyElement])] {
        var routes: [(AudioObjectPropertySelector, [AudioObjectPropertyElement])] = []
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            if writable(id, selector), volumeValue(id, selector) != nil { routes.append((selector, [kAudioObjectPropertyElementMain])) }
        }
        let stereo = channels(id).filter { volumeValue(id, kAudioDevicePropertyVolumeScalar, element: $0) != nil }
        if !stereo.isEmpty && stereo.allSatisfy({ writable(id, kAudioDevicePropertyVolumeScalar, element: $0) }) {
            routes.append((kAudioDevicePropertyVolumeScalar, stereo))
        }
        return routes
    }
    static func routeValue(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ elements: [AudioObjectPropertyElement]) -> Double? {
        let values = elements.compactMap { volumeValue(id, selector, element: $0) }
        guard !values.isEmpty, values.count == elements.count else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
    static func readVolume(_ id: AudioDeviceID) -> Double? {
        for (selector, elements) in volumeRoutes(id) { if let value = routeValue(id, selector, elements) { return value } }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] { if let v = volumeValue(id, selector) { return v } }
        return routeValue(id, kAudioDevicePropertyVolumeScalar, channels(id).filter { volumeValue(id, kAudioDevicePropertyVolumeScalar, element: $0) != nil })
    }
    static func muteValue(_ id: AudioDeviceID, element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Bool? {
        var a = address(kAudioDevicePropertyMute, element: element); var value: UInt32 = 0; var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == 0 else { return nil }
        return value != 0
    }
    static func snapshot() -> OutputSnapshot? { currentID().flatMap { snapshot(id: $0) } }
    static func systemSnapshot() -> OutputSnapshot? {
        guard let id = currentID(), let snap = snapshot(id: id, systemOnly: true), isDefaultEndpoint(id, uid: snap.uid) else { return nil }
        return snap
    }
    static func snapshot(id: AudioDeviceID, systemOnly: Bool = false) -> OutputSnapshot? {
        var aliveAddress = address(kAudioDevicePropertyDeviceIsAlive, scope: kAudioObjectPropertyScopeGlobal)
        var alive: UInt32 = 0; var aliveSize = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &aliveAddress, 0, nil, &aliveSize, &alive) == 0, alive == 1 else { return nil }
        var streams = address(kAudioDevicePropertyStreams); var streamSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == 0, streamSize > 0 else { return nil }
        var a = address(kAudioObjectPropertyName, scope: kAudioObjectPropertyScopeGlobal)
        var name = L("Đầu ra macOS", "macOS output") as CFString; var size = UInt32(MemoryLayout<CFString>.size)
        _ = AudioObjectGetPropertyData(id, &a, 0, nil, &size, &name)
        var uidAddress = address(kAudioDevicePropertyDeviceUID, scope: kAudioObjectPropertyScopeGlobal)
        var uid = "" as CFString; var uidSize = UInt32(MemoryLayout<CFString>.size)
        _ = AudioObjectGetPropertyData(id, &uidAddress, 0, nil, &uidSize, &uid)
        var transportAddress = address(kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal)
        var transport: UInt32 = 0; var transportSize = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioObjectGetPropertyData(id, &transportAddress, 0, nil, &transportSize, &transport)
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        let routes = volumeRoutes(id)
        let builtIn = transport == kAudioDeviceTransportTypeBuiltIn
        let eligibleDefault = !(uid as String).isEmpty && isDefaultEndpoint(id, uid: uid as String)
        let defaultVolume = eligibleDefault ? systemVolume(id, uid: uid as String) : nil
        let defaultMute = eligibleDefault ? systemMute(id, uid: uid as String) : nil
        if systemOnly {
            // Bluetooth HAL gain is the primary readback; Standard Additions can
            // report a detached software volume when the route predates app launch.
            let actualVolume = bluetooth ? (readVolume(id) ?? defaultVolume) : defaultVolume
            return OutputSnapshot(id: id, name: name as String, uid: uid as String, bluetooth: bluetooth, builtIn: builtIn, volume: actualVolume, volumeWritable: defaultVolume != nil || (bluetooth && !routes.isEmpty), mute: defaultMute ?? muteValue(id), muteWritable: defaultMute != nil || writable(id, kAudioDevicePropertyMute))
        }
        let value = defaultVolume ?? readVolume(id)
        let mute = defaultMute ?? muteValue(id)
        return OutputSnapshot(id: id, name: name as String, uid: uid as String, bluetooth: bluetooth, builtIn: builtIn, volume: value, volumeWritable: defaultVolume != nil || !routes.isEmpty, mute: mute, muteWritable: defaultMute != nil || (mute != nil && writable(id, kAudioDevicePropertyMute)))
    }
    static func allOutputs() -> [OutputSnapshot] {
        var a = address(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
        let system = AudioObjectID(kAudioObjectSystemObject); var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == 0, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        let result = ids.withUnsafeMutableBytes { buf -> OSStatus in
            guard let ptr = buf.baseAddress else { return -1 }
            return AudioObjectGetPropertyData(system, &a, 0, nil, &size, ptr)
        }
        guard result == 0 else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size).compactMap { snapshot(id: $0) }
    }
    static func isSameEndpoint(_ target: AudioDeviceID, uid: String?) -> Bool {
        if let uid = uid {
            var a = address(kAudioDevicePropertyDeviceUID, scope: kAudioObjectPropertyScopeGlobal)
            var actual = "" as CFString; var size = UInt32(MemoryLayout<CFString>.size)
            return !uid.isEmpty && AudioObjectGetPropertyData(target, &a, 0, nil, &size, &actual) == 0 && (actual as String) == uid
        }
        return currentID() == target
    }
    // Execute only on the captured UID, confirm actual HAL readback and log OSStatus.
    // Quantized Bluetooth volume can round to a nearby step, so tolerate 4 points.
    static func writeVolume(_ value: Double, target: AudioDeviceID, uid: String? = nil, preferHAL: Bool = false) -> (Bool, String) {
        guard value.isFinite, isSameEndpoint(target, uid: uid) else { return (false, L("Đầu ra đã đổi hoặc UID không hợp lệ.", "Output changed or invalid UID.")) }
        let desired = min(1, max(0, value)); var details: [String] = []
        if !preferHAL, isDefaultEndpoint(target, uid: uid) {
            let result = writeSystemVolume(desired, target: target, uid: uid)
            if result.0 { return result }
            details.append(result.1)
            // Never fall through after a route change during a system-volume operation.
            guard isDefaultEndpoint(target, uid: uid) else { return (false, L("Đầu ra mặc định đã đổi.", "Default output changed.")) }
        }
        for (selector, elements) in volumeRoutes(target) {
            guard isSameEndpoint(target, uid: uid), !preferHAL || isDefaultEndpoint(target, uid: uid) else { return (false, L("Đầu ra đã đổi.", "Output changed.")) }
            let previous = routeValue(target, selector, elements)
            let codes = elements.map { element -> OSStatus in
                guard isSameEndpoint(target, uid: uid), !preferHAL || isDefaultEndpoint(target, uid: uid) else { return -1 }
                var a = address(selector, element: element); var v = Float32(desired)
                return AudioObjectSetPropertyData(target, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
            }
            let label = "\(String(format: "%08X", selector))/\(elements): \(codes)"
            details.append(label)
            // Apple HAL may apply property changes asynchronously. Check off the UI thread.
            for delay in [0.06, 0.12, 0.24, 0.40] {
                guard isSameEndpoint(target, uid: uid), !preferHAL || isDefaultEndpoint(target, uid: uid) else { return (false, L("Đầu ra đã đổi.", "Output changed.")) }
                if codes.contains(where: { $0 != 0 }) { break }
                Thread.sleep(forTimeInterval: delay)
                if let actual = routeValue(target, selector, elements), VolumeReadbackPolicy.confirmed(before: previous, actual: actual, desired: desired) {
                    return (true, L("Đã đọc lại \(Int((actual * 100).rounded()))% · \(label)", "Read back \(Int((actual * 100).rounded()))% · \(label)"))
                }
            }
        }
        if preferHAL, isDefaultEndpoint(target, uid: uid) {
            let fallback = writeSystemVolume(desired, target: target, uid: uid)
            if fallback.0 { return fallback }
            details.append(fallback.1)
        }
        return (false, L("Chưa xác nhận âm lượng \(Int((desired * 100).rounded()))% · ", "Volume \(Int((desired * 100).rounded()))% not confirmed · ") + (details.isEmpty ? L("không có thuộc tính ghi", "no writable property") : details.joined(separator: " | ")))
    }
    static func setVolume(_ value: Double, target: AudioDeviceID, uid: String? = nil) -> Bool {
        writeVolume(value, target: target, uid: uid).0
    }
    static func setMute(_ value: Bool, target: AudioDeviceID, uid: String? = nil) -> Bool {
        guard isSameEndpoint(target, uid: uid) else { return false }
        if isDefaultEndpoint(target, uid: uid), systemMute(target, uid: uid) != nil {
            let script = value ? "set volume with output muted" : "set volume without output muted"
            if systemScript(script, target: target, uid: uid) != nil {
                Thread.sleep(forTimeInterval: 0.12)
                if systemMute(target, uid: uid) == value { return true }
            }
            guard isDefaultEndpoint(target, uid: uid) else { return false }
        }
        guard writable(target, kAudioDevicePropertyMute) else { return false }
        var a = address(kAudioDevicePropertyMute); var v: UInt32 = value ? 1 : 0
        return AudioObjectSetPropertyData(target, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == 0
    }
}
// System volume follows the default output, including Bluetooth.
// This is not a readback of proprietary firmware volume.
private enum EndpointSelection {
    static func choose(mac: Bool, speaker: ClassicSpeaker?, paired: [ClassicSpeaker], outputs: [OutputSnapshot], defaultID: AudioDeviceID?) -> OutputSnapshot? {
        if mac {
            guard let id = defaultID else { return nil }
            return outputs.first { $0.id == id && !$0.uid.isEmpty }
        }
        guard let speaker = speaker else { return nil }
        let eligible = outputs.filter { $0.bluetooth && !$0.uid.isEmpty }
        let exact = eligible.filter { AudioMatchPolicy.uidMatches($0.uid, mac: speaker.id) }
        if !exact.isEmpty { return exact.first { $0.id == defaultID } ?? (exact.count == 1 ? exact.first : nil) }
        let named = eligible.filter { AudioMatchPolicy.key($0.name) == AudioMatchPolicy.key(speaker.name) }
        guard named.count == 1, let candidate = named.first,
              AudioMatchPolicy.matches(speaker, outputs: eligible.map { BluetoothAudioOutput(name: $0.name, uid: $0.uid) }, paired: paired) else { return nil }
        return candidate
    }
}
// Uses the existing verified HAL path only for the selected speaker when it
// is the current Bluetooth audio endpoint. Nil means no command was sent.
private enum SpeakerAudioVolume {
    struct Result {
        let ok: Bool
        let message: String
        let level: UInt8?
        let initial: UInt8?
    }
    static func perform(_ request: DirectVolumeRequest, speaker: ClassicSpeaker, paired: [ClassicSpeaker]) -> Result? {
        guard let output = EndpointSelection.choose(mac: false, speaker: speaker, paired: paired,
              outputs: OutputControl.allOutputs(), defaultID: OutputControl.currentID()),
              output.bluetooth, !output.uid.isEmpty, let current = output.volume, current.isFinite,
              OutputControl.isSameEndpoint(output.id, uid: output.uid) else { return nil }
        let initial = DirectVolumeRequest.level(Int((min(1, max(0, current)) * 100).rounded()))
        let label = L("Đầu ra Bluetooth của loa qua macOS (không phải xác nhận RFCOMM).", "Speaker Bluetooth output via macOS (not RFCOMM confirmation).")
        if case .read = request { return Result(ok: true, message: label, level: initial, initial: initial) }
        guard output.volumeWritable else { return nil }
        guard let desired = request.desired(from: initial) else {
            return Result(ok: false, message: L("Chưa có mức trước khi tắt tiếng.", "No saved pre-mute level.") + " " + label, level: initial, initial: initial)
        }
        if desired == initial { return Result(ok: true, message: label, level: initial, initial: initial) }
        let write = OutputControl.writeVolume(Double(desired) / 31, target: output.id, uid: output.uid)
        guard let updated = OutputControl.snapshot(id: output.id), updated.id == output.id, updated.uid == output.uid,
              let actual = updated.volume, actual.isFinite else {
            return Result(ok: false, message: L("Đầu ra đã đổi hoặc mất phản hồi; chưa xác nhận.", "Output changed or readback unavailable; unconfirmed."), level: nil, initial: initial)
        }
        let level = DirectVolumeRequest.level(Int((min(1, max(0, actual)) * 100).rounded()))
        let matched = write.0 && level == desired
        return Result(ok: matched, message: (matched ? L("Đã đọc lại mức âm lượng đầu ra Bluetooth.", "Bluetooth output volume read back.") : L("Mức âm lượng chưa khớp.", "Volume target not confirmed.")) + " " + write.1 + " " + label, level: level, initial: initial)
    }
}
protocol VolumeBarControl: AnyObject {
    var volume: Double { get }
    var busy: Bool { get }
    var canVolume: Bool { get }
    var canMute: Bool { get }
    var muted: Bool { get }
    var percent: String { get }
    var endpointName: String { get }
    var message: String { get }
    func toggleMute()
    func changeVolume(_ value: Double)
    func editing(_ value: Bool)
}
final class EndpointVolumeController: ObservableObject, VolumeBarControl {
    private let mac: Bool
    private let queue = DispatchQueue(label: "local.ueboom.endpoint.volume", qos: .userInitiated)
    private var target: ClassicSpeaker?
    private var paired: [ClassicSpeaker] = []
    private var generation = UUID()
    private var refreshInProgress = false
    private var volumeRevision = UUID()
    private var dragging = false
    private var draftDeadline = Date.distantPast
    private var pending: DispatchWorkItem?
    private var feedback: DispatchWorkItem?
    private var restored: [String: Double] = [:]
    @Published private var output: OutputSnapshot?
    @Published private(set) var busy = false
    @Published private(set) var volume: Double = 0
    @Published private(set) var boundary: String?
    @Published private(set) var message = L("Chưa có dữ liệu âm lượng.", "No volume data yet.")
    var report: ((String) -> Void)?
    var onBluetoothVolumeWrite: ((AudioDeviceID, String, String, Double) -> Void)?
    private var logPrefix: String { mac ? L("Âm lượng Mac", "Mac volume") : L("Âm lượng loa", "Speaker volume") }
    init(mac: Bool) {
        self.mac = mac
        if captureMode {
            output = OutputSnapshot(id: 0, name: "Sample output", uid: "sample", bluetooth: true, builtIn: false, volume: 0.52, volumeWritable: true, mute: false, muteWritable: true)
            volume = 0.52
        }
    }
    var available: Bool { !busy && !dragging && pending == nil }
    var hasOutput: Bool { output != nil }
    var canVolume: Bool { output?.volumeWritable == true && output?.volume != nil }
    var canMute: Bool { output?.muteWritable == true || canVolume }
    var muted: Bool { output?.mute == true || output?.volume == 0 }
    var percent: String { output?.volume == nil ? "—" : "\(Int((volume * 100).rounded()))%" }
    var endpointName: String { output?.name ?? (mac ? L("Đầu ra hiện tại của Mac", "Current Mac output") : L("Chưa kết nối loa", "Speaker not connected")) }
    private static func selectedOutput(mac: Bool, speaker: ClassicSpeaker?, paired: [ClassicSpeaker]) -> OutputSnapshot? {
        if mac { return OutputControl.systemSnapshot() }
        return EndpointSelection.choose(mac: false, speaker: speaker, paired: paired, outputs: OutputControl.allOutputs(), defaultID: OutputControl.currentID())
    }
    func configure(_ speaker: ClassicSpeaker?, paired: [ClassicSpeaker]) {
        guard !mac else { return }
        if target?.id != speaker?.id {
            generation = UUID(); pending?.cancel(); pending = nil; feedback?.cancel(); boundary = nil; dragging = false; output = nil; volume = 0; busy = false; refreshInProgress = false
        }
        target = speaker; self.paired = paired
    }
    private func apply(_ snap: OutputSnapshot?) {
        if let old = output, let snap = snap, old.id == snap.id, old.uid == snap.uid, snap.volume == nil, old.volume != nil {
            // A transient system read failure is not a zero-volume report.
            return
        }
        if output?.id != snap?.id || output?.uid != snap?.uid {
            pending?.cancel(); pending = nil; dragging = false; volumeRevision = UUID()
        }
        if output != snap { output = snap }
        if !dragging && pending == nil { let value = snap?.volume ?? 0; if volume != value { volume = value } }
    }
    func refresh() {
        guard !refreshInProgress, available else { return }
        refreshInProgress = true
        let token = generation, revision = volumeRevision, isMac = mac, speaker = target, list = paired
        queue.async { [weak self] in
            let snap = Self.selectedOutput(mac: isMac, speaker: speaker, paired: list)
            DispatchQueue.main.async {
                guard let self = self, self.generation == token else { return }
                self.refreshInProgress = false
                if self.available && self.volumeRevision == revision { self.apply(snap) }
            }
        }
    }
    func editing(_ value: Bool) {
        if value { report?(L("\(logPrefix): nhận kéo thanh trượt", "\(logPrefix): slider drag received")) }
        dragging = value
        if !value, pending != nil { commitDraft() }
    }
    func changeVolume(_ value: Double) {
        guard canVolume, value.isFinite else { return }
        volumeRevision = UUID()
        volume = min(1, max(0, value)); pending?.cancel(); draftDeadline = Date().addingTimeInterval(8)
        let revision = volumeRevision
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.volumeRevision == revision else { return }
            self.commitDraft()
        }; pending = work
        if !dragging { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work) }
    }
    private func commitDraft() {
        guard !dragging, pending != nil else { return }
        pending?.cancel()
        if busy {
            if Date() < draftDeadline {
                let retry = DispatchWorkItem { [weak self] in self?.commitDraft() }
                pending = retry
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: retry)
                return
            }
            pending = nil; volume = output?.volume ?? 0; return
        }
        pending = nil
        _ = execute(mac ? .macSet : .volumeSet, amount: Int((volume * 100).rounded()), completion: { _ in })
    }
    func step(_ up: Bool) {
        _ = execute(mac ? (up ? .macUp : .macDown) : (up ? .volumeUp : .volumeDown), amount: 5, completion: { _ in })
    }
    func toggleMute() {
        guard canMute, available else { return }
        _ = execute(mac ? (muted ? .macUnmute : .macMute) : (muted ? .unmute : .mute), amount: 0, completion: { _ in })
    }
    private func flash(_ text: String) {
        feedback?.cancel(); boundary = text
        let work = DispatchWorkItem { [weak self] in self?.boundary = nil }; feedback = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }
    @discardableResult
    func execute(_ action: TimerAction, amount: Int, completion: @escaping (String) -> Void) -> Bool {
        guard available, action.isVolume, action.isMacVolume == mac else { report?(L("\(logPrefix): bỏ qua vì đang xử lý hoặc sai đích", "\(logPrefix): busy or wrong target; skipped")); return false }
        report?(L("\(logPrefix): nhận \(action.rawValue) · \(amount)%", "\(logPrefix): received \(action.displayName) · \(amount)%"))
        busy = true; volumeRevision = UUID()
        let token = generation, revision = volumeRevision, isMac = mac, speaker = target, list = paired, restore = restored
        queue.async { [weak self] in
            let snap = Self.selectedOutput(mac: isMac, speaker: speaker, paired: list)
            var result = L("Không tìm thấy đầu ra phù hợp hoặc chưa hỗ trợ âm lượng.", "No suitable output or volume control unavailable."); var limit: String?; var save: Double?; var bluetoothIntent: Double?
            if let actual = snap {
                var ok = false
                if let value = actual.volume, let desired = SchedulePolicy.desiredVolume(action, current: value, amount: amount) {
                    if [.volumeUp, .macUp].contains(action), value >= 0.999 { limit = L("Đã tối đa", "Maximum"); result = L("Đã đạt âm lượng tối đa.", "Maximum volume reached.") }
                    else if [.volumeDown, .macDown].contains(action), value <= 0.001 { limit = L("Đã tối thiểu", "Minimum"); result = L("Đã đạt âm lượng tối thiểu.", "Minimum volume reached.") }
                    else {
                        let write = isMac && !actual.bluetooth ? OutputControl.writeSystemVolume(desired, target: actual.id, uid: actual.uid) : OutputControl.writeVolume(desired, target: actual.id, uid: actual.uid, preferHAL: isMac && actual.bluetooth)
                        ok = write.0; result = write.1
                        if isMac && actual.bluetooth && OutputControl.isDefaultEndpoint(actual.id, uid: actual.uid) { bluetoothIntent = desired }
                    }
                } else if action.isMute || action.isUnmute {
                    if action.isMute, let v = actual.volume, v > 0 { save = v }
                    if isMac {
                        let script = action.isMute ? "set volume with output muted" : "set volume without output muted"
                        if actual.muteWritable, OutputControl.systemScript(script, target: actual.id, uid: actual.uid) != nil {
                            Thread.sleep(forTimeInterval: 0.12)
                            ok = OutputControl.systemMute(actual.id, uid: actual.uid) == action.isMute
                        }
                    } else if actual.muteWritable { ok = OutputControl.setMute(action.isMute, target: actual.id, uid: actual.uid) }
                    if (!ok || (action.isUnmute && actual.volume == 0)), actual.volumeWritable, let v = actual.volume {
                        func writeLevel(_ desired: Double) -> Bool {
                            isMac ? OutputControl.writeSystemVolume(desired, target: actual.id, uid: actual.uid).0 : OutputControl.setVolume(desired, target: actual.id, uid: actual.uid)
                        }
                        if action.isMute { ok = writeLevel(0) }
                        else if v > 0 { ok = isMac ? OutputControl.systemMute(actual.id, uid: actual.uid) == false : true }
                        else if let old = restore[actual.uid] { ok = writeLevel(old) }
                        else { result = L("Chưa có mức âm lượng trước khi tắt tiếng; chỉnh thanh âm lượng để bật lại.", "No saved pre-mute volume; move the slider to unmute.") }
                    }
                }
                if ok { result = L("Đã xử lý âm lượng macOS · \(actual.name). ", "Adjusted macOS volume · \(actual.name). ") + ((result.hasPrefix("Đã đọc lại") || result.hasPrefix("Read back")) ? result : "") }
            }
            let updated = Self.selectedOutput(mac: isMac, speaker: speaker, paired: list)
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard self.generation == token else { completion(L("Đã đổi loa trong khi xử lý; không cập nhật giao diện loa mới.", "Speaker changed during operation; not updating the new speaker UI.")); return }
                let latest = self.volumeRevision == revision
                self.busy = false; self.apply(updated); self.message = result
                self.report?("\(self.logPrefix): \(result)")
                if latest, let desired = bluetoothIntent, let original = snap,
                   updated?.id == original.id, updated?.uid == original.uid,
                   OutputControl.isDefaultEndpoint(original.id, uid: original.uid) {
                    self.onBluetoothVolumeWrite?(original.id, original.uid, original.name, desired)
                }
                if let save = save, let uid = snap?.uid, (result.hasPrefix("Đã xử lý") || result.hasPrefix("Adjusted macOS volume")) { self.restored[uid] = save }
                if let limit = limit { self.flash(limit) }
                completion(result)
            }
        }
        return true
    }
}

final class DirectSpeakerVolumeController: ObservableObject, VolumeBarControl {
    private weak var model: Controller?
    private var target = ""
    private var generation = UUID()
    private var nextPoll = Date.distantPast
    private var dragging = false
    private var draftDeadline = Date.distantPast
    private var draftDue = Date.distantPast
    private var draft: UInt8?
    private var draftRouteGuard: (() -> Bool)?
    private var draftRevision = UUID()
    private var lastInput = Date.distantPast
    private var disconnectedSince: Date?
    private var pending: DispatchWorkItem?
    private var feedback: DispatchWorkItem?
    private var saved: [String: UInt8] = [:]
    @Published private var level: UInt8?
    @Published private(set) var busy = false
    @Published private(set) var volume: Double = 0
    @Published private(set) var boundary: String?
    @Published private(set) var message = L("Chờ kết nối loa để đọc âm lượng.", "Connect the speaker to read volume.")
    var report: ((String) -> Void)?
    init() { if captureMode { level = 16; volume = 16.0 / 31.0 } }
    var available: Bool { !busy && !dragging && draft == nil && model?.directVolumeReady == true }
    var hasOutput: Bool { model?.directVolumeReady == true }
    var canVolume: Bool { level != nil && (captureMode || (model?.ready == true && (model?.confirmedConnected == true || (disconnectedSince.map { Date().timeIntervalSince($0) < 5 } ?? false)))) }
    var canMute: Bool { canVolume }
    var muted: Bool { level != nil && volume == 0 }
    var percent: String { level == nil ? "—" : "\(Int((volume * 100).rounded()))%" }
    var endpointName: String { model?.activeClassic?.name ?? "BOOM Bluetooth" }
    func configure(_ model: Controller) {
        self.model = model
        if target != model.classicSelected {
            target = model.classicSelected; generation = UUID(); clearDraft(); disconnectedSince = nil
            feedback?.cancel(); boundary = nil; level = nil; volume = 0; busy = false; dragging = false
            nextPoll = .distantPast
        }
        if model.confirmedConnected {
            disconnectedSince = nil
        } else {
            if disconnectedSince == nil { disconnectedSince = Date() }
            // A transient Classic/HAL snapshot must not discard an active user gesture.
            if !model.ready || (!busy && draft == nil && (disconnectedSince.map { Date().timeIntervalSince($0) >= 5 } ?? false)) {
                if draft != nil { clearDraft() }
                dragging = false
                if level != nil { level = nil }
                if volume != 0 { volume = 0 }
                nextPoll = .distantPast
            }
        }
    }
    func refresh(allowPassiveRead: Bool = true) {
        // A slider can lose its end-edit callback when SwiftUI refreshes the view.
        // The latest explicit intent is independent of that callback and of polling.
        if dragging && Date().timeIntervalSince(lastInput) >= 1 { dragging = false }
        if draft != nil { commitDraft(); return }
        guard allowPassiveRead, available, Date() >= nextPoll, model?.powerTransition == nil else { return }
        _ = submit(.read, completion: { _ in })
    }
    func editing(_ value: Bool) {
        dragging = value
        lastInput = Date()
        if value {
            report?(L("Âm lượng loa: bắt đầu kéo thanh trượt.", "Speaker volume: slider drag started."))
        } else if draft != nil {
            draftDue = Date()
            commitDraft()
        }
    }
    private func clearDraft() {
        pending?.cancel(); pending = nil; draft = nil; draftRouteGuard = nil; draftRevision = UUID()
    }
    private func scheduleDraft(after delay: Double) {
        pending?.cancel()
        let revision = draftRevision
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.draftRevision == revision else { return }
            self.commitDraft()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    private func queueLevel(_ value: UInt8, routeGuard: (() -> Bool)? = nil) {
        draftRevision = UUID()
        draftRouteGuard = routeGuard
        draft = value
        volume = Double(value) / 31
        lastInput = Date()
        draftDue = lastInput.addingTimeInterval(0.045)
        draftDeadline = lastInput.addingTimeInterval(12)
        report?(L("Âm lượng loa: đã nhận yêu cầu \(value)/31.", "Speaker volume: queued target \(value)/31."))
        scheduleDraft(after: 0.045)
    }
    func changeVolume(_ value: Double) {
        guard canVolume, value.isFinite else { return }
        let targetLevel = UInt8((min(1, max(0, value)) * 31).rounded())
        if draft == targetLevel { return }
        queueLevel(targetLevel)
    }
    // A Mac volume adjustment may require a direct firmware write if Bluetooth
    // absolute-volume forwarding is stale. Only the selected, matching default
    // BOOM can receive this intent; never change a different speaker.
    func syncFromMac(_ value: Double, routeGuard: @escaping () -> Bool) {
        guard value.isFinite, model?.ready == true, routeGuard(), !dragging else { return }
        let requested = UInt8((min(1, max(0, value)) * 31).rounded())
        // Existing direct writes read hardware first and no-op at the target.
        queueLevel(requested, routeGuard: routeGuard)
    }
    private func commitDraft() {
        guard let requested = draft else { return }
        if let check = draftRouteGuard, !check() {
            clearDraft(); volume = Double(level ?? 0) / 31
            return
        }
        guard Date() >= draftDue else { return }
        if Date() >= draftDeadline {
            clearDraft(); dragging = false
            volume = Double(level ?? 0) / 31
            message = L("Hết thời gian chờ gửi âm lượng; chưa xác nhận.", "Volume request expired before sending; unconfirmed.")
            report?(message); nextPoll = .distantPast
            return
        }
        if busy, model?.retargetDirectVolume(requested) == true {
            clearDraft()
            return
        }
        guard !busy, model?.directVolumeReady == true else {
            scheduleDraft(after: 0.045)
            return
        }
        let routeCheck = draftRouteGuard
        clearDraft()
        // A real user write must not be rejected by the idle/dragging poll gate.
        let accepted = submit(.set(DirectVolumeRequest.percent(requested)), userIntent: true, completion: { _ in })
        if !accepted {
            draft = requested; draftRouteGuard = routeCheck; draftDue = Date()
            scheduleDraft(after: 0.25)
        }
    }
    func step(_ up: Bool) {
        guard canVolume else { return }
        let base = Int((volume * 31).rounded())
        let wanted = min(31, max(0, base + (up ? 1 : -1)))
        if base == wanted { flash(up ? L("Đã tối đa", "Maximum") : L("Đã tối thiểu", "Minimum")); return }
        queueLevel(UInt8(wanted))
    }
    func toggleMute() {
        guard canMute else { return }
        let current = UInt8((volume * 31).rounded())
        if current > 0 {
            saved[target] = current
            queueLevel(0)
        } else if let previous = saved[target] {
            queueLevel(previous)
        } else {
            message = L("Chưa có mức trước khi tắt tiếng; chỉnh thanh âm lượng để bật lại.", "No saved level; move the slider to unmute.")
            report?(message)
        }
    }
    private func flash(_ text: String) {
        feedback?.cancel(); boundary = text
        let work = DispatchWorkItem { [weak self] in self?.boundary = nil }; feedback = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }
    @discardableResult
    func execute(_ action: TimerAction, amount: Int, completion: @escaping (String) -> Void) -> Bool {
        switch action {
        case .volumeUp: return submit(.step(DirectVolumeRequest.delta(amount)), completion: completion)
        case .volumeDown: return submit(.step(-DirectVolumeRequest.delta(amount)), completion: completion)
        case .volumeSet: return submit(.set(amount), completion: completion)
        case .mute: return submit(.mute, completion: completion)
        case .unmute: return submit(.unmute(saved[target]), completion: completion)
        default: return false
        }
    }
    @discardableResult
    private func submit(_ request: DirectVolumeRequest, userIntent: Bool = false, completion: @escaping (String) -> Void) -> Bool {
        guard let model = model, !busy, model.directVolumeReady,
              userIntent || available else { return false }
        let token = generation, id = target
        busy = true
        let accepted = model.runDirectVolume(request) { [weak self] ok, result, value, initial in
            guard let self = self else { return }
            guard self.generation == token, self.target == id else { completion(L("Đã đổi loa.", "Speaker changed.")); return }
            self.busy = false
            if let value = value, self.level != value { self.level = value }
            if self.draft == nil, let last = self.level {
                let actual = Double(last) / 31; if self.volume != actual { self.volume = actual }
            }
            self.nextPoll = Date().addingTimeInterval(ok ? 5 : 8)
            if ok, case .mute = request, let initial = initial, initial > 0 { self.saved[id] = initial }
            if ok, case .step(let n) = request, let initial = initial {
                if n > 0 && initial == 31 { self.flash(L("Đã tối đa", "Maximum")) }
                if n < 0 && initial == 0 { self.flash(L("Đã tối thiểu", "Minimum")) }
            }
            let detail = value.map { " · \($0)/31 (\(DirectVolumeRequest.percent($0))%)" } ?? (self.level == nil ? L(" · chưa có mức xác nhận", " · no confirmed level") : L(" · giữ mức xác nhận gần nhất, chưa cập nhật được", " · retaining last confirmed level; refresh failed"))
            let updatedMessage = result + detail
            if self.message != updatedMessage { self.message = updatedMessage }
            self.report?(L("Âm lượng loa: ", "Speaker volume: ") + self.message)
            completion(self.message)
            if self.draft != nil { self.scheduleDraft(after: 0.08) }
        }
        if !accepted { busy = false; return false }
        return true
    }
}

private enum MediaCommandPolicy {
    static func command(_ code: Int) -> String? {
        switch code {
        case 16: return "toggle-play-pause"
        case 17: return "next-track"
        case 18: return "previous-track"
        case 19: return "pause"
        case 20: return "play"
        default: return nil
        }
    }
}
struct NowPlayingSnapshot: Equatable {
    let title: String, artist: String, bundle: String, identity: String
    let duration: Double?, elapsed: Double?, playing: Bool?, rate: Double
    let received: Double
    static func decode(_ data: Data, wall: Double = Date().timeIntervalSince1970, uptime: Double = ProcessInfo.processInfo.systemUptime) throws -> Self? {
        let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if obj is NSNull { return nil }
        guard let d = obj as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        func text(_ key: String) -> String { (d[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func num(_ key: String) -> Double? { guard let n = d[key] as? NSNumber, n.doubleValue.isFinite else { return nil }; return n.doubleValue }
        let title = text("title"), artist = text("artist"), bundle = text("bundleIdentifier")
        guard !title.isEmpty else { return nil }
        let playing = d["playing"] as? Bool
        let rate = playing == true ? max(0, min(16, num("playbackRate") ?? 1)) : 0
        let duration = (num("durationMicros").map { $0 / 1_000_000 } ?? num("duration")).flatMap { $0 > 0 && $0 < 31_536_000 ? $0 : nil }
        var elapsed = num("elapsedTimeNowMicros").map { $0 / 1_000_000 } ?? num("elapsedTimeNow")
        if elapsed == nil {
            elapsed = num("elapsedTimeMicros").map { $0 / 1_000_000 } ?? num("elapsedTime")
            if let t = num("timestampEpochMicros"), let e = elapsed, rate > 0 { elapsed = e + max(0, wall - t / 1_000_000) * rate }
        }
        if let e = elapsed { elapsed = max(0, min(duration ?? 31_536_000, e)) }
        let identity = [bundle, text("uniqueIdentifier"), text("contentItemIdentifier"), title, artist, text("album")].joined(separator: "\u{1F}")
        return Self(title: title, artist: artist, bundle: bundle, identity: identity, duration: duration, elapsed: elapsed, playing: playing, rate: rate, received: uptime)
    }
    func position(at uptime: Double = ProcessInfo.processInfo.systemUptime) -> Double? {
        guard let elapsed = elapsed else { return nil }
        return max(0, min(duration ?? 31_536_000, elapsed + max(0, uptime - received) * rate))
    }
    static func clock(_ seconds: Double?) -> String {
        guard let s = seconds, s.isFinite, s >= 0, s <= 31_536_000 else { return "--:--" }
        let n = Int(s)
        return n >= 3600 ? String(format: "%d:%02d:%02d", n/3600, n/60%60, n%60) : String(format: "%d:%02d", n/60, n%60)
    }
}
final class SystemMediaController: ObservableObject {
    @Published private(set) var nowPlaying: NowPlayingSnapshot?
    @Published private(set) var nowPlayingStatus = L("Chưa có nội dung đang phát", "Nothing playing")
    @Published private(set) var seekDraft: Double?
    init() {
        if captureMode {
            nowPlaying = NowPlayingSnapshot(title: "Sample Track", artist: "Demo Artist", bundle: "example.demo", identity: "sample", duration: 240, elapsed: 83, playing: true, rate: 0, received: ProcessInfo.processInfo.systemUptime)
            helperStatus = L("Media: dữ liệu minh họa", "Media: sample data")
        }
    }
    private var seekIdentity: String?
    private var seekDragging = false
    private var seekWork: DispatchWorkItem?
    private var seekRevision = UUID()
    private var seekInFlight = false
    private var seekNeedsCommit = false
    private var metadataPending = false
    private var metadataEpoch = 0
    private var metadataFailures = 0
    var canSeek: Bool { nowPlaying?.duration != nil && nowPlaying?.elapsed != nil && !(nowPlaying?.bundle.isEmpty ?? true) && (mediaPending == 0 || seekInFlight) }

    @Published private(set) var helperStatus = L("Media: đang kiểm tra bộ điều khiển", "Media: checking controller")
    var report: ((String) -> Void)?
    private let mediaQueue = DispatchQueue(label: "local.ueboom.control.media-command", qos: .userInitiated)
    private var mediaPending = 0
    private var helperURL: URL? {
        guard let root = Bundle.main.resourceURL else { return nil }
        #if arch(arm64)
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        guard major >= 15 else { return nil }
        let folder = major >= 26 ? "MediaControl26" : "MediaControl"
        let preferred = root.appendingPathComponent(folder + "/bin/media-control")
        let binary = FileManager.default.isExecutableFile(atPath: preferred.path) ? preferred : root.appendingPathComponent("MediaControl/bin/media-control")
        #else
        let binary = root.appendingPathComponent("MediaControl/bin/media-control")
        #endif
        return FileManager.default.isExecutableFile(atPath: binary.path) ? binary : nil
    }
    func checkHelper() {
        let status = helperURL != nil ? L("Media: media-control 0.9.1 · không cần Trợ năng", "Media: media-control 0.9.1 · no Accessibility permission needed") : L("Media: chưa có bộ điều khiển tương thích (Apple Silicon macOS 15+).", "Media: compatible helper unavailable (Apple Silicon, macOS 15+).")
        if helperStatus != status { helperStatus = status }
    }
    private static func queryNowPlaying(_ binary: URL) throws -> NowPlayingSnapshot? {
        let process = Process(); process.executableURL = binary
        process.arguments = ["get", "--micros", "--no-artwork"]
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("ue-now-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: path.path, contents: nil), let handle = try? FileHandle(forWritingTo: path) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? handle.close(); try? FileManager.default.removeItem(at: path) }
        process.standardOutput = handle; process.standardError = FileHandle.nullDevice
        try process.run()
        guard done.wait(timeout: .now() + 5) == .success else { if process.isRunning { process.terminate() }; throw CocoaError(.fileReadUnknown) }
        guard process.terminationStatus == 0 else { throw NSError(domain: "MediaControl", code: Int(process.terminationStatus)) }
        let data = try Data(contentsOf: path)
        return try NowPlayingSnapshot.decode(data)
    }
    func refreshNowPlaying() {
        guard !metadataPending, mediaPending == 0 else { return }
        guard let binary = helperURL else { nowPlaying = nil; nowPlayingStatus = L("Chưa có bộ điều khiển media", "Media helper unavailable"); return }
        metadataPending = true
        let epoch = metadataEpoch
        mediaQueue.async { [weak self] in
            let result = Result { try Self.queryNowPlaying(binary) }
            DispatchQueue.main.async {
                guard let self = self else { return }; self.metadataPending = false
                guard self.metadataEpoch == epoch else { self.refreshNowPlaying(); return }
                switch result {
                case .success(let snapshot):
                    self.metadataFailures = 0
                    if snapshot?.identity != self.nowPlaying?.identity { self.cancelSeek() }
                    self.nowPlaying = snapshot
                    self.nowPlayingStatus = snapshot == nil ? L("Chưa có nội dung đang phát", "Nothing playing") : ""
                case .failure(let error):
                    self.metadataFailures += 1
                    if self.metadataFailures == 1 { self.report?("Now Playing: \(error.localizedDescription)") }
                    if self.metadataFailures >= 2 { self.cancelSeek(); self.nowPlaying = nil; self.nowPlayingStatus = L("Không đọc được thông tin trình phát", "Unable to read playback information") }
                }
            }
        }
    }
    private func cancelSeek() {
        seekWork?.cancel(); seekWork = nil; seekDraft = nil; seekIdentity = nil
        seekDragging = false; seekNeedsCommit = false; seekRevision = UUID()
    }
    func editSeek(_ editing: Bool) {
        seekDragging = editing
        if editing { seekWork?.cancel() }
        else if seekNeedsCommit { commitSeek() }
    }
    func changeSeek(_ value: Double) {
        guard canSeek, value.isFinite, let track = nowPlaying, let duration = track.duration else { return }
        seekIdentity = track.identity
        seekDraft = min(duration, max(0, value))
        seekRevision = UUID(); seekNeedsCommit = true; seekWork?.cancel()
        let revision = seekRevision
        // Debounce even if the platform loses the end-edit event.
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.seekRevision == revision else { return }
            self.commitSeek()
        }
        seekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (seekDragging ? 0.65 : 0.12), execute: work)
    }
    func seekBy(_ delta: Double) {
        guard let position = seekDraft ?? nowPlaying?.position() else { return }
        changeSeek(position + delta)
    }
    private func commitSeek() {
        guard seekNeedsCommit, !seekInFlight, canSeek, let binary = helperURL,
              let target = seekDraft, let identity = seekIdentity else { return }
        seekWork?.cancel(); seekWork = nil; seekNeedsCommit = false
        let revision = seekRevision
        seekInFlight = true; metadataEpoch += 1; mediaPending += 1
        mediaQueue.async { [weak self] in
            var result = L("Bỏ qua tua: bài hát hoặc ứng dụng đã thay đổi.", "Seek skipped: track or app changed.")
            var observed: NowPlayingSnapshot?
            if let current = try? Self.queryNowPlaying(binary), current.identity == identity, let duration = current.duration {
                let seconds = min(duration, max(0, target))
                let argument = String(Int(seconds.rounded()))
                result = Self.runMedia(binary, command: "seek", extra: [argument])
                // The media helper reports command delivery, not actual seek completion.
                // Read back the player position, allowing for playback while waiting.
                let sentAt = ProcessInfo.processInfo.systemUptime
                for delay in [0.12, 0.24, 0.45] {
                    Thread.sleep(forTimeInterval: delay)
                    guard let snapshot = try? Self.queryNowPlaying(binary) else { continue }
                    observed = snapshot
                    guard snapshot.identity == identity else { break }
                    if let actual = snapshot.position() {
                        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - sentAt)
                        let expected = min(duration, seconds + elapsed * snapshot.rate)
                        if abs(actual - expected) <= 2.0 || abs(actual - seconds) <= 2.0 {
                            result = L("Đã xác nhận vị trí tua.", "Seek position confirmed.")
                            break
                        }
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.mediaPending -= 1; self.seekInFlight = false
                if let observed = observed {
                    if observed.identity != identity { self.cancelSeek() }
                    self.nowPlaying = observed
                }
                if self.seekRevision == revision && !self.seekNeedsCommit {
                    self.seekDraft = nil; self.seekIdentity = nil
                }
                self.message = result; self.report?(result)
                if self.seekNeedsCommit { self.commitSeek() }
                else { self.refreshNowPlaying() }
            }
        }
    }
    private static func runMedia(_ url: URL, command: String, extra: [String] = []) -> String {
        let process = Process()
        process.executableURL = url
        process.arguments = [command] + extra
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("ue-media-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: logURL.path, contents: nil), let handle = try? FileHandle(forWritingTo: logURL) else { return L("Không tạo được nhật ký media.", "Cannot create media log.") }
        defer { try? handle.close(); try? FileManager.default.removeItem(at: logURL) }
        process.standardOutput = handle
        process.standardError = handle
        do { try process.run() } catch { return L("Không chạy được media-control: \(error.localizedDescription)", "Cannot launch media-control: \(error.localizedDescription)") }
        guard done.wait(timeout: .now() + 8) == .success else {
            if process.isRunning { process.terminate() }
            return L("Media-control quá thời gian; không gửi lại tự động.", "media-control timed out; no automatic retry.")
        }
        let data = (try? Data(contentsOf: logURL, options: .mappedIfSafe)) ?? Data()
        let detail = String(decoding: data.prefix(800), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if process.terminationStatus != 0 { return L("Media-control lỗi \(process.terminationStatus)", "media-control error \(process.terminationStatus)") + (detail.isEmpty ? "" : ": " + detail) }
        return L("Đã gửi \(command) qua media-control; chưa xác nhận trình phát thực thi.", "Sent \(command) via media-control; player execution unconfirmed.")
    }

    @Published private var output: OutputSnapshot?
    @Published private(set) var volume: Double = 0
    @Published private(set) var message = L("Media: điều khiển phiên phát của macOS; âm lượng: đầu ra hiện tại.", "Media: macOS playback session; volume: current output.")
    private let queue = DispatchQueue(label: "local.ueboom.control.audio", qos: .userInitiated)
    private var refreshing = false
    private var dragging = false
    private var writePending = false
    private var mutePending = false
    private var writeToken = UUID()
    private var pendingVolume: DispatchWorkItem?
    private var restoreVolume: [AudioDeviceID: Double] = [:]
    var outputName: String { output.map { L("Âm lượng · ", "Volume · ") + $0.name } ?? L("Âm lượng · chưa có đầu ra", "Volume · no output") }
    var scheduleAvailable: Bool { !writePending && !mutePending && !dragging && !refreshing && mediaPending == 0 && helperURL != nil }
    var canVolume: Bool { !mutePending && output?.volumeWritable == true && output?.volume != nil }
    var muted: Bool { output?.mute == true || output?.volume == 0 }
    var canMute: Bool { !mutePending && !writePending && !dragging && (output?.muteWritable == true || canVolume) }
    private func apply(_ snap: OutputSnapshot?) {
        let changed = output?.id != snap?.id
        if changed { pendingVolume?.cancel(); writeToken = UUID(); writePending = false; mutePending = false; dragging = false }
        if output != snap { output = snap }
        if changed || (!dragging && !writePending) { let v = snap?.volume ?? 0; if volume != v { volume = v } }
    }
    func refresh() {
        guard !refreshing, !writePending else { return }
        refreshing = true
        queue.async { [weak self] in
            let snap = OutputControl.snapshot()
            DispatchQueue.main.async { guard let self = self else { return }; self.refreshing = false; if !self.writePending { self.apply(snap) } }
        }
    }
    func editing(_ editing: Bool) { dragging = editing; if !editing && writePending { enqueueVolume(immediate: true) } }
    func changeVolume(_ value: Double) {
        guard canVolume else { return }
        volume = min(1, max(0, value)); enqueueVolume(immediate: false)
    }
    private func enqueueVolume(immediate: Bool) {
        guard let id = output?.id else { return }
        pendingVolume?.cancel(); let token = UUID(); writeToken = token; writePending = true
        let desired = volume
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.writeToken == token else { return }
            self.queue.async {
                let ok = OutputControl.setVolume(desired, target: id)
                let snap = OutputControl.snapshot()
                DispatchQueue.main.async {
                    guard self.writeToken == token else { return }; self.writePending = false
                    if !ok { self.dragging = false; self.message = L("Không chỉnh được âm lượng: đầu ra đã đổi hoặc không hỗ trợ.", "Cannot adjust volume: output changed or unsupported.") }
                    self.apply(snap)
                }
            }
        }
        pendingVolume = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (immediate ? 0 : 0.10), execute: work)
    }
    func toggleMute() {
        guard let snap = output, canMute, !writePending, !dragging else { return }
        let target = snap.id; let isMuted = muted
        let native = snap.muteWritable && (snap.mute == true || (snap.volume ?? 1) > 0 || !canVolume)
        if !isMuted, let v = snap.volume, v > 0 { restoreVolume[target] = v }
        let restore = restoreVolume[target] ?? 0.25
        let token = UUID(); writeToken = token; writePending = true; mutePending = true
        queue.async { [weak self] in
            let ok = native ? OutputControl.setMute(!isMuted, target: target) : OutputControl.setVolume(isMuted ? restore : 0, target: target)
            let updated = OutputControl.snapshot()
            DispatchQueue.main.async {
                guard let self = self, self.writeToken == token else { return }; self.writePending = false; self.mutePending = false
                if !ok { self.message = L("Đầu ra hiện tại không hỗ trợ thao tác tắt tiếng hoặc đã đổi.", "Current output does not support mute or changed.") }
                self.apply(updated)
            }
        }
    }
    @discardableResult
    func executeScheduled(_ job: ScheduledJob, speaker: ClassicSpeaker, paired: [ClassicSpeaker], completion: @escaping (String) -> Void) -> Bool {
        guard scheduleAvailable else { return false }
        writePending = true; mutePending = true
        let token = UUID(); writeToken = token
        let restored = output.flatMap { restoreVolume[$0.id] } ?? 0.25
        queue.async { [weak self] in
            let snap = OutputControl.snapshot()
            guard let actual = snap, actual.bluetooth,
                  AudioMatchPolicy.matches(speaker, outputs: [BluetoothAudioOutput(name: actual.name, uid: actual.uid)], paired: paired) else {
                DispatchQueue.main.async { guard let self = self, self.writeToken == token else { return }; self.writePending = false; self.mutePending = false; self.apply(snap); completion(L("Bỏ qua: loa đã chọn không phải đầu ra Bluetooth mặc định.", "Skipped: selected speaker is not the default Bluetooth output.")) }
                return
            }
            if let code = job.action.mediaCommandCode {
                DispatchQueue.main.async {
                    guard let self = self, self.writeToken == token else { return }
                    self.writePending = false; self.mutePending = false
                    guard OutputControl.isDefaultEndpoint(actual.id, uid: actual.uid) else { completion(L("Bỏ qua: đầu ra đã đổi.", "Skipped: output changed.")); return }
                    if !self.send(code, completion: completion) { completion(L("Không gửi được lệnh phát nhạc: bộ điều khiển chưa sẵn sàng.", "Cannot send playback command: controller unavailable.")) }
                }
                return
            }
            var ok = false
            if let v = actual.volume, let desired = SchedulePolicy.desiredVolume(job.action, current: v, amount: job.amount) {
                ok = OutputControl.setVolume(desired, target: actual.id)
            } else if job.action == .mute || job.action == .unmute {
                let desired = job.action == .mute
                if actual.muteWritable { ok = OutputControl.setMute(desired, target: actual.id) }
                else if actual.volumeWritable { ok = OutputControl.setVolume(desired ? 0 : ((actual.volume ?? 0) > 0 ? (actual.volume ?? restored) : restored), target: actual.id) }
            }
            let updated = OutputControl.snapshot()
            let success = ok
            DispatchQueue.main.async {
                guard let self = self, self.writeToken == token else { return }
                self.writePending = false; self.mutePending = false
                if job.action == .mute, success, let previous = actual.volume, previous > 0 { self.restoreVolume[actual.id] = previous }
                self.apply(updated)
                completion(success ? L("Đã ghi âm lượng/tắt tiếng qua CoreAudio.", "Volume/mute written via CoreAudio.") : L("Không chỉnh được: đầu ra đã đổi hoặc không hỗ trợ.", "Cannot adjust: output changed or unsupported."))
            }
        }
        return true
    }
    @discardableResult
    func pauseForSpeakerPowerOff(completion: @escaping () -> Void) -> Bool {
        // A dedicated pause (never toggle) is safe even if Now Playing is stale.
        return send(19) { _ in completion() }
    }
    @discardableResult
    func send(_ code: Int, completion: ((String) -> Void)? = nil) -> Bool {
        report?(L("Media: nhận nút \(code)", "Media: button \(code) received"))
        guard let command = MediaCommandPolicy.command(code), let binary = helperURL else {
            checkHelper(); message = L("Không có media-control tương thích hoặc lệnh không hợp lệ.", "No compatible media-control or invalid command."); report?(message); return false
        }
        guard mediaPending < 4 else { message = L("Media đang xử lý; thử lại sau.", "Media is busy; try again."); report?(message); return false }
        cancelSeek(); metadataEpoch += 1; mediaPending += 1
        mediaQueue.async { [weak self] in
            let result = Self.runMedia(binary, command: command)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.mediaPending -= 1
                self.message = result; self.report?(result); completion?(result); self.refreshNowPlaying()
            }
        }
        return true
    }
}

enum TimerAction: String, CaseIterable, Codable, Hashable {
    case on = "Bật loa", off = "Tắt loa", playPause = "Phát / tạm dừng", play = "Phát", pause = "Tạm dừng", volumeUp = "Tăng âm lượng", volumeDown = "Giảm âm lượng", volumeSet = "Đặt âm lượng", mute = "Tắt tiếng", unmute = "Bật tiếng"
    case macUp = "Tăng âm lượng Mac", macDown = "Giảm âm lượng Mac", macSet = "Đặt âm lượng Mac", macMute = "Tắt tiếng Mac", macUnmute = "Bật tiếng Mac"
    var isPower: Bool { self == .on || self == .off }
    var isMacVolume: Bool { [.macUp, .macDown, .macSet, .macMute, .macUnmute].contains(self) }
    var mediaCommandCode: Int? {
        switch self {
        case .playPause: return 16
        case .play: return 20
        case .pause: return 19
        default: return nil
        }
    }
    var isPlayback: Bool { mediaCommandCode != nil }
    var isVolume: Bool { !isPower && !isPlayback }
    var isSetVolume: Bool { self == .volumeSet || self == .macSet }
    var hasAmount: Bool { [.volumeUp, .volumeDown, .volumeSet, .macUp, .macDown, .macSet].contains(self) }
    var isMute: Bool { self == .mute || self == .macMute }
    var isUnmute: Bool { self == .unmute || self == .macUnmute }
    var displayName: String {
        if vietnamese { return isVolume && !isMacVolume ? rawValue + " loa" : rawValue }
        switch self {
        case .on: return "Power on"
        case .off: return "Power off"
        case .playPause: return "Play / pause"
        case .play: return "Play"
        case .pause: return "Pause"
        case .volumeUp: return "Speaker volume up"
        case .volumeDown: return "Speaker volume down"
        case .volumeSet: return "Set speaker volume"
        case .mute: return "Mute speaker"
        case .unmute: return "Unmute speaker"
        case .macUp: return "Mac volume up"
        case .macDown: return "Mac volume down"
        case .macSet: return "Set Mac volume"
        case .macMute: return "Mute Mac"
        case .macUnmute: return "Unmute Mac"
        }
    }

    var icon: String {
        switch self {
        case .on, .off: return "power"
        case .playPause: return "playpause.fill"
        case .play: return "play.fill"
        case .pause: return "pause.fill"
        case .volumeUp, .macUp: return "speaker.wave.3.fill"
        case .volumeDown, .macDown: return "speaker.wave.1.fill"
        case .volumeSet, .macSet: return "speaker.wave.2.fill"
        case .mute, .macMute: return "speaker.slash.fill"
        case .unmute, .macUnmute: return "speaker.wave.2.fill"
        }
    }
}
struct ScheduledJob: Identifiable, Codable, Equatable {
    var id: UUID
    var action: TimerAction
    var due: Date
    var target: String
    var targetName: String
    var days: [Int] // Calendar: 1=Sunday, 2=Monday ... 7=Saturday
    var hour: Int
    var minute: Int
    var amount: Int
    var enabled: Bool
    var lastResult: String? = nil
    var repeatLabel: String {
        if days.isEmpty { return L("Một lần", "Once") }
        if Set(days) == Set(1...7) { return L("Hằng ngày", "Daily") }
        if Set(days) == Set(2...6) { return L("Thứ 2–6", "Mon–Fri") }
        return [2,3,4,5,6,7,1].filter { days.contains($0) }.map { $0 == 1 ? L("CN", "Sun") : L("T\($0)", ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][$0]) }.joined(separator: " · ")
    }
}
struct SchedulePolicy {
    static let key = "automationSchedules.v1"
    static func load() -> [ScheduledJob] {
        guard let data = UserDefaults.standard.data(forKey: key), let jobs = try? JSONDecoder().decode([ScheduledJob].self, from: data) else { return [] }
        return jobs
    }
    static func save(_ jobs: [ScheduledJob]) {
        if let data = try? JSONEncoder().encode(jobs) { UserDefaults.standard.set(data, forKey: key) }
    }
    static func next(_ job: ScheduledJob, after now: Date, calendar: Calendar = .current) -> Date? {
        guard (0...23).contains(job.hour), (0...59).contains(job.minute) else { return nil }
        return Set(job.days).filter { (1...7).contains($0) }.compactMap { day in
            calendar.nextDate(after: now, matching: DateComponents(hour: job.hour, minute: job.minute, second: 0, weekday: day), matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
        }.min()
    }
    static func desiredVolume(_ action: TimerAction, current: Double, amount: Int) -> Double? {
        let delta = Double(min(100, max(0, amount))) / 100
        switch action {
        case .volumeUp, .macUp: return min(1, current + delta)
        case .volumeDown, .macDown: return max(0, current - delta)
        case .volumeSet, .macSet: return delta
        default: return nil
        }
    }
}

struct BatteryPollPolicy {
    private var target = ""
    private var nextDue = Date.distantPast
    func isDue(target: String, now: Date) -> Bool {
        !target.isEmpty && (self.target != target || now >= nextDue)
    }
    mutating func markAttempt(target: String, now: Date) {
        self.target = target; nextDue = now.addingTimeInterval(600)
    }
}

enum PowerEvidence { case unknown, onRequested, offRequested }
struct PowerPolicy {
    static func grayscaleAppearance(connected: Bool, evidence: PowerEvidence, turningOff: Bool) -> Bool {
        !connected || turningOff || evidence == .offRequested
    }
    static func wantsOff(connected: Bool, evidence: PowerEvidence) -> Bool { connected || evidence == .onRequested }
    static func status(connected: Bool, evidence: PowerEvidence, waiting: Bool) -> String {
        if connected { return evidence == .offRequested ? L("Đã gửi tắt · vẫn còn kết nối", "Power-off sent · still connected") : L("Đang bật · đã kết nối", "On · connected") }
        if waiting { return L("Đã gửi bật · chờ kết nối", "Power-on sent · waiting for connection") }
        switch evidence {
        case .onRequested: return L("Có thể đang bật · chưa kết nối Mac", "May be on · not connected to Mac")
        case .offRequested: return L("Đã gửi tắt · chưa xác nhận", "Power-off sent · unconfirmed")
        case .unknown: return L("Chưa rõ nguồn · chưa kết nối Mac", "Power unknown · not connected to Mac")
        }
    }
}

private let violet = Color(red: 0.36, green: 0.40, blue: 0.94)
private let muted = Color(red: 0.73, green: 0.74, blue: 0.80)
private let green = Color(red: 0.24, green: 0.92, blue: 0.36)
private let panel = Color(red: 0.145, green: 0.15, blue: 0.225)
private struct SpeakerAccentKey: EnvironmentKey { static let defaultValue = violet }
private extension EnvironmentValues {
    var speakerAccent: Color { get { self[SpeakerAccentKey.self] } set { self[SpeakerAccentKey.self] = newValue } }
}
private struct Panel: ViewModifier {
    @Environment(\.speakerAccent) private var accent
    func body(content: Content) -> some View {
        content.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [accent.opacity(0.10), accent.opacity(0.055), Color.white.opacity(0.025)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .allowsHitTesting(false)
            }
    }
}
private extension View { func card() -> some View { modifier(Panel()) } }
private struct PressFeedback: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
    }
}
// Coordinates in the approved transparent PNG canvas, not the surrounding card.
// Scale the canvas exactly as SwiftUI's scaledToFit does.
private enum SpeakerImageSizing {
    static let options = [100, 125, 135, 150, 170]
    static func normalized(_ percent: Int) -> Int { options.contains(percent) ? percent : 100 }
    static func canvas(_ percent: Int) -> CGSize {
        let scale = CGFloat(normalized(percent)) / 100
        return CGSize(width: 180 * scale, height: 248.4 * scale)
    }
    // Keep the original window height through 125%; use additional vertical
    // room for larger choices so the battery, device name and power button fit.
    static func panelHeight(_ percent: Int) -> CGFloat {
        476 + max(0, canvas(percent).height - canvas(125).height)
    }
}
private enum SpeakerHotspotLayout {
    static func rect(image: CGSize, canvas: CGSize, up: Bool) -> CGRect {
        guard image.width > 0, image.height > 0, canvas.width > 0, canvas.height > 0 else { return .zero }
        let scale = min(canvas.width / image.width, canvas.height / image.height)
        let w = image.width * scale, h = image.height * scale
        let left = (canvas.width - w) / 2, top = (canvas.height - h) / 2
        // The vertical minus is centered at ~43.5%, not 50% of the image.
        // Leave a small gap between the two targets to prevent accidental presses.
        let width = w * (up ? 0.43 : 0.28)
        let height = h * (up ? 0.195 : 0.185)
        let center = top + h * (up ? 0.235 : 0.435)
        return CGRect(x: left + (w - width) / 2, y: center - height / 2, width: width, height: height)
    }
}
private final class VolumeHoldRepeater: ObservableObject {
    @Published private(set) var pressed = false
    private var tracking = false
    private var work: DispatchWorkItem?
    private var generation = UUID()
    func update(inside: Bool, enabled: Bool, step: @escaping () -> Void, canRepeat: @escaping () -> Bool) {
        guard inside, enabled else {
            stop(resetTracking: false)
            tracking = true
            return
        }
        guard !tracking else { return }
        tracking = true; pressed = true
        step()
        schedule(after: 0.35, step: step, canRepeat: canRepeat)
    }
    private func schedule(after delay: Double, step: @escaping () -> Void, canRepeat: @escaping () -> Bool) {
        let token = generation
        let next = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == token, self.pressed else { return }
            // Also stop if mouse-up was consumed by a native window or popover.
            guard NSApp.isActive, (NSEvent.pressedMouseButtons & 1) != 0, canRepeat() else {
                self.stop(resetTracking: false); return
            }
            step()
            self.schedule(after: 0.18, step: step, canRepeat: canRepeat)
        }
        work = next
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: next)
    }
    func stop(resetTracking: Bool = true) {
        generation = UUID(); work?.cancel(); work = nil
        if pressed { pressed = false }
        if resetTracking { tracking = false }
    }
    deinit { work?.cancel() }
}
private struct VolumeHoldHotspot: View {
    @Environment(\.speakerAccent) private var accent
    @StateObject private var hold = VolumeHoldRepeater()
    let up: Bool
    let enabled: Bool
    let visible: Bool
    let size: CGSize
    let step: () -> Void
    let canRepeat: () -> Bool
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(visible ? Color.black.opacity(0.65) : Color.white.opacity(0.001))
            if visible { Image(systemName: up ? "plus" : "minus").foregroundStyle(.white) }
            RoundedRectangle(cornerRadius: 5).fill(accent.opacity(hold.pressed ? 0.28 : 0))
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { event in
                let inside = CGRect(origin: .zero, size: size).contains(event.location)
                hold.update(inside: inside, enabled: enabled, step: step, canRepeat: canRepeat)
            }
            .onEnded { _ in hold.stop() })
        .onChange(of: enabled) { value in if !value { hold.stop(resetTracking: false) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in hold.stop() }
        .onDisappear { hold.stop() }
        .help(up ? L("Bấm hoặc giữ để tăng âm lượng loa", "Click or hold to increase speaker volume") : L("Bấm hoặc giữ để giảm âm lượng loa", "Click or hold to decrease speaker volume"))
        .accessibilityLabel(up ? L("Tăng âm lượng loa", "Speaker volume up") : L("Giảm âm lượng loa", "Speaker volume down"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if enabled { step() } }
    }
}
private let appBackgroundColor = Color(red: 0.095, green: 0.10, blue: 0.16)

// An opaque, mouse-transparent tint behind the native traffic lights.
// Do not replace the titlebar or the native window buttons.
private final class TitlebarTintView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
final class WindowChromeView: NSView {
    private weak var configuredWindow: NSWindow?
    private weak var titlebarTint: TitlebarTintView?
    private weak var titlebarSeamTint: TitlebarTintView?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    var themeColor = NSColor(srgbRed: 0.095, green: 0.10, blue: 0.16, alpha: 1)

    private func tintNativeTitlebar(_ window: NSWindow) {
        guard let button = window.standardWindowButton(.closeButton) else { return }
        // Locate the full-width titlebar container via the public native button,
        // rather than depending on private AppKit class names.
        var child: NSView = button
        while let parent = child.superview {
            let bounds = parent.bounds
            if bounds.width >= window.frame.width * 0.85,
               bounds.height >= button.bounds.height, bounds.height <= 100 {
                let tint: TitlebarTintView
                if let existing = titlebarTint, existing.superview === parent {
                    tint = existing
                } else {
                    titlebarTint?.removeFromSuperview()
                    tint = TitlebarTintView(frame: bounds)
                    tint.autoresizingMask = [.width, .height]
                    tint.wantsLayer = true
                    parent.addSubview(tint, positioned: .below, relativeTo: child)
                    titlebarTint = tint
                }
                tint.frame = bounds
                tint.layer?.backgroundColor = themeColor.cgColor
                coverTitlebarSeam(parent)
                return
            }
            child = parent
        }
        // Full-size transparent titlebars can instead reveal the window's background.
        titlebarTint?.removeFromSuperview()
        titlebarTint = nil
        titlebarSeamTint?.removeFromSuperview()
        titlebarSeamTint = nil
    }

    // The system can still draw a one-pixel baseline outside the titlebar's
    // own bounds even with titlebarSeparatorStyle == .none. Cover only that
    // boundary, above both native and hosting views, with the exact header tint.
    private func coverTitlebarSeam(_ titlebar: NSView) {
        var root = titlebar
        while let parent = root.superview { root = parent }
        guard root !== titlebar else { return }
        let barRect = titlebar.convert(titlebar.bounds, to: root)
        guard barRect.width > 0, barRect.height > 0 else { return }
        let seamY = root.isFlipped ? barRect.maxY : barRect.minY
        let stripRect = NSRect(x: barRect.minX, y: seamY - 2,
                               width: barRect.width, height: 4).intersection(root.bounds)
        guard !stripRect.isEmpty else { return }
        let strip: TitlebarTintView
        if let existing = titlebarSeamTint, existing.superview === root {
            strip = existing
        } else {
            titlebarSeamTint?.removeFromSuperview()
            strip = TitlebarTintView(frame: stripRect)
            strip.wantsLayer = true
            strip.autoresizingMask = [.width, root.isFlipped ? .maxYMargin : .minYMargin]
            root.addSubview(strip, positioned: .above, relativeTo: nil)
            titlebarSeamTint = strip
        }
        strip.frame = stripRect
        strip.layer?.backgroundColor = themeColor.cgColor
    }

    func applyIfPossible() {
        guard let window = window else { return }
        if configuredWindow !== window {
            configuredWindow = window
            window.appearance = NSAppearance(named: .darkAqua)
            window.isMovableByWindowBackground = false
        }
        if !window.styleMask.contains(.fullSizeContentView) {
            window.styleMask.insert(.fullSizeContentView)
        }
        window.isOpaque = true
        window.backgroundColor = themeColor
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.toolbar?.showsBaselineSeparator = false
        tintNativeTitlebar(window)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        titlebarTint?.removeFromSuperview(); titlebarTint = nil
        titlebarSeamTint?.removeFromSuperview(); titlebarSeamTint = nil
        configuredWindow = nil
        if let window = window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowChromeChanged(_:)), name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(windowChromeChanged(_:)), name: NSWindow.didResignKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(windowChromeChanged(_:)), name: NSWindow.didResizeNotification, object: window)
        }
        DispatchQueue.main.async { [weak self] in self?.applyIfPossible() }
    }
    @objc private func windowChromeChanged(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.applyIfPossible() }
    }
    deinit { NotificationCenter.default.removeObserver(self) }
}
struct WindowChromeConfigurator: NSViewRepresentable {
    let themeColor: NSColor
    func makeNSView(context: Context) -> WindowChromeView {
        let view = WindowChromeView(frame: .zero); view.themeColor = themeColor; return view
    }
    func updateNSView(_ nsView: WindowChromeView, context: Context) {
        // Media/volume polling also updates this representable; never touch
        // native window layers for an unchanged theme. Attach/resize/key
        // notifications still handle native titlebar layout.
        guard !nsView.themeColor.isEqual(themeColor) else { return }
        nsView.themeColor = themeColor
        DispatchQueue.main.async { nsView.applyIfPossible() }
    }
}

// Named real BOOM 3 finishes. Colors are original illustrative swatches, not
// official calibrated product photos or reproductions of myBOOM fabric artwork.
// Theme-only saturation adjustment. Preserve the original speaker artwork and
// finish definitions; reduce chroma around the same sRGB luma.
private enum ThemeBackgroundPalette {
    static func saturation(for id: String) -> Double {
        switch id {
        case "love", "sunset", "berry-pink", "ultraviolet": return 0.75
        default: return 1
        }
    }
    static func softened(_ rgb: UInt32, finishID: String) -> UInt32 {
        let factor = saturation(for: finishID)
        guard factor < 1 else { return rgb }
        let r = Double((rgb >> 16) & 255)
        let g = Double((rgb >> 8) & 255)
        let b = Double(rgb & 255)
        let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b
        func channel(_ v: Double) -> UInt32 {
            UInt32((gray + (v - gray) * factor).rounded())
        }
        return (channel(r) << 16) | (channel(g) << 8) | channel(b)
    }
}

private struct SpeakerFinish: Identifiable {
    let id: String
    let name: String
    let localName: String
    let fabric: UInt32
    let cap: UInt32
    let button: UInt32
    let group: String
    var label: String { L(localName, name) }
    static let all: [SpeakerFinish] = [
        .init(id: "night", name: "Night Black", localName: "Đen", fabric: 0x292a2e, cap: 0x151619, button: 0x898b90, group: "retail"),
        .init(id: "lagoon", name: "Lagoon Blue", localName: "Xanh dương", fabric: 0x215aab, cap: 0x183c78, button: 0x4272b1, group: "retail"),
        .init(id: "sunset", name: "Sunset Red", localName: "Đỏ", fabric: 0xb62e3f, cap: 0xb82c35, button: 0xe45650, group: "retail"),
        .init(id: "ultraviolet", name: "Ultraviolet Purple", localName: "Tím", fabric: 0x652ba1, cap: 0x642797, button: 0xc555ad, group: "retail"),
        .init(id: "forest", name: "Forest Green", localName: "Xanh rừng", fabric: 0x385c43, cap: 0x294839, button: 0x72987c, group: "retail"),
        .init(id: "peach", name: "Seashell Peach", localName: "Hồng đào", fabric: 0xd6b1ac, cap: 0xe8c6bf, button: 0xf4d9d3, group: "retail"),
        .init(id: "denim", name: "Denim", localName: "Denim", fabric: 0x243957, cap: 0x142b48, button: 0x536d8d, group: "exclusive"),
        .init(id: "cloud", name: "Cloud", localName: "Xanh mây", fabric: 0x9dc3d5, cap: 0xb9d9e5, button: 0xf2f3ee, group: "exclusive"),
        .init(id: "storm", name: "Storm", localName: "Xám bão", fabric: 0x777b80, cap: 0x1b2024, button: 0x272b30, group: "exclusive"),
        .init(id: "jungle-grey", name: "Jungle Grey", localName: "Xám rừng", fabric: 0x697170, cap: 0x3b4140, button: 0x393e3d, group: "special"),
        .init(id: "moon", name: "Moon", localName: "Moon", fabric: 0x33373b, cap: 0xe2e5e4, button: 0xf1f2f2, group: "special"),
        .init(id: "dusk", name: "Dusk", localName: "Dusk", fabric: 0x3f334f, cap: 0x2d223b, button: 0x7c6289, group: "special"),
        .init(id: "unicorn", name: "Unicorn", localName: "Unicorn", fabric: 0xaf9fbd, cap: 0xb5b9d9, button: 0x6dbb9c, group: "special"),
        .init(id: "raincloud", name: "Raincloud", localName: "Raincloud", fabric: 0x787b81, cap: 0xe0e3e4, button: 0xf0f1f2, group: "special"),
        .init(id: "jungle-bell", name: "Jungle Bell", localName: "Jungle Bell", fabric: 0x417151, cap: 0x253e34, button: 0xf4e6cf, group: "studio"),
        .init(id: "ny-kitty", name: "NY Kitty", localName: "NY Kitty", fabric: 0xb991af, cap: 0x413349, button: 0xf1d5e6, group: "studio"),
        .init(id: "frozen-kingdom", name: "Frozen Kingdom", localName: "Frozen Kingdom", fabric: 0x83b0c5, cap: 0x466e91, button: 0xe6f4f9, group: "studio"),
        .init(id: "marble-marvel", name: "Marble Marvel", localName: "Marble Marvel", fabric: 0xb5b1bf, cap: 0x4d4b57, button: 0xf1edee, group: "studio"),
        .init(id: "blue-dreams", name: "Blue Dreams", localName: "Blue Dreams", fabric: 0x487ba9, cap: 0x27496e, button: 0xc1e0ec, group: "studio"),
        .init(id: "berry-fun", name: "Berry Fun", localName: "Berry Fun", fabric: 0xa54e83, cap: 0x743256, button: 0xf5b8d1, group: "studio"),
        .init(id: "heather-gray", name: "Heather Gray", localName: "Heather Gray", fabric: 0x495260, cap: 0x292c35, button: 0xe5e5e5, group: "approved"),
        .init(id: "azure-blue", name: "Azure Blue", localName: "Azure Blue", fabric: 0x126d94, cap: 0x153e54, button: 0xe5e5e5, group: "approved"),
        .init(id: "berry-pink", name: "Berry Pink", localName: "Berry Pink", fabric: 0xb01964, cap: 0x641638, button: 0xe5e5e5, group: "approved"),
        .init(id: "cotton-white", name: "Cotton White", localName: "Cotton White", fabric: 0xd2d0cb, cap: 0x3b334b, button: 0xe5e5e5, group: "approved"),
        .init(id: "graphite", name: "Graphite", localName: "Graphite", fabric: 0x333b42, cap: 0x25292e, button: 0xe5e5e5, group: "approved"),
        .init(id: "tropical", name: "Tropical", localName: "Tropical", fabric: 0x1d644e, cap: 0x193a32, button: 0xe5e5e5, group: "approved"),
        .init(id: "avocado", name: "Avocado", localName: "Avocado", fabric: 0x6a7841, cap: 0x303d27, button: 0xe5e5e5, group: "approved"),
        .init(id: "lagoon-waves", name: "Lagoon Waves", localName: "Lagoon Waves", fabric: 0x187eaa, cap: 0x183d66, button: 0xe5e5e5, group: "approved"),
        .init(id: "love", name: "Love", localName: "Love", fabric: 0xd65786, cap: 0x552c44, button: 0xe5e5e5, group: "approved"),
        .init(id: "graffiti", name: "Graffiti", localName: "Graffiti", fabric: 0xc64b2d, cap: 0x2e3656, button: 0xe5e5e5, group: "approved"),
        .init(id: "monochrome-art", name: "Monochrome Art", localName: "Monochrome Art", fabric: 0x77797b, cap: 0x28282a, button: 0xe5e5e5, group: "approved"),
        .init(id: "geo-pacific", name: "Geo Pacific", localName: "Geo Pacific", fabric: 0x3c729b, cap: 0x233950, button: 0xe5e5e5, group: "approved"),
        .init(id: "camo", name: "Camo", localName: "Camo", fabric: 0x575d38, cap: 0x262b25, button: 0xe5e5e5, group: "approved")
    ]
    static func resolve(_ id: String) -> SpeakerFinish { all.first(where: { $0.id == id && ApprovedSpeakerArt.ids.contains(id) }) ?? all[0] }
    static var ordered: [SpeakerFinish] { ApprovedSpeakerArt.ids.map { resolve($0) } }
    static func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
// Product image sources, cached on the user's Mac, never synthetically recolored.
// Offline standardized front-facing render. Fabric sample comes from the approved
// AI Night Black preview; rare artwork is illustrative, not manufacturer artwork.
// Load the exact approved AI artwork, never reconstruct the fabric procedurally.
private enum ApprovedSpeakerArt {
    static let ids = ["night","lagoon","ultraviolet","heather-gray","forest","sunset","azure-blue","berry-pink","cotton-white","graphite","unicorn","tropical","avocado","peach","lagoon-waves","love","graffiti","monochrome-art","geo-pacific","camo"]
    // Immutable asset revision. The app fetches only the chosen full PNG, never an archive.
    static let revision = "9c694ed1f4652cba28338ac965693e9528d1a7cd"
    private static let previews = NSCache<NSString, NSImage>()
    static func thumbnail(_ id: String) -> NSImage? {
        guard ids.contains(id) else { return nil }
        if let hit = previews.object(forKey: id as NSString) { return hit }
        guard let url = Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "Approved Thumbnails"),
              let image = NSImage(contentsOf: url) else { return nil }
        previews.setObject(image, forKey: id as NSString)
        return image
    }
    static func fullURL(_ id: String) -> URL? {
        guard ids.contains(id) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/" + revision + "/ue-boom-control/assets/approved/v1/full/" + id + ".png")
    }
    // Remove only the old downloaded speaker-art directories, including every revision.
    // User-imported photos live in Application Support and are not a cache.
    static func purgeLegacyCache() {
        guard let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let appCache = root.appendingPathComponent("UE Boom Control", isDirectory: true)
        for name in ["Approved PNG", "Product Photos v1"] {
            let directory = appCache.appendingPathComponent(name, isDirectory: true)
            try? FileManager.default.removeItem(at: directory)
        }
    }
    // Originals persist across launches; the thumbnail catalog is bundle-only.
    static func selectedFile(_ id: String) throws -> URL {
        guard ids.contains(id) else { throw CocoaError(.fileReadInvalidFileName) }
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = root.appendingPathComponent("UE Boom Control/Selected Artwork", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(revision + "-" + id + ".png")
    }
    // Prune only after the selected original exists and has been validated.
    // Never remove the last good original if a replacement download fails.
    static func pruneSelectedArtwork(keeping full: URL) throws {
        let folder = full.deletingLastPathComponent()
        for old in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            if old.lastPathComponent != full.lastPathComponent && old.pathExtension.lowercased() == "png" {
                try FileManager.default.removeItem(at: old)
            }
        }
    }
    static func validatedImage(_ data: Data) -> NSImage? {
        // Approved PNGs are not subject to a compressed file-size cap.
        guard data.count > 8,
              data.prefix(8).elementsEqual([137,80,78,71,13,10,26,10] as [UInt8]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width >= 100, height >= 250, width <= 8192, height <= 8192,
              width * height <= 33_554_432,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: CGFloat(image.width), height: CGFloat(image.height)))
    }
}

private struct ProductPhotoPreview: View {
    let image: NSImage?
    var body: some View {
        Group {
            if let image = image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                VStack(spacing: 5) {
                    Image(systemName: "photo").font(.system(size: 24))
                    Text(L("Chưa có ảnh", "No photo")).font(.system(size: 9))
                }.foregroundStyle(muted)
            }
        }
    }
}
private enum SpeakerPhotoStore {
    static func directory() throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("UE Boom Control/Speaker Photos", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static func image(_ filename: String) -> NSImage? {
        guard UUID(uuidString: String(filename.dropLast(4))) != nil, filename.hasSuffix(".png"),
              let dir = try? directory() else { return nil }
        return NSImage(contentsOf: dir.appendingPathComponent(filename))
    }
    static func save(_ image: NSImage) throws -> String {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let data = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let filename = UUID().uuidString + ".png"
        try data.write(to: directory().appendingPathComponent(filename), options: .atomic)
        return filename
    }
    static func remove(_ filename: String) {
        guard UUID(uuidString: String(filename.dropLast(4))) != nil, filename.hasSuffix(".png"), let dir = try? directory() else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(filename))
    }
}
private struct SpeakerArt: View {
    var connected: Bool
    var isBoom3: Bool
    var finish: SpeakerFinish
    var photo: NSImage?
    var canvas: CGSize
    var body: some View {
        Group {
            if let photo = photo {
                Image(nsImage: photo).resizable().interpolation(.high).scaledToFit()
            } else if isBoom3 {
                ProductPhotoPreview(image: nil).padding(18)
            } else { Image(systemName: "hifispeaker.fill").resizable().scaledToFit().padding(18).foregroundStyle(violet) }
        }.frame(width: canvas.width, height: canvas.height)
            .mask(RoundedRectangle(cornerRadius: 8))
    }
}
private struct PairedSpeakerRow: View {
    @Environment(\.speakerAccent) private var violet
    let speaker: ClassicSpeaker
    let isSelected: Bool
    let connected: Bool
    let isBusy: Bool
    let action: () -> Void

    private var rowLabel: some View {
        HStack(spacing: 7) {
            Image(systemName: "hifispeaker")
                .foregroundStyle(muted)
            Circle().fill(connected ? green : Color.gray)
                .frame(width: 6, height: 6)
            Text(speaker.name).lineLimit(1)
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(violet)
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? violet.opacity(0.24) : Color.clear))

    }
    var body: some View {
        Button(action: action) { rowLabel }
            .buttonStyle(PressFeedback())
            .disabled(isBusy)
    }
}
// Reference-type storage avoids SwiftUI.StateMacro on SDK 27+ standalone CLT.
private final class SpeakerAppearanceState: ObservableObject {
    @Published var speakerFinishes: [String: String] = UserDefaults.standard.dictionary(forKey: "speakerFinishes.v1") as? [String: String] ?? [:]
    @Published var speakerPhotos: [String: String] = UserDefaults.standard.dictionary(forKey: "speakerPhotos.v1") as? [String: String] ?? [:]
    @Published var loadedSpeakerPhoto: NSImage?
    @Published var photoMessage = ""
    @Published var expanded = false
    @Published var advancedExpanded = false
    @Published var productPhotos: [String: NSImage] = [:]
    @Published var failedPhotos = Set<String>()
    private var selectedProductID: String?
    private var requestGeneration = UUID()
    private var download: URLSessionDataTask?
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()
    init() {
        if !captureMode { ApprovedSpeakerArt.purgeLegacyCache() }
    }
    func clearProduct() {
        requestGeneration = UUID()
        download?.cancel()
        download = nil
        selectedProductID = nil
        if !productPhotos.isEmpty { productPhotos.removeAll() }
        if !failedPhotos.isEmpty { failedPhotos.removeAll() }
    }
    func loadProduct(_ id: String, retry: Bool = false) {
        guard !captureMode, let url = ApprovedSpeakerArt.fullURL(id) else { return }
        // Startup and late paired-device discovery can both call this method.
        // Avoid duplicate requests; allow another attempt if no image was loaded.
        guard retry || selectedProductID != id || (download == nil && productPhotos[id] == nil) else { return }
        if selectedProductID != id {
            clearProduct()
            selectedProductID = id
        } else {
            requestGeneration = UUID()
            download?.cancel()
            download = nil
            if !failedPhotos.isEmpty { failedPhotos.removeAll() }
        }
        let file: URL
        do { file = try ApprovedSpeakerArt.selectedFile(id) }
        catch {
            failedPhotos = [id]
            photoMessage = L("Không mở được thư mục lưu ảnh loa.", "Could not open speaker artwork folder.")
            return
        }
        if let data = try? Data(contentsOf: file), let art = ApprovedSpeakerArt.validatedImage(data) {
            if productPhotos[id] == nil { productPhotos = [id: art] }
            do { try ApprovedSpeakerArt.pruneSelectedArtwork(keeping: file) }
            catch { photoMessage = L("Không dọn được ảnh loa cũ.", "Could not remove old speaker artwork.") }
            if !retry { return }
        }
        let generation = requestGeneration
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("UEBoomControl/approved-art-v1", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
        let task = session.dataTask(with: request) { [weak self] data, response, _ in
            var result: NSImage?
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let data = data {
                result = ApprovedSpeakerArt.validatedImage(data)
            }
            DispatchQueue.main.async {
                guard let self = self, self.requestGeneration == generation, self.selectedProductID == id else { return }
                self.download = nil
                guard let result = result, let data = data else { self.failedPhotos = [id]; return }
                // Commit the original bytes first; cancelled requests cannot write
                // after a theme change. A failed download leaves the previous file intact.
                do { try data.write(to: file, options: .atomic) }
                catch {
                    self.failedPhotos = [id]
                    self.photoMessage = L("Không lưu được ảnh gốc vào bộ nhớ máy.", "Could not save original artwork to disk.")
                    return
                }
                do { try ApprovedSpeakerArt.pruneSelectedArtwork(keeping: file) }
                catch { self.photoMessage = L("Không dọn được ảnh loa cũ.", "Could not remove old speaker artwork.") }
                self.productPhotos = [id: result]
            }
        }
        download = task
        task.resume()
    }
    deinit { session.invalidateAndCancel() }
}

// Local-only media shortcuts. Left/right tap changes tracks; a hold scrubs, never both.
private final class LocalMediaKeys: ObservableObject {
    private var monitor: Any?
    private var held: UInt16?
    private var holdWork: DispatchWorkItem?
    private var longPress = false
    private var lastStep = Date.distantPast
    private var resignObserver: NSObjectProtocol?
    func start(media: SystemMediaController, volume: DirectSpeakerVolumeController, model: Controller) {
        stop()
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self, weak media] _ in
            self?.reset(media: media)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self, weak media, weak volume, weak model] event in
            guard let self = self, let media = media, let volume = volume, let model = model else { return event }
            let key = event.keyCode
            if event.type == .keyUp, self.held == key {
                let wasLong = self.longPress
                self.reset(media: media)
                if !wasLong, NSApp.isActive, !model.advanced, !model.scheduleOpen {
                    _ = media.send(key == 123 ? 18 : 17)
                }
                return nil
            }
            guard event.type == .keyDown, NSApp.isActive, event.window?.isKeyWindow == true,
                  !model.advanced, !model.scheduleOpen,
                  !(event.window?.firstResponder is NSTextView),
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return event }
            // Space toggles playback once per press; do not toggle on key repeat.
            if key == 49 {
                if !event.isARepeat { _ = media.send(16) }
                return nil
            }
            if key == 125 || key == 126 {
                guard model.confirmedConnected, !model.grayscaleAppearance, volume.canVolume else { return nil }
                volume.step(key == 126)
                return nil
            }
            guard key == 123 || key == 124 else { return event }
            let delta: Double = key == 123 ? -5 : 5
            if self.held != key {
                self.reset(media: media); self.held = key
                let work = DispatchWorkItem { [weak self, weak media] in
                    guard let self = self, let media = media, self.held == key else { return }
                    self.longPress = true; self.lastStep = Date()
                    media.editSeek(true); media.seekBy(delta)
                }
                self.holdWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            } else if event.isARepeat, self.longPress, Date().timeIntervalSince(self.lastStep) >= 0.16 {
                self.lastStep = Date(); media.seekBy(delta)
            }
            return nil
        }
    }
    private func reset(media: SystemMediaController?) {
        holdWork?.cancel(); holdWork = nil
        if longPress { media?.editSeek(false) }
        held = nil; longPress = false
    }
    func stop() {
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        if let observer = resignObserver { NotificationCenter.default.removeObserver(observer) }; resignObserver = nil
        reset(media: nil)
    }
    deinit { stop() }
}

// Main-app login item uses macOS 13+ ServiceManagement. No helper or LaunchAgent.
private final class StartupPreferences: ObservableObject {
    @Published private(set) var status: SMAppService.Status = .notRegistered
    @Published private(set) var message = ""
    var requested: Bool { status == .enabled || status == .requiresApproval }
    init() { refresh() }
    func refresh() {
        guard !captureMode else { return }
        status = SMAppService.mainApp.status
    }
    func setLoginItem(_ enabled: Bool) {
        guard !captureMode else { return }
        message = ""
        do {
            if enabled && !requested { try SMAppService.mainApp.register() }
            else if !enabled && requested { try SMAppService.mainApp.unregister() }
        } catch {
            message = error.localizedDescription
        }
        refresh()
    }
}

// Accessory activation policy hides only the running Dock icon; the app
// bundle stays a regular installed application discoverable by Finder/Spotlight.
private enum DockVisibilityPolicy {
    static func apply(hidden: Bool) {
        guard !captureMode else { return }
        let permitted = CBManager.authorization == .allowedAlways
        let policy: NSApplication.ActivationPolicy = (hidden && permitted) ? .accessory : .regular
        if NSApp.activationPolicy() != policy {
            _ = NSApp.setActivationPolicy(policy)
        }
    }
}
private final class UEBoomApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Finder, Spotlight, Launchpad and open send a reopen event to a running app.
        // Bring the existing main window back even without Dock or menu bar icons.
        if let window = sender.windows.first(where: { $0.title == "UE Boom Control" && $0.canBecomeKey }) {
            sender.unhide(nil)
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            sender.activate(ignoringOtherApps: true)
            return false
        }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
// Hide once per process launch, not whenever a window reappears.
private final class StartupWindowPolicy {
    static let shared = StartupWindowPolicy()
    private var applied = false
    func apply() {
        guard !captureMode, !applied else { return }
        applied = true
        guard CBManager.authorization == .allowedAlways else { return }
        if UserDefaults.standard.bool(forKey: startHiddenKey) {
            if UserDefaults.standard.bool(forKey: hideDockIconKey) {
                // Keep the main scene and its schedule polling alive.
                for window in NSApp.windows where window.title == "UE Boom Control" {
                    window.orderOut(nil)
                }
            } else {
                NSApp.hide(nil)
            }
        }
    }
}

private struct UEBoomMenu: View {
    @Environment(\.openWindow) private var openWindow
    @AppStorage(languageKey) private var language = "en"
    var body: some View {
        Button(language == "vi" ? "Mở UE Boom Control" : "Open UE Boom Control") {
            openWindow(id: "main")
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button(language == "vi" ? "Thoát" : "Quit") { NSApp.terminate(nil) }
    }
}

// Poll bookkeeping is not UI state. Keep it across SwiftUI body rebuilds
// without publishing changes or depending on the SwiftUI State macro plugin.
private final class PollClockState: ObservableObject {
    var lastConnectionPoll = Date.distantPast
    var lastVolumePoll = Date.distantPast
    var lastMediaPoll = Date.distantPast
}

struct ContentView: View {
    @AppStorage(languageKey) private var language = "en"
    @AppStorage(startHiddenKey) private var startHidden = false
    @AppStorage(menuBarIconKey) private var showMenuBarIcon = true
    @AppStorage(hideDockIconKey) private var hideDockIcon = false
    @AppStorage("speakerImageSize.v1") private var speakerImageSize = 100
    private var speakerImagePercent: Int {
        SpeakerImageSizing.normalized((captureMode ? captureArg("--speaker-size").flatMap { Int($0) } : nil) ?? speakerImageSize)
    }
    private var speakerCanvas: CGSize { SpeakerImageSizing.canvas(speakerImagePercent) }
    private var speakerPanelHeight: CGFloat { SpeakerImageSizing.panelHeight(speakerImagePercent) }
    private var rightPanelHeight: CGFloat { (speakerPanelHeight - 12) / 2 }
    @StateObject private var startupPreferences = StartupPreferences()
    @StateObject private var appearanceState = SpeakerAppearanceState()
    @StateObject private var model = Controller()
    @StateObject private var media = SystemMediaController()
    @StateObject private var localMediaKeys = LocalMediaKeys()
    @StateObject private var speakerVolume = DirectSpeakerVolumeController()
    @StateObject private var macVolume = EndpointVolumeController(mac: true)
    private let clock = Timer.publish(every: 2, tolerance: 0.2, on: .main, in: .common).autoconnect()
    private let connectionClock = Timer.publish(every: 1, tolerance: 0.1, on: .main, in: .common).autoconnect()
    private let volumeClock = Timer.publish(every: 1, tolerance: 0.1, on: .main, in: .common).autoconnect()
    @StateObject private var pollClocks = PollClockState()
    private var connected: Bool { model.confirmedConnected }
    private var appearanceKey: String { model.classicSelected.isEmpty ? "default" : model.classicSelected }
    private var selectedFinish: SpeakerFinish { SpeakerFinish.resolve((captureMode ? captureArg("--finish") : nil) ?? appearanceState.speakerFinishes[appearanceKey] ?? defaultSpeakerFinish) }
    private var selectedArtwork: NSImage? { appearanceState.loadedSpeakerPhoto ?? (isBoom3 ? (appearanceState.productPhotos[selectedFinish.id] ?? ApprovedSpeakerArt.thumbnail(selectedFinish.id)) : nil) }
    private var grayscaleAppearance: Bool { model.grayscaleAppearance }
    private var themeFabric: UInt32 { grayscaleAppearance ? 0x505050 : ThemeBackgroundPalette.softened(selectedFinish.fabric, finishID: selectedFinish.id) }
    private var themeCap: UInt32 { grayscaleAppearance ? 0x303030 : ThemeBackgroundPalette.softened(selectedFinish.cap, finishID: selectedFinish.id) }
    private var backgroundSaturation: Double { grayscaleAppearance ? 0 : ThemeBackgroundPalette.saturation(for: selectedFinish.id) }
    private var finishColor: Color { SpeakerFinish.color(themeFabric) }
    private var chromeColor: NSColor {
        let rgb = themeFabric
        func component(_ shift: Int) -> CGFloat { 0.075 + CGFloat((rgb >> shift) & 255) / 255 * 0.26 }
        return NSColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: 1)
    }
    private func grayscaleDockArtwork(_ artwork: NSImage) -> NSImage? {
        var proposed = NSRect(origin: .zero, size: artwork.size)
        guard let source = artwork.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
              source.width > 0, source.height > 0 else { return nil }
        let scale = min(1, 512.0 / Double(max(source.width, source.height)))
        let w = max(1, Int(Double(source.width) * scale))
        let h = max(1, Int(Double(source.height) * scale))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        guard let image = context.makeImage() else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: CGFloat(w), height: CGFloat(h)))
    }
    private func refreshDockIcon() {
        guard !captureMode else { return }
        if let original = selectedArtwork {
            let artwork = grayscaleAppearance ? (grayscaleDockArtwork(original) ?? original) : original
            let tint = chromeColor
            let icon = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
                let tile = NSRect(x: 44, y: 44, width: 424, height: 424)
                tint.setFill(); NSBezierPath(roundedRect: tile, xRadius: 90, yRadius: 90).fill()
                let h: CGFloat = 355
                let w = min(260, h * artwork.size.width / max(artwork.size.height, 1))
                artwork.draw(in: NSRect(x: (512-w)/2, y: (512-h)/2, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1)
                return true
            }
            NSApplication.shared.applicationIconImage = icon
        } else if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = grayscaleAppearance ? (grayscaleDockArtwork(icon) ?? icon) : icon
        }
    }
    private var violet: Color {
        if grayscaleAppearance { return Color(white: 0.72) }
        if selectedFinish.id == "night" { return Color(red: 0.70, green: 0.72, blue: 0.78) }
        let rgb = selectedFinish.fabric
        func light(_ shift: Int) -> Double { 0.42 + 0.58 * Double((rgb >> shift) & 255) / 255 }
        return Color(red: light(16), green: light(8), blue: light(0))
    }
    private var panel: Color { finishColor.opacity(0.16) }
    private var themedBackground: some View {
        GeometryReader { proxy in
            ZStack {
                grayscaleAppearance ? Color(white: 0.065) : Color(red: 0.065, green: 0.067, blue: 0.083)
                LinearGradient(colors: [finishColor.opacity(0.62), SpeakerFinish.color(themeCap).opacity(0.38), .black.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let art = selectedArtwork {
                    Image(nsImage: art).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped().scaleEffect(1.14).saturation(backgroundSaturation).blur(radius: 42).opacity(0.35)
                }
                LinearGradient(colors: [Color.black.opacity(0.25), Color.black.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                // Match the entire native titlebar width, including the seam.
                // The short plateau covers the titlebar safe area; the blend
                // then runs through the header into the content, without a cut.
                LinearGradient(stops: [
                    .init(color: Color(nsColor: chromeColor), location: 0),
                    .init(color: Color(nsColor: chromeColor), location: min(1, 44 / max(proxy.size.height, 1))),
                    .init(color: Color(nsColor: chromeColor).opacity(0), location: min(1, 140 / max(proxy.size.height, 1)))
                ], startPoint: .top, endPoint: .bottom)
            }.frame(width: proxy.size.width, height: proxy.size.height).clipped()
        }.allowsHitTesting(false)
    }
    private func chooseFinish(_ finish: SpeakerFinish) {
        appearanceState.speakerFinishes[appearanceKey] = finish.id
        UserDefaults.standard.set(appearanceState.speakerFinishes, forKey: "speakerFinishes.v1")
        if let old = appearanceState.speakerPhotos.removeValue(forKey: appearanceKey) { SpeakerPhotoStore.remove(old) }
        UserDefaults.standard.set(appearanceState.speakerPhotos, forKey: "speakerPhotos.v1")
        appearanceState.loadedSpeakerPhoto = nil; appearanceState.photoMessage = ""; appearanceState.loadProduct(finish.id)
        refreshDockIcon()
    }
    private func refreshSpeakerPhoto() {
        appearanceState.loadedSpeakerPhoto = captureMode ? nil : appearanceState.speakerPhotos[appearanceKey].flatMap { SpeakerPhotoStore.image($0) }
        if appearanceState.loadedSpeakerPhoto == nil && isBoom3 { appearanceState.loadProduct(selectedFinish.id) }
        else { appearanceState.clearProduct() }
        refreshDockIcon()
    }
    private func importSpeakerPhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= 25_000_000, let image = NSImage(contentsOf: url),
                  image.size.width > 0, image.size.height > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let filename = try SpeakerPhotoStore.save(image)
            if let old = appearanceState.speakerPhotos.updateValue(filename, forKey: appearanceKey) { SpeakerPhotoStore.remove(old) }
            UserDefaults.standard.set(appearanceState.speakerPhotos, forKey: "speakerPhotos.v1")
            appearanceState.loadedSpeakerPhoto = SpeakerPhotoStore.image(filename)
            appearanceState.clearProduct()
            appearanceState.photoMessage = L("Đã lưu ảnh riêng của loa.", "Custom speaker photo saved.")
            refreshDockIcon()
        } catch { appearanceState.photoMessage = L("Không đọc được ảnh (tối đa 25 MB).", "Cannot read image (maximum 25 MB).") }
    }
    private var canAct: Bool { model.ready && !model.working && !model.scanning && !model.actionCooling && model.activeClassic != nil }
    private func info(_ title: String, _ value: String, icon: String) -> some View {
        HStack(spacing: 8) { Image(systemName: icon).frame(width: 15).foregroundStyle(.secondary); Text(title); Spacer(minLength: 4); Text(value).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75).textSelection(.enabled) }.font(.system(size: 12))
    }
    private func heading(_ title: String, _ icon: String) -> some View { Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold)) }
    private var headerPanel: some View {
        HStack(spacing: 12) {
            Group {
                if let art = selectedArtwork {
                    Image(nsImage: art).resizable().interpolation(.high).scaledToFit().saturation(grayscaleAppearance ? 0 : 1).padding(2)
                } else {
                    Image(systemName: "hifispeaker.fill").resizable().scaledToFit().padding(7).foregroundStyle(violet)
                }
            }.frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("UE Boom Control").font(.system(size: 21, weight: .bold))
                Text(L("Điều khiển loa Bluetooth Ultimate Ears từ Mac", "Control Ultimate Ears Bluetooth speakers from your Mac")).font(.system(size: 12)).foregroundStyle(muted)
            }
            Spacer(minLength: 8)
            if model.ready {
                Label(L("Bluetooth sẵn sàng", "Bluetooth ready"), systemImage: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(green)
            } else {
                Button { model.requestBluetoothPermission() } label: {
                    Label(L("Quyền Bluetooth", "Bluetooth access"), systemImage: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(Color.orange)
                }.buttonStyle(.plain).help(model.status)
            }
            Button { model.scheduleOpen = false; model.advanced.toggle() } label: {
                Image(systemName: "gearshape").font(.system(size: 16)).frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7).fill(violet.opacity(model.advanced ? 0.23 : 0.08)))
            }.buttonStyle(PressFeedback()).foregroundStyle(violet).help(L("Cài đặt", "Settings"))
            .popover(isPresented: $model.advanced, arrowEdge: .bottom) { settingsPanel.preferredColorScheme(.dark) }

        }.padding(.horizontal, 22).frame(height: 58)
    }

    private var speakerPanel: some View {
        VStack(spacing: 8) {
            HStack { batteryRow; Spacer(minLength: 0) }
            Spacer(minLength: 2)
            speakerImageButton
            Text(model.activeClassic?.name ?? L("Chưa chọn loa", "No speaker selected"))
                .font(.system(size: 20, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 2)
            powerButton
        }.padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: speakerColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.22), value: connected)
    }

    private var speakerColors: [Color] {
        [finishColor.opacity(connected ? 0.23 : 0.15), finishColor.opacity(0.14), Color.white.opacity(0.025)]
    }
    private var isBoom3: Bool {
        let name = AudioMatchPolicy.key(model.activeClassic?.name ?? "")
        return name.contains("boom") && !name.contains("megaboom") && !name.contains("hyperboom") && !name.contains("wonderboom")
    }
    private var speakerImageButton: some View {
        ZStack {
            speakerPowerImage
            if isBoom3 && appearanceState.loadedSpeakerPhoto == nil, let art = selectedArtwork,
               ApprovedSpeakerArt.ids.contains(selectedFinish.id) {
                let canvas = speakerCanvas
                let plus = SpeakerHotspotLayout.rect(image: art.size, canvas: canvas, up: true)
                let minus = SpeakerHotspotLayout.rect(image: art.size, canvas: canvas, up: false)
                volumeHotspot(true, size: plus.size).position(x: plus.midX, y: plus.midY).id(selectedFinish.id + "-up")
                volumeHotspot(false, size: minus.size).position(x: minus.midX, y: minus.midY).id(selectedFinish.id + "-down")
            } else if isBoom3 {
                VStack(spacing: 6) {
                    volumeHotspot(true, size: CGSize(width: 24, height: 24), visible: true)
                    volumeHotspot(false, size: CGSize(width: 24, height: 24), visible: true)
                }.position(x: speakerCanvas.width - 16, y: speakerCanvas.height / 2)
            }
            if let notice = speakerVolume.boundary {
                Text(notice).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                    .padding(4).background(violet, in: Capsule()).position(x: speakerCanvas.width / 2, y: speakerCanvas.height - 28.8).allowsHitTesting(false)
            }
        }.frame(width: speakerCanvas.width, height: speakerCanvas.height)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(violet.opacity(speakerVolume.boundary == nil ? 0 : 1), lineWidth: 2).allowsHitTesting(false))
        .scaleEffect(speakerVolume.boundary == nil ? 1 : 1.04)
        .animation(.spring(response: 0.22, dampingFraction: 0.55), value: speakerVolume.boundary)
    }
    private func volumeHotspot(_ up: Bool, size: CGSize, visible: Bool = false) -> some View {
        VolumeHoldHotspot(up: up, enabled: connected && speakerVolume.canVolume && !grayscaleAppearance, visible: visible, size: size,
            step: { if model.confirmedConnected && !model.grayscaleAppearance && speakerVolume.canVolume { speakerVolume.step(up) } },
            canRepeat: {
                model.confirmedConnected && !model.grayscaleAppearance && speakerVolume.canVolume &&
                (up ? speakerVolume.volume < 1 : speakerVolume.volume > 0)
            })
            // While connected, an unavailable volume target must never fall through
            // to the underlying power button. When disconnected, tap the image to wake.
            .allowsHitTesting(connected)
    }
    private var speakerPowerImage: some View {
        Button { model.togglePower() } label: {
            SpeakerArt(connected: connected, isBoom3: isBoom3, finish: selectedFinish, photo: selectedArtwork, canvas: speakerCanvas)
                .colorMultiply(Color(white: grayscaleAppearance ? 0.45 : 1.0))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedback())
        .allowsHitTesting(model.powerActionReady)
        .help(model.wantsOff ? L("Bấm hình loa để tắt", "Click the speaker to turn it off") : L("Bấm hình loa để bật", "Click the speaker to turn it on"))
        .accessibilityLabel(model.wantsOff ? L("Tắt loa", "Power off") : L("Bật loa", "Power on"))
        .contextMenu {
            Button(L("Gửi lệnh bật loa", "Send power-on command")) { model.forcePower(true) }.disabled(!canAct)
            Button(L("Gửi lệnh tắt loa", "Send power-off command")) { model.forcePower(false) }.disabled(!canAct)
        }
    }

    private var batteryRow: some View {
        HStack(spacing: 5) {
            Button { model.readLinkedBattery() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "battery.75percent").foregroundStyle(model.battery == nil ? muted : green)
                    Text(model.battery.map { "\($0)%" } ?? "—").monospacedDigit().frame(minWidth: 34, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(PressFeedback()).disabled(!canAct || model.linkedID == nil)
                .help(model.batteryUpdatedAt.map { L("Lần đọc gần nhất: \($0.formatted(date: .omitted, time: .shortened)). Bấm để cập nhật.", "Last read: \($0.formatted(date: .omitted, time: .shortened)). Click to refresh.") } ?? L("Bấm để cập nhật pin BLE", "Click to refresh BLE battery"))
        }.font(.system(size: 11))
    }

    private var powerButton: some View {
        Button { model.togglePower() } label: {
            HStack(spacing: 7) {
                ZStack {
                    Image(systemName: "power").font(.system(size: 17))
                }.frame(width: 20, height: 20)
                Text(model.powerTransition ?? (model.wantsOff ? L("Tắt loa", "Power off") : L("Bật loa", "Power on"))).font(.system(size: 14, weight: .medium)).lineLimit(1)
            }.frame(maxWidth: .infinity).frame(height: 35).foregroundStyle(.white)
                .background {
                    RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: chromeColor))
                        .overlay(RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [finishColor.opacity(model.wantsOff ? 0.20 : 0.36), SpeakerFinish.color(themeCap).opacity(0.24)], startPoint: .top, endPoint: .bottom)))
                }

        }.buttonStyle(PressFeedback()).allowsHitTesting(model.powerActionReady)
        .contextMenu {
            Button(L("Gửi lệnh bật loa", "Send power-on command")) { model.forcePower(true) }.disabled(!canAct)
            Button(L("Gửi lệnh tắt loa", "Send power-off command")) { model.forcePower(false) }.disabled(!canAct)
        }
        .help(L("Nguồn và kết nối Mac là hai trạng thái riêng. Bấm chuột phải để chọn lệnh bật/tắt nếu trạng thái chưa rõ.", "Power and Mac connection are separate states. Right-click to send an explicit power command if uncertain."))
    }

    private var pairedContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                heading(L("Thiết bị đã ghép đôi", "Paired devices"), "link")
                Spacer()
                Button {
                    if model.scanning { model.stopScan() } else { model.scan() }
                } label: { Image(systemName: model.scanning ? "stop.circle" : "arrow.clockwise") }
                .buttonStyle(PressFeedback())
                .disabled(model.working || model.actionCooling || !model.ready)
                .help(L("Quét hoặc dừng quét", "Start or stop scan"))
            }
            if model.classic.isEmpty && model.otherAudio.isEmpty {
                Text(L("Chưa thấy loa UE đã ghép đôi.", "No paired UE speakers found.")).font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(model.classic) { d in
                            PairedSpeakerRow(speaker: d, isSelected: d.id == model.classicSelected, connected: model.isConnected(d), isBusy: model.working) {
                                model.selectClassic(d)
                            }
                        }
                        ForEach(model.otherAudio) { d in
                            HStack(spacing: 7) { Image(systemName: "hifispeaker"); Circle().fill(model.isConnected(d) ? green : Color.gray).frame(width: 6, height: 6); Text(d.name).lineLimit(1); Spacer() }.font(.system(size: 12)).foregroundStyle(muted).padding(.horizontal, 9).padding(.vertical, 7).help(L("Loa Bluetooth thường; không hỗ trợ giao thức UE", "Other Bluetooth speaker; UE protocol not supported"))
                        }
                    }
                }.frame(maxHeight: 100)
            }
        }
    }
    private var pairedPanel: some View { pairedContent.card() }

    private var infoPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading(L("Thông tin thiết bị", "Device information"), "info.circle"); Divider()
            info("BLE", model.linkedID == nil ? L("Chưa xác minh", "Not verified") : L("Đã lưu liên kết", "Link saved"), icon: "antenna.radiowaves.left.and.right")
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "link").frame(width: 15).foregroundStyle(.secondary)
                Text("Classic").fixedSize(); Spacer(minLength: 4)
                if model.activeClassic != nil && !connected {
                    Button { model.connectClassic() } label: { classicStatusLabel }
                        .buttonStyle(PressFeedback()).disabled(!canAct)
                        .help(L("Bấm trạng thái để kết nối Classic", "Click status to connect Classic"))
                        .accessibilityLabel(model.powerStatus + L(" · Kết nối", " · Connect"))
                } else { classicStatusLabel }
            }.font(.system(size: 12))
            Divider()
            info("MAC", model.activeClassic?.id.uppercased().replacingOccurrences(of: "-", with: ":") ?? "—", icon: "number")
            Divider()
            pairedContent
            Spacer(minLength: 0)
        }.card()
    }
    private var classicStatusLabel: some View {
        HStack(spacing: 4) {
            Circle().fill(connected ? green : model.powerEvidence == .onRequested || model.wakeSent ? Color.orange : Color.gray).frame(width: 6, height: 6)
            Text(model.activeClassic == nil ? L("Chưa chọn", "Not selected") : model.powerStatus)
                .foregroundStyle(connected ? green : muted).lineLimit(1).minimumScaleFactor(0.65)
        }
    }

    private var quickPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            heading(L("Tác vụ nhanh", "Quick actions"), "bolt"); Divider()
            HStack(spacing: 8) {
                Label(L("Tự động kết nối", "Auto-connect"), systemImage: "link"); Spacer()
                Toggle(L("Tự động kết nối", "Auto-connect"), isOn: $model.autoConnect).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.font(.system(size: 11))
            Divider()
            HStack(spacing: 8) {
                Label(L("Khởi động cùng hệ thống", "Launch at login"), systemImage: "power")
                Spacer(minLength: 4)
                Toggle(L("Khởi động cùng hệ thống", "Launch at login"), isOn: Binding(get: { startupPreferences.requested }, set: { startupPreferences.setLoginItem($0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.font(.system(size: 11))
                .help(L("Mở UE Boom Control khi đăng nhập macOS.", "Open UE Boom Control when you sign in to macOS."))
            if startupPreferences.status == .requiresApproval {
                Button(L("Cho phép trong Login Items", "Allow in Login Items")) { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.plain).font(.caption2).foregroundStyle(violet)
            }
            if !startupPreferences.message.isEmpty {
                Text(startupPreferences.message).font(.caption2).foregroundStyle(.orange).lineLimit(1)
                    .help(startupPreferences.message)
            }
            Divider()
            HStack(spacing: 8) {
                Label(L("Ẩn khi khởi động", "Start hidden"), systemImage: "eye.slash")
                Spacer(minLength: 4)
                Toggle(L("Ẩn khi khởi động", "Start hidden"), isOn: $startHidden)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.font(.system(size: 11))
                .help(L("Ẩn cửa sổ khi mở app; mở lại từ Spotlight, Finder, Dock hoặc thanh menu nếu đang bật.", "Hide the window on launch; reopen via Spotlight, Finder, Dock or the menu bar if enabled."))
            Divider()
            soundRow
            Divider()
            timerRow
            Divider()
            HStack(spacing: 6) {
                Label(L("Loa đọc mức pin", "Speak battery level"), systemImage: "speaker.wave.2")
                Spacer(minLength: 4)
                Button(L("Đọc", "Read")) { model.announceBattery() }.buttonStyle(PressFeedback()).foregroundStyle(violet).disabled(!canAct)
            }.font(.system(size: 12)).frame(height: 19)
            Spacer(minLength: 0)
        }.card()
    }

    private var soundRow: some View {
        HStack(spacing: 6) {
            Label(L("Âm báo bật/tắt", "Power sounds"), systemImage: "bell")
            Spacer(minLength: 4)
            Menu {
                Button(L("Bật âm báo", "Enable sounds")) { model.setSpeakerSound(true) }
                Button(L("Tắt âm báo", "Disable sounds")) { model.setSpeakerSound(false) }
            } label: { Text(SoundCommandPlan.label(model.soundRequest)).font(.system(size: 11)).foregroundStyle(violet) }
                // Queue a user request behind an active transaction instead of dimming the menu.
                .menuStyle(.borderlessButton).fixedSize()
                .disabled(!model.ready || model.activeClassic == nil)
                .transaction { $0.animation = nil }
        }.font(.system(size: 12)).help(L("Âm báo của loa qua RFCOMM. Chưa có lệnh đọc lại đã xác minh cho BOOM 3. Đã gửi là lệnh gần nhất, không phải trạng thái thật. Bật sẽ tự phát thử.", "RFCOMM power sounds. No verified readback for BOOM 3. The label is the last request, not actual state. Enabling also plays a test sound."))
    }

    private var timerRow: some View {
        HStack(spacing: 6) {
            Label(L("Lịch tự động", "Schedules"), systemImage: "timer")
            Spacer(minLength: 4)
            Button { model.advanced = false; model.scheduleOpen.toggle() } label: {
                HStack(spacing: 4) {
                    Text(model.nextTimer.map { $0.action.displayName + " · " + $0.due.formatted(date: .omitted, time: .shortened) } ?? L("Cài đặt", "Settings"))
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Image(systemName: "chevron.right").font(.system(size: 9))
                }
            }.buttonStyle(PressFeedback()).foregroundStyle(violet)
                .popover(isPresented: $model.scheduleOpen, arrowEdge: .bottom) { schedulePanel.preferredColorScheme(.dark) }
        }.font(.system(size: 12)).frame(height: 19)
    }

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                heading(L("Cài đặt", "Settings"), "gearshape"); Spacer()
                Text(appVersionLabel).font(.caption.monospacedDigit()).foregroundStyle(muted).textSelection(.enabled)
                Button { appearanceState.expanded = false; appearanceState.advancedExpanded = false; model.advanced = false } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 17)) }.buttonStyle(PressFeedback()).foregroundStyle(muted)
            }
            Divider()
            HStack {
                Text(L("Ngôn ngữ", "Language")); Spacer()
                Picker("Language", selection: $language) { Text("English").tag("en"); Text("Tiếng Việt").tag("vi") }.labelsHidden().frame(width: 150)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button {
                        appearanceState.expanded.toggle()
                        // Opening the picker only displays bundled small thumbnails.
                    } label: {
                        HStack { Label(L("Màu và phiên bản loa", "Speaker finish"), systemImage: "paintpalette"); Spacer(); Text(selectedFinish.name).foregroundStyle(muted); Image(systemName: appearanceState.expanded ? "chevron.up" : "chevron.down") }.padding(9)
                    }.buttonStyle(PressFeedback()).background(RoundedRectangle(cornerRadius: 8).fill(panel))
                    if appearanceState.expanded { appearanceSettings }
                    speakerSizeSettings
                    menuBarIconSettings
                    dockIconSettings
                    advancedSettings
                    aboutSettings
                }.padding(2)
            }.frame(height: 480)
        }.padding(16).frame(width: 460)
            .background {
                // A lightweight fixed gradient avoids recompositing a large
                // blurred speaker image behind native controls on every poll.
                LinearGradient(colors: [Color(nsColor: chromeColor), SpeakerFinish.color(themeCap).opacity(0.42), Color(white: 0.07)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .tint(violet).environment(\.speakerAccent, violet)
            .transaction { $0.animation = nil }
            .onDisappear { appearanceState.expanded = false; appearanceState.advancedExpanded = false }
    }
    private var menuBarIconSettings: some View {
        HStack(spacing: 8) {
            Label(L("Hiện biểu tượng trên thanh menu", "Show menu bar icon"), systemImage: "menubar.rectangle")
            Spacer(minLength: 4)
            Toggle(L("Hiện biểu tượng trên thanh menu", "Show menu bar icon"), isOn: $showMenuBarIcon)
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(panel))
            .help(L("Ẩn hoặc hiện biểu tượng UE Boom Control trên thanh menu macOS. Không ảnh hưởng Dock hay kết nối loa.", "Show or hide UE Boom Control in the macOS menu bar. Does not affect the Dock or speaker connection."))
    }
    private var dockIconSettings: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Label(L("Ẩn biểu tượng Dock", "Hide Dock icon"), systemImage: "dock.rectangle")
                Spacer(minLength: 4)
                Toggle(L("Ẩn biểu tượng Dock", "Hide Dock icon"), isOn: $hideDockIcon)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            Text(L("App vẫn chạy nền; mở lại bằng Spotlight hoặc Finder. Có thể ẩn cả biểu tượng thanh menu.", "The app keeps running; reopen via Spotlight or Finder. The menu bar icon may also be hidden."))
                .font(.caption2).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(panel))
    }
    private var advancedSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { appearanceState.advancedExpanded.toggle() } label: {
                HStack {
                    Label(L("Cài đặt nâng cao", "Advanced settings"), systemImage: "slider.horizontal.3")
                    Spacer()
                    Image(systemName: appearanceState.advancedExpanded ? "chevron.up" : "chevron.down")
                }.padding(9)
            }.buttonStyle(PressFeedback()).background(RoundedRectangle(cornerRadius: 8).fill(panel))
            if appearanceState.advancedExpanded || (captureMode && captureArg("--page") == "settings-advanced") {
                bluetoothSettings
                diagnosticsSettings
            }
        }
    }
    private var speakerSizeSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L("Kích thước ảnh loa", "Speaker image size"), systemImage: "arrow.up.left.and.arrow.down.right")
                Spacer()
                Text("\(speakerImagePercent)%").monospacedDigit().foregroundStyle(muted)
            }
            Picker(L("Kích thước ảnh loa", "Speaker image size"), selection: $speakerImageSize) {
                ForEach(SpeakerImageSizing.options, id: \.self) { percent in
                    Text("\(percent)%").tag(percent)
                }
            }.pickerStyle(.segmented).labelsHidden()
            Text(L("Thay đổi ngay; ảnh giữ đúng tỷ lệ. Kích thước lớn mở rộng cửa sổ theo chiều dọc.", "Applies immediately; preserves aspect ratio. Larger sizes extend the window vertically."))
                .font(.caption2).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(panel))
    }
    private var appVersionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "v\(version) (\(build))"
    }
    private var aboutSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(L("Giới thiệu", "About"), "info.circle")
            Divider()
            HStack {
                Text("UE Boom Control").fontWeight(.semibold)
                Spacer()
                Text(appVersionLabel).monospacedDigit().foregroundStyle(muted).textSelection(.enabled)
            }
            HStack {
                Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                Spacer()
                Link(destination: URL(string: "https://github.com/trisanghy")!) {
                    HStack(spacing: 5) {
                        Text("github.com/trisanghy")
                        Image(systemName: "arrow.up.right").font(.caption2)
                    }
                }.foregroundStyle(violet)
            }
            HStack {
                Label(L("Trang chủ", "Website"), systemImage: "globe")
                Spacer()
                Link(destination: URL(string: "https://trisanghy.github.io/")!) {
                    HStack(spacing: 5) {
                        Text("trisanghy.github.io")
                        Image(systemName: "arrow.up.right").font(.caption2)
                    }
                }.foregroundStyle(violet)
            }
        }.font(.system(size: 12)).padding(9).background(RoundedRectangle(cornerRadius: 8).fill(panel))
    }
    private var appearanceSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading(L("Màu và phiên bản loa", "Speaker finish"), "paintpalette")
            Text(L("20 ảnh PNG đã duyệt. Ảnh nhỏ có sẵn trong app. Mở app chỉ tải ảnh gốc nếu chưa có trên máy; đổi mẫu tải ảnh mới và xóa ảnh gốc cũ sau khi lưu thành công. Ảnh AI chỉ là minh họa.", "20 approved transparent PNGs. Thumbnails are bundled. On launch, the original is downloaded only if missing on disk; switching finishes replaces the old original after a successful save. AI imagery is illustrative."))
                .font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L("Nhập ảnh loa thật…", "Import real speaker photo…")) { importSpeakerPhoto() }.buttonStyle(.bordered)
                if appearanceState.loadedSpeakerPhoto != nil { Button(L("Dùng hình dựng", "Use render")) { chooseFinish(selectedFinish) }.buttonStyle(.borderless) }
            }
            Button(L("Tải lại ảnh đã chọn", "Retry selected image")) { appearanceState.loadProduct(selectedFinish.id, retry: true) }.buttonStyle(.borderless)
            if !appearanceState.photoMessage.isEmpty { Text(appearanceState.photoMessage).font(.caption).foregroundStyle(muted) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(SpeakerFinish.ordered) { finish in
                    Button { chooseFinish(finish) } label: {
                        VStack(spacing: 2) {
                            ProductPhotoPreview(image: ApprovedSpeakerArt.thumbnail(finish.id)).frame(width: 64,height: 85)
                            Text(finish.name).font(.system(size: 9, weight: .medium)).lineLimit(2).multilineTextAlignment(.center).frame(height: 24)
                            Text(appearanceState.failedPhotos.contains(finish.id) ? L("Lỗi tải ảnh lớn", "Full image unavailable") : L("Ảnh đã duyệt", "Approved art")).font(.system(size: 8)).foregroundStyle(muted)
                        }.frame(maxWidth: .infinity).padding(4)
                            .background(RoundedRectangle(cornerRadius: 7).fill(violet.opacity(finish.id == selectedFinish.id && appearanceState.loadedSpeakerPhoto == nil ? 0.23 : 0.04)))

                    }.buttonStyle(PressFeedback()).accessibilityLabel(finish.name)
                }
            }
            Link(L("Tham khảo myBOOM Studio chính thức", "Official myBOOM Studio reference"), destination: URL(string: "https://news.logitech.com/press-releases/news-details/2019/Personalize-Your-Ultimate-Ears-Speaker-with-myBOOM-Studio/default.aspx")!)
                .font(.caption)
        }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(panel))
    }
    private var schedulePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                heading(L("Lịch tự động", "Schedules"), "calendar.badge.clock"); Spacer()
                Button { model.scheduleOpen = false } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 17)) }.buttonStyle(PressFeedback()).foregroundStyle(muted)
            }
            Divider()
            ScrollView { timerSettings.padding(2) }.frame(height: 460)
        }.padding(16).frame(width: 480).background(themedBackground).tint(violet).environment(\.speakerAccent, violet)
    }
    private var timerSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Loa: ", "Speaker: ") + (model.activeClassic?.name ?? L("Chưa chọn", "Not selected"))).font(.caption).foregroundStyle(muted)
                Spacer()
                Text(L("\(model.schedules.filter { $0.enabled }.count) đang bật", "\(model.schedules.filter { $0.enabled }.count) enabled")).font(.caption).foregroundStyle(muted)
            }
            scheduleEditor
            Divider()
            HStack { Text(L("Lịch đã lưu", "Saved schedules")).fontWeight(.semibold); Spacer(); Text(L("\(model.schedules.count) lịch", "\(model.schedules.count) schedules")).foregroundStyle(muted) }
            if model.schedules.isEmpty { Text(L("Chưa có lịch. Thêm lịch ở trên để bắt đầu.", "No schedules yet. Add one above.")).foregroundStyle(muted).padding(.vertical, 8) }
            ForEach(model.schedules.sorted { $0.due < $1.due }) { job in scheduleRow(job) }
            Text(L("Giữ app mở và Mac thức. Lịch lưu qua lần mở lại; quá 5 phút sẽ bỏ qua lượt cũ. Lịch âm lượng loa dùng RFCOMM trực tiếp; lịch âm lượng Mac dùng đầu ra hệ thống hiện tại, kể cả Bluetooth. Lịch Mac cũ cũng theo đầu ra hiện tại. Phát, Tạm dừng và Phát / tạm dừng chỉ chạy khi loa đã chọn là đầu ra mặc định.", "Keep the app open and Mac awake. Schedules persist; missed runs older than five minutes are skipped. Speaker volume uses direct RFCOMM; Mac volume uses the current system output, including Bluetooth. Play, Pause and Play/Pause require the selected speaker as the default output.")).font(.caption2).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 12))
    }
    private var scheduleEditor: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack { Text(model.editingSchedule == nil ? L("Thêm lịch", "Add schedule") : L("Sửa lịch", "Edit schedule")).font(.system(size: 14, weight: .semibold)); Spacer(); if model.editingSchedule != nil { Button(L("Hủy sửa", "Cancel edit")) { model.resetScheduleDraft() }.buttonStyle(.borderless) } }
            HStack {
                Label(L("Hành động", "Action"), systemImage: model.scheduleAction.icon); Spacer()
                Picker(L("Hành động", "Action"), selection: $model.scheduleAction) { ForEach(TimerAction.allCases, id: \.self) { action in Text(action.displayName).tag(action) } }.labelsHidden().frame(width: 218)
            }
            if model.scheduleAction.hasAmount {
                HStack { Text(model.scheduleAction.isSetVolume ? L("Mức âm lượng", "Volume level") : L("Thay đổi (điểm %)", "Change (percentage points)")); Spacer(); Stepper("\(model.scheduleAmount)%", value: $model.scheduleAmount, in: (model.scheduleAction.isSetVolume ? 0 : 1)...100).fixedSize() }
            }
            Divider()
            HStack {
                Label(L("Thời gian", "Time"), systemImage: "clock"); Spacer()
                DatePicker(L("Thời gian", "Time"), selection: $model.timerDraft, displayedComponents: model.scheduleDays.isEmpty ? [.date, .hourAndMinute] : [.hourAndMinute]).labelsHidden().datePickerStyle(.compact)
            }
            HStack(spacing: 5) {
                Text(L("Lặp", "Repeat")).foregroundStyle(muted); Spacer()
                Button(L("Một lần", "Once")) { model.scheduleDays = [] }.buttonStyle(.bordered)
                Button(L("T2–T6", "Mon–Fri")) { model.scheduleDays = Set(2...6) }.buttonStyle(.bordered)
                Button(L("Hằng ngày", "Daily")) { model.scheduleDays = Set(1...7) }.buttonStyle(.bordered)
            }.controlSize(.small)
            HStack(spacing: 5) {
                ForEach([2,3,4,5,6,7,1], id: \.self) { day in
                    Button { if model.scheduleDays.contains(day) { model.scheduleDays.remove(day) } else { model.scheduleDays.insert(day) } } label: {
                        Text(day == 1 ? L("CN", "Sun") : L("T\(day)", ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][day])).font(.system(size: 12, weight: .medium)).frame(maxWidth: .infinity).frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 6).fill(model.scheduleDays.contains(day) ? violet.opacity(0.8) : Color.white.opacity(0.06)))
                    }.buttonStyle(PressFeedback()).accessibilityLabel(day == 1 ? L("Chủ nhật", "Sunday") : L("Thứ \(day)", ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day]))
                }
            }
            if model.scheduleDays.isEmpty {
                HStack { Text(L("Hẹn nhanh", "Quick timer")); Spacer(); Menu(L("Chọn thời lượng", "Choose duration")) { ForEach([15,30,60,120,180,360,720,1440,2880,4320,10080], id: \.self) { minutes in Button(minutes < 60 ? L("\(minutes) phút", "\(minutes) min") : minutes < 1440 ? L("\(minutes / 60) giờ", "\(minutes / 60) h") : L("\(minutes / 1440) ngày", "\(minutes / 1440) d")) { model.timerDraft = Date().addingTimeInterval(Double(minutes * 60)) } } } }
            }
            Button { model.saveSchedule() } label: { Label(model.editingSchedule == nil ? L("Thêm lịch", "Add schedule") : L("Lưu thay đổi", "Save changes"), systemImage: model.editingSchedule == nil ? "plus" : "checkmark").frame(maxWidth: .infinity).padding(.vertical, 4) }.buttonStyle(.borderedProminent).disabled(model.activeClassic == nil && !model.scheduleAction.isMacVolume)
            if !model.scheduleMessage.isEmpty { Text(model.scheduleMessage).font(.caption).foregroundStyle(muted) }
        }.padding(12).background(RoundedRectangle(cornerRadius: 10).fill(panel))
    }
    private func scheduleRow(_ job: ScheduledJob) -> some View {
        HStack(spacing: 10) {
            Image(systemName: job.action.icon).font(.system(size: 15)).foregroundStyle(violet).frame(width: 32, height: 32).background(violet.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(job.action.displayName + (job.action.hasAmount ? " · \(job.amount)%" : "")).fontWeight(.medium)
                Text(job.due.formatted(date: .abbreviated, time: .shortened) + " · " + job.repeatLabel).font(.caption).foregroundStyle(muted)
                Text(job.action.isMacVolume ? L("Đầu ra hiện tại của Mac", "Current Mac output") : job.targetName).font(.caption2).foregroundStyle(muted)
                if let result = job.lastResult { Text(result).font(.caption2).foregroundStyle(muted).lineLimit(2) }
            }
            Spacer(minLength: 4)
            Toggle(L("Bật lịch", "Enable schedule"), isOn: Binding(get: { model.schedules.first { $0.id == job.id }?.enabled ?? false }, set: { model.setScheduleEnabled(job.id, $0) })).labelsHidden().toggleStyle(.switch).controlSize(.small)
            Button { model.editSchedule(job) } label: { Image(systemName: "pencil") }.buttonStyle(PressFeedback()).disabled(!job.action.isMacVolume && job.target != model.classicSelected).help(L("Sửa lịch", "Edit schedule"))
            Button { model.removeSchedule(job.id) } label: { Image(systemName: "trash") }.buttonStyle(PressFeedback()).foregroundStyle(muted).help(L("Xóa lịch", "Delete schedule"))
        }.padding(9).background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
    }
    private var bluetoothSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Bluetooth", "antenna.radiowaves.left.and.right")
            Divider()
            Text(L("MAC Bluetooth của Mac đã ghép đôi", "Paired Mac Bluetooth address")).font(.caption).foregroundStyle(muted)
            HStack(spacing: 8) {
                TextField(L("MAC của Mac", "Mac Bluetooth address"), text: $model.mac).textFieldStyle(.roundedBorder).font(.system(.caption, design: .monospaced))
                Button(L("Lấy từ Mac", "Get from Mac")) { model.autoMAC() }.frame(width: 104)
            }.disabled(model.working)
            Divider()
            HStack { Text(L("Hiện mọi thiết bị BLE", "Show all BLE devices")); Spacer(); Toggle(L("Hiện mọi thiết bị BLE", "Show all BLE devices"), isOn: $model.showAll).labelsHidden().toggleStyle(.switch).controlSize(.small) }
            blePicker
            bleActions
            Text(L("Chỉ xác minh BLE của loa đang chọn. Âm báo RFCOMM còn thử nghiệm.", "Verify BLE only for the selected speaker. RFCOMM power sounds are experimental.")).font(.caption2).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 12)).controlSize(.regular).card().fixedSize(horizontal: false, vertical: true)
    }
    private var diagnosticsSettings: some View {
        VStack(alignment: .leading, spacing: 9) {
            heading(L("Chẩn đoán & quyền", "Diagnostics & permissions"), "wrench.and.screwdriver")
            Divider()
            Toggle(L("Nhật ký chẩn đoán", "Diagnostic logging"), isOn: $model.diagnosticsEnabled).toggleStyle(.switch).tint(violet)
            Text(L("Mặc định tắt mỗi lần mở app. Bật khi cần kiểm tra lỗi; tắt sẽ xóa nhật ký trong bộ nhớ.", "Off at every launch. Enable for troubleshooting; disabling clears the in-memory log.")).font(.caption2).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            if model.diagnosticsEnabled {
                HStack { Text(L("Nhật ký Bluetooth / Media", "Bluetooth / media log")); Spacer(); Button(L("Sao chép", "Copy")) { model.copyLog() }.frame(width: 104).disabled(model.logs.isEmpty) }
            }
            Divider()
            HStack { Text(L("Thao tác hiện tại", "Current operation")); Spacer(); Button(L("Hủy", "Cancel")) { model.cancelCurrent() }.frame(width: 104).disabled(!model.busy && !model.scanning && !model.classicBusy) }
            Divider()
            HStack { Text(L("Điều khiển media", "Media control")); Spacer(); Button(L("Kiểm tra", "Check")) { media.checkHelper() }.frame(width: 104) }
            Text(media.helperStatus).font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            Text(model.status).font(.caption2).foregroundStyle(muted).lineLimit(3, reservesSpace: true).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            Text(media.message + L("\nLoa: ", "\nSpeaker: ") + speakerVolume.message + "\nMac: " + macVolume.message).font(.caption2).foregroundStyle(muted).lineLimit(7, reservesSpace: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.font(.system(size: 12)).controlSize(.regular).card().fixedSize(horizontal: false, vertical: true)
    }

    private var blePicker: some View {
        Picker("BLE", selection: Binding<UUID?>(get: { model.selected }, set: { id in if let d = model.devices.first(where: { $0.id == id }) { model.select(d) } else { model.selected = nil } })) { Text(L("Chọn BLE", "Select BLE")).tag(nil as UUID?); ForEach(model.visible) { d in Text(d.name + (d.rssi.map { " · \($0) dBm" } ?? "") + " · " + String(d.id.uuidString.prefix(8))).tag(Optional(d.id)) } }.disabled(model.working)
    }

    private var bleActions: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Button { model.verifyLink() } label: { Text(L("Xác minh BLE", "Verify BLE")).frame(maxWidth: .infinity) }.disabled(model.working || model.selected == nil || model.activeClassic == nil || !model.ready)
                Button { UserDefaults.standard.removeObject(forKey: "verifiedBLE." + model.classicSelected); model.selected = nil; model.battery = nil; model.say(L("Đã bỏ liên kết BLE.", "BLE link removed.")) } label: { Text(L("Bỏ liên kết", "Unlink")).frame(maxWidth: .infinity) }.disabled(model.working || model.activeClassic == nil)
            }
            HStack { Text(L("Cài đặt hệ thống", "System Settings")); Spacer(); Button("Bluetooth macOS") { if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) } } }
        }.buttonStyle(.bordered)
    }

    private func mediaKey(_ icon: String, _ title: String, _ code: Int, primary: Bool = false) -> some View {
        Button { media.send(code) } label: {
            Image(systemName: icon).font(.system(size: primary ? 18 : 15, weight: .semibold))
                .frame(width: primary ? 42 : 34, height: primary ? 42 : 34)
                .background(Circle().fill(primary ? violet.opacity(0.85) : Color.white.opacity(0.06)))
        }.buttonStyle(PressFeedback()).help(title).accessibilityLabel(title)
    }
    private func volumeGroup(_ title: String, controller: any VolumeBarControl, left: Bool) -> some View {
        VStack(alignment: left ? .leading : .trailing, spacing: 3) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(muted)
                Text(left ? L("· trực tiếp", "· direct") : "· " + controller.endpointName).font(.system(size: 9)).foregroundStyle(muted.opacity(0.7)).lineLimit(1).truncationMode(.tail)
            }
            HStack(spacing: 5) {
                Button { controller.toggleMute() } label: {
                    Image(systemName: controller.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 13)).frame(width: 22, height: 23)
                }.buttonStyle(PressFeedback()).disabled(!controller.canMute).help(L("Tắt / bật tiếng ", "Mute / unmute ") + title)
                Slider(value: Binding(get: { controller.volume }, set: { controller.changeVolume($0) }), in: 0...1, onEditingChanged: { controller.editing($0) })
                    .controlSize(.small).frame(width: 112).disabled(!controller.canVolume)
                Text(controller.percent).font(.system(size: 11)).monospacedDigit().frame(width: 34, alignment: .trailing)
            }
        }.frame(width: 218, alignment: left ? .leading : .trailing)
            .help(controller.endpointName + " · " + controller.message + (left ? L(" · Âm lượng vật lý của loa, xác nhận qua RFCOMM.", " · Physical speaker volume, verified via RFCOMM.") : L(" · Đồng bộ Control Center, không tự đổi đầu ra. Nếu BOOM đang phát thì hai mức có thể đồng bộ.", " · Syncs with Control Center, does not change output. Both levels may synchronize when BOOM is active.")))
    }
    private var mediaPanel: some View {
        VStack(spacing: 6) {
            VStack(spacing: 2) {
                Text(media.nowPlaying?.title ?? media.nowPlayingStatus)
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    .help(media.nowPlaying?.title ?? media.nowPlayingStatus)
                if let track = media.nowPlaying, !track.artist.isEmpty {
                    Text(track.artist).font(.system(size: 10)).foregroundStyle(muted).lineLimit(1)
                }
            }.frame(height: 31).frame(maxWidth: .infinity)
            HStack(spacing: 0) {
                volumeGroup(L("Âm lượng loa", "Speaker volume"), controller: speakerVolume, left: true)
                Spacer(minLength: 8)
                HStack(spacing: 10) {
                    mediaKey("backward.end.fill", L("Bài trước", "Previous track"), 18)
                    mediaKey(media.nowPlaying?.playing == true ? "pause.fill" : "play.fill", L("Phát / Tạm dừng", "Play / Pause"), 16, primary: true)
                    mediaKey("forward.end.fill", L("Bài tiếp", "Next track"), 17)
                }.foregroundStyle(Color.white)
                Spacer(minLength: 8)
                volumeGroup(L("Âm lượng Mac", "Mac volume"), controller: macVolume, left: false)
            }.frame(height: 48)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let track = media.nowPlaying
                let position = media.seekDraft ?? track?.position()
                HStack(spacing: 8) {
                    Text(NowPlayingSnapshot.clock(position)).frame(width: 52, alignment: .leading)
                    if let duration = track?.duration, track?.elapsed != nil {
                        GeometryReader { geometry in
                            let width = max(1, geometry.size.width - 14)
                            let fraction = min(1, max(0, (position ?? 0) / duration))
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                                Capsule().fill(violet).frame(width: max(0, width * fraction + 7), height: 4)
                                Circle().fill(Color.white).frame(width: 14, height: 14).offset(x: width * fraction)
                            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                                    .onChanged { event in
                                        guard media.canSeek else { return }
                                        media.editSeek(true)
                                        media.changeSeek(min(1, max(0, (event.location.x - 7) / width)) * duration)
                                    }
                                    .onEnded { event in
                                        if media.canSeek { media.changeSeek(min(1, max(0, (event.location.x - 7) / width)) * duration) }
                                        media.editSeek(false)
                                    })
                        }.frame(height: 18).opacity(media.canSeek ? 1 : 0.55)
                            .accessibilityLabel(L("Vị trí phát", "Playback position"))
                            .accessibilityValue(NowPlayingSnapshot.clock(position))
                            .accessibilityAdjustableAction { direction in
                                switch direction {
                                case .increment: media.seekBy(5)
                                case .decrement: media.seekBy(-5)
                                @unknown default: break
                                }
                            }
                            .help(L("Bấm hoặc kéo để tua; giữ ← / → để tua", "Click or drag to seek; hold ← / → to scrub"))
                    } else {
                        Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                    }
                    Text(NowPlayingSnapshot.clock(track?.duration)).frame(width: 52, alignment: .trailing)
                }.font(.system(size: 10)).monospacedDigit().foregroundStyle(muted).frame(height: 18)
            }
        }.padding(.horizontal, 14).padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [panel.opacity(0.82), Color.white.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .allowsHitTesting(false)
            }
    }

    private func refreshVolumeEndpoints() {
        speakerVolume.configure(model)
        macVolume.refresh()
    }
    @ViewBuilder private var captureContent: some View {
        switch captureArg("--page") ?? "main" {
        case "settings", "settings-advanced": settingsPanel
        case "appearance": appearanceSettings.frame(width: 460)
        case "schedule": schedulePanel
        case "speaker": speakerPanel.frame(width: 347, height: speakerPanelHeight)
        case "device": infoPanel.frame(width: 347, height: rightPanelHeight)
        case "paired": pairedPanel.frame(width: 347, height: 174)
        case "actions": quickPanel.frame(width: 347, height: rightPanelHeight)
        case "media": mediaPanel.frame(width: 706)
        default: dashboard
        }
    }
    var body: some View {
        if captureMode {
            VStack(spacing: 4) { captureContent; Text(L("Ảnh giao diện · dữ liệu minh họa CI", "UI screenshot · CI sample data")).font(.caption2).foregroundStyle(muted) }
                .padding(8).background(themedBackground).preferredColorScheme(.dark).tint(violet).environment(\.speakerAccent, violet).allowsHitTesting(false)
                .environment(\.locale, Locale(identifier: vietnamese ? "vi_VN" : "en_US"))
                .fixedSize()
        } else { dashboard.environment(\.locale, Locale(identifier: language == "vi" ? "vi_VN" : "en_US")) }
    }
    // Explicit capture entry: do not depend on SwiftUI Window scene activation
    // or onAppear/terminate callbacks in the hosted CI runner.
    @MainActor static func captureFromCommandLine() {
        guard let path = captureArg("--output") else { exit(2) }
        fputs("Starting isolated SwiftUI hosting capture\n", stderr)
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.accessory)
        let hosting = NSHostingView(rootView: ContentView())
        hosting.appearance = NSAppearance(named: .darkAqua)
        let size = hosting.fittingSize
        guard size.width.isFinite, size.height.isFinite, size.width > 10, size.height > 10,
              size.width < 4096, size.height < 4096 else { exit(3) }
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        hosting.layoutSubtreeIfNeeded(); hosting.displayIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { exit(3) }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard rep.pixelsWide > 10, rep.pixelsHigh > 10, let png = rep.representation(using: .png, properties: [:]) else { exit(4) }
        let colors = Set((1...8).flatMap { y in (1...8).compactMap { x in rep.colorAt(x: rep.pixelsWide*x/9, y: rep.pixelsHigh*y/9)?.description } })
        guard colors.count > 2 else { exit(6) }
        do { try png.write(to: URL(fileURLWithPath: path), options: .atomic); window.orderOut(nil); exit(0) } catch { fputs("\(error)\n", stderr); exit(5) }
    }
    private var dashboard: some View {
        VStack(spacing: 0) {
            headerPanel
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    speakerPanel.frame(width: 347, height: speakerPanelHeight)
                    VStack(spacing: 12) {
                        infoPanel.frame(width: 347, height: rightPanelHeight)
                        quickPanel.frame(width: 347, height: rightPanelHeight)
                    }
                }
                mediaPanel.frame(width: 706)
            }.padding(16)
        }
        .frame(width: 738)
        .fixedSize(horizontal: true, vertical: true)
        .background(themedBackground.ignoresSafeArea())
        .background(WindowChromeConfigurator(themeColor: chromeColor).frame(width: 0, height: 0).allowsHitTesting(false))
        .preferredColorScheme(.dark).tint(violet)
        .environment(\.speakerAccent, violet)
        .animation(.easeInOut(duration: 0.28), value: selectedFinish.id)
        .animation(.easeInOut(duration: 0.28), value: grayscaleAppearance)
        .onChange(of: grayscaleAppearance) { _ in refreshDockIcon() }
        .onAppear {
            guard !captureMode else { return }
            DispatchQueue.main.async {
                DockVisibilityPolicy.apply(hidden: hideDockIcon)
                StartupWindowPolicy.shared.apply()
                if CBManager.authorization == .notDetermined {
                    NSApp.activate(ignoringOtherApps: true)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    model.startBluetooth()
                }
            }
            startupPreferences.refresh()
            model.pauseMediaBeforePowerOff = { [weak media = media] completion in
                media?.pauseForSpeakerPowerOff(completion: completion) ?? false
            }
            media.report = { [weak model = model] line in model?.log(line) }
            speakerVolume.report = { [weak model = model] line in model?.log(line) }
            macVolume.report = { [weak model = model] line in model?.log(line) }
            macVolume.onBluetoothVolumeWrite = { [weak model = model, weak speakerVolume = speakerVolume] id, uid, name, desired in
                guard let model = model, let speaker = model.activeClassic,
                      Controller.isUE(speaker.name),
                      AudioMatchPolicy.matches(speaker, outputs: [BluetoothAudioOutput(name: name, uid: uid)], paired: model.pairedForVolume) else { return }
                speakerVolume?.syncFromMac(desired, routeGuard: { [weak model] in
                    guard let model = model, model.classicSelected == speaker.id, model.confirmedConnected else { return false }
                    return OutputControl.isDefaultEndpoint(id, uid: uid)
                })
            }
            localMediaKeys.start(media: media, volume: speakerVolume, model: model)
            media.refresh(); media.checkHelper(); media.refreshNowPlaying(); refreshVolumeEndpoints(); refreshSpeakerPhoto()
        }
        .onChange(of: hideDockIcon) { hidden in DockVisibilityPolicy.apply(hidden: hidden) }
        .onChange(of: model.ready) { ready in
            if ready { DockVisibilityPolicy.apply(hidden: hideDockIcon) }
        }
        .onDisappear { localMediaKeys.stop() }
        .onChange(of: appearanceState.productPhotos.keys.sorted()) { _ in refreshDockIcon() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in if !captureMode { startupPreferences.refresh(); media.checkHelper(); media.refreshNowPlaying(); macVolume.refresh() } }
        .onReceive(volumeClock) { now in
            guard !captureMode, NSApp.isActive || now.timeIntervalSince(pollClocks.lastVolumePoll) >= 5 else { return }
            pollClocks.lastVolumePoll = now
            macVolume.refresh()
        }
        .onChange(of: model.classicSelected) { _ in if !captureMode { refreshVolumeEndpoints(); refreshSpeakerPhoto() } }
        // The saved device ID may not change when the paired-device list first
        // arrives. Load its selected artwork once BOOM identification is ready.
        .onChange(of: isBoom3) { detected in
            if !captureMode && detected { refreshSpeakerPhoto() }
        }
        .onChange(of: model.advanced) { opened in
            if !captureMode && !opened { speakerVolume.refresh(); model.pollBatteryIfDue() }
        }
        .onReceive(connectionClock) { now in
            guard !captureMode else { return }
            // Keep the one-second schedule/user-intent tick; only passive
            // endpoint enumeration slows down when the app is inactive.
            let pollDue = NSApp.isActive || model.working || model.powerTransition != nil || now.timeIntervalSince(pollClocks.lastConnectionPoll) >= 5
            if model.ready && pollDue {
                pollClocks.lastConnectionPoll = now
                if !model.working && !model.scanning { model.refreshClassic(quiet: true) }
                else { model.refreshAudioOutputs() }
            }
            // The dedicated volumeClock already refreshes the Mac output.
            speakerVolume.configure(model)
            model.pollQueuedSound()
            model.pollSchedules(media: media, speakerVolume: speakerVolume, macVolume: macVolume)
            // A background RFCOMM read toggles classicBusy and disables native
            // settings controls. Defer only passive reads while editing settings.
            // Connection detection, schedules and queued user writes stay active.
            speakerVolume.refresh(allowPassiveRead: !model.advanced)
            if !model.advanced { model.pollBatteryIfDue() }
        }
        .onReceive(clock) { now in
            guard !captureMode, NSApp.isActive || now.timeIntervalSince(pollClocks.lastMediaPoll) >= 8 else { return }
            pollClocks.lastMediaPoll = now
            media.refresh(); media.refreshNowPlaying()
        }
    }
}
struct UEBoomControlApp: App {
    @NSApplicationDelegateAdaptor(UEBoomApplicationDelegate.self) private var appDelegate
    @AppStorage(menuBarIconKey) private var showMenuBarIcon = true
    var body: some Scene {
        Window("UE Boom Control", id: "main") { ContentView() }.windowResizability(.contentSize)
        MenuBarExtra("UE Boom Control", systemImage: "speaker.wave.2", isInserted: $showMenuBarIcon) { UEBoomMenu() }
    }
}

@main struct UEBoomControlEntry {
    @MainActor static func main() {
        if captureMode { ContentView.captureFromCommandLine() } else { UEBoomControlApp.main() }
    }
}
