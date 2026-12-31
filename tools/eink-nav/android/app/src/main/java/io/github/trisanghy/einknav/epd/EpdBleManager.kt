package io.github.trisanghy.einknav.epd

import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Build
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
    private var gatt: BluetoothGatt? = null
    private var epdChar: BluetoothGattCharacteristic? = null
    private var desiredAddress: String? = null
    private var autoReconnectEnabled = true

    private val writeMutex = Mutex()
    private var writeAck: CompletableDeferred<Boolean>? = null
    private var mtuAck: CompletableDeferred<Int>? = null

    @Volatile
    private var pendingFrame: Pair<ByteArray, Boolean>? = null
    private var isDrainingQueue = false

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val dev = result.device ?: return
            val name = dev.name ?: result.scanRecord?.deviceName ?: return
            if (name.isBlank()) return
            val isNrf = name.startsWith("NRF_EPD", ignoreCase = true)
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
            _state.value = _state.value.copy(devices = sorted)
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                _state.value = _state.value.copy(
                    connectedName = g.device.name ?: "NRF_EPD",
                    connectedAddress = g.device.address
                )
                g.requestMtu(247)
                g.discoverServices()
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                epdChar = null
                hasInitializedEpdInSession = false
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
        val scanner = adapter?.bluetoothLeScanner ?: return
        discoveredMap.clear()
        _state.value = _state.value.copy(isScanning = true, devices = emptyList())
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()
        scanner.startScan(null, settings, scanCallback)
        scope.launch {
            delay(8000)
            stopScan()
        }
    }

    fun stopScan() {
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
    fun enqueueBwFrame(bwPlane: ByteArray, fullRefresh: Boolean) {
        if (!_state.value.isConnected) return
        pendingFrame = Pair(bwPlane, fullRefresh)
        scope.launch { drainFrameQueue() }
    }

    private suspend fun drainFrameQueue() = writeMutex.withLock {
        if (isDrainingQueue) return
        isDrainingQueue = true
        try {
            while (true) {
                val item = pendingFrame ?: break
                pendingFrame = null
                sendBwFrameInternal(item.first, item.second)
            }
        } finally {
            isDrainingQueue = false
            _state.value = _state.value.copy(isBusySending = false)
        }
    }

    private var hasInitializedEpdInSession = false

    private suspend fun sendBwFrameInternal(bwPlane: ByteArray, fullRefresh: Boolean) {
        if (!_state.value.isConnected || epdChar == null) return
        _state.value = _state.value.copy(isBusySending = true)
        val t0 = System.currentTimeMillis()
        val mtu = _state.value.mtu
        val rle = _state.value.rleSupport

        // Only run heavy CMD_INIT reset on Full Refresh or first frame (saves ~1.5s on Partial!)
        if (fullRefresh || !hasInitializedEpdInSession) {
            writePacket(byteArrayOf(EpdCodec.CMD_INIT), withResponse = true)
            delay(20)
            hasInitializedEpdInSession = true
        }

        val batch = EpdCodec.buildWriteImagePackets(bwPlane, mtu = mtu, rleSupport = rle)
        var noReplyLeft = 8
        for (i in batch.packets.indices) {
            val isLast = i == batch.packets.lastIndex
            val withResp = isLast || noReplyLeft <= 0
            writePacket(batch.packets[i], withResponse = withResp)
            if (withResp) {
                noReplyLeft = 8
            } else {
                noReplyLeft--
                delay(7)
            }
        }

        if (fullRefresh) {
            writePacket(byteArrayOf(EpdCodec.CMD_REFRESH), withResponse = true)
        } else {
            // Fast / Partial Refresh via SSD16xx Display Mode 2 (only changed distance digits update!)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x3C), false); delay(5)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x80.toByte()), false); delay(5)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x21), false); delay(5)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0x00, 0x00), false); delay(5)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x22), false); delay(5)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_DATA, 0xFF.toByte()), false); delay(5)
            writePacket(byteArrayOf(EpdCodec.CMD_SEND_CMD, 0x20), true)
        }

        val elapsed = System.currentTimeMillis() - t0
        val modeLabel = if (fullRefresh) "Full" else "Partial"
        _state.value = _state.value.copy(
            lastTransferInfo = "$modeLabel · ${batch.wireBytes}B/${batch.rawBytes}B (${batch.packets.size} gói · ${elapsed}ms)"
        )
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
            }
        }
    }

    private suspend fun writePacket(payload: ByteArray, withResponse: Boolean): Boolean {
        val g = gatt ?: return false
        val ch = epdChar ?: return false
        val deferred = if (withResponse) CompletableDeferred<Boolean>() else null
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

        if (!ok) return false
        return if (deferred != null) {
            withTimeoutOrNull(2500L) { deferred.await() } ?: false
        } else {
            true
        }
    }

    fun close() {
        disconnect()
        scope.cancel()
    }
}
