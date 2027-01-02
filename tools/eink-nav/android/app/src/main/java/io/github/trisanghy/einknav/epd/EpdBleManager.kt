package io.github.trisanghy.einknav.epd

import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.nio.charset.StandardCharsets
import java.util.UUID

data class ScannedEpdDevice(
    val name: String,
    val address: String,
    val rssi: Int,
    val isNrfEpd: Boolean
)

data class BleUiState(
    val isScanning: Boolean = false,
    val isConnected: Boolean = false,
    val isBusySending: Boolean = false,
    val connectedName: String? = null,
    val connectedAddress: String? = null,
    val mtu: Int = 20,
    val rleSupport: Boolean = false,
    val batteryPercent: Int? = null,
    val batteryMillivolts: Int? = null,
    val batteryProbeStatus: String? = null,
    val lastTransferInfo: String = "Chưa gửi khung hình",
    val scanError: String? = null,
    val devices: List<ScannedEpdDevice> = emptyList()
)

@SuppressLint("MissingPermission")
class EpdBleManager(private val context: Context) {
    private val btManager = context.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private val adapter: BluetoothAdapter? get() = btManager.adapter
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private val _state = MutableStateFlow(BleUiState())
    val state: StateFlow<BleUiState> = _state.asStateFlow()

    private val discoveredMap = LinkedHashMap<String, ScannedEpdDevice>()
    private var scanTimeoutJob: Job? = null
    private var gatt: BluetoothGatt? = null
    private var epdChar: BluetoothGattCharacteristic? = null
    private val prefs = context.getSharedPreferences("eink_nav_ble_prefs", Context.MODE_PRIVATE)
    private var desiredAddress: String? = null
    private var autoReconnectEnabled = true

    private val writeMutex = Mutex()
    private var writeAck: CompletableDeferred<Boolean>? = null
    private var mtuAck: CompletableDeferred<Int>? = null
    private var cccdAck: CompletableDeferred<Boolean>? = null

    private data class QueuedFrame(val bwPlane: ByteArray, val fullRefresh: Boolean, val renderMs: Long = 0L, val hardwareFull: Boolean = false)

