import Foundation
import CoreBluetooth

struct ScannedEpdDevice: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int
    let isNrfEpd: Bool
    let peripheral: CBPeripheral
}

final class EpdBleManager: NSObject, ObservableObject {
    @Published var isScanning = false
    @Published var isConnected = false
    @Published var isBusySending = false
    @Published var connectedName: String?
    @Published var mtu: Int = 185
    @Published var rleSupport = false
    @Published var batteryPercent: Int? = nil
    @Published var batteryMillivolts: Int? = nil
    @Published var batteryProbeStatus: String? = nil
    @Published var fastRefreshMode: Int = 1

    static let batteryServiceUUID = CBUUID(string: "180F")
    static let batteryLevelUUID = CBUUID(string: "2A19")
    @Published var lastTransferInfo = "Chưa gửi khung hình"
    @Published var devices: [ScannedEpdDevice] = []
    @Published var bluetoothStateText = "Đang khởi tạo Bluetooth..."

    private var central: CBCentralManager!
    private var activePeripheral: CBPeripheral?
    private var epdChar: CBCharacteristic?
    private var vnSeq: UInt8 = 0
    private var batteryProbeActive = false
    private var batteryProbeReceived = false

    private func millivoltsToPercent(_ mv: Int) -> Int {
        if mv >= 3400 {
            return min(100, max(0, (mv - 3300) * 100 / 900))
        }
        return min(100, max(0, (mv - 2100) * 100 / 900))
    }

    private var desiredPeripheralID: UUID?
    private var autoReconnect = true

    private let lastDeviceKey = "eink_nav_last_ble_uuid"
    private var discoveredMap: [UUID: ScannedEpdDevice] = [:]

    // Busy guard & latest-frame coalescing queue
    private var pendingFrame: (Data, Bool, Int, Bool)?
    private var isSendingLoopActive = false
    private var writeContinuation: CheckedContinuation<Bool, Never>?

    override init() {
        super.init()
        if let saved = UserDefaults.standard.string(forKey: lastDeviceKey),
           let uuid = UUID(uuidString: saved) {
            desiredPeripheralID = uuid
        }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func startScan() {
        guard central.state == .poweredOn else { return }
        discoveredMap.removeAll()
        var seedList: [ScannedEpdDevice] = []
        let connected = central.retrieveConnectedPeripherals(withServices: [EpdCodec.serviceUUID])
        for p in connected {
            let name = (p.name?.isEmpty == false) ? p.name! : "NRF_EPD"
            let d = ScannedEpdDevice(id: p.identifier, name: name, rssi: -45, isNrfEpd: true, peripheral: p)
            discoveredMap[p.identifier] = d
            seedList.append(d)
        }
        if let savedID = desiredPeripheralID, discoveredMap[savedID] == nil,
           let p = central.retrievePeripherals(withIdentifiers: [savedID]).first {
            let name = (p.name?.isEmpty == false) ? p.name! : "NRF_EPD"
            let d = ScannedEpdDevice(id: p.identifier, name: name, rssi: -50, isNrfEpd: true, peripheral: p)
            discoveredMap[p.identifier] = d
            seedList.append(d)
        }
        devices = seedList.sorted {
            if $0.isNrfEpd != $1.isNrfEpd { return $0.isNrfEpd }
            return $0.rssi > $1.rssi
        }
        isScanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
            self?.stopScan()
        }
    }

