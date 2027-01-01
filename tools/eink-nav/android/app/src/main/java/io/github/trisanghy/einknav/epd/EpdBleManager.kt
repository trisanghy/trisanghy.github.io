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
    private var desiredAddress: String? = null
    private var autoReconnectEnabled = true

    private val writeMutex = Mutex()
    private var writeAck: CompletableDeferred<Boolean>? = null
    private var mtuAck: CompletableDeferred<Int>? = null

    private data class QueuedFrame(val bwPlane: ByteArray, val fullRefresh: Boolean, val renderMs: Long = 0L, val hardwareFull: Boolean = false)

    @Volatile
    private var pendingFrame: QueuedFrame? = null
    private var isDrainingQueue = false

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val dev = result.device ?: return
            val safeDevName = try { dev.name } catch (_: SecurityException) { null }
            val name = result.scanRecord?.deviceName?.takeIf { it.isNotBlank() } ?: safeDevName ?: return
            if (name.isBlank()) return
            val isNrf = name.startsWith("NRF_EPD", ignoreCase = true) || name.startsWith("EINK", ignoreCase = true)
            discoveredMap[dev.address] = ScannedEpdDevice(
                name = name,
                address = dev.address,
                rssi = result.rssi,
                isNrfEpd = isNrf
            )
            val sorted = discoveredMap.values.sortedWith(
                compareByDescending<ScannedEpdDevice> { it.isNrfEpd }
                    .thenByDescending { it.rssi }
            )
            _state.value = _state.value.copy(devices = sorted, scanError = null)
        }

        override fun onScanFailed(errorCode: Int) {
            scanTimeoutJob?.cancel()
            _state.value = _state.value.copy(
                isScanning = false,
                scanError = "Lỗi quét BLE (mã $errorCode) — bấm Quét lại"
            )
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                _state.value = _state.value.copy(
                    connectedName = g.device.name ?: "NRF_EPD",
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
                redBypassConfigured = false
                writeAck?.complete(false)
                _state.value = _state.value.copy(
                    isConnected = false,
                    isBusySending = false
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
            if (cccd != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    g.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                } else {
                    @Suppress("DEPRECATION")
                    cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    @Suppress("DEPRECATION")
                    g.writeDescriptor(cccd)
                }
            }
            _state.value = _state.value.copy(isConnected = true)
            scope.launch {
                delay(220)
                writePacket(byteArrayOf(EpdCodec.CMD_INIT), withResponse = true)
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
            @Suppress("DEPRECATION")
            handleNotify(c.value ?: return)
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            handleNotify(value)
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            writeAck?.complete(status == BluetoothGatt.GATT_SUCCESS)
        }
    }

    private fun handleNotify(bytes: ByteArray) {
        val text = String(bytes, StandardCharsets.UTF_8)
        val mtuMatch = Regex("mtu=(\\d+)").find(text)
        var nextMtu = _state.value.mtu
        if (mtuMatch != null) {
            nextMtu = mtuMatch.groupValues[1].toIntOrNull()?.coerceAtLeast(20) ?: nextMtu
        }
        val rle = _state.value.rleSupport || text.contains("rle=1")
        _state.value = _state.value.copy(mtu = nextMtu, rleSupport = rle)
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
        _state.value = _state.value.copy(isScanning = true, devices = emptyList(), scanError = null)
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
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
    private var redBypassConfigured: Boolean = false
    private var lastHighPriorityMs: Long = 0L

    fun onRefreshModeChanged() {
        lastDisplayedBwPlane = null
        lutLoadedMode = -1
        lutLoadedVcom = -1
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
        if (mode == 4) return HEMA_CLEAN_3S_100 to 850L
        if (forceGentleClean || mode == 5) return HEMA_CLEAN_BW_100 to 1200L
        return when (mode) {
            0 -> buildDirectNoFlashLut(0x06) to 200L  // Siêu tốc ~0.20s (0 nháy)
            1 -> buildDirectNoFlashLut(0x09) to 290L  // Cục bộ ~0.29s (0 nháy, mặc định)
            2 -> buildDirectNoFlashLut(0x0E) to 520L  // Rõ nét ~0.52s (0 nháy)
            else -> buildDirectNoFlashLut(0x16) to 860L // Đậm ~0.86s (0 nháy)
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

        // Keep panel awake on continuous power; only full-init on first frame, explicit fullRefresh, or recovery from Full 0x05
        val recoveringFromFull = lastWasHardwareFull && fastRefreshMode != 6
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
            if (hardwareFull || fastRefreshMode == 6) {
                writePacket(byteArrayOf(EpdCodec.CMD_REFRESH), withResponse = true)
                lastWasHardwareFull = true
                lutLoadedMode = -1
                lutLoadedVcom = -1
                redBypassConfigured = false
                waitMs = 3200L
                tag = "Full 0x05"
            } else {
                val useClean = fullRefresh || fastRefreshMode == 4 || fastRefreshMode == 5
                val effMode = if (recoveringFromFull && fastRefreshMode < 2) 2 else fastRefreshMode
                val (lut, dMs) = lutForMode(effMode, forceGentleClean = useClean)
                val vcom: Int = when {
                    useClean -> 0x36
                    recoveringFromFull -> 0x2E
                    else -> 0x26
                }
                val cacheKey = if (useClean && effMode != 4) 5 else effMode
                triggerHemaLutRefresh(lut, vcom = vcom, loadLut = true)
                lutLoadedMode = cacheKey
                lutLoadedVcom = vcom
                lastWasHardwareFull = false
                waitMs = dMs
                tag = when {
                    fastRefreshMode == 4 -> "Khử mờ 3s"
                    useClean -> "Khử mờ 5s"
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

            // Try SSD1680 delta window write (0x44/0x45/0x4E/0x4F + 0x24 + 0x04) when only a sub-rectangle changed
            var usedWindow = false
            var sentBytes = 0
            var proto = if (rle) "RLE" else "Legacy"
            val byteW = 16
            val totalH = 250
            if (prev != null && prev.size == 4000 && bwPlane.size == 4000) {
                var minX = byteW
                var maxX = -1
                var minY = totalH
                var maxY = -1
                for (y in 0 until totalH) {
                    val rowOff = y * byteW
                    for (x in 0 until byteW) {
                        if (bwPlane[rowOff + x] != prev[rowOff + x]) {
                            if (x < minX) minX = x
                            if (x > maxX) maxX = x
                            if (y < minY) minY = y
                            if (y > maxY) maxY = y
                        }
                    }
                }
                if (maxX < minX || maxY < minY) return
                val winW = maxX - minX + 1
                val winH = maxY - minY + 1
                val winBytes = winW * winH
                if (winBytes <= 2400) {
                    val sub = ByteArray(winBytes)
                    var dst = 0
                    for (y in minY..maxY) {
                        System.arraycopy(bwPlane, y * byteW + minX, sub, dst, winW)
                        dst += winW
                    }
                    // Set SSD1680 RAM X/Y window & cursor
                    writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x44), false)
                    writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, minX.toByte(), maxX.toByte()), false)
                    writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x45), false)
                    writePacket(
                        byteArrayOf(
                            EpdCodec.CMD_SEND_DATA,
                            (minY and 0xFF).toByte(),
                            ((minY ushr 8) and 0xFF).toByte(),
                            (maxY and 0xFF).toByte(),
                            ((maxY ushr 8) and 0xFF).toByte()
                        ),
                        false
                    )
                    writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x4E), false)
                    writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, minX.toByte()), false)
                    writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x4F), false)
                    writePacket(
                        byteArrayOf(
                            EpdCodec.CMD_SEND_DATA,
                            (minY and 0xFF).toByte(),
                            ((minY ushr 8) and 0xFF).toByte()
                        ),
                        false
                    )
                    writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x24), false)
                    val winPackets = EpdCodec.buildRawSendDataPackets(sub, mtu)
                    sendPacketListReliably(winPackets, ackFirst = false)
                    usedWindow = true
                    sentBytes = winBytes
                    proto = "Win"
                }
            }

            if (!usedWindow) {
                // Restore full SSD1680 RAM window & reset cursor (0,0) before full-plane write
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x44), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x0F), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x45), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x00, 0xF9.toByte(), 0x00), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x4E), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x4F), false)
                writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x00), false)
                val batch = EpdCodec.buildWriteImagePackets(bwPlane = bwPlane, mtu = mtu, rleSupport = rle, isBlack = true)
                sendPacketListReliably(batch.packets)
                sentBytes = batch.wireBytes
            }
            val modeTag = when (fastRefreshMode) {
                0 -> "0.25s"
                1 -> "0.35s"
                2 -> "0.55s"
                3 -> "0.9s"
                4 -> "Khử mờ 3s"
                5 -> "Khử mờ 5s"
                else -> "Full 0x05"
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
            if (fastRefreshMode == 6) {
                writePacket(byteArrayOf(EpdCodec.CMD_REFRESH), withResponse = true)
                lastWasHardwareFull = true
                lutLoadedMode = -1
                lutLoadedVcom = -1
                redBypassConfigured = false
                waitMs = 3200L
            } else {
                val isCleanMode = (fastRefreshMode == 4 || fastRefreshMode == 5)
                val vcom = if (isCleanMode) 0x36 else 0x26
                val (lut, dMs) = lutForMode(fastRefreshMode, forceGentleClean = isCleanMode)
                val needLutUpload = (lutLoadedMode != fastRefreshMode || lutLoadedVcom != vcom)
                triggerHemaLutRefresh(lut, vcom = vcom, loadLut = needLutUpload)
                lutLoadedMode = fastRefreshMode
                lutLoadedVcom = vcom
                lastWasHardwareFull = false
                waitMs = dMs
            }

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