    @Volatile
    private var pendingFrame: QueuedFrame? = null
    private var isDrainingQueue = false

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            processScanResult(result)
        }

        override fun onBatchScanResults(results: MutableList<ScanResult>) {
            for (r in results) {
                processScanResult(r)
            }
        }

        override fun onScanFailed(errorCode: Int) {
            scanTimeoutJob?.cancel()
            _state.value = _state.value.copy(
                isScanning = false,
                scanError = "Lỗi quét BLE (mã $errorCode) — bấm Quét lại"
            )
        }
    }

    private fun processScanResult(result: ScanResult) {
        val dev = result.device ?: return
        val addr = dev.address ?: return
        val safeDevName = try { dev.name } catch (_: SecurityException) { null }
        val recName = result.scanRecord?.deviceName?.takeIf { it.isNotBlank() }
        val hasEpdService = result.scanRecord?.serviceUuids?.any { it.uuid == EpdCodec.SERVICE_UUID } == true
        val rawName = recName ?: safeDevName?.takeIf { it.isNotBlank() }
        if (rawName == null && !hasEpdService) return
        val lastAddr = prefs.getString("last_addr", null)
        val isLast = lastAddr != null && lastAddr.equals(addr, ignoreCase = true)
        val name = rawName ?: "NRF_EPD (${addr.takeLast(5)})"
        val isNrf = isLast || hasEpdService ||
            name.startsWith("NRF_EPD", ignoreCase = true) ||
            name.startsWith("EINK", ignoreCase = true)
        discoveredMap[addr] = ScannedEpdDevice(
            name = name,
            address = addr,
            rssi = result.rssi,
            isNrfEpd = isNrf
        )
        val sorted = discoveredMap.values.sortedWith(
            compareByDescending<ScannedEpdDevice> { it.isNrfEpd }
                .thenByDescending { it.rssi }
        )
        _state.value = _state.value.copy(devices = sorted, scanError = null)
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                val devName = g.device.name ?: "NRF_EPD"
                prefs.edit()
                    .putString("last_addr", g.device.address)
                    .putString("last_name", devName)
                    .apply()
                _state.value = _state.value.copy(
                    connectedName = devName,
                    connectedAddress = g.device.address
                )
                try { g.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH) } catch (_: Exception) {}
                try {
                    g.setPreferredPhy(
                        BluetoothDevice.PHY_LE_2M_MASK,
                        BluetoothDevice.PHY_LE_2M_MASK,
                        BluetoothDevice.PHY_OPTION_NO_PREFERRED
                    )
                } catch (_: Exception) {}
                g.requestMtu(247)
                g.discoverServices()
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                epdChar = null
                hasInitializedEpdInSession = false
                lastDisplayedBwPlane = null
                lastWasHardwareFull = false
                lutLoadedMode = -1
                lutLoadedVcom = -1
                mode0Streak = 0
                redBypassConfigured = false
                writeAck?.complete(false)
                _state.value = _state.value.copy(
                    isConnected = false,
                    isBusySending = false,
                    batteryPercent = null,
                    batteryMillivolts = null,
                    batteryProbeStatus = null
                )
                g.close()
                if (gatt === g) gatt = null
                val target = desiredAddress
                if (autoReconnectEnabled && target != null) {
                    scope.launch {
                        delay(2500)
                        if (desiredAddress == target && !_state.value.isConnected) {
                            connect(target)
                        }
                    }
                }
            }
        }

        override fun onMtuChanged(g: BluetoothGatt, mtu: Int, status: Int) {
            val usable = (mtu - 3).coerceAtLeast(20)
            try { g.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH) } catch (_: Exception) {}
            try {
                g.setPreferredPhy(
                    BluetoothDevice.PHY_LE_2M_MASK,
                    BluetoothDevice.PHY_LE_2M_MASK,
                    BluetoothDevice.PHY_OPTION_NO_PREFERRED
                )
            } catch (_: Exception) {}
            _state.value = _state.value.copy(mtu = usable)
            mtuAck?.complete(usable)
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS) return
            val svc = g.getService(EpdCodec.SERVICE_UUID) ?: return
            val ch = svc.getCharacteristic(EpdCodec.CHAR_UUID) ?: return
            epdChar = ch
            g.setCharacteristicNotification(ch, true)
            val cccd = ch.getDescriptor(EpdCodec.CCCD_UUID)
            cccdAck = CompletableDeferred()
            if (cccd != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    g.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                } else {
                    @Suppress("DEPRECATION")
                    cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    @Suppress("DEPRECATION")
                    g.writeDescriptor(cccd)
                }
            } else {
                cccdAck?.complete(false)
            }
            _state.value = _state.value.copy(isConnected = true)
            val batChar = g.getService(BATTERY_SERVICE_UUID)?.getCharacteristic(BATTERY_LEVEL_UUID)
            scope.launch {
                withTimeoutOrNull(700L) { cccdAck?.await() }
                delay(180)
                writePacket(byteArrayOf(EpdCodec.CMD_INIT), withResponse = true)
                delay(300)
                val probeSeq = ((++vnSeq) and 0xFF).toByte()
                try {
                    writePacket(
                        byteArrayOf(0xEA.toByte(), 0x56, 0x4E, 0x17, probeSeq),
                        withResponse = true
                    )
                } catch (_: Exception) {}
                if (batChar != null) {
                    delay(260)
                    try { g.readCharacteristic(batChar) } catch (_: Exception) {}
                    try {
                        if ((batChar.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0) {
                            g.setCharacteristicNotification(batChar, true)
                        }
                    } catch (_: Exception) {}
                }
            }
        }

        override fun onDescriptorWrite(g: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (descriptor.uuid == EpdCodec.CCCD_UUID) {
                cccdAck?.complete(status == BluetoothGatt.GATT_SUCCESS)
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS && c.uuid == BATTERY_LEVEL_UUID) {
                @Suppress("DEPRECATION")
                val v = c.value
                if (v != null && v.isNotEmpty()) {
                    val pct = (v[0].toInt() and 0xFF).coerceIn(0, 100)
                    _state.value = _state.value.copy(batteryPercent = pct)
                }
            }
        }

        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS && c.uuid == BATTERY_LEVEL_UUID && value.isNotEmpty()) {
                val pct = (value[0].toInt() and 0xFF).coerceIn(0, 100)
                _state.value = _state.value.copy(batteryPercent = pct)
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
            @Suppress("DEPRECATION")
            val v = c.value ?: return
            if (c.uuid == BATTERY_LEVEL_UUID && v.isNotEmpty()) {
                val pct = (v[0].toInt() and 0xFF).coerceIn(0, 100)
                _state.value = _state.value.copy(batteryPercent = pct)
                return
            }
            handleNotify(v)
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            if (c.uuid == BATTERY_LEVEL_UUID && value.isNotEmpty()) {
                val pct = (value[0].toInt() and 0xFF).coerceIn(0, 100)
                _state.value = _state.value.copy(batteryPercent = pct)
                return
            }
            handleNotify(value)
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            writeAck?.complete(status == BluetoothGatt.GATT_SUCCESS)
        }
    }

    private var vnSeq: Int = 0
    @Volatile
    private var batteryProbeActive: Boolean = false
    private var vnBatAck: CompletableDeferred<Int>? = null

    fun readBatteryManually() {
        val g = gatt
        if (!_state.value.isConnected || g == null || epdChar == null) {
            _state.value = _state.value.copy(batteryProbeStatus = "Chưa kết nối thẻ")
            return
        }
        scope.launch {
            _state.value = _state.value.copy(batteryProbeStatus = "Đang đọc pin...")
            val batChar = g.getService(BATTERY_SERVICE_UUID)?.getCharacteristic(BATTERY_LEVEL_UUID)
            if (batChar != null) {
                try {
                    g.readCharacteristic(batChar)
                    delay(350)
                } catch (_: Exception) {}
                if (_state.value.batteryPercent != null) {
                    _state.value = _state.value.copy(batteryProbeStatus = null)
                    return@launch
                }
            }
            writeMutex.withLock {
                batteryProbeActive = true
                try {
                    for (attempt in 1..3) {
                        if (!_state.value.isConnected) {
                            _state.value = _state.value.copy(batteryProbeStatus = "Đã ngắt kết nối")
                            return@withLock
                        }
                        val deferred = CompletableDeferred<Int>()
                        vnBatAck = deferred
                        val probeSeq = ((++vnSeq) and 0xFF).toByte()
                        val sent = writePacket(
                            byteArrayOf(0xEA.toByte(), 0x56, 0x4E, 0x17, probeSeq),
                            withResponse = true
                        )
                        if (!sent) {
                            _state.value = _state.value.copy(batteryProbeStatus = "Lỗi gửi lệnh pin ($attempt/3)")
                            delay(450)
                            continue
                        }
                        val res = withTimeoutOrNull(2000L) { deferred.await() }
                        if (res == 0 || _state.value.batteryPercent != null) {
                            return@withLock
                        }
                        if (res == 5 && attempt < 3) {
                            _state.value = _state.value.copy(batteryProbeStatus = "Thẻ bận, thử lại ($attempt/3)...")
                            delay(450)
                            continue
                        }
                        if (res == null && attempt < 3) {
                            _state.value = _state.value.copy(batteryProbeStatus = "Chưa phản hồi, thử lại ($attempt/3)...")
                            delay(450)
                            continue
                        }
                        if (res != null && res != 0 && res != -2) {
                            _state.value = _state.value.copy(batteryProbeStatus = "VN pin mã $res")
                            return@withLock
                        }
                        if (res == -2) {
                            return@withLock
                        }
                    }
                    if (_state.value.batteryPercent == null) {
                        _state.value = _state.value.copy(batteryProbeStatus = "FW không trả lời pin (3/3)")
                    }
                } finally {
                    batteryProbeActive = false
                    vnBatAck = null
                }
            }
        }
    }

    private fun millivoltsToPercent(mv: Int): Int {
        return if (mv >= 3400) {
            ((mv - 3300) * 100 / 900).coerceIn(0, 100)
        } else {
            ((mv - 2100) * 100 / 900).coerceIn(0, 100)
        }
    }

    private fun handleNotify(bytes: ByteArray) {
        if (bytes.size == 7 &&
            (bytes[0].toInt() and 0xFF) == 0xEA &&
            (bytes[1].toInt() and 0xFF) == 0x56 &&
            (bytes[2].toInt() and 0xFF) == 0x4E &&
            (bytes[3].toInt() and 0xFF) == 0x17
        ) {
            val status = bytes[5].toInt() and 0xFF
            val raw = bytes[6].toInt() and 0xFF
            if (status == 0 && raw in 5..100) {
                val mv = raw * 100
                val pct = millivoltsToPercent(mv)
                val vStr = String.format(java.util.Locale.US, "%.1fV", mv / 1000.0)
                _state.value = _state.value.copy(
                    batteryMillivolts = mv,
                    batteryPercent = pct,
                    batteryProbeStatus = null,
                    lastTransferInfo = "Pin thẻ: $vStr (~$pct%)"
                )
                vnBatAck?.complete(0)
                return
            } else {
                _state.value = _state.value.copy(
                    batteryProbeStatus = "VN pin mã $status (raw=$raw)",
                    lastTransferInfo = "Phản hồi pin VN: mã $status, raw=$raw"
                )
                vnBatAck?.complete(status)
                return
            }
        }
        val text = String(bytes, StandardCharsets.UTF_8)
        if (bytes.size in 5..12) {
            val vMatch = Regex("^v=(\\d{3,5})\\s*$").find(text)
            val mv = vMatch?.groupValues?.get(1)?.toIntOrNull()?.takeIf { it in 500..10000 }
            if (mv != null) {
                val pct = millivoltsToPercent(mv)
                val vStr = String.format(java.util.Locale.US, "%.2fV", mv / 1000.0)
                _state.value = _state.value.copy(
                    batteryMillivolts = mv,
                    batteryPercent = pct,
                    batteryProbeStatus = null,
                    lastTransferInfo = "Pin thẻ: $vStr (~$pct%)"
                )
                vnBatAck?.complete(0)
                return
            }
        }
        if (batteryProbeActive && bytes.isNotEmpty()) {
            val hex = bytes.take(8).joinToString("") { "%02X".format(it.toInt() and 0xFF) }
            _state.value = _state.value.copy(batteryProbeStatus = "RX: $hex")
            vnBatAck?.complete(-2)
        }
        val mtuMatch = Regex("mtu=(\\d+)").find(text)
        var nextMtu = _state.value.mtu
        if (mtuMatch != null) {
            nextMtu = mtuMatch.groupValues[1].toIntOrNull()?.coerceAtLeast(20) ?: nextMtu
        }
        val rle = _state.value.rleSupport || text.contains("rle=1")
        val batMatch = Regex("batt?=(\\d{1,3})", RegexOption.IGNORE_CASE).find(text)
        val parsedBat = batMatch?.groupValues?.get(1)?.toIntOrNull()?.takeIf { it in 0..100 }
        _state.value = _state.value.copy(
            mtu = nextMtu,
            rleSupport = rle,
            batteryPercent = parsedBat ?: _state.value.batteryPercent
        )
    }

    companion object {
        val BATTERY_SERVICE_UUID: UUID = UUID.fromString("0000180f-0000-1000-8000-00805f9b34fb")
        val BATTERY_LEVEL_UUID: UUID = UUID.fromString("00002a19-0000-1000-8000-00805f9b34fb")
    }

    fun startScan() {
        stopScan()
        val ad = adapter
        if (ad == null || !ad.isEnabled) {
            _state.value = _state.value.copy(
                isScanning = false,
                devices = emptyList(),
                scanError = "Bluetooth đang tắt — hãy bật Bluetooth rồi bấm Quét lại"
            )
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val hasScan = ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
            if (!hasScan) {
                _state.value = _state.value.copy(
                    isScanning = false,
                    devices = emptyList(),
                    scanError = "Chưa cấp quyền Thiết bị lân cận (Bluetooth) — bấm Quét lại để cấp quyền"
                )
                return
            }
        }
        val scanner = ad.bluetoothLeScanner
        if (scanner == null) {
            _state.value = _state.value.copy(
                isScanning = false,
                devices = emptyList(),
                scanError = "Không khởi tạo được bộ quét BLE — thử tắt/bật lại Bluetooth"
            )
            return
        }
        discoveredMap.clear()
        val lastAddr = prefs.getString("last_addr", null)
        val lastName = prefs.getString("last_name", null)
        if (!lastAddr.isNullOrBlank()) {
            discoveredMap[lastAddr] = ScannedEpdDevice(
                name = lastName?.takeIf { it.isNotBlank() } ?: "NRF_EPD",
                address = lastAddr,
                rssi = -50,
                isNrfEpd = true
            )
        }
        try {
            val gattConnected = btManager.getConnectedDevices(BluetoothProfile.GATT)
            for (dev in gattConnected) {
                val dAddr = dev.address ?: continue
                val dName = try { dev.name } catch (_: SecurityException) { null } ?: "NRF_EPD"
                val isNrf = (lastAddr != null && lastAddr.equals(dAddr, ignoreCase = true)) ||
                    dName.startsWith("NRF_EPD", ignoreCase = true) ||
                    dName.startsWith("EINK", ignoreCase = true)
                if (isNrf) {
                    discoveredMap[dAddr] = ScannedEpdDevice(
                        name = dName,
                        address = dAddr,
                        rssi = -45,
                        isNrfEpd = true
                    )
                }
            }
        } catch (_: Exception) {}
        try {
            val bonded = ad.bondedDevices
            if (bonded != null) {
                for (dev in bonded) {
                    val dAddr = dev.address ?: continue
                    val dName = try { dev.name } catch (_: SecurityException) { null } ?: continue
                    val isNrf = (lastAddr != null && lastAddr.equals(dAddr, ignoreCase = true)) ||
                        dName.startsWith("NRF_EPD", ignoreCase = true) ||
                        dName.startsWith("EINK", ignoreCase = true)
                    if (isNrf) {
                        discoveredMap[dAddr] = ScannedEpdDevice(
                            name = dName,
                            address = dAddr,
                            rssi = -55,
                            isNrfEpd = true
                        )
                    }
                }
            }
        } catch (_: Exception) {}
        val seedList = discoveredMap.values.sortedWith(
            compareByDescending<ScannedEpdDevice> { it.isNrfEpd }
                .thenByDescending { it.rssi }
        )
        _state.value = _state.value.copy(isScanning = true, devices = seedList, scanError = null)
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .setCallbackType(ScanSettings.CALLBACK_TYPE_ALL_MATCHES)
            .setMatchMode(ScanSettings.MATCH_MODE_AGGRESSIVE)
            .setNumOfMatches(ScanSettings.MATCH_NUM_MAX_ADVERTISEMENT)
            .setReportDelay(0L)
            .build()
        try {
            scanner.startScan(null, settings, scanCallback)
        } catch (e: SecurityException) {
            _state.value = _state.value.copy(
                isScanning = false,
                scanError = "Thiếu quyền Bluetooth (${e.message ?: "SecurityException"})"
            )
            return
        } catch (e: Exception) {
            _state.value = _state.value.copy(
                isScanning = false,
                scanError = "Lỗi bật quét BLE: ${e.message ?: "Không xác định"}"
            )
            return
        }
        scanTimeoutJob?.cancel()
        scanTimeoutJob = scope.launch {
            delay(12000)
            stopScan()
        }
    }

    fun stopScan() {
        scanTimeoutJob?.cancel()
        scanTimeoutJob = null
        if (!_state.value.isScanning) return
        try {
            adapter?.bluetoothLeScanner?.stopScan(scanCallback)
        } catch (_: Exception) {
        }
        _state.value = _state.value.copy(isScanning = false)
    }

    fun connect(address: String) {
        stopScan()
        val dev = adapter?.getRemoteDevice(address) ?: return
        desiredAddress = address
        autoReconnectEnabled = true
        gatt?.close()
        gatt = dev.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
    }

    fun disconnect() {
        autoReconnectEnabled = false
        desiredAddress = null
        gatt?.disconnect()
        gatt?.close()
        gatt = null
        epdChar = null
        _state.value = _state.value.copy(isConnected = false, isBusySending = false)
    }

    /**
     * Enqueues a 1-bit B&W frame for BLE transfer. If BLE is currently busy,
     * coalesces into pendingFrame so only the freshest frame is sent next (zero packet pile-up).
     */
    fun enqueueBwFrame(bwPlane: ByteArray, fullRefresh: Boolean, renderMs: Long = 0L, hardwareFull: Boolean = false) {
        if (!_state.value.isConnected) return
        val prevFull = pendingFrame?.fullRefresh == true
        val prevHwFull = pendingFrame?.hardwareFull == true
        pendingFrame = QueuedFrame(bwPlane, fullRefresh || prevFull, renderMs, hardwareFull || prevHwFull)
        scope.launch { drainFrameQueue() }
    }

    fun enqueueBwrFrame(bwPlane: ByteArray, redPlane: ByteArray, renderMs: Long = 0L) {
        if (!_state.value.isConnected) return
        scope.launch {
            writeMutex.withLock {
                sendBwrFrameInternal(bwPlane, redPlane, renderMs)
            }
        }
    }

    private suspend fun sendBwrFrameInternal(bwPlane: ByteArray, redPlane: ByteArray, renderMs: Long = 0L) {
        if (!_state.value.isConnected || epdChar == null) return
        _state.value = _state.value.copy(isBusySending = true)
        try {
            val t0 = System.currentTimeMillis()
            val mtu = _state.value.mtu
            val rle = _state.value.rleSupport
            if (lastWasHardwareFull) {
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x12), withResponse = true)
                delay(140)
            }
            writePacket(byteArrayOf(EpdCodec.CMD_INIT), withResponse = true)
            delay(45)
            hasInitializedEpdInSession = true
            lutLoadedMode = -1
            lutLoadedVcom = -1
            redBypassConfigured = false

            // 1. Write BW plane to RAM1 (0x24)
            val bwBatch = EpdCodec.buildWriteImagePackets(bwPlane = bwPlane, mtu = mtu, rleSupport = rle, isBlack = true)
            sendPacketListReliably(bwBatch.packets)

            // 2. Write RED plane to RAM2 (0x26)
            val redBatch = EpdCodec.buildWriteImagePackets(bwPlane = redPlane, mtu = mtu, rleSupport = rle, isBlack = false)
            sendPacketListReliably(redBatch.packets)

            // 3. Normal BWR display update (disable red bypass) — strict withResponse ordering
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x3C), true)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x05), true)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x21), true)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x00), true)

            // 4. Hardware 3-color BWR refresh (~14s on SSD1680)
            writePacket(byteArrayOf(EpdCodec.CMD_REFRESH), withResponse = true)
            lastWasHardwareFull = true
            hasInitializedEpdInSession = false
            lastDisplayedBwPlane = null
            lutLoadedMode = -1
            lutLoadedVcom = -1
            redBypassConfigured = false

            val bleWriteMs = System.currentTimeMillis() - t0
            val waitMs = 14000L
            val proto = if (rle) "RLE" else "Legacy"
            _state.value = _state.value.copy(
                lastTransferInfo = "BWR 3 màu ($proto) · ${bwBatch.wireBytes + redBatch.wireBytes}B | R:${renderMs} BLE:${bleWriteMs} EPD:${waitMs}ms"
            )
            delay(waitMs)
        } finally {
            _state.value = _state.value.copy(isBusySending = false)
        }
    }

    suspend fun sendBwFrameBlocking(bwPlane: ByteArray, fullRefresh: Boolean, renderMs: Long = 0L): Long {
        if (!_state.value.isConnected) return 0L
        val t0 = System.currentTimeMillis()
        writeMutex.withLock { sendBwFrameInternal(bwPlane, fullRefresh, renderMs) }
        return System.currentTimeMillis() - t0
    }

    private suspend fun drainFrameQueue() = writeMutex.withLock {
        if (isDrainingQueue) return
        isDrainingQueue = true
        try {
            while (true) {
                val item = pendingFrame ?: break
                pendingFrame = null
                sendBwFrameInternal(item.bwPlane, item.fullRefresh, item.renderMs, item.hardwareFull)
            }
        } finally {
            isDrainingQueue = false
            _state.value = _state.value.copy(isBusySending = false)
        }
    }

      @Volatile
    var fastRefreshMode: Int = 1

    private var hasInitializedEpdInSession = false
    private var lastDisplayedBwPlane: ByteArray? = null
    @Volatile
    private var lastWasHardwareFull: Boolean = false
    private var lutLoadedMode: Int = -1
    private var lutLoadedVcom: Int = -1
    private var mode0Streak: Int = 0
    private var redBypassConfigured: Boolean = false
    private var lastHighPriorityMs: Long = 0L

    fun onRefreshModeChanged() {
        lastDisplayedBwPlane = null
        lutLoadedMode = -1
        lutLoadedVcom = -1
        mode0Streak = 0
    }

    // Modes 0..3 (<5s): 1-phase direct drive, ZERO flash, ZERO invert!
    // Proven polarity on NRF_EPD_AAF3: 0x40 (VSH1) = JET BLACK, 0x80 (VSL) = PURE WHITE
    private fun buildDirectNoFlashLut(frames: Byte): ByteArray = byteArrayOf(
        0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x80.toByte(), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x80.toByte(), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        frames, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00
    )

    // Mode 4 (>=5s) & destination >20s clean: gentle B&W anti-ghosting clear (ZERO red)
    private val HEMA_CLEAN_BW_100 = byteArrayOf(
        0x80.toByte(), 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80.toByte(), 0x80.toByte(), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x80.toByte(), 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80.toByte(), 0x80.toByte(), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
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
    )

    // Mode 4 (3s): lighter & faster B&W anti-ghosting clear (ZERO red)
    private val HEMA_CLEAN_3S_100 = byteArrayOf(
        0x80.toByte(), 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80.toByte(), 0x80.toByte(), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x80.toByte(), 0x40, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x40, 0x80.toByte(), 0x80.toByte(), 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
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
    )

    private fun lutForMode(mode: Int, forceGentleClean: Boolean): Pair<ByteArray, Long> {
        if (mode == 4) return HEMA_CLEAN_BW_100 to 5000L // Mode 4: 5.0s nháy B&W khử bóng mờ (không full 0x05)
        if (forceGentleClean) return HEMA_CLEAN_BW_100 to 1200L
        return when (mode) {
            0 -> buildDirectNoFlashLut(0x08) to 320L   // 0.2s (8 frames + 320ms chờ SSD1680 hết BUSY, 0 nháy)
            1 -> buildDirectNoFlashLut(0x0E) to 500L   // 0.5s (0 nháy, mặc định)
            2 -> buildDirectNoFlashLut(0x1C) to 1000L  // 1.0s (0 nháy)
            else -> buildDirectNoFlashLut(0x46) to 3000L // Mode 3: 3.0s (0 nháy toàn màn hình)
        }
    }

    private suspend fun sendBwFrameInternal(bwPlane: ByteArray, fullRefresh: Boolean, renderMs: Long = 0L, hardwareFull: Boolean = false) {
        if (!_state.value.isConnected || epdChar == null) return
        _state.value = _state.value.copy(isBusySending = true)
        val t0 = System.currentTimeMillis()
        if (t0 - lastHighPriorityMs > 10_000L) {
            lastHighPriorityMs = t0
            try { gatt?.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH) } catch (_: Exception) {}
        }
        val mtu = _state.value.mtu
        val rle = _state.value.rleSupport

        // Keep panel awake on continuous power; only full-init on first frame, explicit fullRefresh, or recovery from hardwareFull
        val recoveringFromFull = lastWasHardwareFull
        val effectiveFull = hardwareFull || fullRefresh || !hasInitializedEpdInSession || lastDisplayedBwPlane == null || recoveringFromFull

        if (effectiveFull) {
            if (recoveringFromFull) {
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x12), withResponse = true)
                delay(140)
            }
            writePacket(byteArrayOf(EpdCodec.CMD_INIT), withResponse = true)
            delay(35)
            val isFirstInit = !hasInitializedEpdInSession
            hasInitializedEpdInSession = true
            lutLoadedMode = -1
            lutLoadedVcom = -1
            redBypassConfigured = false

            // 1. Clear RED RAM2 (0x26) to all 0xFF ONLY on first init in session
            if (isFirstInit) {
                val allWhite = ByteArray(bwPlane.size) { 0xFF.toByte() }
                val redClearBatch = EpdCodec.buildWriteImagePackets(
                    bwPlane = allWhite,
                    mtu = mtu,
                    rleSupport = rle,
                    isBlack = false
                )
                sendPacketListReliably(redClearBatch.packets)
            }

            // 2. Write B&W image to RAM1 (0x24)
            val batch = EpdCodec.buildWriteImagePackets(
                bwPlane = bwPlane,
                mtu = mtu,
                rleSupport = rle,
                isBlack = true
            )
            sendPacketListReliably(batch.packets)

            // 3. Configure border & bypass RED RAM (0x21 = 0x40, 0x00) once per wake session
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x3C), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x80.toByte()), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x21), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x40, 0x00), true)
            redBypassConfigured = true

            val waitMs: Long
            val tag: String
            if (hardwareFull) {
                writePacket(byteArrayOf(EpdCodec.CMD_REFRESH), withResponse = true)
                lastWasHardwareFull = true
                lutLoadedMode = -1
                lutLoadedVcom = -1
                redBypassConfigured = false
                waitMs = 5000L
                tag = "Full 0x05"
            } else {
                val useClean = fullRefresh || fastRefreshMode == 4
                val effMode = if (recoveringFromFull && fastRefreshMode < 1) 1 else fastRefreshMode
                val (lut, dMs) = lutForMode(effMode, forceGentleClean = useClean)
                val vcom: Int = when {
                    useClean -> 0x36
                    recoveringFromFull -> 0x2E
                    else -> 0x26
                }
                val cacheKey = if (fastRefreshMode == 4) 4 else if (useClean) 99 else effMode
                triggerHemaLutRefresh(lut, vcom = vcom, loadLut = true)
                lutLoadedMode = cacheKey
                lutLoadedVcom = vcom
                mode0Streak = 0
                lastWasHardwareFull = false
                waitMs = dMs
                tag = when {
                    fastRefreshMode == 4 -> "5.0s Refresh màn"
                    useClean -> "Khử mờ nhẹ"
                    recoveringFromFull -> "Mở khóa sau Full"
                    else -> "Khởi tạo nhanh"
                }
            }

            lastDisplayedBwPlane = bwPlane.copyOf()
            val bleWriteMs = System.currentTimeMillis() - t0
            val totalMs = renderMs + bleWriteMs + waitMs
            val proto = if (rle) "RLE" else "Legacy"
            _state.value = _state.value.copy(
                lastTransferInfo = "$tag ($proto) · ${batch.wireBytes}B | R:${renderMs} BLE:${bleWriteMs} EPD:${waitMs} = ${totalMs}ms"
            )
            delay(waitMs)
        } else {
            val prev = lastDisplayedBwPlane
            if (prev != null && bwPlane.contentEquals(prev)) return

            // Always reset full SSD1680 RAM window & cursor (0,0) and send full-plane via CMD_WRITE_IMG (0x30)
            // — matches iOS exactly and prevents delta-window vertical slicing/wrapping (e.g. "02m" repeating across arrow).
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x44), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x0F), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x45), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x00, 0xF9.toByte(), 0x00), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x4E), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x4F), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x00), true)
            val batch = EpdCodec.buildWriteImagePackets(bwPlane = bwPlane, mtu = mtu, rleSupport = rle, isBlack = true)
            sendPacketListReliably(batch.packets)
            val sentBytes = batch.wireBytes
            val proto = if (rle) "RLE" else "Legacy"
            val modeTag = when (fastRefreshMode) {
                0 -> "0.2s"
                1 -> "0.5s"
                2 -> "1.0s"
                3 -> "3.0s"
                else -> "5.0s Refresh màn"
            }
            val modeLabel = "Fast[$modeTag] ($proto)"

            if (!redBypassConfigured) {
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x3C), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x80.toByte()), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x21), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x40, 0x00), true)
                redBypassConfigured = true
            }

            val waitMs: Long
            val isCleanMode = (fastRefreshMode == 4)
            val needMode0Settle = (fastRefreshMode == 0 && mode0Streak >= 12)
            val effFastMode = if (needMode0Settle) 1 else fastRefreshMode
            val vcom = if (isCleanMode) 0x36 else 0x26
            val (lut, dMs) = lutForMode(effFastMode, forceGentleClean = isCleanMode)
            val needLutUpload = (lutLoadedMode != effFastMode || lutLoadedVcom != vcom)
            triggerHemaLutRefresh(lut, vcom = vcom, loadLut = needLutUpload)
            lutLoadedMode = effFastMode
            lutLoadedVcom = vcom
            mode0Streak = if (fastRefreshMode == 0 && !needMode0Settle) mode0Streak + 1 else 0
            lastWasHardwareFull = false
            waitMs = dMs

            lastDisplayedBwPlane = bwPlane.copyOf()
            val bleWriteMs = System.currentTimeMillis() - t0
            val totalMs = renderMs + bleWriteMs + waitMs
            _state.value = _state.value.copy(
                lastTransferInfo = "$modeLabel · ${sentBytes}B | R:${renderMs} BLE:${bleWriteMs} EPD:${waitMs} = ${totalMs}ms"
            )
            delay(waitMs)
        }
    }

    private suspend fun triggerHemaLutRefresh(lut: ByteArray, vcom: Int = 0x26, loadLut: Boolean = true) {
        if (loadLut) {
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x2C), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, vcom.toByte()), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x03), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x15), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x04), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x41, 0x00, 0x32), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x3A), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x30), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x3B), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x0A), false)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x32), false)
            val lutPkt = ByteArray(1 + lut.size)
            lutPkt[0] = EpdCodec.CMD_SEND_DATA
            lut.copyInto(lutPkt, 1)
            writePacket(lutPkt, true)
        }
        writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x22), false)
        writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0xC7.toByte()), false)
        writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x20), true)
    }

    private suspend fun sendPacketListReliably(packets: List<ByteArray>, ackFirst: Boolean = true) {
        // Always ACK last packet (and packet 0 for CMD_WRITE_IMG); cap no-response burst at 6
        var noReplyLeft = 6
        for (i in packets.indices) {
            val isFirst = ackFirst && i == 0
            val isLast = i == packets.lastIndex
            val withResp = isFirst || isLast || noReplyLeft <= 0
            writePacket(packets[i], withResponse = withResp)
            noReplyLeft = if (withResp) 6 else noReplyLeft - 1
        }
    }

    fun returnToClockMode() {
        scope.launch {
            writeMutex.withLock {
                val ts = (System.currentTimeMillis() / 1000L).toInt()
                val tz = (java.util.TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 3600000).toByte()
                val cmd = byteArrayOf(
                    EpdCodec.CMD_SET_TIME,
                    ((ts ushr 24) and 0xFF).toByte(),
                    ((ts ushr 16) and 0xFF).toByte(),
                    ((ts ushr 8) and 0xFF).toByte(),
                    (ts and 0xFF).toByte(),
                    tz,
                    2 // Clock mode
                )
                writePacket(cmd, true)
                hasInitializedEpdInSession = false
                lastDisplayedBwPlane = null
                lastWasHardwareFull = false
                lutLoadedMode = -1
                lutLoadedVcom = -1
                mode0Streak = 0
                redBypassConfigured = false
            }
        }
    }

    private suspend fun writePacket(payload: ByteArray, withResponse: Boolean): Boolean {
        val g = gatt ?: return false
        val ch = epdChar ?: return false
        // Always await onCharacteristicWrite on Android (even for NO_RESPONSE!) so BluetoothGatt never drops a packet
        val deferred = CompletableDeferred<Boolean>()
        writeAck = deferred

        val writeType = if (withResponse) {
            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        } else {
            BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        }

        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            g.writeCharacteristic(ch, payload, writeType) == BluetoothStatusCodes.SUCCESS
        } else {
            @Suppress("DEPRECATION")
            ch.writeType = writeType
            @Suppress("DEPRECATION")
            ch.value = payload
            @Suppress("DEPRECATION")
            g.writeCharacteristic(ch)
        }

        if (!ok) {
            writeAck = null
            return false
        }
        val timeoutMs = if (withResponse) 650L else 120L
        return withTimeoutOrNull(timeoutMs) { deferred.await() } ?: false
    }

    fun close() {
        disconnect()
        scope.cancel()
    }
}