    func readBatteryManually() {
        guard isConnected, let p = activePeripheral, let ch = epdChar else {
            batteryProbeStatus = "Chưa kết nối thẻ"
            return
        }
        batteryProbeStatus = "Đang đọc pin..."
        batteryProbeActive = true
        batteryProbeReceived = false
        if let batSvc = p.services?.first(where: { $0.uuid == EpdBleManager.batteryServiceUUID }),
           let batCh = batSvc.characteristics?.first(where: { $0.uuid == EpdBleManager.batteryLevelUUID }) {
            p.readValue(for: batCh)
        }
        func attemptProbe(_ index: Int) {
            guard isConnected, let active = activePeripheral, let activeCh = epdChar else {
                batteryProbeActive = false
                return
            }
            if batteryPercent != nil || batteryProbeReceived {
                batteryProbeActive = false
                return
            }
            if index > 3 {
                batteryProbeActive = false
                if batteryPercent == nil {
                    batteryProbeStatus = "FW không trả lời pin (3/3)"
                }
                return
            }
            vnSeq &+= 1
            let probe = Data([0xEA, 0x56, 0x4E, 0x17, vnSeq])
            active.writeValue(probe, for: activeCh, type: .withResponse)
            if index > 1 {
                batteryProbeStatus = "Thử lại đọc pin (\(index)/3)..."
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.45) { [weak self] in
                attemptProbe(index + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
            attemptProbe(1)
        }
    }

    func stopScan() {
        guard isScanning else { return }
        central.stopScan()
        isScanning = false
    }

    func connect(device: ScannedEpdDevice) {
        stopScan()
        autoReconnect = true
        desiredPeripheralID = device.id
        UserDefaults.standard.set(device.id.uuidString, forKey: lastDeviceKey)
        activePeripheral = device.peripheral
        activePeripheral?.delegate = self
        central.connect(device.peripheral, options: nil)
    }

    func reconnectLastKnownIfPossible() {
        guard central.state == .poweredOn, autoReconnect, let uuid = desiredPeripheralID else { return }
        let known = central.retrievePeripherals(withIdentifiers: [uuid])
        if let p = known.first {
            activePeripheral = p
            p.delegate = self
            central.connect(p, options: nil)
        }
    }

    func disconnect() {
        autoReconnect = false
        desiredPeripheralID = nil
        if let p = activePeripheral {
            central.cancelPeripheralConnection(p)
        }
        activePeripheral = nil
        epdChar = nil
        isConnected = false
        isBusySending = false
        batteryPercent = nil
        batteryMillivolts = nil
        batteryProbeStatus = nil
        connectedName = nil
        hasInitializedEpdInSession = false
        lastDisplayedBwPlane = nil
        lastWasHardwareFull = false
        lutLoadedMode = -1
        lutLoadedVcom = 0
        mode0Streak = 0
        redBypassConfigured = false
    }

    func enqueueBwFrame(_ bwPlane: Data, fullRefresh: Bool, renderMs: Int = 0, hardwareFull: Bool = false) {
        guard isConnected, epdChar != nil else { return }
        let prevFull = pendingFrame?.1 ?? false
        let prevHwFull = pendingFrame?.3 ?? false
        pendingFrame = (bwPlane, fullRefresh || prevFull, renderMs, hardwareFull || prevHwFull)
        if !isSendingLoopActive {
            isSendingLoopActive = true
            Task { @MainActor in
                await self.drainQueue()
            }
        }
    }

    func enqueueBwrFrame(bwPlane: Data, redPlane: Data, renderMs: Int = 0) {
        guard isConnected, epdChar != nil else { return }
        Task { @MainActor in
            await self.sendBwrFrameNow(bwPlane: bwPlane, redPlane: redPlane, renderMs: renderMs)
        }
    }

    @MainActor
    private func sendBwrFrameNow(bwPlane: Data, redPlane: Data, renderMs: Int = 0) async {
        guard isConnected, let p = activePeripheral, let ch = epdChar else { return }
        isBusySending = true
        defer { isBusySending = false }
        let t0 = Date()
        let effectiveMtu = min(mtu, max(20, p.maximumWriteValueLength(for: .withoutResponse)))

        if lastWasHardwareFull {
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x12]), to: p, char: ch, withResponse: true)
            try? await Task.sleep(nanoseconds: 140_000_000)
        }
        _ = await writeAndWait(Data([EpdCodec.cmdInit]), to: p, char: ch, withResponse: true)
        try? await Task.sleep(nanoseconds: 45_000_000)
        hasInitializedEpdInSession = true
        lutLoadedMode = -1
        lutLoadedVcom = 0
        redBypassConfigured = false

        let bwBatch = EpdCodec.buildWriteImagePackets(bwPlane: bwPlane, mtu: effectiveMtu, rleSupport: rleSupport, isBlack: true)
        await sendPacketListReliably(bwBatch.packets, to: p, char: ch)

