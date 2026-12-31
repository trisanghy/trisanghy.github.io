package io.github.trisanghy.einknav.service

import android.annotation.SuppressLint
import android.app.*
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.*
import androidx.core.app.NotificationCompat
import io.github.trisanghy.einknav.R
import io.github.trisanghy.einknav.epd.BleUiState
import io.github.trisanghy.einknav.epd.EpdBleManager
import io.github.trisanghy.einknav.epd.EpdCodec
import io.github.trisanghy.einknav.model.*
import io.github.trisanghy.einknav.nav.GeoMath
import io.github.trisanghy.einknav.nav.NavRefreshScheduler
import io.github.trisanghy.einknav.nav.OffRouteDetector
import io.github.trisanghy.einknav.net.ProxyApiClient
import io.github.trisanghy.einknav.render.CpuMapRenderer
import io.github.trisanghy.einknav.ui.MainActivity
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class NavServiceState(
    val isNavigating: Boolean = false,
    val isMockMode: Boolean = false,
    val isGmapsNotifMode: Boolean = false,
    val gmapsBridgeEnabled: Boolean = true,
    val statusMessage: String = "Sẵn sàng",
    val activeRoute: NavRoute? = null,
    val frameState: NavFrameState = NavFrameState(),
    val previewBitmap: Bitmap? = null,
    val lastRefreshReason: String = "Khởi tạo",
    val ble: BleUiState = BleUiState(),
    val gpsAccuracyMeters: Float = 0f,
    val hasGpsFix: Boolean = false
)

/**
 * ForegroundService (location|connectedDevice) keeping GPS, Google Maps Notification Bridge,
 * CPU 1-bit rendering, Mock Navigation, and BLE transmission alive 100% when screen is locked.
 */
class NavigationForegroundService : Service() {

