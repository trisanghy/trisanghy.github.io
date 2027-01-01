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
    @Published var fastRefreshMode: Int = 1
    @Published var lastTransferInfo = "Chưa gửi khung hình"
    @Published var devices: [ScannedEpdDevice] = []
    @Published var bluetoothStateText = "Đang khởi tạo Bluetooth..."

    private var central: CBCentralManager!
    private var activePeripheral: CBPeripheral?
    private var epdChar: CBCharacteristic?
    private var desiredPeripheralID: UUID?
    private var autoReconnect = true

    private let lastDeviceKey = "eink_nav_last_ble_uuid"
    private var discoveredMap: [UUID: ScannedEpdDevice] = [:]

    // Busy guard & latest-frame coalescing queue
    private var pendingFrame: (Data, Bool)?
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
        devices = []
        isScanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
            self?.stopScan()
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
    }

    func enqueueBwFrame(_ bwPlane: Data, fullRefresh: Bool) {
        guard isConnected, epdChar != nil else { return }
        pendingFrame = (bwPlane, fullRefresh)
        if !isSendingLoopActive {
            isSendingLoopActive = true
            Task { @MainActor in
                await self.drainQueue()
            }
        }
    }

    func returnToClockMode() {
        guard isConnected, let p = activePeripheral, let ch = epdChar else { return }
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
        lastTransferInfo = "Đã gửi lệnh về Đồng hồ"
    }

    @MainActor
    private func drainQueue() async {
        defer {
            isSendingLoopActive = false
            isBusySending = false
        }
        while let next = pendingFrame {
            pendingFrame = nil
            await sendFrameNow(bwPlane: next.0, fullRefresh: next.1)
        }
    }

    private var hasInitializedEpdInSession = false
    private var lastDisplayedBwPlane: Data?

    @MainActor
    private func sendFrameNow(bwPlane: Data, fullRefresh: Bool) async {
        guard isConnected, let p = activePeripheral, let ch = epdChar else { return }
        isBusySending = true
        let t0 = Date()

        let effectiveMtu = min(mtu, max(20, p.maximumWriteValueLength(for: .withoutResponse)))
        let effectiveFull = fullRefresh || fastRefreshMode == 5 || !hasInitializedEpdInSession || lastDisplayedBwPlane == nil

        if effectiveFull {
            _ = await writeAndWait(Data([EpdCodec.cmdInit]), to: p, char: ch, withResponse: true)
            try? await Task.sleep(nanoseconds: 35_000_000)
            hasInitializedEpdInSession = true

            // 1. Clear RED RAM2 (0x26) to all 0xFF FIRST via official CMD_WRITE_IMG (isBlack=false)
            let allWhite = Data(repeating: 0xFF, count: bwPlane.count)
            let redClearBatch = EpdCodec.buildWriteImagePackets(
                bwPlane: allWhite,
                mtu: effectiveMtu,
                rleSupport: rleSupport,
                isBlack: false
            )
            await sendPacketListReliably(redClearBatch.packets, to: p, char: ch)

            // 2. Write B&W image to RAM1 (0x24) SECOND via official CMD_WRITE_IMG (isBlack=true)
            let batch = EpdCodec.buildWriteImagePackets(
                bwPlane: bwPlane,
                mtu: effectiveMtu,
                rleSupport: rleSupport,
                isBlack: true
            )
            await sendPacketListReliably(batch.packets, to: p, char: ch)

            // 3. Official firmware CMD_REFRESH (0x05)
            _ = await writeAndWait(Data([EpdCodec.cmdRefresh]), to: p, char: ch, withResponse: true)

            lastDisplayedBwPlane = bwPlane
            let elapsedMs = Int(Date().timeIntervalSince(t0) * 1000.0)
            let proto = rleSupport ? "RLE" : "Legacy"
            lastTransferInfo = "Full B&W (\(proto)) · \(batch.wireBytes)B (\(elapsedMs)ms)"
            try? await Task.sleep(nanoseconds: 3_200_000_000)
        } else {
            let prevPlane = lastDisplayedBwPlane!

            // 1. Reset X/Y counter and write previous B&W frame to RAM2 (0x26) via official CMD_WRITE_IMG
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x4E]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x00]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x4F]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x00, 0x00]), to: p, char: ch, withResponse: true)
            let prevBatch = EpdCodec.buildWriteImagePackets(
                bwPlane: prevPlane,
                mtu: effectiveMtu,
                rleSupport: rleSupport,
                isBlack: false
            )
            await sendPacketListReliably(prevBatch.packets, to: p, char: ch)

            // 2. Write NEW B&W frame to RAM1 (0x24)
            let batch = EpdCodec.buildWriteImagePackets(
                bwPlane: bwPlane,
                mtu: effectiveMtu,
                rleSupport: rleSupport,
                isBlack: true
            )
            await sendPacketListReliably(batch.packets, to: p, char: ch)

            // 3. Trigger SSD16xx Display Mode 2 Partial Refresh
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x3C]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x80]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x21]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0x00, 0x00]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x22]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendData, 0xFF]), to: p, char: ch, withResponse: true)
            _ = await writeAndWait(Data([EpdCodec.cmdSendCmd, 0x20]), to: p, char: ch, withResponse: true)

            lastDisplayedBwPlane = bwPlane
            let elapsedMs = Int(Date().timeIntervalSince(t0) * 1000.0)
            let proto = rleSupport ? "RLE" : "Legacy"
            let modeTag: String
            let settleNs: UInt64
            switch fastRefreshMode {
            case 0: modeTag = "0.25s"; settleNs = 250_000_000
            case 1: modeTag = "0.35s"; settleNs = 350_000_000
            case 2: modeTag = "0.55s"; settleNs = 550_000_000
            case 3: modeTag = "0.9s";  settleNs = 900_000_000
            case 4: modeTag = "5s";    settleNs = 1_400_000_000
            default: modeTag = "0.35s"; settleNs = 350_000_000
            }
            lastTransferInfo = "Fast[\(modeTag)] (\(proto)) · \(batch.wireBytes)B (\(elapsedMs)ms)"
            try? await Task.sleep(nanoseconds: settleNs)
        }
    }

    @MainActor
    private func sendPacketListReliably(_ packets: [Data], to p: CBPeripheral, char: CBCharacteristic) async {
        var noReplyLeft = 6
        for (idx, pkt) in packets.enumerated() {
            let isLast = (idx == packets.count - 1)
            let withResp = isLast || noReplyLeft <= 0
            _ = await writeAndWait(pkt, to: p, char: char, withResponse: withResp)
            if withResp {
                noReplyLeft = 6
            } else {
                noReplyLeft -= 1
                try? await Task.sleep(nanoseconds: 12_000_000)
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
        peripheral.discoverServices([EpdCodec.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        isBusySending = false
        epdChar = nil
        hasInitializedEpdInSession = false
        lastDisplayedBwPlane = nil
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
        guard let svc = peripheral.services?.first(where: { $0.uuid == EpdCodec.serviceUUID }) else { return }
        peripheral.discoverCharacteristics([EpdCodec.charUUID, EpdCodec.appVerUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let ch = service.characteristics?.first(where: { $0.uuid == EpdCodec.charUUID }) else { return }
        epdChar = ch
        isConnected = true
        mtu = max(20, peripheral.maximumWriteValueLength(for: .withoutResponse))
        peripheral.setNotifyValue(true, for: ch)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            peripheral.writeValue(Data([EpdCodec.cmdInit]), for: ch, type: .withResponse)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, let text = String(data: data, encoding: .utf8) else { return }
        if let range = text.range(of: #"mtu=(\d+)"#, options: .regularExpression) {
            let digits = text[range].filter { $0.isNumber }
            if let parsed = Int(digits), parsed >= 20 {
                mtu = parsed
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