        let redBatch = EpdCodec.buildWriteImagePackets(bwPlane: redPlane, mtu: effectiveMtu, rleSupport: rleSupport, isBlack: false)
        await sendPacketListReliably(redBatch.packets, to: p, char: ch)

        _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x3C]), to: p, char: ch, withResponse: true)
        _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x05]), to: p, char: ch, withResponse: true)
        _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x21]), to: p, char: ch, withResponse: true)
        _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x00, 0x00]), to: p, char: ch, withResponse: true)

        _ = await writeAndWait(Data([EpdCodec.cmdRefresh]), to: p, char: ch, withResponse: true)
        lastWasHardwareFull = true
        hasInitializedEpdInSession = false
        lastDisplayedBwPlane = nil
        lutLoadedMode = -1
        lutLoadedVcom = 0
        redBypassConfigured = false

        let bleWriteMs = Int(Date().timeIntervalSince(t0) * 1000.0)
        let proto = rleSupport ? "RLE" : "Legacy"
        lastTransferInfo = "BWR 3 màu (\(proto)) · \(bwBatch.wireBytes + redBatch.wireBytes)B | R:\(renderMs) BLE:\(bleWriteMs) EPD:14000ms"
        try? await Task.sleep(nanoseconds: 14_000_000_000)
    }

    func triggerGhostClearFullRefresh() {
        guard isConnected, let p = activePeripheral, let ch = epdChar else { return }
        if let lastBw = lastDisplayedBwPlane {
            lastTransferInfo = "Đang Full Refresh khử bóng mờ B&W..."
            enqueueBwFrame(lastBw, fullRefresh: true, renderMs: 0, hardwareFull: true)
        } else {
            lastTransferInfo = "Đang Full Refresh khử bóng mờ..."
            p.writeValue(Data([EpdCodec.cmdRefresh]), for: ch, type: .withResponse)
        }
    }

    func returnToClockMode(fullRefresh: Bool = false) {
        guard isConnected, let p = activePeripheral, let ch = epdChar else { return }
        let sendSetTime = { [weak self] in
            let ts = UInt32(Date().timeIntervalSince1970)
            let tz = Int8(TimeZone.current.secondsFromGMT() / 3600)
            let cmd = Data([
                EpdCodec.cmdSetTime,
                UInt8((ts >> 24) & 0xFF),
                UInt8((ts >> 16) & 0xFF),
                UInt8((ts >> 8) & 0xFF),
                UInt8(ts & 0xFF),
                UInt8(bitPattern: tz),
                2
            ])
            p.writeValue(cmd, for: ch, type: .withResponse)
            self?.hasInitializedEpdInSession = false
            self?.lastDisplayedBwPlane = nil
            self?.lastWasHardwareFull = false
            self?.lutLoadedMode = -1
            self?.lutLoadedVcom = 0
            self?.mode0Streak = 0
            self?.redBypassConfigured = false
            self?.lastTransferInfo = fullRefresh ? "Đã Full Refresh & về Đồng hồ" : "Đã gửi lệnh về Đồng hồ"
        }
        if fullRefresh {
            p.writeValue(Data([EpdCodec.cmdRefresh]), for: ch, type: .withResponse)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: sendSetTime)
        } else {
            sendSetTime()
        }
    }

    @MainActor
    private func drainQueue() async {
        defer {
            isSendingLoopActive = false
            isBusySending = false
        }
        while let next = pendingFrame {
            pendingFrame = nil
            await sendFrameNow(bwPlane: next.0, fullRefresh: next.1, renderMs: next.2, hardwareFull: next.3)
        }
    }

    private var hasInitializedEpdInSession = false
    private var lastDisplayedBwPlane: Data?
    private var lastWasHardwareFull = false
    private var lutLoadedMode: Int = -1
    private var lutLoadedVcom: UInt8 = 0
    private var mode0Streak: Int = 0
    private var redBypassConfigured = false

    func onRefreshModeChanged() {
        lastDisplayedBwPlane = nil
        lastWasHardwareFull = false
        lutLoadedMode = -1
        lutLoadedVcom = 0
        mode0Streak = 0
    }

    // Modes 0..3 (<5s): 1-phase direct drive, ZERO flash, ZERO invert (identical to Android)
    private func buildDirectNoFlashLut(frames: UInt8) -> [UInt8] {
        var lut = [UInt8](repeating: 0x00, count: 100)
        lut[0] = 0x40
        lut[10] = 0x80
        lut[20] = 0x40
        lut[30] = 0x80
        lut[50] = frames
        return lut
    }

    // Mode 4 (>=5s) & gentle anti-ghosting clear (ZERO red)
    private let hemaCleanBw100: [UInt8] = [
        0x80, 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x80, 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x08, 0x00, 0x00, 0x00, 0x01,
        0x0E, 0x00, 0x00, 0x00, 0x01,
        0x0A, 0x00, 0x00, 0x00, 0x01,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00
    ]

    // Mode 4 (3s): lighter & faster B&W anti-ghosting clear (ZERO red)
    private let hemaClean3s100: [UInt8] = [
        0x80, 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x80, 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x05, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x00, 0x00, 0x00, 0x01,
        0x06, 0x00, 0x00, 0x00, 0x01,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00
    ]

    private func lutForMode(_ mode: Int, forceGentleClean: Bool) -> ([UInt8], UInt64) {
        if mode == 4 { return (hemaCleanBw100, 5_000_000_000) }
        if forceGentleClean { return (hemaCleanBw100, 1_200_000_000) }
        switch mode {
        case 0: return (buildDirectNoFlashLut(frames: 0x08), 320_000_000)
        case 1: return (buildDirectNoFlashLut(frames: 0x0E), 500_000_000)
        case 2: return (buildDirectNoFlashLut(frames: 0x1C), 1_000_000_000)
        default: return (buildDirectNoFlashLut(frames: 0x46), 3_000_000_000)
        }
    }

    @MainActor
    private func triggerHemaLutRefresh(lut: [UInt8], vcom: UInt8, mtu effectiveMtu: Int, loadLut: Bool, to p: CBPeripheral, char ch: CBCharacteristic) async {
        if loadLut {
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x2C]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, vcom]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x03]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x15]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x04]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x41, 0x00, 0x32]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x3A]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x30]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x3B]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x0A]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x32]), to: p, char: ch, withResponse: false)
            let lutPkts = EpdCodec.buildRawSendDataPackets(Data(lut), mtu: effectiveMtu)
            for (idx, pkt) in lutPkts.enumerated() {
                _ = await writeAndWait(pkt, to: p, char: ch, withResponse: idx == lutPkts.count - 1)
            }
        }
        _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x22]), to: p, char: ch, withResponse: false)
        _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0xC7]), to: p, char: ch, withResponse: false)
        _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x20]), to: p, char: ch, withResponse: true)
    }

    @MainActor
    private func sendFrameNow(bwPlane: Data, fullRefresh: Bool, renderMs: Int = 0, hardwareFull: Bool = false) async {
        guard isConnected, let p = activePeripheral, let ch = epdChar else { return }
        isBusySending = true
        let t0 = Date()

        let effectiveMtu = min(mtu, max(20, p.maximumWriteValueLength(for: .withoutResponse)))
        let recoveringFromFull = lastWasHardwareFull
        let effectiveFull = hardwareFull || fullRefresh || !hasInitializedEpdInSession || lastDisplayedBwPlane == nil || recoveringFromFull

        if effectiveFull {
            if recoveringFromFull {
                _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x12]), to: p, char: ch, withResponse: true)
                try? await Task.sleep(nanoseconds: 140_000_000)
            }
            _ = await writeAndWait(Data([EpdCodec.cmdInit]), to: p, char: ch, withResponse: true)
            try? await Task.sleep(nanoseconds: 35_000_000)
            let isFirstInit = !hasInitializedEpdInSession
            hasInitializedEpdInSession = true
            lutLoadedMode = -1
            lutLoadedVcom = 0
            redBypassConfigured = false

            if isFirstInit {
                let allWhite = Data(repeating: 0xFF, count: bwPlane.count)
                let redClearBatch = EpdCodec.buildWriteImagePackets(
                    bwPlane: allWhite,
                    mtu: effectiveMtu,
                    rleSupport: rleSupport,
                    isBlack: false
                )
                await sendPacketListReliably(redClearBatch.packets, to: p, char: ch)
            }

            let batch = EpdCodec.buildWriteImagePackets(
                bwPlane: bwPlane,
                mtu: effectiveMtu,
                rleSupport: rleSupport,
                isBlack: true
            )
            await sendPacketListReliably(batch.packets, to: p, char: ch)

            // Bypass RED RAM as 0 (0x21 = 0x40, 0x00) once per wake session
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x3C]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x80]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x21]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x40, 0x00]), to: p, char: ch, withResponse: true)
            redBypassConfigured = true

            let waitNs: UInt64
            let tag: String
            if hardwareFull {
                _ = await writeAndWait(Data([EpdCodec.cmdRefresh]), to: p, char: ch, withResponse: true)
                lastWasHardwareFull = true
                lutLoadedMode = -1
                lutLoadedVcom = 0
                redBypassConfigured = false
                waitNs = 5_000_000_000
                tag = "Full 0x05"
            } else {
                let useClean = fullRefresh || fastRefreshMode == 4
                let effMode = (recoveringFromFull && fastRefreshMode < 1) ? 1 : fastRefreshMode
                let (lut, dNs) = lutForMode(effMode, forceGentleClean: useClean)
                let vcom: UInt8 = useClean ? 0x36 : (recoveringFromFull ? 0x2E : 0x26)
                let cacheKey = (fastRefreshMode == 4) ? 4 : (useClean ? 99 : effMode)
                await triggerHemaLutRefresh(lut: lut, vcom: vcom, mtu: effectiveMtu, loadLut: true, to: p, char: ch)
                lutLoadedMode = cacheKey
                lutLoadedVcom = vcom
                mode0Streak = 0
                lastWasHardwareFull = false
                waitNs = dNs
                if fastRefreshMode == 4 { tag = "5.0s Refresh màn" }
                else if useClean { tag = "Khử mờ nhẹ" }
                else if recoveringFromFull { tag = "Mở khóa sau Full" }
                else { tag = "Khởi tạo nhanh" }
            }

            lastDisplayedBwPlane = bwPlane
            let bleWriteMs = Int(Date().timeIntervalSince(t0) * 1000.0)
            let waitMs = Int(waitNs / 1_000_000)
            let totalMs = renderMs + bleWriteMs + waitMs
            let proto = rleSupport ? "RLE" : "Legacy"
            lastTransferInfo = "\(tag) (\(proto)) · \(batch.wireBytes)B | R:\(renderMs) BLE:\(bleWriteMs) EPD:\(waitMs) = \(totalMs)ms"
            try? await Task.sleep(nanoseconds: waitNs)
        } else {
            if lastDisplayedBwPlane == bwPlane { return }
            // Panel stays awake: SKIP redundant CMD_INIT (0x01), but ALWAYS reset SSD1680 RAM X/Y pointer to (0,0)
            // so a previously interrupted/dropped BLE frame can NEVER cause circular image wraparound!
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x4E]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x00]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x4F]), to: p, char: ch, withResponse: false)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x00, 0x00]), to: p, char: ch, withResponse: true)
            let batch = EpdCodec.buildWriteImagePackets(
                bwPlane: bwPlane,
                mtu: effectiveMtu,
                rleSupport: rleSupport,
                isBlack: true
            )
            await sendPacketListReliably(batch.packets, to: p, char: ch)

            if !redBypassConfigured {
                _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x3C]), to: p, char: ch, withResponse: false)
                _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x80]), to: p, char: ch, withResponse: false)
                _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x21]), to: p, char: ch, withResponse: false)
                _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x40, 0x00]), to: p, char: ch, withResponse: true)
                redBypassConfigured = true
            }

            let waitNs: UInt64
            let modeTag: String
            switch fastRefreshMode {
            case 0: modeTag = "0.2s"
            case 1: modeTag = "0.5s"
            case 2: modeTag = "1.0s"
            case 3: modeTag = "3.0s"
            default: modeTag = "5.0s Refresh màn"
            }

            let isCleanMode = (fastRefreshMode == 4)
            let needMode0Settle = (fastRefreshMode == 0 && mode0Streak >= 12)
            let effFastMode = needMode0Settle ? 1 : fastRefreshMode
            let vcom: UInt8 = isCleanMode ? 0x36 : 0x26
            let (lut, dNs) = lutForMode(effFastMode, forceGentleClean: isCleanMode)
            let needLutUpload = (lutLoadedMode != effFastMode || lutLoadedVcom != vcom)
            await triggerHemaLutRefresh(lut: lut, vcom: vcom, mtu: effectiveMtu, loadLut: needLutUpload, to: p, char: ch)
            lutLoadedMode = effFastMode
            lutLoadedVcom = vcom
            mode0Streak = (fastRefreshMode == 0 && !needMode0Settle) ? (mode0Streak + 1) : 0
            lastWasHardwareFull = false
            waitNs = dNs

            lastDisplayedBwPlane = bwPlane
            let bleWriteMs = Int(Date().timeIntervalSince(t0) * 1000.0)
            let waitMs = Int(waitNs / 1_000_000)
            let totalMs = renderMs + bleWriteMs + waitMs
            let proto = rleSupport ? "RLE" : "Legacy"
            lastTransferInfo = "Fast[\(modeTag)] (\(proto)) · \(batch.wireBytes)B | R:\(renderMs) BLE:\(bleWriteMs) EPD:\(waitMs) = \(totalMs)ms"
            try? await Task.sleep(nanoseconds: waitNs)
        }
    }

    @MainActor
    private func sendPacketListReliably(_ packets: [Data], to p: CBPeripheral, char: CBCharacteristic) async {
        // Always ACK packet 0 (BEGIN header) & last packet, and cap no-response burst at 5 (< nRF52 6-slot RX queue)
        var noReplyLeft = 5
        for (idx, pkt) in packets.enumerated() {
            let isFirst = (idx == 0)
            let isLast = (idx == packets.count - 1)
            let withResp = isFirst || isLast || noReplyLeft <= 0
            if !withResp && !p.canSendWriteWithoutResponse {
                try? await Task.sleep(nanoseconds: 3_000_000)
            }
            _ = await writeAndWait(pkt, to: p, char: char, withResponse: withResp)
            if withResp {
                noReplyLeft = 5
            } else {
                noReplyLeft -= 1
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
        }
    }

    @MainActor
    private func writeAndWait(_ data: Data, to p: CBPeripheral, char: CBCharacteristic, withResponse: Bool) async -> Bool {
        if !withResponse {
            p.writeValue(data, for: char, type: .withoutResponse)
            return true
        }
        return await withCheckedContinuation { cont in
            self.writeContinuation = cont
            p.writeValue(data, for: char, type: .withResponse)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                if let pending = self?.writeContinuation {
                    self?.writeContinuation = nil
                    pending.resume(returning: false)
                }
            }
        }
    }
}