    companion object {
        private const val CHANNEL_ID = "eink_nav_channel"
        private const val NOTIF_ID = 250128
        private const val PREFS = "eink_nav_prefs"

        private val _state = MutableStateFlow(NavServiceState())
        val state: StateFlow<NavServiceState> = _state.asStateFlow()

        @Volatile
        var instance: NavigationForegroundService? = null
            private set
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private lateinit var bleManager: EpdBleManager
    private lateinit var locationManager: LocationManager
    private lateinit var apiClient: ProxyApiClient
    private val scheduler = NavRefreshScheduler()
    private val offRouteDetector = OffRouteDetector()
    private var wakeLock: PowerManager.WakeLock? = null

    private var activeRoute: NavRoute? = null
    @Volatile private var cachedNearbyRoads: List<List<LatLng>> = emptyList()
    private var nearbyRoadsJob: Job? = null
    @Volatile private var lastRoadsFetchPos: LatLng? = null
    @Volatile private var lastRoadsFetchMs: Long = 0L
    @Volatile private var lastRerouteMs: Long = 0L
    @Volatile private var currentGpsAccuracyMeters: Float = 999f
    private var currentStepIdx = 0
    private var mockJob: Job? = null
    private var arrivedCleanJob: Job? = null
    private var lastKnownLocation: LatLng = LatLng(21.0285, 105.8542)
    private var bestLocation: Location? = null
    private var lastValidBearingDeg: Double = 0.0
    @set:JvmName("assignMockSpeedKmh") @Volatile var mockSpeedKmh: Int = 40
    fun setMockSpeedKmh(kmh: Int) { mockSpeedKmh = kmh.coerceIn(10, 250) }

    private fun isBetterLocation(candidate: Location, current: Location?): Boolean {
        if (candidate.latitude == 0.0 && candidate.longitude == 0.0) return false
        if (current == null) return true
        val timeDelta = candidate.time - current.time
        val isSignificantlyNewer = timeDelta > 15_000L
        val isSignificantlyOlder = timeDelta < -15_000L
        if (isSignificantlyNewer) return true
        if (isSignificantlyOlder) return false

        // Reject wild teleport spikes (> 300 km/h in < 5s) from low-accuracy fixes
        if (timeDelta in 1..5000L && candidate.accuracy > 25f) {
            val jumpM = GeoMath.distanceMeters(
                LatLng(current.latitude, current.longitude),
                LatLng(candidate.latitude, candidate.longitude)
            )
            val speedMs = jumpM / (timeDelta / 1000.0)
            if (speedMs > 85.0) return false
        }

        val accDelta = (candidate.accuracy - current.accuracy).toInt()
        val isMoreAccurate = accDelta < 0
        val isSignificantlyLessAccurate = accDelta > 45
        val isSameProvider = candidate.provider == current.provider
        if (isMoreAccurate) return true
        if (timeDelta > 0 && !isSignificantlyLessAccurate) return true
        if (timeDelta > 0 && isSameProvider && candidate.accuracy <= 65f) return true
        return false
    }

    private fun resolveSmoothBearing(location: Location, pos: LatLng, prev: Location?): Double {
        if (location.hasBearing() && location.speed >= 1.5f) {
            lastValidBearingDeg = location.bearing.toDouble()
            return lastValidBearingDeg
        }
        if (prev != null && location.accuracy <= 30f) {
            val prevPos = LatLng(prev.latitude, prev.longitude)
            if (GeoMath.distanceMeters(prevPos, pos) >= 4.0) {
                lastValidBearingDeg = GeoMath.bearingDegrees(prevPos, pos)
                return lastValidBearingDeg
            }
        }
        return if (_state.value.isNavigating && lastValidBearingDeg == 0.0) {
            computeRouteBearing(pos)
        } else {
            lastValidBearingDeg
        }
    }

    private val initialLocationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            if (!isBetterLocation(location, bestLocation)) return
            val prev = bestLocation
            bestLocation = location
            val pos = LatLng(location.latitude, location.longitude)
            lastKnownLocation = pos
            val bearing = resolveSmoothBearing(location, pos, prev)
            if (!_state.value.isNavigating) {
                _state.value = _state.value.copy(
                    frameState = _state.value.frameState.copy(currentPos = pos, bearingDeg = bearing),
                    gpsAccuracyMeters = location.accuracy,
                    hasGpsFix = true
                )
            }
            // Keep refining until we lock onto a crisp <= 15m fix
            if (location.accuracy <= 15f) {
                try { locationManager.removeUpdates(this) } catch (_: Exception) {}
            }
        }
    }
    private var currentSettings = AppSettings()
    private var gmapsBridgeEnabled = true
    private var lastGmapsSignature = ""
    private var lastGmapsRoad = ""
    private var gmapsPartialStreak = 0
    private var lastGmapsSendMs = 0L

    private val timeFormat = SimpleDateFormat("HH:mm", Locale.getDefault())

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            if (_state.value.isMockMode || isSpeedTestRunning()) return
            if (!isBetterLocation(location, bestLocation)) return
            val prev = bestLocation
            bestLocation = location
            val pos = LatLng(location.latitude, location.longitude)
            lastKnownLocation = pos
            val bearing = resolveSmoothBearing(location, pos, prev)
            val speedKmh = (location.speed * 3.6f).toInt().coerceAtLeast(0)
            currentGpsAccuracyMeters = location.accuracy
            _state.value = _state.value.copy(
                gpsAccuracyMeters = location.accuracy,
                hasGpsFix = true
            )
            processPositionUpdate(pos, bearing, speedKmh)
        }
    }

    override fun onCreate() {
        super.onCreate()
        bleManager = EpdBleManager(this)
        locationManager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        apiClient = ProxyApiClient { currentSettings }
        instance = this
        loadSettings()
        createNotificationChannel()

        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "EinkNav::NavCpuLock")

        scope.launch {
            bleManager.state.collect { bleState ->
                _state.value = _state.value.copy(ble = bleState)
                if (bleState.connectedAddress != null) {
                    getSharedPreferences(PREFS, MODE_PRIVATE)
                        .edit()
                        .putString("last_ble_mac", bleState.connectedAddress)
                        .apply()
                }
            }
        }

        // Render initial desk preview immediately
        renderAndOptionallySend(
            NavFrameState(currentPos = readLastKnownGps()?.also { lastKnownLocation = it } ?: lastKnownLocation, minimapRadiusMeters = currentSettings.minimapRadiusMeters, timeText = nowHHMM(), batteryPercent = readBatteryPercent()),
            forceSend = false,
            forceFull = true,
            reason = "Xem trước 250×128"
        )
        refreshInitialLocation()

        // Auto-reconnect last tag if known
        val savedMac = getSharedPreferences(PREFS, MODE_PRIVATE).getString("last_ble_mac", null)
        if (!savedMac.isNullOrBlank()) {
            try {
                bleManager.connect(savedMac)
            } catch (_: Exception) {
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        promoteToForeground("Sẵn sàng dẫn đường E-Ink")
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    fun getSettings(): AppSettings = currentSettings

    fun setGmapsBridgeEnabled(enabled: Boolean) {
        gmapsBridgeEnabled = enabled
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean("gmaps_bridge", enabled).apply()
        _state.value = _state.value.copy(gmapsBridgeEnabled = enabled)
    }

    fun updateSettings(newSettings: AppSettings) {
        currentSettings = newSettings
        scheduler.preferPartial = newSettings.fastPartialRefresh
        scheduler.fullRefreshEveryN = newSettings.fullRefreshEveryN
        scheduler.minPartialIntervalMs = newSettings.partialIntervalMs
        getSharedPreferences(PREFS, MODE_PRIVATE).edit()
            .putString("proxy_url", newSettings.proxyBaseUrl)
            .putString("app_token", newSettings.appToken)
            .putBoolean("fast_partial", newSettings.fastPartialRefresh)
            .putInt("full_every_n", newSettings.fullRefreshEveryN)
            .putInt("rotation_deg", newSettings.rotationDeg)
            .putString("travel_mode", newSettings.travelMode)
            .putLong("partial_interval_ms", newSettings.partialIntervalMs)
            .putInt("minimap_radius_m", newSettings.minimapRadiusMeters.coerceIn(100, 5000))
            .putInt("schema_ver", 3)
            .apply()
    }

    private fun loadSettings() {
        val sp = getSharedPreferences(PREFS, MODE_PRIVATE)
        val schemaVer = sp.getInt("schema_ver", 1)
        gmapsBridgeEnabled = sp.getBoolean("gmaps_bridge", true)

        // Auto-migrate v1.0.0..v1.0.4 installs: flip 90° -> 270° and pre-fill live Cloud Run proxy if empty
        if (schemaVer < 3) {
            val oldProxy = sp.getString("proxy_url", "")?.trim() ?: ""
            val cleanProxy = if (oldProxy.isBlank() || oldProxy.contains("YOUR-SUBDOMAIN")) {
                AppSettings.DEFAULT_PROXY_URL
            } else {
                oldProxy
            }
            val edit = sp.edit()
                .putString("proxy_url", cleanProxy)
                .putInt("schema_ver", 3)
            if (schemaVer < 2) edit.putInt("rotation_deg", 270)
            edit.apply()
        }

        currentSettings = AppSettings(
            proxyBaseUrl = sp.getString("proxy_url", AppSettings.DEFAULT_PROXY_URL) ?: AppSettings.DEFAULT_PROXY_URL,
            appToken = sp.getString("app_token", AppSettings.DEFAULT_APP_TOKEN) ?: AppSettings.DEFAULT_APP_TOKEN,
            fastPartialRefresh = sp.getBoolean("fast_partial", true),
            fullRefreshEveryN = sp.getInt("full_every_n", 6),
            rotationDeg = sp.getInt("rotation_deg", 270),
            travelMode = sp.getString("travel_mode", "TWO_WHEELER") ?: "TWO_WHEELER",
            partialIntervalMs = sp.getLong("partial_interval_ms", 2000L).coerceIn(500L, 10000L),
            minimapRadiusMeters = sp.getInt("minimap_radius_m", 260).coerceIn(100, 5000)
        )
        scheduler.preferPartial = currentSettings.fastPartialRefresh
        scheduler.minPartialIntervalMs = currentSettings.partialIntervalMs
        scheduler.fullRefreshEveryN = currentSettings.fullRefreshEveryN
        _state.value = _state.value.copy(gmapsBridgeEnabled = gmapsBridgeEnabled)
    }

    /**
     * Called by GoogleMapsNotificationListener whenever the official Google Maps app updates
     * its live turn-by-turn navigation notification. Renders clean Turn-Only 250x128 1-bit HUD.
     */
    fun onGoogleMapsNotification(data: GmapsNotificationData) {
        if (!gmapsBridgeEnabled) return
        // Do not overwrite if user explicitly started built-in Mock GPS demo
        if (_state.value.isMockMode || isSpeedTestRunning()) return

        val nowMs = System.currentTimeMillis()
        val sig = "${data.distanceText}|${data.roadOrInstruction}|${data.inferredManeuver}"
        val roadChanged = data.roadOrInstruction != lastGmapsRoad
        if (sig == lastGmapsSignature && nowMs - lastGmapsSendMs < 4000L) return
        if (!roadChanged && nowMs - lastGmapsSendMs < 1200L) return

        val allowFullAntiGhost = currentSettings.fullRefreshEveryN > 0
        val fullRefresh = !currentSettings.fastPartialRefresh ||
            (allowFullAntiGhost && (
                roadChanged ||
                lastGmapsSignature.isEmpty() ||
                gmapsPartialStreak >= maxOf(currentSettings.fullRefreshEveryN, 2)
            ))

        lastGmapsSignature = sig
        lastGmapsRoad = data.roadOrInstruction
        lastGmapsSendMs = nowMs
        gmapsPartialStreak = if (fullRefresh) 0 else gmapsPartialStreak + 1

        val bmp = CpuMapRenderer.renderNotificationMode(
            distanceText = data.distanceText,
            roadOrInstruction = data.roadOrInstruction,
            etaSubtext = data.etaSubtext,
            maneuver = data.inferredManeuver,
            googleIconBitmap = data.turnIconBitmap,
            timeText = nowHHMM(),
            batteryPercent = readBatteryPercent()
        )

        val reason = if (fullRefresh) {
            if (roadChanged) "Google Maps: Đổi ngã rẽ → Full" else "Google Maps: Full Refresh"
        } else {
            "Google Maps: Partial nhanh"
        }

        _state.value = _state.value.copy(
            isGmapsNotifMode = true,
            statusMessage = "Đang đồng bộ Google Maps gốc",
            frameState = _state.value.frameState.copy(
                shortLabel = data.roadOrInstruction,
                distanceToTurnMeters = data.distanceMetersEstimate,
                maneuver = data.inferredManeuver
            ),
            previewBitmap = bmp,
            lastRefreshReason = reason
        )

        updateNotification("Google Maps: ${data.distanceText} · ${data.roadOrInstruction}")
        pushBitmapToBleIfConnected(bmp, fullRefresh)
    }

    fun onGoogleMapsNotificationCleared() {
        lastGmapsSignature = ""
        lastGmapsRoad = ""
        gmapsPartialStreak = 0
        if (_state.value.isGmapsNotifMode) {
            _state.value = _state.value.copy(
                isGmapsNotifMode = false,
                statusMessage = "Google Maps đã kết thúc dẫn đường"
            )
            updateNotification("E-Ink Nav · Sẵn sàng")
        }
    }

    private fun pushBitmapToBleIfConnected(bmp: Bitmap, fullRefresh: Boolean) {
        if (!bleManager.state.value.isConnected) return
        val pixels = IntArray(CpuMapRenderer.WIDTH * CpuMapRenderer.HEIGHT)
        bmp.getPixels(pixels, 0, CpuMapRenderer.WIDTH, 0, 0, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT)
        val bwPlane = EpdCodec.packArgbTo1BitBw(
            pixels = pixels,
            width = CpuMapRenderer.WIDTH,
            height = CpuMapRenderer.HEIGHT,
            rotationDeg = currentSettings.rotationDeg
        )
        bleManager.enqueueBwFrame(bwPlane, fullRefresh = fullRefresh)
    }

    fun startBleScan() = bleManager.startScan()
    fun connectBle(address: String) = bleManager.connect(address)
    fun disconnectBle() = bleManager.disconnect()
    fun returnTagToClock() = bleManager.returnToClockMode()

    suspend fun searchPlaces(query: String): Result<List<PlaceResult>> =
        apiClient.searchPlaces(query, lastKnownLocation)

    fun sendTestFrameNow() {
        val frame = NavFrameState(
            stepIndex = 0,
            maneuver = "TURN_RIGHT",
            shortLabel = "Rẽ phải",
            streetName = "Phố Tràng Tiền",
            distanceToTurnMeters = 150,
            minimapRadiusMeters = currentSettings.minimapRadiusMeters,
            timeText = nowHHMM(),
            batteryPercent = readBatteryPercent()
        )
        renderAndOptionallySend(frame, forceSend = true, forceFull = true, reason = "Ảnh test B&W (Full)")
    }

    private var speedTestJob: Job? = null

    fun setPartialIntervalMs(ms: Long) {
        val clamped = ms.coerceIn(500L, 10000L)
        currentSettings = currentSettings.copy(partialIntervalMs = clamped)
        scheduler.minPartialIntervalMs = clamped
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putLong("partial_interval_ms", clamped).apply()
    }

    fun getFastRefreshModeLabel(): String {
        if (!::bleManager.isInitialized) return "Chế độ: Cục bộ 0.35s"
        return when (bleManager.fastRefreshMode) {
            0 -> "Chế độ: Siêu tốc 0.25s"
            1 -> "Chế độ: Cục bộ 0.35s"
            2 -> "Chế độ: Rõ nét 0.55s"
            3 -> "Chế độ: Đậm 0.9s"
            4 -> "Chế độ: Khử mờ 5s"
            else -> "Chế độ: Full 0x05"
        }
    }

    fun setMinimapRadiusMeters(meters: Int, pushToTag: Boolean = false) {
        val clamped = meters.coerceIn(100, 5000)
        currentSettings = currentSettings.copy(minimapRadiusMeters = clamped)
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putInt("minimap_radius_m", clamped).apply()
        val updatedFrame = _state.value.frameState.copy(minimapRadiusMeters = clamped)
        renderAndOptionallySend(
            frame = updatedFrame,
            forceSend = pushToTag,
            forceFull = false,
            reason = "Bán kính minimap: ${clamped}m"
        )
    }

    fun getFastRefreshMode(): Int = if (::bleManager.isInitialized) bleManager.fastRefreshMode else 1

    fun getFastRefreshModeShortLabel(): String = when (getFastRefreshMode()) {
        0 -> "0.25s"
        1 -> "0.35s"
        2 -> "0.55s"
        3 -> "0.9s"
        4 -> "5s"
        else -> "0x05"
    }

    fun setFastRefreshMode(mode: Int): String {
        if (!::bleManager.isInitialized) return "Chế độ: Cục bộ 0.35s"
        bleManager.fastRefreshMode = mode.coerceIn(0, 5)
        val label = getFastRefreshModeLabel()
        _state.value = _state.value.copy(statusMessage = "Đã đổi $label")
        return label
    }

    fun cycleFastRefreshMode(): String {
        if (!::bleManager.isInitialized) return "Chế độ: Cục bộ 0.35s"
        return setFastRefreshMode((bleManager.fastRefreshMode + 1) % 6)
    }

  fun isSpeedTestRunning(): Boolean = speedTestJob?.isActive == true

    fun stopSpeedTest() {
        if (speedTestJob?.isActive == true) {
            speedTestJob?.cancel()
            speedTestJob = null
        }
    }

    fun toggleMeterSpeedTest(): Boolean {
        if (speedTestJob?.isActive == true) {
            speedTestJob?.cancel()
            speedTestJob = null
            _state.value = _state.value.copy(statusMessage = "Đã dừng test 00-100m")
            return false
        }
        stopNavigation(keepRoute = true)
        speedTestJob = scope.launch {
            val startMs = System.currentTimeMillis()
            var framesSent = 0
            for (m in 0..100) {
                if (!isActive) break
                val frame = NavFrameState(
                    stepIndex = 0,
                    maneuver = "TURN_RIGHT",
                    shortLabel = "Test 00-100m",
                    streetName = "Đo tốc độ thẻ",
                    distanceToTurnMeters = m,
                    timeText = nowHHMM(),
                    batteryPercent = readBatteryPercent()
                )
                val bmp = CpuMapRenderer.render(frame)
                val pixels = IntArray(CpuMapRenderer.WIDTH * CpuMapRenderer.HEIGHT)
                bmp.getPixels(pixels, 0, CpuMapRenderer.WIDTH, 0, 0, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT)
                val bwPlane = EpdCodec.packArgbTo1BitBw(pixels, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT, currentSettings.rotationDeg)
                val dt = bleManager.sendBwFrameBlocking(bwPlane, fullRefresh = (m == 0))
                framesSent++
                val avgMs = ((System.currentTimeMillis() - startMs) / framesSent.coerceAtLeast(1))
                val targetSec = String.format("%.1f", currentSettings.partialIntervalMs / 1000.0)
                _state.value = _state.value.copy(
                    frameState = frame,
                    previewBitmap = bmp,
                    lastRefreshReason = "Test ${m}m · ${dt}ms/khung (TB ${avgMs}ms) · Nhịp ${targetSec}s",
                    statusMessage = "Đang test 00-100m: ${m}m (${dt}ms/khung)"
                )
                val waitMs = (currentSettings.partialIntervalMs - dt).coerceAtLeast(50L)
                delay(waitMs)
            }
            _state.value = _state.value.copy(statusMessage = "Xong test 00-100m ($framesSent khung)")
        }
        return true
    }

    fun previewRoute(destination: PlaceResult, onError: (String) -> Unit) {
        scope.launch {
            _state.value = _state.value.copy(statusMessage = "Đang tính tuyến tới ${destination.name}...")
            val origin = readLastKnownGps() ?: lastKnownLocation
            val res = apiClient.computeRoute(
                origin = origin,
                destination = LatLng(destination.lat, destination.lng),
                destinationName = destination.name,
                travelMode = currentSettings.travelMode
            )
            res.onSuccess { route ->
                stopSpeedTest()
                stopNavigation(keepRoute = true)
                activeRoute = route
                currentStepIdx = 0
                frozenMapPos = origin
                frozenMapBearing = computeRouteBearing(origin)
                cachedNearbyRoads = emptyList()
                lastRoadsFetchPos = null
                ensureNearbyRoadsAround(origin, route, force = true)
                val firstStep = route.steps.firstOrNull()
                val previewFrame = NavFrameState(
                    stepIndex = 0,
                    maneuver = firstStep?.maneuver ?: "STRAIGHT",
                    shortLabel = firstStep?.shortLabel ?: "Đi thẳng",
                    streetName = firstStep?.streetName ?: route.destinationName,
                    distanceToTurnMeters = firstStep?.distanceMeters ?: route.distanceMeters,
                    remainingTotalMeters = route.distanceMeters,
                    speedKmh = 0,
                    bearingDeg = computeRouteBearing(origin),
                    currentPos = origin,
                    mapAnchorPos = origin,
                    mapAnchorBearing = computeRouteBearing(origin),
                    routePolyline = route.polyline,
                    nearbyRoads = cachedNearbyRoads,
                    minimapRadiusMeters = currentSettings.minimapRadiusMeters.coerceIn(100, 5000),
                    timeText = nowHHMM(),
                    batteryPercent = readBatteryPercent(),
                    offRoute = false
                )
                _state.value = _state.value.copy(
                    isNavigating = false,
                    isMockMode = false,
                    activeRoute = route,
                    statusMessage = route.destinationName
                )
                renderAndOptionallySend(previewFrame, forceSend = false, forceFull = false, reason = "Xem trước tuyến")
            }.onFailure { err ->
                _state.value = _state.value.copy(statusMessage = "Lỗi tuyến: ${err.message}")
                onError(err.message ?: "Không tính được tuyến đường")
            }
        }
    }

    fun startActiveRouteReal(): Boolean {
        val route = activeRoute ?: return false
        beginRoute(route, mockMode = false)
        return true
    }

    fun startRealNavigation(destination: PlaceResult, onError: (String) -> Unit) {
        scope.launch {
            _state.value = _state.value.copy(statusMessage = "Đang tính tuyến...")
            val origin = readLastKnownGps() ?: lastKnownLocation
            val res = apiClient.computeRoute(
                origin = origin,
                destination = LatLng(destination.lat, destination.lng),
                destinationName = destination.name,
                travelMode = currentSettings.travelMode
            )
            res.onSuccess { route ->
                beginRoute(route, mockMode = false)
            }.onFailure { err ->
                _state.value = _state.value.copy(statusMessage = "Lỗi tuyến: ${err.message}")
                onError(err.message ?: "Không tính được tuyến đường")
            }
        }
    }

    fun startMockNavigation(routeOverride: NavRoute? = null) {
        val route = routeOverride ?: activeRoute ?: DemoRoutes.hanoiHoanKiemDemo()
        beginRoute(route, mockMode = true)
    }

    @SuppressLint("MissingPermission")
    private fun beginRoute(route: NavRoute, mockMode: Boolean) {
        stopSpeedTest()
        stopNavigation(keepRoute = true)
        activeRoute = route
        cachedNearbyRoads = emptyList()
        lastRoadsFetchPos = null
        lastRoadsFetchMs = 0L
        lastRerouteMs = System.currentTimeMillis()
        val initialCenter = if (mockMode) (route.polyline.firstOrNull() ?: lastKnownLocation) else lastKnownLocation
        ensureNearbyRoadsAround(initialCenter, route, force = true)
        currentStepIdx = 0
        frozenMapPos = null
        frozenMapBearing = null
        frozenMapDist = null
        scheduler.reset()
        offRouteDetector.reset()

        promoteToForeground("Đang dẫn đường: ${route.destinationName}")
        if (wakeLock?.isHeld == false) {
            wakeLock?.acquire(4 * 60 * 60 * 1000L) // up to 4h trip safety cap
        }

        _state.value = _state.value.copy(
            isNavigating = true,
            isMockMode = mockMode,
            activeRoute = route,
            statusMessage = if (mockMode) "Đang chạy thử (${route.destinationName})" else "Đang dẫn đường (${route.destinationName})"
        )

        if (mockMode) {
            launchMockTrip(route)
        } else {
            try {
                try { locationManager.removeUpdates(initialLocationListener) } catch (_: Exception) {}
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    locationManager.allProviders.contains(LocationManager.FUSED_PROVIDER)) {
                    locationManager.requestLocationUpdates(LocationManager.FUSED_PROVIDER, 600L, 1f, locationListener, Looper.getMainLooper())
                }
                if (locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                    locationManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 500L, 1f, locationListener, Looper.getMainLooper())
                }
                if (locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                    locationManager.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, 2500L, 5f, locationListener, Looper.getMainLooper())
                }
            } catch (e: SecurityException) {
                _state.value = _state.value.copy(statusMessage = "Thiếu quyền GPS: ${e.message}")
            }
            val startPos = route.polyline.firstOrNull() ?: lastKnownLocation
            processPositionUpdate(startPos, computeRouteBearing(startPos), 0)
        }
    }

    private fun launchMockTrip(route: NavRoute) {
        val poly = route.polyline
        if (poly.size < 2) return
        mockJob = scope.launch {
            var segIdx = 0
            var frac = 0.0
            // Comfortable desk-test pace (~16 km/h, ~6.8m per 1.5s tick) so E-Ink Partial updates are crystal clear!
            // Dynamic speed via mockSpeedKmh (10..250 km/h)
            while (isActive && segIdx < poly.size - 1) {
                val a = poly[segIdx]
                val b = poly[segIdx + 1]
                val segDist = GeoMath.distanceMeters(a, b).coerceAtLeast(1.0)
                val pos = LatLng(
                    a.lat + (b.lat - a.lat) * frac,
                    a.lng + (b.lng - a.lng) * frac
                )
                val bearing = GeoMath.bearingDegrees(a, b)
                val speedKmh = mockSpeedKmh.coerceIn(10, 250)
                val stepMetersPerTick = speedKmh / 3.6
                processPositionUpdate(pos, bearing, speedKmh)

                delay(1000L)
                frac += stepMetersPerTick / segDist
                while (frac >= 1.0 && segIdx < poly.size - 1) {
                    frac -= 1.0
                    segIdx++
                }
            }
            // Final arrival frame
            val end = poly.last()
            currentStepIdx = route.steps.lastIndex.coerceAtLeast(0)
            processPositionUpdate(end, 0.0, 0)
        }
    }

    fun stopNavigation(keepRoute: Boolean = false) {
        mockJob?.cancel()
        mockJob = null
        arrivedCleanJob?.cancel()
        arrivedCleanJob = null
        try {
            locationManager.removeUpdates(locationListener)
        } catch (_: Exception) {
        }
        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }
        if (!keepRoute) {
            activeRoute = null
            _state.value = _state.value.copy(
                isNavigating = false,
                isMockMode = false,
                activeRoute = null,
                frameState = _state.value.frameState.copy(
                    currentPos = lastKnownLocation,
                    routePolyline = emptyList(),
                    distanceToTurnMeters = 0,
                    shortLabel = "Sẵn sàng",
                    maneuver = "STRAIGHT",
                    offRoute = false
                ),
                statusMessage = "Đã huỷ dẫn đường"
            )
            renderAndOptionallySend(_state.value.frameState, forceSend = false, forceFull = false, reason = "Đã huỷ tuyến")
        } else {
            _state.value = _state.value.copy(
                isNavigating = false,
                isMockMode = false,
                statusMessage = "Đã dừng dẫn đường"
            )
        }
        updateNotification("E-Ink Nav · ${if (!keepRoute) "Đã huỷ dẫn đường" else "Đã dừng dẫn đường"}")
    }

    private var frozenMapPos: LatLng? = null
    private var frozenMapBearing: Double? = null
    private var frozenMapDist: Int? = null

    private fun processPositionUpdate(pos: LatLng, bearingDeg: Double, speedKmh: Int) {
        val route = activeRoute ?: return
        val steps = route.steps
        if (steps.isEmpty()) return

        // Advance step when within 25m of current step end
        while (currentStepIdx < steps.lastIndex) {
            val dEnd = GeoMath.distanceMeters(pos, steps[currentStepIdx].end)
            if (dEnd < 25.0) currentStepIdx++ else break
        }

        val step = steps[currentStepIdx]
        val hasValidStepEnd = kotlin.math.abs(step.end.lat) > 0.001 || kotlin.math.abs(step.end.lng) > 0.001
        val fallbackEnd = route.polyline.lastOrNull(); val distToTurn = if (hasValidStepEnd) GeoMath.distanceMeters(pos, step.end).toInt() else if (fallbackEnd != null) GeoMath.distanceMeters(pos, fallbackEnd).toInt() else step.distanceMeters.coerceAtLeast(0)
        val remainingTotal = distToTurn + steps.drop(currentStepIdx + 1).sumOf { it.distanceMeters }

        // Refresh nearby branch roads dynamically around live position (supports 300km+ long routes!)
        ensureNearbyRoadsAround(pos, route, force = false)

        // Guarded off-route detection: never reroute when stationary/indoors or when GPS accuracy is noisy
        val nowMs = System.currentTimeMillis()
        var isOffRoute = false
        if (!_state.value.isMockMode && route.polyline.size >= 2) {
            val devMeters = GeoMath.minDistanceToPolylineMeters(pos, route.polyline)
            val goodFix = currentGpsAccuracyMeters in 0.1f..25f
            val moving = speedKmh >= 8
            val dynamicThresh = maxOf(65.0, currentGpsAccuracyMeters.toDouble() * 2.5)
            if (goodFix && moving && devMeters > dynamicThresh) {
                isOffRoute = true
                if (offRouteDetector.update(devMeters, nowMs) && (nowMs - lastRerouteMs) >= 25_000L) {
                    lastRerouteMs = nowMs
                    triggerReroute(pos, route)
                }
            } else {
                offRouteDetector.reset()
            }
        }

        val decision = scheduler.evaluate(
            stepIndex = currentStepIdx,
            distanceMeters = distToTurn,
            speedKmh = speedKmh,
            offRoute = isOffRoute,
            nowMs = nowMs,
            bearingDeg = bearingDeg
        )

        // Check if moving vehicle arrow has reached the edge of the frozen minimap frame (~260m lookahead)
        var arrowLeftFrame = false
        val anchor = frozenMapPos
        val anchorB = frozenMapBearing
        if (anchor != null && anchorB != null) {
            val cosLat = kotlin.math.cos(Math.toRadians(anchor.lat))
            val eastM = (pos.lng - anchor.lng) * (111412.84 * cosLat)
            val northM = (pos.lat - anchor.lat) * 111132.92
            val bRad = Math.toRadians(anchorB)
            val rx = eastM * kotlin.math.cos(bRad) - northM * kotlin.math.sin(bRad)
            val ry = eastM * kotlin.math.sin(bRad) + northM * kotlin.math.cos(bRad)
            val scale = 88.0 / currentSettings.minimapRadiusMeters.coerceIn(100, 5000).toDouble()
            val carX = 64.0 + rx * scale
            val carY = 98.0 - ry * scale
            arrowLeftFrame = (carX < 20.0 || carX > 108.0 || carY < 22.0 || carY > 114.0)
        }

        // Only shift minimap background when turning/changing heading, arrow reaches frame edge, or anti-ghost refresh
        if (frozenMapPos == null || decision.updateMap || arrowLeftFrame) {
            frozenMapPos = pos
            frozenMapBearing = bearingDeg
            frozenMapDist = distToTurn
        }

        val frame = NavFrameState(
            stepIndex = currentStepIdx,
            maneuver = step.maneuver,
            shortLabel = step.shortLabel,
            streetName = step.streetName,
            distanceToTurnMeters = distToTurn,
            remainingTotalMeters = remainingTotal,
            speedKmh = speedKmh,
            bearingDeg = bearingDeg,
            currentPos = pos,
            mapAnchorPos = frozenMapPos,
            mapAnchorBearing = frozenMapBearing,
            mapAnchorDistanceMeters = frozenMapDist,
            routePolyline = route.polyline,
            nearbyRoads = cachedNearbyRoads,
            minimapRadiusMeters = currentSettings.minimapRadiusMeters,
            timeText = nowHHMM(),
            batteryPercent = readBatteryPercent(),
            offRoute = isOffRoute
        )

        val notifTitle = "${GeoMath.formatDistanceCompact(distToTurn)} · ${step.shortLabel}"
        updateNotification("$notifTitle (${step.streetName})")

        renderAndOptionallySend(
            frame = frame,
            forceSend = decision.shouldSend || arrowLeftFrame,
            forceFull = decision.fullRefresh,
            reason = decision.reason
        )

        val stoppedAtDestination = (currentStepIdx >= steps.lastIndex && distToTurn <= 30 && speedKmh <= 3)
        if (stoppedAtDestination) {
            if (arrivedCleanJob == null) {
                arrivedCleanJob = scope.launch {
                    delay(20_000L)
                    if (!isActive || activeRoute == null) return@launch
                    renderAndOptionallySend(
                        frame = frame.copy(timeText = nowHHMM(), batteryPercent = readBatteryPercent()),
                        forceSend = true,
                        forceFull = true,
                        reason = "Dừng ở đích >20s → Làm mới toàn màn nhanh"
                    )
                }
            }
        } else if (arrivedCleanJob != null) {
            arrivedCleanJob?.cancel()
            arrivedCleanJob = null
        }
    }

    private fun ensureNearbyRoadsAround(pos: LatLng, route: NavRoute, force: Boolean) {
        val nowMs = System.currentTimeMillis()
        val prevPos = lastRoadsFetchPos
        val movedFar = prevPos == null || GeoMath.distanceMeters(prevPos, pos) >= 800.0
        val retryEmpty = cachedNearbyRoads.isEmpty() && (nowMs - lastRoadsFetchMs) >= 12_000L
        if (!force && !movedFar && !retryEmpty) return
        if (nearbyRoadsJob?.isActive == true) return

        lastRoadsFetchPos = pos
        lastRoadsFetchMs = nowMs
        nearbyRoadsJob = scope.launch {
            val rad = currentSettings.minimapRadiusMeters.coerceIn(300, 2200)
            val roads = apiClient.fetchNearbyBranchRoads(route.polyline, pos, rad)
            if (isActive && activeRoute === route && roads.isNotEmpty()) {
                cachedNearbyRoads = roads
                val cur = _state.value.frameState
                if (_state.value.isNavigating) {
                    renderAndOptionallySend(
                        frame = cur.copy(nearbyRoads = roads),
                        forceSend = true,
                        forceFull = false,
                        reason = "Đã tải ${roads.size} đường nhánh"
                    )
                }
            }
        }
    }

    private fun triggerReroute(origin: LatLng, oldRoute: NavRoute) {
        val dest = oldRoute.polyline.lastOrNull() ?: return
        scope.launch {
            _state.value = _state.value.copy(statusMessage = "Lệch tuyến >40m · Đang tìm lại đường...")
            apiClient.computeRoute(origin, dest, oldRoute.destinationName, currentSettings.travelMode)
                .onSuccess { newRoute ->
                    activeRoute = newRoute
                    currentStepIdx = 0
                    scheduler.reset()
                    _state.value = _state.value.copy(
                        activeRoute = newRoute,
                        statusMessage = "Đã cập nhật tuyến mới"
                    )
                }
        }
    }

    private fun renderAndOptionallySend(
        frame: NavFrameState,
        forceSend: Boolean,
        forceFull: Boolean,
        reason: String
    ) {
        val bmp = CpuMapRenderer.render(frame)
        _state.value = _state.value.copy(
            frameState = frame,
            previewBitmap = bmp,
            lastRefreshReason = reason
        )

        if (forceSend && bleManager.state.value.isConnected) {
            val pixels = IntArray(CpuMapRenderer.WIDTH * CpuMapRenderer.HEIGHT)
            bmp.getPixels(pixels, 0, CpuMapRenderer.WIDTH, 0, 0, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT)
            val bwPlane = EpdCodec.packArgbTo1BitBw(
                pixels = pixels,
                width = CpuMapRenderer.WIDTH,
                height = CpuMapRenderer.HEIGHT,
                rotationDeg = currentSettings.rotationDeg
            )
            bleManager.enqueueBwFrame(bwPlane, fullRefresh = forceFull)
        }
    }

    private fun computeRouteBearing(pos: LatLng): Double {
        val poly = activeRoute?.polyline ?: return 0.0
        if (poly.size < 2) return 0.0
        return GeoMath.bearingDegrees(pos, poly[1])
    }

    @SuppressLint("MissingPermission")
    private fun readLastKnownLocationObj(): Location? {
        return try {
            val providers = mutableListOf(
                LocationManager.GPS_PROVIDER,
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                locationManager.allProviders.contains(LocationManager.FUSED_PROVIDER)) {
                providers.add(0, LocationManager.FUSED_PROVIDER)
            }
            var chosen: Location? = null
            for (provider in providers) {
                val loc = try { locationManager.getLastKnownLocation(provider) } catch (_: Exception) { null }
                if (loc != null && isBetterLocation(loc, chosen)) {
                    chosen = loc
                }
            }
            chosen
        } catch (_: Exception) {
            null
        }
    }

    @SuppressLint("MissingPermission")
    private fun readLastKnownGps(): LatLng? {
        val loc = readLastKnownLocationObj() ?: return null
        if (isBetterLocation(loc, bestLocation)) bestLocation = loc
        return LatLng(loc.latitude, loc.longitude)
    }

    @SuppressLint("MissingPermission")
    fun refreshInitialLocation() {
        readLastKnownLocationObj()?.let { loc ->
            if (isBetterLocation(loc, bestLocation)) bestLocation = loc
            val pos = LatLng(loc.latitude, loc.longitude)
            lastKnownLocation = pos
            if (!_state.value.isNavigating) {
                _state.value = _state.value.copy(
                    frameState = _state.value.frameState.copy(currentPos = pos),
                    gpsAccuracyMeters = loc.accuracy,
                    hasGpsFix = true
                )
            }
        }
        if (!_state.value.isNavigating) {
            try { locationManager.removeUpdates(initialLocationListener) } catch (_: Exception) {}
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                locationManager.allProviders.contains(LocationManager.FUSED_PROVIDER)) {
                try { locationManager.requestLocationUpdates(LocationManager.FUSED_PROVIDER, 1000L, 1f, initialLocationListener, Looper.getMainLooper()) } catch (_: Exception) {}
            }
            try { locationManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 1f, initialLocationListener, Looper.getMainLooper()) } catch (_: Exception) {}
            try { locationManager.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, 1500L, 3f, initialLocationListener, Looper.getMainLooper()) } catch (_: Exception) {}
        }
    }

    private fun nowHHMM(): String = timeFormat.format(Date())

    private fun readBatteryPercent(): Int {
        val intent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, 80) ?: 80
        val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        return ((level * 100) / scale.coerceAtLeast(1)).coerceIn(0, 100)
    }

    private fun createNotificationChannel() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ch = NotificationChannel(CHANNEL_ID, "Dẫn đường E-Ink", NotificationManager.IMPORTANCE_LOW)
        nm.createNotificationChannel(ch)
    }

    private fun buildNotification(text: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java)
        val pi = PendingIntent.getActivity(this, 0, openIntent, PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_nav_notification)
            .setContentTitle("E-Ink Google Maps Nav")
            .setContentText(text)
            .setOngoing(true)
            .setContentIntent(pi)
            .build()
    }

    private fun promoteToForeground(text: String) {
        val notif = buildNotification(text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            try {
                startForeground(
                    NOTIF_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                )
            } catch (_: SecurityException) {
                try {
                    startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
                } catch (_: Exception) {
                    startForeground(NOTIF_ID, notif)
                }
            }
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }

    private fun updateNotification(text: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIF_ID, buildNotification(text))
    }

    override fun onDestroy() {
        stopNavigation()
        bleManager.close()
        scope.cancel()
        instance = null
        super.onDestroy()
    }
}