extension EpdBleManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            bluetoothStateText = "Bluetooth sẵn sàng"
            reconnectLastKnownIfPossible()
        case .poweredOff:
            bluetoothStateText = "Vui lòng bật Bluetooth"
            isConnected = false
        case .unauthorized:
            bluetoothStateText = "Chưa cấp quyền Bluetooth"
        default:
            bluetoothStateText = "Bluetooth đang chờ..."
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        guard !name.isEmpty else { return }
        let isNrf = name.uppercased().hasPrefix("NRF_EPD")
        discoveredMap[peripheral.identifier] = ScannedEpdDevice(
            id: peripheral.identifier,
            name: name,
            rssi: RSSI.intValue,
            isNrfEpd: isNrf,
            peripheral: peripheral
        )
        devices = discoveredMap.values.sorted {
            if $0.isNrfEpd != $1.isNrfEpd { return $0.isNrfEpd }
            return $0.rssi > $1.rssi
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedName = peripheral.name ?? "NRF_EPD"
        peripheral.delegate = self
        peripheral.discoverServices([EpdCodec.serviceUUID, EpdBleManager.batteryServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        isBusySending = false
        batteryPercent = nil
        batteryMillivolts = nil
        batteryProbeStatus = nil
        epdChar = nil
        hasInitializedEpdInSession = false
        lastDisplayedBwPlane = nil
        lastWasHardwareFull = false
        lutLoadedMode = -1
        lutLoadedVcom = 0
        mode0Streak = 0
        redBypassConfigured = false
        if let cont = writeContinuation {
            writeContinuation = nil
            cont.resume(returning: false)
        }
        if autoReconnect {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.reconnectLastKnownIfPossible()
            }
        }
    }
}

extension EpdBleManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let svc = peripheral.services?.first(where: { $0.uuid == EpdCodec.serviceUUID }) {
            peripheral.discoverCharacteristics([EpdCodec.charUUID, EpdCodec.appVerUUID], for: svc)
        }
        if let batSvc = peripheral.services?.first(where: { $0.uuid == EpdBleManager.batteryServiceUUID }) {
            peripheral.discoverCharacteristics([EpdBleManager.batteryLevelUUID], for: batSvc)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if service.uuid == EpdBleManager.batteryServiceUUID {
            if let batCh = service.characteristics?.first(where: { $0.uuid == EpdBleManager.batteryLevelUUID }) {
                peripheral.readValue(for: batCh)
                if batCh.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: batCh)
                }
            }
            return
        }
        guard let ch = service.characteristics?.first(where: { $0.uuid == EpdCodec.charUUID }) else { return }
        epdChar = ch
        isConnected = true
        mtu = max(20, peripheral.maximumWriteValueLength(for: .withoutResponse))
        peripheral.setNotifyValue(true, for: ch)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            peripheral.writeValue(Data([EpdCodec.cmdInit]), for: ch, type: .withResponse)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.60) { [weak self] in
            guard let self = self, self.isConnected else { return }
            self.vnSeq &+= 1
            let probe = Data([0xEA, 0x56, 0x4E, 0x17, self.vnSeq])
            peripheral.writeValue(probe, for: ch, type: .withResponse)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        if characteristic.uuid == EpdBleManager.batteryLevelUUID, let first = data.first {
            batteryPercent = min(100, max(0, Int(first)))
            return
        }
        let bytes = [UInt8](data)
        if bytes.count == 7 &&
            bytes[0] == 0xEA && bytes[1] == 0x56 && bytes[2] == 0x4E &&
            bytes[3] == 0x17 {
            let status = Int(bytes[5])
            let raw = Int(bytes[6])
            batteryProbeReceived = true
            if status == 0 && (5...100).contains(raw) {
                let mv = raw * 100
                let pct = millivoltsToPercent(mv)
                batteryMillivolts = mv
                batteryPercent = pct
                batteryProbeStatus = nil
                lastTransferInfo = String(format: "Pin thẻ: %.1fV (~%d%%)", Double(mv) / 1000.0, pct)
                return
            } else {
                batteryProbeStatus = "VN pin mã \(status) (raw=\(raw))"
                lastTransferInfo = "Phản hồi pin VN: mã \(status), raw=\(raw)"
                return
            }
        }
        if batteryProbeActive && !bytes.isEmpty {
            let hex = bytes.prefix(8).map { String(format: "%02X", $0) }.joined()
            batteryProbeStatus = "RX: \(hex)"
            batteryProbeReceived = true
        }
        guard let text = String(data: data, encoding: .utf8) else { return }
        if (5...12).contains(bytes.count),
           let vRange = text.range(of: #"^v=(\d{3,5})\s*$"#, options: .regularExpression) {
            let digits = text[vRange].filter { $0.isNumber }
            if let mv = Int(digits), (500...10000).contains(mv) {
                let pct = millivoltsToPercent(mv)
                batteryMillivolts = mv
                batteryPercent = pct
                lastTransferInfo = String(format: "Pin thẻ: %.2fV (~%d%%)", Double(mv) / 1000.0, pct)
                return
            }
        }
        if let range = text.range(of: #"mtu=(\d+)"#, options: .regularExpression) {
            let digits = text[range].filter { $0.isNumber }
            if let parsed = Int(digits), parsed >= 20 {
                mtu = parsed
            }
        }
        if let range = text.range(of: #"batt?=(\d{1,3})"#, options: [.regularExpression, .caseInsensitive]) {
            let digits = text[range].filter { $0.isNumber }
            if let parsed = Int(digits), (0...100).contains(parsed) {
                batteryPercent = parsed
            }
        }
        if text.contains("rle=1") {
            rleSupport = true
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let cont = writeContinuation {
            writeContinuation = nil
            cont.resume(returning: error == nil)
        }
    }
}
