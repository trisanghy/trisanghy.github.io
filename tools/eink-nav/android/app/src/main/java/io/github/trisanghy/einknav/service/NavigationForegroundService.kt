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
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.LocationManager
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.Granularity
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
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
import io.github.trisanghy.einknav.net.NearbyRoadCache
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
import kotlin.math.roundToInt
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

data class NavServiceState(
    val isNavigating: Boolean = false,
    val isMockMode: Boolean = false,
    val isRouting: Boolean = false,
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
        private const val CHANNEL_ID = "eink_nav_live_v2"
        private const val NOTIF_ID = 250128
        private const val PREFS = "eink_nav_prefs"
        private const val VOICE_GAP_MS = 1_800L
        private const val VOICE_SAME_TYPE_GAP_MS = 800L
        private const val VOICE_TTL_MS = 3_000L
        private const val VOICE_MAX_SPEAK_MS = 4_500L

        private val _state = MutableStateFlow(NavServiceState())
        val state: StateFlow<NavServiceState> = _state.asStateFlow()

        @Volatile
        var instance: NavigationForegroundService? = null
            private set
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private lateinit var bleManager: EpdBleManager
    private lateinit var locationManager: LocationManager
    private lateinit var fusedLocationClient: FusedLocationProviderClient
    private lateinit var apiClient: ProxyApiClient
    private val roadCache by lazy { NearbyRoadCache(this) }
    private val scheduler = NavRefreshScheduler()
    private val offRouteDetector = OffRouteDetector()
    private var wakeLock: PowerManager.WakeLock? = null

    private var activeRoute: NavRoute? = null
    @Volatile private var cachedNearbyRoads: List<List<LatLng>> = emptyList()
    @Volatile private var cachedRoadMetas: List<RoadSegmentMeta> = emptyList()
    @Volatile private var cachedCameras: List<TrafficCamera> = emptyList()
    private var nearbyRoadsJob: Job? = null
    private var zoomRefetchJob: Job? = null
    @Volatile private var lastRoadsFetchPos: LatLng? = null
    @Volatile private var lastRoadsFetchRadius: Int = 0
    @Volatile private var lastRoadsFetchMs: Long = 0L
    @Volatile private var lastRerouteMs: Long = 0L
    @Volatile private var currentGpsAccuracyMeters: Float = 999f
    private var currentStepIdx = 0
    private var mockJob: Job? = null
    private var arrivedCleanJob: Job? = null
    private var lastKnownLocation: LatLng = LatLng(21.0285, 105.8542)
    private var bestLocation: Location? = null
    private var lastValidBearingDeg: Double = 0.0
    private var hasValidBearing: Boolean = false
    private var sensorManager: SensorManager? = null
    @Volatile private var compassHeadingDeg: Double? = null
    @Volatile private var compassHeadingMs: Long = 0L
    @Volatile private var lastSpeedMs: Float = 0f
    private var lastCompassUiPushMs: Long = 0L
    private val headingTrail = ArrayList<Pair<LatLng, Long>>()
    private var isWrongWay: Boolean = false
    private var wrongWayStreak: Int = 0
    private var wrongWayStartPos: LatLng? = null
    private var wrongWayStartMs: Long = 0L
    private var lastWrongWayRerouteMs: Long = 0L
    private val rotMatrix = FloatArray(9)
    private val orientAngles = FloatArray(3)

    private val compassListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            if (event.sensor.type == Sensor.TYPE_ROTATION_VECTOR || event.sensor.type == Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR) {
                SensorManager.getRotationMatrixFromVector(rotMatrix, event.values)
                SensorManager.getOrientation(rotMatrix, orientAngles)
                val rawDeg = normalizeDeg(Math.toDegrees(orientAngles[0].toDouble()))
                val nowMs = System.currentTimeMillis()
                val prev = compassHeadingDeg
                val smoothed = if (prev != null) circularLerp(prev, rawDeg, 0.25) else rawDeg
                compassHeadingDeg = smoothed
                compassHeadingMs = nowMs
                if (!_state.value.isMockMode && lastSpeedMs < 1.2f) {
                    val diff = kotlin.math.abs(shortestAngleDiff(lastValidBearingDeg, smoothed))
                    if ((!hasValidBearing || diff >= 6.0) && (nowMs - lastCompassUiPushMs) >= 250L) {
                        lastCompassUiPushMs = nowMs
                        lastValidBearingDeg = smoothed
                        hasValidBearing = true
                        _state.value = _state.value.copy(
                            frameState = _state.value.frameState.copy(bearingDeg = smoothed)
                        )
                    }
                }
            }
        }
        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private fun normalizeDeg(deg: Double): Double {
        val m = deg % 360.0
        return if (m < 0.0) m + 360.0 else m
    }

    private fun shortestAngleDiff(from: Double, to: Double): Double {
        var d = (to - from) % 360.0
        if (d > 180.0) d -= 360.0
        if (d < -180.0) d += 360.0
        return d
    }

    private fun circularLerp(from: Double, to: Double, alpha: Double): Double =
        normalizeDeg(from + shortestAngleDiff(from, to) * alpha)
    @get:JvmName("readMockSpeedKmh") @set:JvmName("assignMockSpeedKmh") @Volatile var mockSpeedKmh: Int = 40
    fun getMockSpeedKmh(): Int = mockSpeedKmh
    fun getLastKnownLocation(): LatLng = lastKnownLocation
    fun setMockSpeedKmh(kmh: Int) {
        val clamped = kmh.coerceIn(10, 2000)
        mockSpeedKmh = clamped
        currentSettings = currentSettings.copy(mockSpeedKmh = clamped)
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putInt("mock_speed_kmh", clamped).apply()
    }

    private fun isBetterLocation(candidate: Location, current: Location?): Boolean {
        if (candidate.latitude == 0.0 && candidate.longitude == 0.0) return false
        if (!candidate.hasAccuracy() || candidate.accuracy <= 0f) return current == null
        if (current == null) return candidate.accuracy <= 250f || candidate.provider == LocationManager.GPS_PROVIDER

        val timeDelta = candidate.time - current.time
        val isSignificantlyOlder = timeDelta < -15_000L
        if (isSignificantlyOlder) return false

        // Never let a coarse cell/Wi-Fi fix (> 45m) overwrite a crisp GNSS/Fused fix (<= 25m) within 3 minutes
        if (current.accuracy <= 25f && candidate.accuracy > 45f && timeDelta < 180_000L) {
            return false
        }
        // Never downgrade dramatically to a very coarse fix (> 100m) when we already have a better fix
        if (candidate.accuracy > 100f && candidate.accuracy > current.accuracy * 1.5f && timeDelta < 300_000L) {
            return false
        }

        // Reject wild teleport spikes (> 250 km/h) from low-accuracy fixes
        if (timeDelta in 1..15_000L && candidate.accuracy > 20f) {
            val jumpM = GeoMath.distanceMeters(
                LatLng(current.latitude, current.longitude),
                LatLng(candidate.latitude, candidate.longitude)
            )
            val speedMs = jumpM / (timeDelta / 1000.0)
            if (speedMs > 70.0) return false
        }

        val isSignificantlyNewer = timeDelta > 20_000L
        if (isSignificantlyNewer && candidate.accuracy <= 45f) return true

        val accDelta = (candidate.accuracy - current.accuracy).toInt()
        val isMoreAccurate = accDelta < 0
        val isSignificantlyLessAccurate = accDelta > 45
        val isSameProvider = candidate.provider == current.provider
        if (isMoreAccurate) return true
        if (timeDelta > 0 && !isSignificantlyLessAccurate) return true
        if (timeDelta > 0 && isSameProvider && candidate.accuracy <= 65f) return true
        return false
    }

    private fun computeMovementHistoryBearing(pos: LatLng, accuracy: Float, nowMs: Long): Pair<Double?, Double> {
        if (accuracy in 0.1f..35f) {
            val last = headingTrail.lastOrNull()
            if (last == null || GeoMath.distanceMeters(last.first, pos) >= 1.5 || (nowMs - last.second) >= 1500L) {
                headingTrail.add(Pair(pos, nowMs))
            }
            headingTrail.removeAll { nowMs - it.second > 18_000L }
            while (headingTrail.size > 10) headingTrail.removeAt(0)
        }
        if (headingTrail.size < 2) return Pair(null, 0.0)
        var bestAnchor: LatLng? = null
        var bestDist = 0.0
        for (i in headingTrail.size - 2 downTo 0) {
            val pt = headingTrail[i].first
            val d = GeoMath.distanceMeters(pt, pos)
            if (d >= 5.0) {
                bestAnchor = pt
                bestDist = d
                if (d >= 10.0) break
            }
        }
        return if (bestAnchor != null) Pair(GeoMath.bearingDegrees(bestAnchor, pos), bestDist) else Pair(null, 0.0)
    }

    private fun resolveSmoothBearing(location: Location, pos: LatLng, prev: Location?): Double {
        val nowMs = System.currentTimeMillis()
        val speedMs = if (location.hasSpeed()) location.speed.coerceAtLeast(0f) else 0f
        lastSpeedMs = speedMs
        val (trailB, trailDisp) = computeMovementHistoryBearing(pos, location.accuracy, nowMs)
        val hasCourse = location.hasBearing() && speedMs >= 1.3f
        val rawCourse = location.bearing.toDouble()
        val hasTrail = trailB != null && trailDisp >= 5.0
        val cb = compassHeadingDeg
        val hasCompass = cb != null && (nowMs - compassHeadingMs) <= 6_000L

        val target: Double? = when {
            speedMs >= 3.3f -> {
                if (hasCourse && hasTrail && trailB != null) circularLerp(trailB, rawCourse, 0.65)
                else if (hasCourse) rawCourse
                else trailB
            }
            speedMs >= 1.0f || hasTrail -> {
                val moveB = if (hasCourse && hasTrail && trailB != null) circularLerp(trailB, rawCourse, 0.5)
                    else trailB ?: if (hasCourse) rawCourse else null
                if (moveB != null && cb != null && hasCompass) {
                    val conflict = kotlin.math.abs(shortestAngleDiff(moveB, cb))
                    if (conflict > 85.0 && trailDisp >= 6.0) moveB else circularLerp(cb, moveB, 0.65)
                } else moveB ?: if (hasCompass) cb else null
            }
            else -> {
                if (hasCompass && cb != null) cb
                else if (hasValidBearing) lastValidBearingDeg
                else if (_state.value.isNavigating) computeRouteBearing(pos)
                else null
            }
        }

        if (target != null) {
            if (hasValidBearing) {
                val alpha = if (speedMs >= 3.3f) 0.50 else 0.35
                lastValidBearingDeg = circularLerp(lastValidBearingDeg, target, alpha)
            } else {
                lastValidBearingDeg = normalizeDeg(target)
                hasValidBearing = true
            }
        }
        return lastValidBearingDeg
    }

    private fun routeTangentBearingAhead(pos: LatLng, poly: List<LatLng>): Pair<Double, Double>? {
        if (poly.size < 2) return null
        var bestSeg = 0
        var bestD = Double.MAX_VALUE
        for (i in 0 until poly.size - 1) {
            val a = poly[i]
            val b = poly[i + 1]
            val dx = b.lng - a.lng
            val dy = b.lat - a.lat
            val len2 = dx * dx + dy * dy
            val t = if (len2 > 1e-12) (((pos.lng - a.lng) * dx + (pos.lat - a.lat) * dy) / len2).coerceIn(0.0, 1.0) else 0.0
            val proj = LatLng(a.lat + t * dy, a.lng + t * dx)
            val d = GeoMath.distanceMeters(pos, proj)
            if (d < bestD) {
                bestD = d
                bestSeg = i
            }
        }
        var aheadIdx = (bestSeg + 1).coerceAtMost(poly.lastIndex)
        var acc = 0.0
        while (aheadIdx < poly.lastIndex && acc < 20.0) {
            acc += GeoMath.distanceMeters(poly[aheadIdx], poly[aheadIdx + 1])
            aheadIdx++
        }
        val fromPt = poly[bestSeg]
        val toPt = poly[aheadIdx]
        if (GeoMath.distanceMeters(fromPt, toPt) < 1.5) return null
        return Pair(GeoMath.bearingDegrees(fromPt, toPt), bestD)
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

    private fun handleLocationUpdate(location: Location, isIdleProbe: Boolean) {
        if (!isIdleProbe && (_state.value.isMockMode || isSpeedTestRunning())) return
        if (!isBetterLocation(location, bestLocation)) return
        val prev = bestLocation
        bestLocation = location
        val pos = LatLng(location.latitude, location.longitude)
        lastKnownLocation = pos
        val bearing = resolveSmoothBearing(location, pos, prev)
        currentGpsAccuracyMeters = location.accuracy
        if (!_state.value.isNavigating) {
            _state.value = _state.value.copy(
                frameState = _state.value.frameState.copy(currentPos = pos, bearingDeg = bearing),
                gpsAccuracyMeters = location.accuracy,
                hasGpsFix = true
            )
        } else if (!isIdleProbe) {
            val speedKmh = (location.speed * 3.6f).toInt().coerceAtLeast(0)
            _state.value = _state.value.copy(
                gpsAccuracyMeters = location.accuracy,
                hasGpsFix = true
            )
            processPositionUpdate(pos, bearing, speedKmh)
        }
    }

    private val fusedNavCallback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            val loc = result.lastLocation ?: return
            handleLocationUpdate(loc, isIdleProbe = !_state.value.isNavigating)
        }
    }

    private val fusedIdleCallback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            val loc = result.lastLocation ?: return
            handleLocationUpdate(loc, isIdleProbe = true)
            if (loc.accuracy <= 10f) {
                try { fusedLocationClient.removeLocationUpdates(this) } catch (_: Exception) {}
            }
        }
    }

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            handleLocationUpdate(location, isIdleProbe = false)
        }
    }

    override fun onCreate() {
        super.onCreate()
        bleManager = EpdBleManager(this)
        locationManager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val rotSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
            ?: sensorManager?.getDefaultSensor(Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)
        if (rotSensor != null) {
            sensorManager?.registerListener(compassListener, rotSensor, SensorManager.SENSOR_DELAY_UI)
        }
        fusedLocationClient = LocationServices.getFusedLocationProviderClient(this)
        apiClient = ProxyApiClient(context = this) { currentSettings }
        instance = this
        loadSettings()
        createNotificationChannel()
        promoteToForeground("E-Ink Nav · Đang chạy nền")
        GoogleMapsNotificationListener.requestRebindIfEnabled(this)
        GoogleMapsNotificationListener.pendingGmapsData?.let { pending ->
            GoogleMapsNotificationListener.pendingGmapsData = null
            onGoogleMapsNotification(pending)
        }

        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "EinkNav::NavCpuLock")

        scope.launch {
            bleManager.state.collect { bleState ->
                _state.value = _state.value.copy(ble = bleState)
                val nowConnected = bleState.connectedAddress != null
                val nowMs = System.currentTimeMillis()
                if (nowConnected) {
                    getSharedPreferences(PREFS, MODE_PRIVATE)
                        .edit()
                        .putString("last_ble_mac", bleState.connectedAddress)
                        .apply()
                    if (!wasBleConnected && !_state.value.isNavigating && activeRoute == null) {
                        sendSmartStandbyClock(fullRefresh = false, bwClearRefresh = true)
                        _state.value = _state.value.copy(lastRefreshReason = "Mở app / kết nối thẻ → Mặt đồng hồ thông minh (B/W)")
                    }
                    lastBleDisconnectedAtMs = 0L
                } else if (wasBleConnected) {
                    lastBleDisconnectedAtMs = nowMs
                    smartClockTickJob?.cancel()
                    smartClockTickJob = null
                }
                wasBleConnected = nowConnected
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
        GoogleMapsNotificationListener.requestRebindIfEnabled(this)
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    fun getSettings(): AppSettings = currentSettings

    fun setGmapsBridgeEnabled(enabled: Boolean) {
        gmapsBridgeEnabled = enabled
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean("gmaps_bridge", enabled).apply()
        _state.value = _state.value.copy(gmapsBridgeEnabled = enabled)
    }

    fun setTravelMode(mode: String) {
        val norm = if (mode == "DRIVE") "DRIVE" else "TWO_WHEELER"
        if (currentSettings.travelMode == norm) return
        updateSettings(currentSettings.copy(travelMode = norm))
        recomputeActivePreviewIfNeeded()
    }

    fun toggleRouteOption(option: String) {
        val updated = when (option) {
            "highways" -> currentSettings.copy(avoidHighways = !currentSettings.avoidHighways)
            "tolls" -> currentSettings.copy(avoidTolls = !currentSettings.avoidTolls)
            "ferries" -> currentSettings.copy(avoidFerries = !currentSettings.avoidFerries)
            else -> return
        }
        updateSettings(updated)
        recomputeActivePreviewIfNeeded()
    }

    private fun recomputeActivePreviewIfNeeded() {
        val route = activeRoute
        if (route != null && !_state.value.isNavigating) {
            val dest = route.polyline.lastOrNull()
            if (dest != null) {
                previewRoute(
                    PlaceResult(name = route.destinationName, address = "", lat = dest.lat, lng = dest.lng, placeId = ""),
                    onError = {}
                )
            }
        }
    }

    fun updateSettings(newSettings: AppSettings) {
        val clockChanged = newSettings.smartClockStyle != currentSettings.smartClockStyle ||
            newSettings.smartClockWeatherEnabled != currentSettings.smartClockWeatherEnabled
        currentSettings = newSettings
        if (!newSettings.voiceAlertsEnabled) {
            try { ttsEngine?.stop() } catch (_: Throwable) {}
        }
        scheduler.preferPartial = newSettings.fastPartialRefresh
        scheduler.fullRefreshEveryN = newSettings.fullRefreshEveryN
        scheduler.minPartialIntervalMs = newSettings.partialIntervalMs
        if (::bleManager.isInitialized) {
            bleManager.fastRefreshMode = newSettings.fastRefreshMode.coerceIn(0, 4)
        }
        mockSpeedKmh = newSettings.mockSpeedKmh.coerceIn(10, 2000)
        getSharedPreferences(PREFS, MODE_PRIVATE).edit()
            .putString("proxy_url", newSettings.proxyBaseUrl)
            .putString("app_token", newSettings.appToken)
            .putBoolean("fast_partial", newSettings.fastPartialRefresh)
            .putInt("full_every_n", newSettings.fullRefreshEveryN)
            .putInt("rotation_deg", newSettings.rotationDeg)
            .putString("travel_mode", newSettings.travelMode)
            .putLong("partial_interval_ms", newSettings.partialIntervalMs)
            .putInt("minimap_radius_m", newSettings.minimapRadiusMeters.coerceIn(100, 5000))
            .putString("theme_mode", newSettings.themeMode)
            .putInt("fast_refresh_mode", newSettings.fastRefreshMode.coerceIn(0, 4))
            .putInt("mock_speed_kmh", newSettings.mockSpeedKmh.coerceIn(10, 2000))
            .putString("map_type", newSettings.mapType)
            .putBoolean("map_traffic", newSettings.showTraffic)
            .putBoolean("map_transit", newSettings.showTransit)
            .putBoolean("map_bike", newSettings.showBike)
            .putBoolean("auto_clock_on_arrive", newSettings.autoClockOnArrive)
            .putInt("auto_clock_delay_sec", newSettings.autoClockDelaySec.coerceIn(5, 600))
            .putBoolean("smart_zoom_enabled", newSettings.smartZoomEnabled)
            .putBoolean("voice_alerts_enabled", newSettings.voiceAlertsEnabled)
            .putBoolean("vibration_alerts_enabled", newSettings.vibrationAlertsEnabled)
            .putBoolean("alert_turns_enabled", newSettings.alertTurnsEnabled)
            .putBoolean("alert_overspeed_enabled", newSettings.alertOverspeedEnabled)
            .putBoolean("alert_current_speed_limit_enabled", newSettings.alertCurrentSpeedLimitEnabled)
            .putBoolean("alert_next_speed_limit_enabled", newSettings.alertNextSpeedLimitEnabled)
            .putBoolean("alert_residential_enabled", newSettings.alertResidentialEnabled)
            .putBoolean("alert_traffic_camera_enabled", newSettings.alertTrafficCameraEnabled)
            .putBoolean("trip_history_enabled", newSettings.tripHistoryEnabled)
            .putBoolean("smart_clock_weather_enabled", newSettings.smartClockWeatherEnabled)
            .putInt("smart_clock_style", newSettings.smartClockStyle.coerceIn(0, 3))
            .putInt("schema_ver", 3)
            .apply()
        if (clockChanged && !_state.value.isNavigating && activeRoute == null) {
            sendSmartStandbyClock(fullRefresh = false)
        }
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
            partialIntervalMs = sp.getLong("partial_interval_ms", 600L).coerceIn(300L, 10000L),
            minimapRadiusMeters = sp.getInt("minimap_radius_m", 260).coerceIn(100, 5000),
            themeMode = sp.getString("theme_mode", "AUTO") ?: "AUTO",
            fastRefreshMode = sp.getInt("fast_refresh_mode", 1).coerceIn(0, 4),
            mockSpeedKmh = sp.getInt("mock_speed_kmh", 40).coerceIn(10, 2000),
            mapType = sp.getString("map_type", "m") ?: "m",
            showTraffic = sp.getBoolean("map_traffic", false),
            showTransit = sp.getBoolean("map_transit", false),
            showBike = sp.getBoolean("map_bike", false),
            autoClockOnArrive = sp.getBoolean("auto_clock_on_arrive", true),
            autoClockDelaySec = sp.getInt("auto_clock_delay_sec", 20).coerceIn(5, 600),
            smartZoomEnabled = sp.getBoolean("smart_zoom_enabled", false),
            voiceAlertsEnabled = sp.getBoolean("voice_alerts_enabled", true),
            vibrationAlertsEnabled = sp.getBoolean("vibration_alerts_enabled", true),
            alertTurnsEnabled = sp.getBoolean("alert_turns_enabled", true),
            alertOverspeedEnabled = sp.getBoolean("alert_overspeed_enabled", true),
            alertCurrentSpeedLimitEnabled = sp.getBoolean("alert_current_speed_limit_enabled", true),
            alertNextSpeedLimitEnabled = sp.getBoolean("alert_next_speed_limit_enabled", true),
            alertResidentialEnabled = sp.getBoolean("alert_residential_enabled", true),
            alertTrafficCameraEnabled = sp.getBoolean("alert_traffic_camera_enabled", true),
            tripHistoryEnabled = sp.getBoolean("trip_history_enabled", true),
                    smartClockWeatherEnabled = true,
            smartClockStyle = sp.getInt("smart_clock_style", 1).coerceIn(0, 3)
        )
        if (::bleManager.isInitialized) {
            bleManager.fastRefreshMode = currentSettings.fastRefreshMode
        }
        mockSpeedKmh = currentSettings.mockSpeedKmh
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
        val tPack = System.currentTimeMillis()
        val pixels = IntArray(CpuMapRenderer.WIDTH * CpuMapRenderer.HEIGHT)
        bmp.getPixels(pixels, 0, CpuMapRenderer.WIDTH, 0, 0, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT)
        val bwPlane = EpdCodec.packArgbTo1BitBw(
            pixels = pixels,
            width = CpuMapRenderer.WIDTH,
            height = CpuMapRenderer.HEIGHT,
            rotationDeg = currentSettings.rotationDeg
        )
        val packMs = System.currentTimeMillis() - tPack
        bleManager.enqueueBwFrame(bwPlane, fullRefresh = fullRefresh, renderMs = packMs)
    }

    fun startBleScan() = bleManager.startScan()
    fun stopBleScan() = bleManager.stopScan()
    fun connectBle(address: String) = bleManager.connect(address)
    fun disconnectBle() = bleManager.disconnect()
    fun returnTagToClock(): Boolean {
        val connected = bleManager.state.value.isConnected
        if (!connected) {
            val savedMac = getSharedPreferences(PREFS, MODE_PRIVATE).getString("last_ble_mac", null)
            if (!savedMac.isNullOrBlank()) {
                runCatching { bleManager.connect(savedMac) }
            }
        }
        sendSmartStandbyClock(fullRefresh = false, bwClearRefresh = true)
        return connected
    }
    fun returnTagToClockFullRefresh() = sendSmartStandbyClock(fullRefresh = true, extraFastRefreshes = 2)
    fun returnToNativeClock() {
        smartClockTickJob?.cancel()
        bleManager.returnToClockMode()
    }
    fun readTagBatteryNow() = bleManager.readBatteryManually()

    suspend fun searchPlaces(query: String): Result<List<PlaceResult>> =
        apiClient.searchPlaces(query, lastKnownLocation)

    suspend fun searchNearbyPoi(categoryKey: String): Result<List<PlaceResult>> =
        apiClient.searchNearbyPoi(categoryKey, lastKnownLocation)

    fun setMapLayers(mapType: String, traffic: Boolean, transit: Boolean, bike: Boolean) {
        updateSettings(
            currentSettings.copy(
                mapType = mapType,
                showTraffic = traffic,
                showTransit = transit,
                showBike = bike
            )
        )
    }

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
        val clamped = ms.coerceIn(300L, 10000L)
        currentSettings = currentSettings.copy(partialIntervalMs = clamped)
        scheduler.minPartialIntervalMs = clamped
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putLong("partial_interval_ms", clamped).apply()
    }

    fun getFastRefreshModeLabel(): String {
        if (!::bleManager.isInitialized) return "Chế độ: 0.5s"
        return when (bleManager.fastRefreshMode) {
            0 -> "Chế độ: 0.2s"
            1 -> "Chế độ: 0.5s"
            2 -> "Chế độ: 1.0s"
            3 -> "Chế độ: 3.0s"
            else -> "Chế độ: 5.0s Refresh màn"
        }
    }

    private fun roadsZoomTier(rad: Int): Int = when {
        rad <= 500 -> 0
        rad <= 1000 -> 1
        rad <= 2600 -> 2
        else -> 3
    }

    fun setMinimapRadiusMeters(meters: Int, pushToTag: Boolean = false) {
        val clamped = meters.coerceIn(100, 5000)
        currentSettings = currentSettings.copy(minimapRadiusMeters = clamped)
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putInt("minimap_radius_m", clamped).apply()
        val curFrame = _state.value.frameState
        frozenMapPos = curFrame.currentPos
        frozenMapBearing = curFrame.bearingDeg
        frozenMapDist = curFrame.distanceToTurnMeters
        val updatedFrame = curFrame.copy(
            minimapRadiusMeters = clamped,
            mapAnchorPos = curFrame.currentPos,
            mapAnchorBearing = curFrame.bearingDeg,
            mapAnchorDistanceMeters = curFrame.distanceToTurnMeters
        )
        renderAndOptionallySend(
            frame = updatedFrame,
            forceSend = pushToTag,
            forceFull = false,
            reason = "Bán kính minimap: ${clamped}m"
        )
        val route = activeRoute
        val needRefetch = lastRoadsFetchRadius == 0 ||
            clamped > (lastRoadsFetchRadius * 1.15).toInt() ||
            roadsZoomTier(clamped) != roadsZoomTier(lastRoadsFetchRadius)
        if (route != null && needRefetch) {
            zoomRefetchJob?.cancel()
            val pos = updatedFrame.currentPos
            if (pushToTag) {
                ensureNearbyRoadsAround(pos, route, force = true)
            } else {
                zoomRefetchJob = scope.launch {
                    delay(350L)
                    if (isActive && activeRoute === route) {
                        ensureNearbyRoadsAround(pos, route, force = true)
                    }
                }
            }
        }
    }

    fun getFastRefreshMode(): Int = if (::bleManager.isInitialized) bleManager.fastRefreshMode else 1

    fun getFastRefreshModeShortLabel(): String = when (getFastRefreshMode()) {
        0 -> "0.2s"
        1 -> "0.5s"
        2 -> "1.0s"
        3 -> "3.0s"
        else -> "5.0s"
    }

    fun setFastRefreshMode(mode: Int): String {
        val clamped = mode.coerceIn(0, 4)
        if (::bleManager.isInitialized) {
            bleManager.fastRefreshMode = clamped
            bleManager.onRefreshModeChanged()
        }
        val fastPartial = true
        currentSettings = currentSettings.copy(fastRefreshMode = clamped, fastPartialRefresh = fastPartial)
        scheduler.preferPartial = fastPartial
        getSharedPreferences(PREFS, MODE_PRIVATE).edit()
            .putInt("fast_refresh_mode", clamped)
            .putBoolean("fast_partial", fastPartial)
            .apply()
        val label = getFastRefreshModeLabel()
        _state.value = _state.value.copy(statusMessage = "Đã đổi $label")
        return label
    }

    fun cycleFastRefreshMode(): String {
        if (!::bleManager.isInitialized) return "Chế độ: 0.5s"
        return setFastRefreshMode((bleManager.fastRefreshMode + 1) % 5)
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

    fun previewRoute(
        destination: PlaceResult,
        originOverride: PlaceResult? = null,
        waypoints: List<PlaceResult> = emptyList(),
        displayTitle: String? = null,
        onError: (String) -> Unit
    ) {
        if (_state.value.isRouting) return
        scope.launch {
            val title = displayTitle ?: destination.name
            _state.value = _state.value.copy(
                isRouting = true,
                statusMessage = "Đang tính tuyến tới $title..."
            )
            val origin = if (originOverride != null) {
                LatLng(originOverride.lat, originOverride.lng)
            } else {
                readLastKnownGps() ?: lastKnownLocation
            }
            val res = apiClient.computeRoute(
                origin = origin,
                destination = LatLng(destination.lat, destination.lng),
                destinationName = title,
                travelMode = currentSettings.travelMode,
                waypoints = waypoints.map { LatLng(it.lat, it.lng) }
            )
            res.onSuccess { route ->
                stopSpeedTest()
                stopNavigation(keepRoute = true)
                activeRoute = route
                currentStepIdx = 0
                frozenMapPos = origin
                frozenMapBearing = computeRouteBearing(origin)
                val prevFetchPos = lastRoadsFetchPos
                if (prevFetchPos == null || GeoMath.distanceMeters(prevFetchPos, origin) > 1200.0) {
                    cachedNearbyRoads = emptyList()
                    lastRoadsFetchPos = null
                }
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
                    isRouting = false,
                    activeRoute = route,
                    statusMessage = route.destinationName
                )
                vibrateShort(60L)
                renderAndOptionallySend(previewFrame, forceSend = false, forceFull = false, reason = "Xem trước tuyến")
            }.onFailure { err ->
                _state.value = _state.value.copy(
                    isRouting = false,
                    statusMessage = "Lỗi tuyến: ${err.message}"
                )
                onError(err.message ?: "Không tính được tuyến đường")
            }
        }
    }

    fun selectAlternativeRoute(altIndex: Int) {
        val current = activeRoute ?: return
        if (altIndex !in current.alternatives.indices) return
        val chosen = current.alternatives[altIndex]
        val remainingAlts = buildList {
            add(current.copy(alternatives = emptyList()))
            current.alternatives.forEachIndexed { idx, r ->
                if (idx != altIndex) add(r.copy(alternatives = emptyList()))
            }
        }
        val swapped = chosen.copy(alternatives = remainingAlts)
        activeRoute = swapped
        currentStepIdx = 0
        val origin = readLastKnownGps() ?: lastKnownLocation
        val firstStep = swapped.steps.firstOrNull()
        val previewFrame = NavFrameState(
            stepIndex = 0,
            maneuver = firstStep?.maneuver ?: "STRAIGHT",
            shortLabel = firstStep?.shortLabel ?: "Đi thẳng",
            streetName = firstStep?.streetName ?: swapped.destinationName,
            distanceToTurnMeters = firstStep?.distanceMeters ?: swapped.distanceMeters,
            remainingTotalMeters = swapped.distanceMeters,
            speedKmh = 0,
            bearingDeg = computeRouteBearing(origin),
            currentPos = origin,
            mapAnchorPos = origin,
            mapAnchorBearing = computeRouteBearing(origin),
            routePolyline = swapped.polyline,
            nearbyRoads = cachedNearbyRoads,
            minimapRadiusMeters = currentSettings.minimapRadiusMeters.coerceIn(100, 5000),
            timeText = nowHHMM(),
            batteryPercent = readBatteryPercent(),
            offRoute = false
        )
        _state.value = _state.value.copy(
            activeRoute = swapped,
            statusMessage = swapped.destinationName
        )
        renderAndOptionallySend(previewFrame, forceSend = false, forceFull = false, reason = "Đổi tuyến phụ")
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

    private var cachedOldQuarterDemoRoute: NavRoute? = null
    private var cachedOldQuarter5kmDemoRoute: NavRoute? = null

    fun startOldQuarterDemo5km() {
        cachedOldQuarter5kmDemoRoute?.let {
            beginRoute(it, mockMode = true)
            return
        }
        scope.launch {
            _state.value = _state.value.copy(statusMessage = "Đang tải chạy thử Phố cổ ~5km (3 điểm dừng)...")
            val waypoints = listOf(
                LatLng(21.02430, 105.85760) to "Nhà Hát Lớn",
                LatLng(21.03095, 105.85240) to "Điểm dừng 1: Đền Ngọc Sơn",
                LatLng(21.03810, 105.84950) to "Điểm dừng 2: Chợ Đồng Xuân",
                LatLng(21.04020, 105.84420) to "Điểm dừng 3: Cửa Bắc"
            )
            val allPts = mutableListOf<LatLng>()
            val allSteps = mutableListOf<RouteStep>()
            var totalDist = 0
            var totalDur = 0
            var okAll = true
            for (i in 0 until waypoints.size - 1) {
                val leg = apiClient.computeRoute(
                    origin = waypoints[i].first,
                    destination = waypoints[i + 1].first,
                    destinationName = waypoints[i + 1].second,
                    travelMode = currentSettings.travelMode
                ).getOrNull()
                if (leg == null || leg.polyline.size < 2) {
                    okAll = false
                    break
                }
                if (allPts.isEmpty()) allPts.addAll(leg.polyline) else allPts.addAll(leg.polyline.drop(1))
                leg.steps.forEach { st ->
                    val isLastLeg = i == waypoints.size - 2
                    if (!isLastLeg && st.maneuver == "ARRIVE") {
                        allSteps.add(st.copy(index = allSteps.size, maneuver = "STRAIGHT", shortLabel = "Điểm dừng ${i + 1}", streetName = waypoints[i + 1].second))
                    } else {
                        allSteps.add(st.copy(index = allSteps.size))
                    }
                }
                totalDist += leg.distanceMeters
                totalDur += leg.durationSeconds
            }
            val route = if (okAll && allPts.size >= 4 && allSteps.isNotEmpty()) {
                NavRoute(
                    destinationName = "Phố cổ Hà Nội (~5km · 3 điểm dừng)",
                    distanceMeters = totalDist,
                    durationSeconds = totalDur,
                    travelMode = currentSettings.travelMode,
                    polyline = allPts,
                    steps = allSteps
                ).also { cachedOldQuarter5kmDemoRoute = it }
            } else {
                DemoRoutes.hanoiOldQuarter5kmDemo()
            }
            beginRoute(route, mockMode = true)
        }
    }

    fun startMockNavigation(routeOverride: NavRoute? = null) {
        val direct = routeOverride ?: activeRoute ?: cachedOldQuarterDemoRoute
        if (direct != null) {
            beginRoute(direct, mockMode = true)
            return
        }
        // Fetch a real ~3km turn-by-turn route across Hanoi Old Quarter (Nhà Hát Lớn -> Cửa Bắc / Phố cổ)
        scope.launch {
            _state.value = _state.value.copy(statusMessage = "Đang tải tuyến mẫu ~3km Phố cổ Hà Nội...")
            val origin = LatLng(21.0243, 105.8576) // Nhà Hát Lớn
            val dest = LatLng(21.0402, 105.8442)   // Phố cổ - Cửa Bắc / Phan Đình Phùng (~3km)
            val fetched = apiClient.computeRoute(
                origin = origin,
                destination = dest,
                destinationName = "Phố cổ Hà Nội (~3km)",
                travelMode = currentSettings.travelMode
            ).getOrNull()
            val route = if (fetched != null && fetched.polyline.size >= 4) {
                cachedOldQuarterDemoRoute = fetched
                fetched
            } else {
                DemoRoutes.hanoiHoanKiemDemo()
            }
            beginRoute(route, mockMode = true)
        }
    }

    @SuppressLint("MissingPermission")
    private fun beginRoute(route: NavRoute, mockMode: Boolean) {
        stopSpeedTest()
        stopNavigation(keepRoute = true)
        activeRoute = route
        val initialCenter = if (mockMode) (route.polyline.firstOrNull() ?: lastKnownLocation) else lastKnownLocation
        val prevFetchPos = lastRoadsFetchPos
        if (prevFetchPos == null || GeoMath.distanceMeters(prevFetchPos, initialCenter) > 1200.0) {
            cachedNearbyRoads = emptyList()
            lastRoadsFetchPos = null
            lastRoadsFetchMs = 0L
        }
        lastRerouteMs = System.currentTimeMillis()
        ensureNearbyRoadsAround(initialCenter, route, force = true)
        prepareRouteGeometry(route)
        frozenMapPos = null
        frozenMapBearing = null
        frozenMapDist = null
        tripStartEpochMs = System.currentTimeMillis()
        tripStartTimeText = nowHHMM()
        tripEndTimeText = ""
        tripFinalDurationSec = 0
        tripDistanceAccumMeters = 0.0
        tripLastPos = null
        tripMaxSpeedKmh = 0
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
                // Primary: Google Play Services FusedLocationProviderClient (GNSS + Wi-Fi + IMU, same engine as Google Maps)
                val flpReq = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
                    .setMinUpdateIntervalMillis(500L)
                    .setMaxUpdateDelayMillis(1200L)
                    .setGranularity(Granularity.GRANULARITY_FINE)
                    .setWaitForAccurateLocation(false)
                    .build()
                try {
                    fusedLocationClient.removeLocationUpdates(fusedNavCallback)
                    fusedLocationClient.requestLocationUpdates(flpReq, fusedNavCallback, Looper.getMainLooper())
                } catch (_: Exception) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        locationManager.allProviders.contains(LocationManager.FUSED_PROVIDER)) {
                        locationManager.requestLocationUpdates(LocationManager.FUSED_PROVIDER, 600L, 1f, locationListener, Looper.getMainLooper())
                    }
                }
                // Direct GNSS backup (no noisy cell-tower NETWORK_PROVIDER polling during nav)
                if (locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                    locationManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 1f, locationListener, Looper.getMainLooper())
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
            // Dynamic speed via mockSpeedKmh (10..2000 km/h)
            while (isActive && segIdx < poly.size - 1) {
                val a = poly[segIdx]
                val b = poly[segIdx + 1]
                val segDist = GeoMath.distanceMeters(a, b).coerceAtLeast(1.0)
                val pos = LatLng(
                    a.lat + (b.lat - a.lat) * frac,
                    a.lng + (b.lng - a.lng) * frac
                )
                val bearing = GeoMath.bearingDegrees(a, b)
                val speedKmh = mockSpeedKmh.coerceIn(10, 2000)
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
        idleClockJob?.cancel()
        idleClockJob = null
        try {
            locationManager.removeUpdates(locationListener); try { fusedLocationClient.removeLocationUpdates(fusedNavCallback) } catch (_: Exception) {}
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
        val delayMs = currentSettings.autoClockDelaySec.coerceIn(5, 600) * 1000L
        idleClockJob = scope.launch {
            delay(delayMs)
            if (!isActive || _state.value.isNavigating) return@launch
            sendSmartStandbyClock(fullRefresh = false, bwClearRefresh = true)
            _state.value = _state.value.copy(
                lastRefreshReason = "Đã dừng ${currentSettings.autoClockDelaySec}s → Mặt đồng hồ thông minh (B/W)"
            )
        }
    }

    private var frozenMapPos: LatLng? = null
    private var frozenMapBearing: Double? = null
    private var frozenMapDist: Int? = null
    private var tripStartEpochMs: Long = 0L
    private var tripStartTimeText: String = ""
    private var tripEndTimeText: String = ""
    private var tripFinalDurationSec: Int = 0
    private var tripDistanceAccumMeters: Double = 0.0
    private var tripLastPos: LatLng? = null
    private var tripMaxSpeedKmh: Int = 0
    private var routeCumDistMeters: DoubleArray = DoubleArray(0)
    private var stepEndPolyIndices: IntArray = IntArray(0)
    private var currentPolyIdx: Int = 0

    private fun prepareRouteGeometry(route: NavRoute) {
        val poly = route.polyline
        val steps = route.steps
        currentStepIdx = 0
        currentPolyIdx = 0

        if (poly.size < 2) {
            routeCumDistMeters = DoubleArray(0)
            stepEndPolyIndices = IntArray(0)
            return
        }

        val cum = DoubleArray(poly.size)
        cum[0] = 0.0
        for (i in 1 until poly.size) {
            cum[i] = cum[i - 1] + GeoMath.distanceMeters(poly[i - 1], poly[i])
        }
        routeCumDistMeters = cum

        val endIndices = IntArray(steps.size)
        var searchStart = 0
        for (sIdx in steps.indices) {
            if (sIdx == steps.lastIndex) {
                endIndices[sIdx] = poly.lastIndex
                break
            }
            val target = steps[sIdx].end
            val validTarget = kotlin.math.abs(target.lat) > 0.001 || kotlin.math.abs(target.lng) > 0.001
            if (!validTarget) {
                endIndices[sIdx] = ((sIdx + 1) * poly.lastIndex / steps.size.coerceAtLeast(1)).coerceIn(searchStart, poly.lastIndex)
                searchStart = endIndices[sIdx]
                continue
            }
            var bestIdx = searchStart
            var bestDist = Double.MAX_VALUE
            for (k in searchStart until poly.size) {
                val d = GeoMath.distanceMeters(poly[k], target)
                if (d < bestDist) {
                    bestDist = d
                    bestIdx = k
                }
                // Stop scanning too far past a tight match so looped routes don't jump ahead
                if (bestDist < 18.0 && d > 180.0) break
            }
            endIndices[sIdx] = bestIdx
            searchStart = bestIdx
        }
        val (enrichedSteps, enrichedEnds) = enrichStepsWithSharpTurns(route, cum, endIndices)
        val changed = enrichedSteps.size != steps.size ||
            enrichedSteps.indices.any { enrichedSteps[it].maneuver != steps[it].maneuver }
        if (changed) {
            val updated = route.copy(steps = enrichedSteps)
            activeRoute = updated
            _state.value = _state.value.copy(activeRoute = updated)
        }
        stepEndPolyIndices = enrichedEnds
    }

    private fun normalizeSignedAngle(deg: Double): Double {
        var a = deg % 360.0
        if (a > 180.0) a -= 360.0
        if (a <= -180.0) a += 360.0
        return a
    }

    private fun enrichStepsWithSharpTurns(
        route: NavRoute,
        cum: DoubleArray,
        existingEnds: IntArray
    ): Pair<List<RouteStep>, IntArray> {
        val poly = route.polyline
        if (poly.size < 4 || cum.size != poly.size || existingEnds.size != route.steps.size || route.steps.isEmpty()) {
            return route.steps to existingEnds
        }
        val totalLen = cum.lastOrNull() ?: 0.0
        if (totalLen < 50.0) return route.steps to existingEnds

        class Bend(val idx: Int, val dist: Double, val delta: Double)
        val rawCandidates = ArrayList<Bend>()
        for (i in 1 until poly.lastIndex) {
            val d = cum[i]
            if (d < 20.0 || (totalLen - d) < 20.0) continue
            var bIdx = i - 1
            while (bIdx > 0 && (d - cum[bIdx]) < 20.0) bIdx--
            var fIdx = i + 1
            while (fIdx < poly.lastIndex && (cum[fIdx] - d) < 20.0) fIdx++
            if (GeoMath.distanceMeters(poly[bIdx], poly[i]) < 5.0 || GeoMath.distanceMeters(poly[i], poly[fIdx]) < 5.0) continue
            val inB = GeoMath.bearingDegrees(poly[bIdx], poly[i])
            val outB = GeoMath.bearingDegrees(poly[i], poly[fIdx])
            val delta = normalizeSignedAngle(outB - inB)
            if (kotlin.math.abs(delta) >= 50.0) {
                rawCandidates.add(Bend(i, d, delta))
            }
        }
        if (rawCandidates.isEmpty()) return route.steps to existingEnds

        val peaks = ArrayList<Bend>()
        for (c in rawCandidates) {
            val last = peaks.lastOrNull()
            if (last != null && (c.dist - last.dist) < 35.0) {
                if (kotlin.math.abs(c.delta) > kotlin.math.abs(last.delta)) {
                    peaks[peaks.lastIndex] = c
                }
            } else {
                peaks.add(c)
            }
        }

        fun turnForDelta(delta: Double): Pair<String, String> = when {
            delta > 125.0 -> "TURN_SHARP_RIGHT" to "Rẽ gấp phải"
            delta > 0.0 -> "TURN_RIGHT" to "Rẽ phải"
            delta < -125.0 -> "TURN_SHARP_LEFT" to "Rẽ gấp trái"
            else -> "TURN_LEFT" to "Rẽ trái"
        }

        val outSteps = route.steps.toMutableList()
        val outEnds = existingEnds.toMutableList()

        for (pk in peaks) {
            var nearIdx = -1
            var bestDiff = 30.0
            for (sIdx in outEnds.indices) {
                val diff = kotlin.math.abs(cum[outEnds[sIdx]] - pk.dist)
                if (diff <= bestDiff) {
                    bestDiff = diff
                    nearIdx = sIdx
                }
            }
            if (nearIdx >= 0) {
                val cur = outSteps[nearIdx]
                val mUp = cur.maneuver.uppercase()
                if (mUp.isEmpty() || mUp == "STRAIGHT" || mUp == "DEPART" || mUp == "CONTINUE") {
                    val (mCode, mLabel) = turnForDelta(pk.delta)
                    outSteps[nearIdx] = cur.copy(
                        maneuver = mCode,
                        shortLabel = mLabel,
                        instruction = if (cur.streetName.isBlank()) mLabel else "$mLabel · ${cur.streetName}"
                    )
                }
                continue
            }

            var containerIdx = -1
            for (sIdx in outEnds.indices) {
                val prevEnd = if (sIdx == 0) 0 else outEnds[sIdx - 1]
                if (pk.idx > prevEnd && pk.idx < outEnds[sIdx]) {
                    containerIdx = sIdx
                    break
                }
            }
            if (containerIdx < 0) continue
            val orig = outSteps[containerIdx]
            val prevEnd = if (containerIdx == 0) 0 else outEnds[containerIdx - 1]
            val seg1Dist = (cum[pk.idx] - cum[prevEnd]).roundToInt().coerceAtLeast(1)
            val seg2Dist = (cum[outEnds[containerIdx]] - cum[pk.idx]).roundToInt().coerceAtLeast(1)
            val cornerPt = poly[pk.idx]
            val (mCode, mLabel) = turnForDelta(pk.delta)
            val firstHalf = orig.copy(
                maneuver = mCode,
                shortLabel = mLabel,
                instruction = if (orig.streetName.isBlank()) mLabel else "$mLabel · ${orig.streetName}",
                distanceMeters = seg1Dist,
                end = cornerPt,
                encodedPolyline = ""
            )
            val secondHalf = orig.copy(
                distanceMeters = seg2Dist,
                start = cornerPt,
                encodedPolyline = ""
            )
            outSteps[containerIdx] = firstHalf
            outSteps.add(containerIdx + 1, secondHalf)
            val origEnd = outEnds[containerIdx]
            outEnds[containerIdx] = pk.idx
            outEnds.add(containerIdx + 1, origEnd)
        }

        val finalSteps = outSteps.mapIndexed { idx, st -> st.copy(index = idx) }
        return finalSteps to outEnds.toIntArray()
    }

    private fun projectOntoSegment(p: LatLng, a: LatLng, b: LatLng): Pair<Double, Double> {
        val cosLat = kotlin.math.cos(Math.toRadians((a.lat + b.lat) * 0.5))
        val mPerDegLat = 111132.92
        val mPerDegLng = 111412.84 * cosLat
        val ax = 0.0
        val ay = 0.0
        val bx = (b.lng - a.lng) * mPerDegLng
        val by = (b.lat - a.lat) * mPerDegLat
        val px = (p.lng - a.lng) * mPerDegLng
        val py = (p.lat - a.lat) * mPerDegLat
        val lenSq = bx * bx + by * by
        val t = if (lenSq < 1e-6) 0.0 else ((px * bx + py * by) / lenSq).coerceIn(0.0, 1.0)
        val dx = px - (ax + bx * t)
        val dy = py - (ay + by * t)
        return Pair(t, kotlin.math.hypot(dx, dy))
    }

    private fun projectPositionOnRoute(pos: LatLng, poly: List<LatLng>): Pair<Int, Double> {
        if (poly.size < 2 || routeCumDistMeters.size != poly.size) return Pair(0, 0.0)
        val winStart = (currentPolyIdx - 6).coerceAtLeast(0)
        val winEnd = (currentPolyIdx + 150).coerceAtMost(poly.size - 2)
        var bestSeg = winStart
        var bestT = 0.0
        var bestErr = Double.MAX_VALUE
        for (i in winStart..winEnd) {
            val (t, err) = projectOntoSegment(pos, poly[i], poly[i + 1])
            if (err < bestErr) {
                bestErr = err
                bestSeg = i
                bestT = t
            }
        }
        // If vehicle jumped outside local window (e.g., tunnel exit or manual jump), scan full polyline
        if (bestErr > 120.0) {
            for (i in 0 until poly.size - 1) {
                val (t, err) = projectOntoSegment(pos, poly[i], poly[i + 1])
                if (err < bestErr) {
                    bestErr = err
                    bestSeg = i
                    bestT = t
                }
            }
        }
        if (bestErr <= 150.0) {
            currentPolyIdx = bestSeg
        }
        val segLen = routeCumDistMeters[bestSeg + 1] - routeCumDistMeters[bestSeg]
        val traveled = routeCumDistMeters[bestSeg] + bestT * segLen
        return Pair(bestSeg, traveled)
    }

    private fun processPositionUpdate(pos: LatLng, bearingDeg: Double, speedKmh: Int) {
        val route = activeRoute ?: return
        val steps = route.steps
        if (steps.isEmpty()) return

        if (route.polyline.size >= 2 && routeCumDistMeters.size != route.polyline.size) {
            prepareRouteGeometry(route)
        }
        val activeSteps = activeRoute?.steps ?: steps

        val totalRouteMeters = routeCumDistMeters.lastOrNull()?.toInt()?.coerceAtLeast(1) ?: route.distanceMeters.coerceAtLeast(1)
        val prevStepIdx = currentStepIdx
        val distToTurn: Int
        val remainingTotal: Int
        val traveledMetersInt: Int

        if (route.polyline.size >= 2 && routeCumDistMeters.size == route.polyline.size && stepEndPolyIndices.size == activeSteps.size) {
            val (_, traveled) = projectPositionOnRoute(pos, route.polyline)
            // Keep turn arrow visible right through the intersection; advance only after passing ~5m past the corner
            while (currentStepIdx < activeSteps.lastIndex) {
                val stepEndMeters = routeCumDistMeters[stepEndPolyIndices[currentStepIdx]]
                val nextEndMeters = routeCumDistMeters[stepEndPolyIndices[currentStepIdx + 1]]
                val passBuf = minOf(5.0, (nextEndMeters - stepEndMeters).coerceAtLeast(0.0) * 0.25)
                if (traveled >= stepEndMeters + passBuf) {
                    currentStepIdx++
                } else {
                    break
                }
            }
            val targetMeters = routeCumDistMeters[stepEndPolyIndices[currentStepIdx]]
            distToTurn = (targetMeters - traveled).roundToInt().coerceAtLeast(0)
            remainingTotal = (routeCumDistMeters.last() - traveled).roundToInt().coerceAtLeast(0)
            traveledMetersInt = traveled.roundToInt().coerceIn(0, totalRouteMeters)
        } else {
            while (currentStepIdx < steps.lastIndex) {
                val dEnd = GeoMath.distanceMeters(pos, steps[currentStepIdx].end)
                if (dEnd < 25.0) currentStepIdx++ else break
            }
            val sFallback = steps[currentStepIdx]
            val hasValidStepEnd = kotlin.math.abs(sFallback.end.lat) > 0.001 || kotlin.math.abs(sFallback.end.lng) > 0.001
            val fallbackEnd = route.polyline.lastOrNull()
            distToTurn = if (hasValidStepEnd) GeoMath.distanceMeters(pos, sFallback.end).toInt()
            else if (fallbackEnd != null) GeoMath.distanceMeters(pos, fallbackEnd).toInt()
            else sFallback.distanceMeters.coerceAtLeast(0)
            remainingTotal = distToTurn + steps.drop(currentStepIdx + 1).sumOf { it.distanceMeters }
            traveledMetersInt = (totalRouteMeters - remainingTotal).coerceIn(0, totalRouteMeters)
        }

        val step = activeSteps[currentStepIdx.coerceAtMost(activeSteps.lastIndex)]
        val isArrived = step.maneuver.equals("ARRIVE", ignoreCase = true) && distToTurn <= 35 && remainingTotal <= 35
        val avgKmh = when {
            _state.value.isMockMode -> speedKmh.coerceIn(15, 120)
            speedKmh >= 12 -> speedKmh
            else -> 32
        }
        val etaMins = ((remainingTotal / 1000.0) / avgKmh * 60.0).roundToInt().coerceAtLeast(1)
        val etaText = if (isArrived) "" else timeFormat.format(Date(System.currentTimeMillis() + etaMins * 60_000L))
        val prevTripPos = tripLastPos
        if (prevTripPos != null) {
            val stepD = GeoMath.distanceMeters(prevTripPos, pos)
            if (stepD in 1.0..150.0) {
                tripDistanceAccumMeters += stepD
            }
        }
        tripLastPos = pos
        if (speedKmh > tripMaxSpeedKmh) tripMaxSpeedKmh = speedKmh
        if (tripStartEpochMs == 0L) {
            tripStartEpochMs = System.currentTimeMillis()
            tripStartTimeText = nowHHMM()
        }
        if (isArrived && tripEndTimeText.isEmpty()) {
            tripEndTimeText = nowHHMM()
            tripFinalDurationSec = ((System.currentTimeMillis() - tripStartEpochMs) / 1000L).toInt().coerceAtLeast(1)
        }
        val tripDurSec = if (tripFinalDurationSec > 0) tripFinalDurationSec
            else ((System.currentTimeMillis() - tripStartEpochMs) / 1000L).toInt().coerceAtLeast(1)
        val tripDistMeters = if (tripDistanceAccumMeters >= route.distanceMeters * 0.5) {
            tripDistanceAccumMeters.roundToInt()
        } else {
            maxOf(route.distanceMeters, tripDistanceAccumMeters.roundToInt())
        }
        val rawAvgKmh = if (tripDurSec >= 3 && tripDistMeters > 0) {
            ((tripDistMeters.toDouble() / tripDurSec.toDouble()) * 3.6).roundToInt()
        } else {
            speedKmh.coerceAtLeast(0)
        }
        val tripAvgKmh = if (tripMaxSpeedKmh > 0) minOf(rawAvgKmh, tripMaxSpeedKmh) else rawAvgKmh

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
            val carX = 50.0 + rx * scale
            val carY = 98.0 - ry * scale
            arrowLeftFrame = (carX < 14.0 || carX > 86.0 || carY < 22.0 || carY > 114.0)
        }

        // Wrong-way detection: if heading opposes route tangent by >=125 deg -> prompt U-turn ("Quay đầu")
        val prevWrongWay = isWrongWay
        if (!_state.value.isMockMode && !isArrived && route.polyline.size >= 2) {
            val tan = routeTangentBearingAhead(pos, route.polyline)
            if (tan != null && tan.second <= 85.0) {
                val diff = kotlin.math.abs(shortestAngleDiff(bearingDeg, tan.first))
                val hasCompassFresh = compassHeadingDeg != null && (nowMs - compassHeadingMs) <= 5_000L
                val oppositeMove = diff >= 125.0 && speedKmh >= 4
                val oppositeCompass = diff >= 135.0 && hasCompassFresh
                if (oppositeMove || oppositeCompass) {
                    wrongWayStreak++
                    if (wrongWayStreak >= 2 && !isWrongWay) {
                        isWrongWay = true
                        wrongWayStartPos = pos
                        wrongWayStartMs = nowMs
                    }
                } else if (diff <= 85.0) {
                    wrongWayStreak = 0
                    isWrongWay = false
                    wrongWayStartPos = null
                }
            } else {
                wrongWayStreak = 0
                isWrongWay = false
                wrongWayStartPos = null
            }
            val noUturnHere = isWrongWay && isNoUturnRoad(pos)
            val wwStart = wrongWayStartPos
            if (isWrongWay && wwStart != null) {
                val minMs = if (noUturnHere) 3_500L else 12_000L
                val minCooldownMs = if (noUturnHere) 12_000L else 22_000L
                val minDisp = if (noUturnHere) 12.0 else 35.0
                if ((nowMs - wrongWayStartMs) >= minMs &&
                    (nowMs - lastWrongWayRerouteMs) >= minCooldownMs &&
                    GeoMath.distanceMeters(wwStart, pos) >= minDisp) {
                    lastWrongWayRerouteMs = nowMs
                    triggerReroute(pos, route)
                }
            }
        } else {
            wrongWayStreak = 0
            isWrongWay = false
        }
        val wrongWayChanged = isWrongWay != prevWrongWay
        val noUturnRoad = isWrongWay && isNoUturnRoad(pos)

        // Never suggest U-turn on one-way roads or expressways/highways; instead keep going & reroute!
        val displayManeuver = if (isWrongWay) (if (noUturnRoad) "STRAIGHT" else "UTURN_LEFT") else step.maneuver
        val displayShortLabel = if (isWrongWay) (if (noUturnRoad) "Tìm lại đường" else "Quay đầu") else step.shortLabel
        val displayDistToTurn = if (isWrongWay) (if (noUturnRoad) distToTurn else 0) else distToTurn
        val displayStreetName = if (isWrongWay) step.currentRoadName.ifBlank { route.destinationName } else step.streetName

        val stepChanged = currentStepIdx != prevStepIdx || wrongWayChanged
        // Force-push newly rotated minimap immediately after passing a turn, when heading shifts, or arrow hits edge
        if (stepChanged || frozenMapPos == null || decision.updateMap || arrowLeftFrame) {
            frozenMapPos = pos
            frozenMapBearing = bearingDeg
            frozenMapDist = distToTurn
        }

        val (roadSpeedLimit, roadInResidential) = resolveRoadSigns(pos)
        val (nextSpeedLimit, nextSpeedDist) = resolveNextSpeedLimit(pos, roadSpeedLimit, route)
        val (camDist, camType, camSpeed) = resolveNextCamera(pos, route)

        val frame = NavFrameState(
            stepIndex = currentStepIdx,
            maneuver = displayManeuver,
            shortLabel = displayShortLabel,
            streetName = displayStreetName,
            currentRoadName = step.currentRoadName,
            distanceToTurnMeters = displayDistToTurn,
            remainingTotalMeters = remainingTotal,
            speedKmh = speedKmh,
            bearingDeg = bearingDeg,
            currentPos = pos,
            mapAnchorPos = frozenMapPos,
            mapAnchorBearing = frozenMapBearing,
            mapAnchorDistanceMeters = frozenMapDist,
            routePolyline = route.polyline,
            nearbyRoads = cachedNearbyRoads,
            minimapRadiusMeters = effectiveMinimapRadius(displayDistToTurn, displayManeuver, speedKmh),
            timeText = nowHHMM(),
            etaText = etaText,
            batteryPercent = readBatteryPercent(),
            offRoute = isOffRoute,
            speedLimitKmh = roadSpeedLimit,
            inResidentialZone = roadInResidential,
            nextSpeedLimitKmh = nextSpeedLimit,
            nextSpeedLimitDistanceMeters = nextSpeedDist,
            nextCameraDistanceMeters = camDist,
            nextCameraType = camType,
            nextCameraSpeedKmh = camSpeed,
            tripDistanceMeters = tripDistMeters,
            tripDurationSeconds = tripDurSec,
            tripAvgSpeedKmh = tripAvgKmh,
            tripMaxSpeedKmh = tripMaxSpeedKmh,
            tripStartTimeText = tripStartTimeText,
            tripEndTimeText = tripEndTimeText
        )

        val distCompact = if (isWrongWay && !noUturnRoad) "NGAY" else GeoMath.formatDistanceCompact(displayDistToTurn)
        val remCompact = GeoMath.formatDistanceCompact(remainingTotal)
        val arrowGlyph = maneuverGlyph(displayManeuver)
        val islandTitle = if (isArrived) "Bạn đã đến nơi" else "$distCompact · $displayShortLabel"
        val islandSub = if (isArrived) {
            route.destinationName
        } else {
            val road = displayStreetName.ifBlank { route.destinationName }
            if (etaText.isNotBlank()) "$road · Còn $remCompact ($etaText)" else "$road · Còn $remCompact"
        }
        val islandPill = if (isArrived) "Đã đến" else "$arrowGlyph $distCompact"
        updateNavIslandNotification(
            title = islandTitle,
            subtitle = islandSub,
            shortPill = islandPill,
            progressCur = traveledMetersInt,
            progressMax = totalRouteMeters,
            isNavigating = true,
            maneuver = if (isArrived) "ARRIVE" else displayManeuver,
            distCompact = if (isArrived) "Đã đến" else distCompact
        )

        handleVoiceAndVibration(
            stepIdx = currentStepIdx,
            distToTurn = displayDistToTurn,
            shortLabel = displayShortLabel,
            streetName = displayStreetName,
            speedKmh = speedKmh,
            speedLimit = roadSpeedLimit,
            nextSpeedLimit = nextSpeedLimit,
            nextSpeedDist = nextSpeedDist,
            inResidential = roadInResidential,
            camDist = camDist,
            camType = camType,
            camSpeed = camSpeed,
            isOffRoute = isOffRoute,
            isArrived = isArrived
        )
        renderAndOptionallySend(
            frame = frame,
            forceSend = decision.shouldSend || arrowLeftFrame || stepChanged,
            forceFull = decision.fullRefresh,
            reason = if (wrongWayChanged) (if (isWrongWay) (if (noUturnRoad) "Đường 1 chiều/Cao tốc → Tìm lại đường" else "Đi ngược chiều → Quay đầu") else "Đã quay đúng hướng") else if (stepChanged) "Qua lối rẽ → Bản đồ mới" else decision.reason
        )

        val stoppedAtDestination = isArrived || (currentStepIdx >= activeSteps.lastIndex && distToTurn <= 30 && speedKmh <= 3)
        if (stoppedAtDestination) {
            recordTripHistoryIfNeeded(route, tripDistMeters, tripDurSec, tripAvgKmh, tripMaxSpeedKmh)
            if (arrivedCleanJob == null) {
                arrivedCleanJob = scope.launch {
                    // Run B&W anti-ghosting flash 5s after arrival (NO hardwareFull 0x05 to avoid red panel fill)
                    delay(5_000L)
                    if (!isActive || activeRoute == null) return@launch
                    renderAndOptionallySend(
                        frame = frame.copy(timeText = nowHHMM(), batteryPercent = readBatteryPercent()),
                        forceSend = true,
                        forceFull = true,
                        reason = "Đến nơi 5s → Nháy B&W xóa bóng mờ",
                        hardwareFull = false
                    )
                    if (currentSettings.autoClockOnArrive) {
                        delay(5 * 60_000L)
                        if (!isActive || activeRoute == null) return@launch
                        sendSmartStandbyClock(fullRefresh = false, bwClearRefresh = true)
                        _state.value = _state.value.copy(
                            lastRefreshReason = "Tổng kết hành trình 5p → Mặt đồng hồ thông minh (B/W)"
                        )
                    }
                }
            }
        } else if (arrivedCleanJob != null) {
            arrivedCleanJob?.cancel()
            arrivedCleanJob = null
        }
    }

    private fun isNoUturnRoad(pos: LatLng): Boolean {
        val metas = cachedRoadMetas
        if (metas.isEmpty()) return false
        var bestDist = 38.0
        var bestMeta: RoadSegmentMeta? = null
        for (meta in metas) {
            if (meta.points.size < 2) continue
            val d = GeoMath.minDistanceToPolylineMeters(pos, meta.points)
            if (d < bestDist) {
                bestDist = d
                bestMeta = meta
            }
        }
        val m = bestMeta ?: return false
        if (m.isOneWay) return true
        val rc = m.roadClass.lowercase(Locale.ROOT)
        if (rc == "motorway" || rc == "motorway_link" || rc == "trunk" || rc == "trunk_link") return true
        if ((m.maxSpeedKmh ?: 0) >= 80) return true
        return false
    }

    private fun resolveRoadSigns(pos: LatLng): Pair<Int?, Boolean> {
        val metas = cachedRoadMetas
        if (metas.isEmpty()) return Pair(null, false)
        var bestDist = 38.0
        var bestMeta: RoadSegmentMeta? = null
        var anyUrbanNear = false
        for (m in metas) {
            if (m.points.size < 2) continue
            val d = GeoMath.minDistanceToPolylineMeters(pos, m.points)
            if (d <= 45.0 && m.inResidentialZone) anyUrbanNear = true
            if (d < bestDist) {
                bestDist = d
                bestMeta = m
            }
        }
        val rawLimit = bestMeta?.maxSpeedKmh ?: if (anyUrbanNear) 50 else null
        val limit = adjustSpeedLimitForVehicle(rawLimit, currentSettings.travelMode)
        val inRes = (bestMeta?.inResidentialZone == true) || anyUrbanNear
        return Pair(limit, inRes)
    }

    private fun adjustSpeedLimitForVehicle(rawLimit: Int?, travelMode: String): Int? {
        if (rawLimit == null || travelMode == "DRIVE") return rawLimit
        return when {
            rawLimit >= 90 -> 70
            rawLimit >= 70 -> 60
            else -> rawLimit
        }
    }

    private fun resolveNextSpeedLimit(pos: LatLng, currentLimit: Int?, route: NavRoute?): Pair<Int?, Int?> {
        val poly = route?.polyline ?: return Pair(null, null)
        if (poly.size < 2 || cachedRoadMetas.isEmpty()) return Pair(null, null)
        var startIdx = 0
        var bestD = Double.MAX_VALUE
        for (i in poly.indices) {
            val d = GeoMath.distanceMeters(pos, poly[i])
            if (d < bestD) {
                bestD = d
                startIdx = i
            }
        }
        var aheadMeters = 0.0
        var lastSampleMeters = -60.0
        var prev = pos
        for (i in (startIdx + 1) until poly.size) {
            val pt = poly[i]
            aheadMeters += GeoMath.distanceMeters(prev, pt)
            prev = pt
            if (aheadMeters > 3000.0) break
            if (aheadMeters < 35.0 || (aheadMeters - lastSampleMeters) < 55.0) continue
            lastSampleMeters = aheadMeters
            val (candLimit, _) = resolveRoadSigns(pt)
            if (candLimit != null && candLimit != currentLimit) {
                return Pair(candLimit, aheadMeters.toInt())
            }
        }
        return Pair(null, null)
    }

    private fun resolveNextCamera(pos: LatLng, route: NavRoute?): Triple<Int?, String?, Int?> {
        val cams = cachedCameras
        val poly = route?.polyline ?: return Triple(null, null, null)
        if (cams.isEmpty() || poly.size < 2) return Triple(null, null, null)
        var startIdx = 0
        var bestD = Double.MAX_VALUE
        for (i in poly.indices) {
            val d = GeoMath.distanceMeters(pos, poly[i])
            if (d < bestD) {
                bestD = d
                startIdx = i
            }
        }
        var bestCamDist = Double.MAX_VALUE
        var bestCam: TrafficCamera? = null
        var segCumDist = 0.0
        for (i in startIdx until poly.lastIndex) {
            val p1 = poly[i]
            val p2 = poly[i + 1]
            val segLen = GeoMath.distanceMeters(p1, p2)
            val segList = listOf(p1, p2)
            for (cam in cams) {
                val perp = GeoMath.minDistanceToPolylineMeters(cam.pos, segList)
                if (perp > 35.0) continue
                val along = segCumDist + GeoMath.distanceMeters(p1, cam.pos)
                if (along in 1.0..1000.0 && along < bestCamDist) {
                    bestCamDist = along
                    bestCam = cam
                }
            }
            segCumDist += segLen
            if (segCumDist > 1200.0) break
        }
        val found = bestCam ?: return Triple(null, null, null)
        return Triple(bestCamDist.toInt(), found.type, found.maxSpeedKmh)
    }

    private fun ensureNearbyRoadsAround(pos: LatLng, route: NavRoute, force: Boolean) {
        val nowMs = System.currentTimeMillis()
        val rad = currentSettings.minimapRadiusMeters.coerceIn(150, 5500)
        val prevPos = lastRoadsFetchPos
        val moveThreshold = (lastRoadsFetchRadius * 0.45).coerceIn(220.0, 900.0)
        val movedFar = prevPos == null || GeoMath.distanceMeters(prevPos, pos) >= moveThreshold
        val radiusChanged = lastRoadsFetchRadius == 0 ||
            rad > (lastRoadsFetchRadius * 1.15).toInt() ||
            roadsZoomTier(rad) != roadsZoomTier(lastRoadsFetchRadius)
        val retryEmpty = (cachedNearbyRoads.isEmpty() || lastRoadsFetchRadius == 0) && (nowMs - lastRoadsFetchMs) >= 4_000L
        if (!force && !movedFar && !radiusChanged && !retryEmpty) return
        if (nearbyRoadsJob?.isActive == true) {
            if (!force && !radiusChanged) return
            nearbyRoadsJob?.cancel()
        }

        lastRoadsFetchPos = pos
        lastRoadsFetchRadius = rad
        lastRoadsFetchMs = nowMs
        nearbyRoadsJob = scope.launch {
            // 1. Instant 0ms load from persistent grid cache (weekly purge for infrequent cells)
            val cached = withContext(Dispatchers.IO) { roadCache.get(pos, rad) }
            if (isActive && activeRoute === route && !cached.isNullOrEmpty()) {
                cachedRoadMetas = cached
                val roads = cached.map { it.points }
                cachedNearbyRoads = roads
                val cur = _state.value.frameState
                val (limit, resZone) = resolveRoadSigns(cur.currentPos)
                val (nextLim, nextDist) = resolveNextSpeedLimit(cur.currentPos, limit, activeRoute)
                val (camDist, camType, camSpeed) = resolveNextCamera(cur.currentPos, activeRoute)
                renderAndOptionallySend(
                    frame = cur.copy(
                        nearbyRoads = roads,
                        speedLimitKmh = limit,
                        inResidentialZone = resZone,
                        nextSpeedLimitKmh = nextLim,
                        nextSpeedLimitDistanceMeters = nextDist,
                        nextCameraDistanceMeters = camDist,
                        nextCameraType = camType,
                        nextCameraSpeedKmh = camSpeed
                    ),
                    forceSend = _state.value.isNavigating || bleManager.state.value.isConnected,
                    forceFull = false,
                    reason = "Cache: ${roads.size} đường nhánh"
                )
                // Delay camera lookup so it never competes with minimap Overpass slots
                launch {
                    delay(2000L)
                    val cams = try { apiClient.fetchTrafficCameras(pos, rad.coerceIn(1500, 3500)) } catch (_: Exception) { emptyList() }
                    if (isActive && activeRoute === route && cams.isNotEmpty()) {
                        cachedCameras = cams
                    }
                }
                return@launch
            }
            // 2. Cache miss -> fetch Overpass side roads first, delay camera query by 2s
            launch {
                delay(2000L)
                val cams = try { apiClient.fetchTrafficCameras(pos, rad.coerceIn(1500, 3500)) } catch (_: Exception) { emptyList() }
                if (isActive && activeRoute === route && cams.isNotEmpty()) {
                    cachedCameras = cams
                }
            }
            val metas = apiClient.fetchNearbyRoadsWithMeta(route.polyline, pos, rad)
            if (isActive && activeRoute === route) {
                if (metas.isNotEmpty()) {
                    withContext(Dispatchers.IO) { roadCache.put(pos, rad, metas) }
                    cachedRoadMetas = metas
                    val roads = metas.map { it.points }
                    cachedNearbyRoads = roads
                    val cur = _state.value.frameState
                    val (limit, resZone) = resolveRoadSigns(cur.currentPos)
                    val (nextLim, nextDist) = resolveNextSpeedLimit(cur.currentPos, limit, activeRoute)
                    val (camDist, camType, camSpeed) = resolveNextCamera(cur.currentPos, activeRoute)
                    renderAndOptionallySend(
                        frame = cur.copy(
                            nearbyRoads = roads,
                            speedLimitKmh = limit,
                            inResidentialZone = resZone,
                            nextSpeedLimitKmh = nextLim,
                            nextSpeedLimitDistanceMeters = nextDist,
                            nextCameraDistanceMeters = camDist,
                            nextCameraType = camType,
                            nextCameraSpeedKmh = camSpeed
                        ),
                        forceSend = _state.value.isNavigating || bleManager.state.value.isConnected,
                        forceFull = false,
                        reason = "Đã tải ${roads.size} đường bản đồ"
                    )
                } else {
                    lastRoadsFetchRadius = 0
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
                    prepareRouteGeometry(newRoute)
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
        reason: String,
        hardwareFull: Boolean = false
    ) {
        val tRender = System.currentTimeMillis()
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
            val renderMs = System.currentTimeMillis() - tRender
            bleManager.enqueueBwFrame(bwPlane, fullRefresh = forceFull, renderMs = renderMs, hardwareFull = hardwareFull)
            trackBatteryDrainOnFrameSent(frame.batteryPercent)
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
            try { fusedLocationClient.removeLocationUpdates(fusedIdleCallback) } catch (_: Exception) {}
            try {
                fusedLocationClient.lastLocation.addOnSuccessListener { loc ->
                    if (loc != null) handleLocationUpdate(loc, isIdleProbe = true)
                }
                val idleReq = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
                    .setMinUpdateIntervalMillis(500L)
                    .setGranularity(Granularity.GRANULARITY_FINE)
                    .setMaxUpdates(15)
                    .build()
                fusedLocationClient.requestLocationUpdates(idleReq, fusedIdleCallback, Looper.getMainLooper())
            } catch (_: Exception) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    locationManager.allProviders.contains(LocationManager.FUSED_PROVIDER)) {
                    try { locationManager.requestLocationUpdates(LocationManager.FUSED_PROVIDER, 1000L, 1f, initialLocationListener, Looper.getMainLooper()) } catch (_: Exception) {}
                }
            }
            try { locationManager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 1f, initialLocationListener, Looper.getMainLooper()) } catch (_: Exception) {}
        }
    }

    private fun nowHHMM(): String = timeFormat.format(Date())

    fun readTagBatteryPercent(): Int? =
        if (::bleManager.isInitialized) bleManager.state.value.batteryPercent else null

    fun readBatteryPercent(): Int {
        readTagBatteryPercent()?.let { return it }
        val intent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, 80) ?: 80
        val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        return ((level * 100) / scale.coerceAtLeast(1)).coerceIn(0, 100)
    }

    private fun maneuverGlyph(maneuver: String): String = when (maneuver.uppercase()) {
        "TURN_LEFT", "TURN_SHARP_LEFT" -> "↰"
        "TURN_RIGHT", "TURN_SHARP_RIGHT" -> "↱"
        "TURN_SLIGHT_LEFT", "FORK_LEFT", "RAMP_LEFT" -> "↖"
        "TURN_SLIGHT_RIGHT", "FORK_RIGHT", "RAMP_RIGHT" -> "↗"
        "UTURN_LEFT", "UTURN_RIGHT" -> "↶"
        "ROUNDABOUT_LEFT", "ROUNDABOUT_RIGHT" -> "⟳"
        "ARRIVE" -> "⚑"
        else -> "↑"
    }

    private fun createNotificationChannel() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ch = NotificationChannel(
            CHANNEL_ID,
            "Dẫn đường E-Ink (Island / Chạy nền)",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "Hiển thị chỉ dẫn rẽ trực tiếp trên Island và giữ app chạy nền ổn định"
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        nm.createNotificationChannel(ch)
    }

    private fun renderManeuverIcon(maneuver: String): android.graphics.drawable.Icon {
        val sz = 96
        val bmp = Bitmap.createBitmap(sz, sz, Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(bmp)
        val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = android.graphics.Color.WHITE
            style = android.graphics.Paint.Style.STROKE
            strokeWidth = 10f
            strokeCap = android.graphics.Paint.Cap.ROUND
            strokeJoin = android.graphics.Paint.Join.ROUND
        }
        val fillP = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = android.graphics.Color.WHITE
            style = android.graphics.Paint.Style.FILL
        }
        val path = android.graphics.Path()
        when (maneuver.uppercase()) {
            "TURN_LEFT", "TURN_SHARP_LEFT" -> {
                path.moveTo(62f, 78f); path.lineTo(62f, 40f); path.lineTo(28f, 40f)
                c.drawPath(path, p)
                val head = android.graphics.Path().apply { moveTo(18f, 40f); lineTo(38f, 24f); lineTo(38f, 56f); close() }
                c.drawPath(head, fillP)
            }
            "TURN_RIGHT", "TURN_SHARP_RIGHT" -> {
                path.moveTo(34f, 78f); path.lineTo(34f, 40f); path.lineTo(68f, 40f)
                c.drawPath(path, p)
                val head = android.graphics.Path().apply { moveTo(78f, 40f); lineTo(58f, 24f); lineTo(58f, 56f); close() }
                c.drawPath(head, fillP)
            }
            "TURN_SLIGHT_LEFT", "FORK_LEFT", "RAMP_LEFT" -> {
                path.moveTo(58f, 78f); path.lineTo(58f, 52f); path.lineTo(32f, 26f)
                c.drawPath(path, p)
                val head = android.graphics.Path().apply { moveTo(24f, 18f); lineTo(46f, 22f); lineTo(28f, 40f); close() }
                c.drawPath(head, fillP)
            }
            "TURN_SLIGHT_RIGHT", "FORK_RIGHT", "RAMP_RIGHT" -> {
                path.moveTo(38f, 78f); path.lineTo(38f, 52f); path.lineTo(64f, 26f)
                c.drawPath(path, p)
                val head = android.graphics.Path().apply { moveTo(72f, 18f); lineTo(50f, 22f); lineTo(68f, 40f); close() }
                c.drawPath(head, fillP)
            }
            "UTURN_LEFT", "UTURN_RIGHT" -> {
                path.moveTo(64f, 76f); path.lineTo(64f, 38f)
                path.arcTo(android.graphics.RectF(30f, 20f, 64f, 54f), 0f, -180f, false)
                path.lineTo(30f, 62f)
                c.drawPath(path, p)
                val head = android.graphics.Path().apply { moveTo(30f, 76f); lineTo(16f, 56f); lineTo(44f, 56f); close() }
                c.drawPath(head, fillP)
            }
            "ROUNDABOUT_LEFT", "ROUNDABOUT_RIGHT" -> {
                c.drawCircle(48f, 44f, 18f, p)
                c.drawLine(48f, 62f, 48f, 80f, p)
                val head = android.graphics.Path().apply { moveTo(48f, 14f); lineTo(60f, 28f); lineTo(36f, 28f); close() }
                c.drawPath(head, fillP)
            }
            "ARRIVE" -> {
                c.drawLine(30f, 20f, 30f, 80f, p)
                val flag = android.graphics.Path().apply { moveTo(30f, 22f); lineTo(74f, 34f); lineTo(30f, 48f); close() }
                c.drawPath(flag, fillP)
            }
            else -> {
                c.drawLine(48f, 78f, 48f, 30f, p)
                val head = android.graphics.Path().apply { moveTo(48f, 16f); lineTo(66f, 36f); lineTo(30f, 36f); close() }
                c.drawPath(head, fillP)
            }
        }
        return android.graphics.drawable.Icon.createWithBitmap(bmp)
    }

    private fun buildNavIslandNotification(
        title: String,
        subtitle: String,
        shortPill: String,
        progressCur: Int,
        progressMax: Int,
        isNavigating: Boolean,
        maneuver: String = "STRAIGHT",
        distCompact: String = shortPill
    ): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pi = PendingIntent.getActivity(this, 0, openIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

        val turnIcon = if (isNavigating) renderManeuverIcon(maneuver) else null
        val pct = if (progressMax > 0) ((progressCur * 100.0) / progressMax).roundToInt().coerceIn(0, 100) else 0

        val extras = Bundle().apply {
            if (isNavigating) {
                // Android 16+ Live Updates promoted ongoing pill (same path as Google Maps)
                putBoolean("android.requestPromotedOngoing", true)
                putString("android.shortCriticalText", shortPill.take(12))

                // Xiaomi HyperOS Focus Notification / Super Island v3 payload
                putBoolean("miui.focus.enable", true)
                putString("miui.focus.ticker", shortPill)
                if (turnIcon != null) {
                    putBundle("miui.focus.pics", Bundle().apply {
                        putParcelable("miui.focus.pic_turn", turnIcon)
                    })
                }
                try {
                    val paramV2 = JSONObject().apply {
                        put("protocol", 3)
                        put("enableFloat", false)
                        put("islandFirstFloat", false)
                        put("updatable", true)
                        put("ticker", shortPill)
                        put("baseInfo", JSONObject().apply {
                            put("type", 1)
                            put("title", title)
                            put("content", subtitle)
                        })
                        if (progressMax > 0) {
                            put("progressInfo", JSONObject().apply {
                                put("progress", pct)
                                put("colorProgress", "#1A73E8")
                            })
                        }
                        put("param_island", JSONObject().apply {
                            put("islandProperty", 1)
                            put("bigIslandArea", JSONObject().apply {
                                put("imageTextInfoLeft", JSONObject().apply {
                                    put("type", 1)
                                    put("picInfo", JSONObject().apply {
                                        put("type", 1)
                                        put("pic", "miui.focus.pic_turn")
                                    })
                                    put("textInfo", JSONObject().apply {
                                        put("title", distCompact.take(12))
                                        put("showHighlightColor", true)
                                    })
                                })
                                if (progressMax > 0) {
                                    put("progressTextInfo", JSONObject().apply {
                                        put("progressInfo", JSONObject().apply {
                                            put("progress", pct)
                                            put("colorReach", "#1A73E8")
                                        })
                                        put("textInfo", JSONObject().apply {
                                            put("title", "${pct}%")
                                        })
                                    })
                                }
                            })
                            put("smallIslandArea", JSONObject().apply {
                                put("picInfo", JSONObject().apply {
                                    put("type", 1)
                                    put("pic", "miui.focus.pic_turn")
                                })
                            })
                        })
                    }
                    putString("miui.focus.param", JSONObject().put("param_v2", paramV2).toString())
                } catch (_: Exception) {
                }
            }
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_nav_notification)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setSubText(if (isNavigating) shortPill else "Chạy nền")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(if (isNavigating) NotificationCompat.CATEGORY_NAVIGATION else NotificationCompat.CATEGORY_SERVICE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(pi)
            .addExtras(extras)

        if (isNavigating && turnIcon != null) {
            builder.setLargeIcon(turnIcon)
        }
        if (isNavigating && progressMax > 0) {
            builder.setProgress(progressMax, progressCur.coerceIn(0, progressMax), false)
        }
        return builder.build()
    }

    private fun buildNotification(text: String): Notification =
        buildNavIslandNotification(
            title = "E-Ink Google Maps Nav",
            subtitle = text,
            shortPill = "E-Ink",
            progressCur = 0,
            progressMax = 0,
            isNavigating = false
        )

    private fun promoteToForeground(text: String) {
        val notif = buildNotification(text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val attempts = listOf(
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            )
            for (svcType in attempts) {
                try {
                    startForeground(NOTIF_ID, notif, svcType)
                    return
                } catch (_: Exception) {
                }
            }
            try {
                startForeground(NOTIF_ID, notif)
            } catch (_: Exception) {
            }
        } else {
            try {
                startForeground(NOTIF_ID, notif)
            } catch (_: Exception) {
            }
        }
    }

    fun refreshForegroundNotification() {
        val st = _state.value
        if (st.isNavigating) {
            val f = st.frameState
            val dist = GeoMath.formatDistanceCompact(f.distanceToTurnMeters)
            val pill = "${maneuverGlyph(f.maneuver)} $dist"
            updateNavIslandNotification("$dist · ${f.shortLabel}", f.streetName, pill, 0, 0, true, f.maneuver, dist)
        } else {
            val bleNote = if (st.ble.isConnected) "Đã nối ${st.ble.connectedName} · Chạy nền" else "Đang chạy nền · Sẵn sàng dẫn đường"
            promoteToForeground(bleNote)
        }
    }

    private fun updateNavIslandNotification(
        title: String,
        subtitle: String,
        shortPill: String,
        progressCur: Int,
        progressMax: Int,
        isNavigating: Boolean,
        maneuver: String = "STRAIGHT",
        distCompact: String = shortPill
    ) {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, buildNavIslandNotification(title, subtitle, shortPill, progressCur, progressMax, isNavigating, maneuver, distCompact))
        } catch (_: Exception) {
        }
    }

    private fun updateNotification(text: String) {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, buildNotification(text))
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        try { sensorManager?.unregisterListener(compassListener) } catch (_: Exception) {}
        stopNavigation()
        try { ttsDrainJob?.cancel() } catch (_: Exception) {}
        ttsPendingAlert = null
        try {
            ttsEngine?.stop()
            ttsEngine?.shutdown()
        } catch (_: Exception) {}
        ttsEngine = null
        bleManager.close()
        scope.cancel()
        instance = null
        super.onDestroy()
    }

    private data class PendingVoiceAlert(
        val priority: Int,
        val typeKey: String,
        val text: String,
        val vibeMs: Long,
        val isCriticalTurn: Boolean,
        val enqueuedAtMs: Long
    )

    private var ttsEngine: TextToSpeech? = null
    private var ttsReady: Boolean = false
    private var ttsActivePriority: Int = Int.MAX_VALUE
    private var ttsActiveTypeKey: String = ""
    private var ttsActiveCriticalTurn: Boolean = false
    private var ttsActiveStartedMs: Long = 0L
    private var ttsLastFinishedMs: Long = 0L
    private var ttsLastFinishedTypeKey: String = ""
    private var ttsPendingAlert: PendingVoiceAlert? = null
    private var ttsDrainJob: kotlinx.coroutines.Job? = null
    private var lastSpokenStepKey: String = ""
    private var lastSpeedAlertMs: Long = 0L
    private var lastRerouteAlertMs: Long = 0L
    private var lastSpokenSpeedLimit: Int? = null
    private var lastSpokenSpeedLimitAtMs: Long = 0L
    private var candidateSpeedLimit: Int? = null
    private var candidateSpeedLimitSinceMs: Long = 0L
    private var lastSpokenNextSpeedKey: String = ""
    private var lastSpokenNextSpeedAtMs: Long = 0L
    private var lastSpokenResidentialState: Boolean? = null
    private var lastSpokenResidentialAtMs: Long = 0L
    private var candidateResidentialState: Boolean? = null
    private var candidateResidentialSinceMs: Long = 0L
    private var lastSpokenCameraKey: String = ""
    private var idleClockJob: kotlinx.coroutines.Job? = null
    private var smartClockTickJob: kotlinx.coroutines.Job? = null
    private var smartClockLastMinute: String = ""
    private var wasBleConnected: Boolean = false
    private var lastBleDisconnectedAtMs: Long = 0L
    private var lastRecordedTripKey: String = ""
    private var cachedWeatherTemp: String = ""
    private var cachedWeatherLabel: String = ""
    private var cachedWeatherMs: Long = 0L
    private var cachedWeatherSnapshot: WeatherSnapshot? = null
    private var cachedLocationName: String = ""
    private var batteryLastPct: Int = -1
    private var batteryFramesSinceRef: Int = 0
    private var batteryFramesPerPct: Double = 0.0
    private var batteryWarnedLow: Boolean = false

    private fun effectiveMinimapRadius(distToTurn: Int, maneuver: String, speedKmh: Int): Int {
        val base = currentSettings.minimapRadiusMeters.coerceIn(100, 5000)
        if (!currentSettings.smartZoomEnabled) return base
        val m = maneuver.uppercase(Locale.US)
        if ((m.contains("ROUNDABOUT") || m.contains("ROTARY") || m.contains("UTURN")) && distToTurn <= 250) {
            return minOf(base, 180).coerceAtLeast(120)
        }
        if (distToTurn <= 120) return minOf(base, 220).coerceAtLeast(140)
        if (distToTurn <= 250) return minOf(base, 300).coerceAtLeast(180)
        if (distToTurn >= 700 && speedKmh >= 45) return maxOf(base, base * 3 / 2).coerceAtMost(1500)
        return base
    }

    private fun handleVoiceAndVibration(
        stepIdx: Int,
        distToTurn: Int,
        shortLabel: String,
        streetName: String,
        speedKmh: Int,
        speedLimit: Int?,
        nextSpeedLimit: Int?,
        nextSpeedDist: Int?,
        inResidential: Boolean,
        camDist: Int?,
        camType: String?,
        camSpeed: Int?,
        isOffRoute: Boolean,
        isArrived: Boolean
    ) {
        if (!currentSettings.voiceAlertsEnabled && !currentSettings.vibrationAlertsEnabled) return
        val now = System.currentTimeMillis()
        flushPendingVoiceAlert(now)

        // P0: Khẩn cấp (Đến nơi, Tìm lại đường, Quá tốc độ, Camera phạt nguội)
        if (isArrived) {
            if (currentSettings.alertTurnsEnabled) {
                val key = "arrived-${activeRoute?.destinationName ?: ""}"
                if (lastSpokenStepKey != key) {
                    lastSpokenStepKey = key
                    enqueueVoiceAlert(0, "arrived", "Đã đến nơi", 180L, false, now)
                }
            }
            return
        }
        if (isOffRoute && currentSettings.alertTurnsEnabled && now - lastRerouteAlertMs >= 15_000L) {
            lastRerouteAlertMs = now
            enqueueVoiceAlert(0, "reroute", "Tìm lại đường", 150L, false, now)
            return
        }
        if (currentSettings.alertOverspeedEnabled && speedLimit != null && speedLimit > 0 && speedKmh > speedLimit + 3 && now - lastSpeedAlertMs >= 12_000L) {
            lastSpeedAlertMs = now
            enqueueVoiceAlert(0, "overspeed", "Quá tốc độ $speedLimit", 220L, false, now)
        }
        if (currentSettings.alertTrafficCameraEnabled && camDist != null && camDist in 1..500) {
            val band = if (camDist <= 250) 250 else 500
            val camKey = "${camType ?: "cam"}-${camSpeed ?: 0}-$band"
            if (lastSpokenCameraKey != camKey) {
                lastSpokenCameraKey = camKey
                val text = if (camSpeed != null && camSpeed > 0) "$band mét, camera $camSpeed" else "$band mét, camera phạt nguội"
                enqueueVoiceAlert(0, "camera", text, 140L, false, now)
            }
        } else if (camDist == null || camDist > 600) {
            lastSpokenCameraKey = ""
        }

        // P1: Dẫn đường (ưu tiên không bị P2/P3 nuốt mất)
        if (currentSettings.alertTurnsEnabled) {
            val roadClean = streetName.trim()
            if (distToTurn <= 35) {
                val key = "now-$stepIdx"
                if (lastSpokenStepKey != key) {
                    lastSpokenStepKey = key
                    val phrase = if (roadClean.isEmpty()) shortLabel else "$shortLabel $roadClean"
                    enqueueVoiceAlert(1, "turn", phrase, 120L, true, now)
                }
            } else if (distToTurn in 80..160) {
                val key = "soon-$stepIdx"
                if (lastSpokenStepKey != key) {
                    lastSpokenStepKey = key
                    val rounded = ((distToTurn / 10) * 10).coerceAtLeast(50)
                    val phrase = if (roadClean.isEmpty()) "$rounded mét, $shortLabel" else "$rounded mét, $shortLabel vào $roadClean"
                    enqueueVoiceAlert(1, "turn", phrase, 60L, distToTurn < 50, now)
                }
            }
        }

        // P2: Biển báo tốc độ (lọc nhiễu >= 2.5s, cooldown 15s)
        if (currentSettings.alertNextSpeedLimitEnabled && nextSpeedLimit != null && nextSpeedLimit > 0 && nextSpeedDist != null && nextSpeedDist in 1..250 && nextSpeedLimit != speedLimit) {
            val nextKey = "next-$nextSpeedLimit-$stepIdx"
            if (lastSpokenNextSpeedKey != nextKey && now - lastSpokenNextSpeedAtMs >= 15_000L) {
                lastSpokenNextSpeedKey = nextKey
                lastSpokenNextSpeedAtMs = now
                enqueueVoiceAlert(2, "next_speed", "Sắp đến $nextSpeedLimit", 90L, false, now)
            }
        }
        if (currentSettings.alertCurrentSpeedLimitEnabled && speedLimit != null && speedLimit > 0) {
            if (candidateSpeedLimit != speedLimit) {
                candidateSpeedLimit = speedLimit
                candidateSpeedLimitSinceMs = now
            } else if (now - candidateSpeedLimitSinceMs >= 2_500L) {
                val sameAsLast = speedLimit == lastSpokenSpeedLimit
                if (!sameAsLast && now - lastSpokenSpeedLimitAtMs >= 15_000L) {
                    lastSpokenSpeedLimit = speedLimit
                    lastSpokenSpeedLimitAtMs = now
                    enqueueVoiceAlert(2, "speed_limit", "Giới hạn $speedLimit", 80L, false, now)
                }
            }
        } else {
            candidateSpeedLimit = null
            candidateSpeedLimitSinceMs = 0L
        }

        // P3: Vùng khu đông dân cư (ổn định >= 5s, cooldown 30s)
        if (currentSettings.alertResidentialEnabled) {
            if (lastSpokenResidentialState == null) {
                lastSpokenResidentialState = inResidential
                candidateResidentialState = inResidential
                candidateResidentialSinceMs = now
            } else if (candidateResidentialState != inResidential) {
                candidateResidentialState = inResidential
                candidateResidentialSinceMs = now
            } else if (lastSpokenResidentialState != inResidential && now - candidateResidentialSinceMs >= 5_000L && now - lastSpokenResidentialAtMs >= 30_000L) {
                lastSpokenResidentialState = inResidential
                lastSpokenResidentialAtMs = now
                enqueueVoiceAlert(3, "residential", if (inResidential) "Khu đông dân cư" else "Hết đông dân cư", 100L, false, now)
            }
        }
    }

    private fun enqueueVoiceAlert(
        priority: Int,
        typeKey: String,
        text: String,
        vibeMs: Long,
        isCriticalTurn: Boolean,
        now: Long
    ) {
        val isSpeaking = ttsActiveStartedMs > 0L && (now - ttsActiveStartedMs) < VOICE_MAX_SPEAK_MS
        if (ttsActiveStartedMs > 0L && !isSpeaking) {
            ttsLastFinishedMs = now
            ttsLastFinishedTypeKey = ttsActiveTypeKey
            ttsActiveStartedMs = 0L
            ttsActivePriority = Int.MAX_VALUE
            ttsActiveCriticalTurn = false
        }

        if (isSpeaking) {
            val canInterrupt = (priority == 0 && (ttsActivePriority >= 2 || (ttsActivePriority == 1 && !ttsActiveCriticalTurn))) ||
                (priority == 1 && ttsActivePriority >= 2)
            if (canInterrupt) {
                ttsPendingAlert = null
                speakNow(priority, typeKey, text, vibeMs, isCriticalTurn, now, flush = true)
                return
            }
            if (priority >= 3 && (ttsActivePriority <= 2 || (ttsPendingAlert?.priority ?: 99) <= 2)) return
            if (priority >= 2 && (ttsActivePriority <= 1 || (ttsPendingAlert?.priority ?: 99) <= 1)) return
            val existing = ttsPendingAlert
            if (existing == null || priority <= existing.priority) {
                ttsPendingAlert = PendingVoiceAlert(priority, typeKey, text, vibeMs, isCriticalTurn, now)
                scheduleVoiceDrain(VOICE_GAP_MS)
            }
            return
        }

        val minGap = if (typeKey != ttsLastFinishedTypeKey) VOICE_GAP_MS else VOICE_SAME_TYPE_GAP_MS
        val elapsedSinceFinish = now - ttsLastFinishedMs
        if (ttsLastFinishedMs > 0L && elapsedSinceFinish < minGap) {
            val existing = ttsPendingAlert
            if (existing == null || priority <= existing.priority) {
                ttsPendingAlert = PendingVoiceAlert(priority, typeKey, text, vibeMs, isCriticalTurn, now)
                scheduleVoiceDrain((minGap - elapsedSinceFinish).coerceAtLeast(250L))
            }
            return
        }

        speakNow(priority, typeKey, text, vibeMs, isCriticalTurn, now, flush = true)
    }

    private fun flushPendingVoiceAlert(now: Long) {
        val pending = ttsPendingAlert ?: return
        if (now - pending.enqueuedAtMs > VOICE_TTL_MS) {
            ttsPendingAlert = null
            return
        }
        val isSpeaking = ttsActiveStartedMs > 0L && (now - ttsActiveStartedMs) < VOICE_MAX_SPEAK_MS
        if (isSpeaking) return
        val minGap = if (pending.typeKey != ttsLastFinishedTypeKey) VOICE_GAP_MS else VOICE_SAME_TYPE_GAP_MS
        val elapsed = now - ttsLastFinishedMs
        if (ttsLastFinishedMs > 0L && elapsed < minGap) {
            scheduleVoiceDrain((minGap - elapsed).coerceAtLeast(250L))
            return
        }
        ttsPendingAlert = null
        speakNow(pending.priority, pending.typeKey, pending.text, pending.vibeMs, pending.isCriticalTurn, now, flush = true)
    }

    private fun scheduleVoiceDrain(delayMs: Long) {
        ttsDrainJob?.cancel()
        ttsDrainJob = scope.launch {
            delay(delayMs.coerceIn(200L, VOICE_TTL_MS + 200L))
            flushPendingVoiceAlert(System.currentTimeMillis())
        }
    }

    private fun speakNow(
        priority: Int,
        typeKey: String,
        text: String,
        vibeMs: Long,
        isCriticalTurn: Boolean,
        now: Long,
        flush: Boolean
    ) {
        ttsActivePriority = priority
        ttsActiveTypeKey = typeKey
        ttsActiveCriticalTurn = isCriticalTurn
        ttsActiveStartedMs = now
        speakAndVibrate(text, vibeMs, flush)
    }

    private fun speakAndVibrate(text: String, vibeMs: Long, flush: Boolean = true) {
        if (currentSettings.vibrationAlertsEnabled) {
            try {
                val vib = getSystemService(VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vib?.vibrate(VibrationEffect.createOneShot(vibeMs, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    vib?.vibrate(vibeMs)
                }
            } catch (_: Throwable) {}
        }
        if (currentSettings.voiceAlertsEnabled) {
            try {
                val queueMode = if (flush) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
                val uttId = "eink_nav_${System.currentTimeMillis()}"
                if (ttsEngine == null) {
                    ttsEngine = TextToSpeech(this) { status ->
                        if (status == TextToSpeech.SUCCESS) {
                            ttsReady = true
                            ttsEngine?.language = Locale("vi", "VN")
                            ttsEngine?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                                override fun onStart(utteranceId: String?) {}
                                override fun onDone(utteranceId: String?) {
                                    onTtsUtteranceFinished()
                                }
                                @Deprecated("Deprecated in Java")
                                override fun onError(utteranceId: String?) {
                                    onTtsUtteranceFinished()
                                }
                                override fun onError(utteranceId: String?, errorCode: Int) {
                                    onTtsUtteranceFinished()
                                }
                            })
                            if (currentSettings.voiceAlertsEnabled) {
                                ttsEngine?.speak(text, queueMode, null, uttId)
                            }
                        } else {
                            onTtsUtteranceFinished()
                        }
                    }
                } else if (ttsReady) {
                    ttsEngine?.speak(text, queueMode, null, uttId)
                } else {
                    onTtsUtteranceFinished()
                }
            } catch (_: Throwable) {
                onTtsUtteranceFinished()
            }
        } else {
            ttsActiveStartedMs = 0L
            ttsActivePriority = Int.MAX_VALUE
            ttsActiveCriticalTurn = false
        }
    }

    private fun onTtsUtteranceFinished() {
        val now = System.currentTimeMillis()
        ttsLastFinishedMs = now
        ttsLastFinishedTypeKey = ttsActiveTypeKey
        ttsActiveStartedMs = 0L
        ttsActivePriority = Int.MAX_VALUE
        ttsActiveCriticalTurn = false
        if (ttsPendingAlert != null) {
            scheduleVoiceDrain(VOICE_GAP_MS)
        }
    }

    private fun trackBatteryDrainOnFrameSent(percent: Int) {
        if (percent <= 0 || percent > 100) return
        val sp = getSharedPreferences(PREFS, MODE_PRIVATE)
        if (batteryLastPct <= 0) {
            batteryLastPct = sp.getInt("bat_last_pct", -1)
            batteryFramesSinceRef = sp.getInt("bat_frames_ref", 0)
            batteryFramesPerPct = sp.getFloat("bat_fpp", 0f).toDouble()
        }
        if (batteryLastPct <= 0 || percent > batteryLastPct + 5) {
            batteryLastPct = percent
            batteryFramesSinceRef = 1
            if (percent > 25) batteryWarnedLow = false
        } else if (percent < batteryLastPct) {
            val delta = (batteryLastPct - percent).coerceAtLeast(1)
            val sample = batteryFramesSinceRef.toDouble() / delta.toDouble()
            batteryFramesPerPct = if (batteryFramesPerPct > 0.0) batteryFramesPerPct * 0.7 + sample * 0.3 else sample
            batteryLastPct = percent
            batteryFramesSinceRef = 1
        } else {
            batteryFramesSinceRef += 1
        }
        sp.edit()
            .putInt("bat_last_pct", batteryLastPct)
            .putInt("bat_frames_ref", batteryFramesSinceRef)
            .putFloat("bat_fpp", batteryFramesPerPct.toFloat())
            .apply()
        if (percent <= 20 && !batteryWarnedLow) {
            batteryWarnedLow = true
            _state.value = _state.value.copy(statusMessage = "Pin thẻ còn $percent% — nên sạc sớm")
        }
    }

    fun getBatteryStatsSummary(): String {
        val pct = readTagBatteryPercent()
        val sp = getSharedPreferences(PREFS, MODE_PRIVATE)
        val fpp = if (batteryFramesPerPct > 0.0) batteryFramesPerPct else sp.getFloat("bat_fpp", 0f).toDouble()
        val frames = if (batteryFramesSinceRef > 0) batteryFramesSinceRef else sp.getInt("bat_frames_ref", 0)
        return when {
            pct == null -> "Pin thẻ: --% (FW chưa phát 0x180F)"
            fpp > 0.0 -> {
                val est = (pct.coerceAtLeast(0) * fpp).roundToInt()
                "Pin thẻ: $pct% · ~${String.format(Locale.US, "%.1f", fpp)} khung/% · còn ~$est khung"
            }
            else -> "Pin thẻ: $pct% · Đang đo hao pin ($frames khung)"
        }
    }

    fun getTagBatterySubtitle(): String {
        val pct = readTagBatteryPercent()
        val mtu = bleManager.state.value.mtu
        val sp = getSharedPreferences(PREFS, MODE_PRIVATE)
        val fpp = if (batteryFramesPerPct > 0.0) batteryFramesPerPct else sp.getFloat("bat_fpp", 0f).toDouble()
        val probeStatus = bleManager.state.value.batteryProbeStatus
        return if (bleManager.state.value.isConnected) {
            when {
                pct == null && !probeStatus.isNullOrBlank() -> "MTU $mtu · $probeStatus"
                pct == null -> "MTU $mtu · FW chưa phát pin"
                fpp > 0.0 -> {
                    val est = (pct.coerceAtLeast(0) * fpp).roundToInt()
                    "MTU $mtu · còn ~$est khung"
                }
                else -> "MTU $mtu · Pin thẻ $pct%"
            }
        } else {
            "Bấm Quét để tìm thẻ E-Ink"
        }
    }

    private fun recordTripHistoryIfNeeded(route: NavRoute, distanceMeters: Int, durationSeconds: Int, avgSpeedKmh: Int, maxSpeedKmh: Int) {
        if (!currentSettings.tripHistoryEnabled) return
        val key = "${route.destinationName}-$tripStartTimeText"
        if (lastRecordedTripKey == key || distanceMeters < 50) return
        lastRecordedTripKey = key
        val df = SimpleDateFormat("dd/MM", Locale.getDefault())
        val endPt = route.polyline.lastOrNull() ?: lastKnownLocation
        val sp = getSharedPreferences(PREFS, MODE_PRIVATE)
        val arr = try { JSONArray(sp.getString("trip_history_v1", "[]")) } catch (_: Throwable) { JSONArray() }
        val obj = JSONObject()
            .put("id", UUID.randomUUID().toString())
            .put("startedAtText", if (tripStartTimeText.isEmpty()) nowHHMM() else tripStartTimeText)
            .put("endedAtText", if (tripEndTimeText.isEmpty()) nowHHMM() else tripEndTimeText)
            .put("dateText", df.format(Date()))
            .put("startLabel", "Vị trí xuất phát")
            .put("endLabel", route.destinationName)
            .put("destLat", endPt.lat)
            .put("destLng", endPt.lng)
            .put("distanceMeters", distanceMeters)
            .put("durationSeconds", durationSeconds.coerceAtLeast(1))
            .put("avgSpeedKmh", avgSpeedKmh)
            .put("maxSpeedKmh", maxSpeedKmh)
            .put("travelMode", currentSettings.travelMode)
        val newArr = JSONArray()
        newArr.put(obj)
        val maxKeep = minOf(arr.length(), 49)
        for (i in 0 until maxKeep) {
            newArr.put(arr.getJSONObject(i))
        }
        sp.edit().putString("trip_history_v1", newArr.toString()).apply()
    }

    fun getTripHistory(): List<TripRecord> {
        val sp = getSharedPreferences(PREFS, MODE_PRIVATE)
        val out = mutableListOf<TripRecord>()
        try {
            val arr = JSONArray(sp.getString("trip_history_v1", "[]"))
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                out.add(
                    TripRecord(
                        id = o.optString("id"),
                        startedAtText = o.optString("startedAtText"),
                        endedAtText = o.optString("endedAtText"),
                        dateText = o.optString("dateText"),
                        startLabel = o.optString("startLabel"),
                        endLabel = o.optString("endLabel"),
                        destLat = o.optDouble("destLat"),
                        destLng = o.optDouble("destLng"),
                        distanceMeters = o.optInt("distanceMeters"),
                        durationSeconds = o.optInt("durationSeconds"),
                        avgSpeedKmh = o.optInt("avgSpeedKmh"),
                        maxSpeedKmh = o.optInt("maxSpeedKmh"),
                        travelMode = o.optString("travelMode")
                    )
                )
            }
        } catch (_: Throwable) {}
        return out
    }

    fun deleteTripRecord(id: String) {
        val sp = getSharedPreferences(PREFS, MODE_PRIVATE)
        val arr = try { JSONArray(sp.getString("trip_history_v1", "[]")) } catch (_: Throwable) { JSONArray() }
        val newArr = JSONArray()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            if (o.optString("id") != id) newArr.put(o)
        }
        sp.edit().putString("trip_history_v1", newArr.toString()).apply()
    }

    fun clearTripHistory() {
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putString("trip_history_v1", "[]").apply()
    }

    private fun weatherCodeToVi(code: Int): String = when (code) {
        0 -> "Trời quang"
        1, 2 -> "Ít mây"
        3 -> "Nhiều mây"
        45, 48 -> "Sương mù"
        in 51..57 -> "Mưa phùn"
        in 61..67 -> "Có mưa"
        in 71..77 -> "Tuyết"
        in 80..82 -> "Mưa rào"
        in 95..99 -> "Có giông"
        else -> "Thời tiết"
    }

    private fun scheduleSmartClockMinuteTick() {
        smartClockTickJob?.cancel()
        smartClockTickJob = scope.launch {
            while (isActive && !_state.value.isNavigating && activeRoute == null && bleManager.state.value.isConnected) {
                val cal = java.util.Calendar.getInstance()
                val sec = cal.get(java.util.Calendar.SECOND)
                val waitMs = ((60 - sec) * 1000L + 350L).coerceIn(1_000L, 61_000L)
                delay(waitMs)
                if (!isActive || _state.value.isNavigating || activeRoute != null || !bleManager.state.value.isConnected) break
                val hhmm = nowHHMM()
                if (hhmm != smartClockLastMinute) {
                    sendSmartStandbyClock(fullRefresh = false)
                }
            }
        }
    }

    private fun vibrateShort(ms: Long) {
        try {
            val vib = getSystemService(VIBRATOR_SERVICE) as? Vibrator ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))
            } else {
                @Suppress("DEPRECATION")
                vib.vibrate(ms)
            }
        } catch (_: Throwable) {}
    }

    private fun reverseGeocodeNominatim(pos: LatLng): String {
        return try {
            val url = URL("https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${pos.lat}&lon=${pos.lng}&zoom=18&addressdetails=1&accept-language=vi")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                setRequestProperty("User-Agent", "EinkNav/1.1.60 (https://github.com/trisanghy/trisanghy.github.io)")
            }
            val code = conn.responseCode
            val body = if (code in 200..299) conn.inputStream.bufferedReader().use { it.readText() } else ""
            conn.disconnect()
            if (body.isBlank()) return ""
            val addr = JSONObject(body).optJSONObject("address") ?: return ""
            val stripPrefix = Regex("^(Tỉnh|Thành phố|TP\\.|Quận|Huyện|Thị xã|Xã|Phường|Thị trấn)\\s*", RegexOption.IGNORE_CASE)
            val seen = LinkedHashSet<String>()
            val parts = mutableListOf<String>()
            listOf("road", "hamlet", "village", "neighbourhood", "quarter", "suburb", "residential", "town", "city_district", "county", "city", "state")
                .map { addr.optString(it, "").replace(stripPrefix, "").trim() }
                .forEach { v ->
                    if (v.isNotEmpty() && !v.matches(Regex("^\\d+$")) && seen.add(v.lowercase(Locale("vi", "VN")))) {
                        parts.add(v)
                    }
                }
            parts.joinToString(", ")
        } catch (_: Throwable) {
            ""
        }
    }

    private fun reverseGeocodeBigDataCloud(pos: LatLng): String {
        return try {
            val url = URL("https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=${pos.lat}&longitude=${pos.lng}&localityLanguage=vi")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                setRequestProperty("User-Agent", "EinkNav/1.1.60")
            }
            val code = conn.responseCode
            val body = if (code in 200..299) conn.inputStream.bufferedReader().use { it.readText() } else ""
            conn.disconnect()
            if (body.isBlank()) return ""
            val root = JSONObject(body)
            val stripPrefix = Regex("^(Tỉnh|Thành phố|TP\\.|Quận|Huyện|Thị xã|Xã|Phường|Thị trấn)\\s*", RegexOption.IGNORE_CASE)
            val seen = LinkedHashSet<String>()
            val parts = mutableListOf<String>()
            fun addPart(raw: String) {
                val v = raw.replace(stripPrefix, "").trim()
                if (v.isNotEmpty() && !v.equals("Việt Nam", ignoreCase = true) && !v.equals("Vietnam", ignoreCase = true) &&
                    !v.matches(Regex("^\\d+$")) && seen.add(v.lowercase(Locale("vi", "VN")))) {
                    parts.add(v)
                }
            }
            val loc = root.optString("locality", "")
            if (loc.isNotBlank()) addPart(loc)
            val adminArr = root.optJSONObject("localityInfo")?.optJSONArray("administrative")
            if (adminArr != null) {
                val items = mutableListOf<Pair<Int, String>>()
                for (i in 0 until adminArr.length()) {
                    val o = adminArr.optJSONObject(i) ?: continue
                    val lvl = o.optInt("adminLevel", 0)
                    val nm = o.optString("name", "").trim()
                    if (lvl >= 4 && nm.isNotEmpty()) items.add(lvl to nm)
                }
                items.sortedByDescending { it.first }.forEach { addPart(it.second) }
            }
            val city = root.optString("city", "")
            if (city.isNotBlank()) addPart(city)
            val princ = root.optString("principalSubdivision", "")
            if (princ.isNotBlank()) addPart(princ)
            parts.joinToString(", ")
        } catch (_: Throwable) {
            ""
        }
    }

    private fun reverseGeocodePhoton(pos: LatLng): String {
        return try {
            val url = URL("https://photon.komoot.io/reverse?lat=${pos.lat}&lon=${pos.lng}")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                setRequestProperty("User-Agent", "EinkNav/1.1.60")
            }
            val code = conn.responseCode
            val body = if (code in 200..299) conn.inputStream.bufferedReader().use { it.readText() } else ""
            conn.disconnect()
            if (body.isBlank()) return ""
            val props = JSONObject(body).optJSONArray("features")?.optJSONObject(0)?.optJSONObject("properties") ?: return ""
            val stripPrefix = Regex("^(Tỉnh|Thành phố|TP\\.|Quận|Huyện|Thị xã|Xã|Phường|Thị trấn)\\s*", RegexOption.IGNORE_CASE)
            val seen = LinkedHashSet<String>()
            val parts = mutableListOf<String>()
            listOf("street", "locality", "district", "city", "county", "state")
                .map { props.optString(it, "").replace(stripPrefix, "").trim() }
                .forEach { v ->
                    if (v.isNotEmpty() && !v.matches(Regex("^\\d+$")) && seen.add(v.lowercase(Locale("vi", "VN")))) {
                        parts.add(v)
                    }
                }
            parts.joinToString(", ")
        } catch (_: Throwable) {
            ""
        }
    }

    private fun reverseGeocodeShort(pos: LatLng): String {
        val stripPrefix = Regex("^(Tỉnh|Thành phố|TP\\.|Quận|Huyện|Thị xã|Xã|Phường|Thị trấn)\\s*", RegexOption.IGNORE_CASE)
        val candidates = mutableListOf<String>()
        try {
            val gc = android.location.Geocoder(this, Locale("vi", "VN"))
            @Suppress("DEPRECATION")
            val addrs = gc.getFromLocation(pos.lat, pos.lng, 1)
            val a = addrs?.firstOrNull()
            if (a != null) {
                val seen = LinkedHashSet<String>()
                val parts = mutableListOf<String>()
                listOfNotNull(a.thoroughfare, a.subLocality, a.locality, a.subAdminArea, a.adminArea)
                    .map { it.replace(stripPrefix, "").trim() }
                    .forEach { v ->
                        if (v.isNotEmpty() && !v.matches(Regex("^\\d+$")) && seen.add(v.lowercase(Locale("vi", "VN")))) {
                            parts.add(v)
                        }
                    }
                val joined = parts.joinToString(", ")
                if (joined.isNotEmpty()) candidates.add(joined)
            }
        } catch (_: Throwable) {}
        val bestSoFar = candidates.maxByOrNull { it.count { c -> c == ',' } * 100 + it.length }.orEmpty()
        if (bestSoFar.count { it == ',' } >= 2) return bestSoFar
        val nom = reverseGeocodeNominatim(pos)
        if (nom.isNotEmpty()) candidates.add(nom)
        val bestAfterNom = candidates.maxByOrNull { it.count { c -> c == ',' } * 100 + it.length }.orEmpty()
        if (bestAfterNom.count { it == ',' } >= 2) return bestAfterNom
        val photon = reverseGeocodePhoton(pos)
        if (photon.isNotEmpty()) candidates.add(photon)
        val bdc = reverseGeocodeBigDataCloud(pos)
        if (bdc.isNotEmpty()) candidates.add(bdc)
        return candidates.maxByOrNull { it.count { c -> c == ',' } * 100 + it.length }.orEmpty().ifEmpty { cachedLocationName }
    }

    private var cachedWeatherSource: String = ""

    private fun metSymbolToWmo(symbol: String): Int {
        val s = symbol.lowercase(Locale.US)
        return when {
            s.contains("thunder") -> 95
            s.contains("heavyrain") || s.contains("rainshowers") -> 80
            s.contains("rain") || s.contains("sleet") -> 61
            s.contains("drizzle") -> 51
            s.contains("snow") -> 71
            s.contains("fog") -> 45
            s.contains("cloudy") -> 3
            s.contains("partlycloudy") || s.contains("fair") -> 2
            else -> 0
        }
    }

    private fun wwoCodeToWmo(code: Int): Int = when (code) {
        113 -> 0
        116 -> 2
        119, 122 -> 3
        143, 248, 260 -> 45
        176, 263, 266, 281, 284 -> 51
        293, 296, 299, 302, 305, 308, 311, 314 -> 61
        353, 356, 359 -> 80
        200, 386, 389, 392, 395 -> 95
        179, 182, 185, 227, 230, 317, 320, 323, 326, 329, 332, 335, 338 -> 71
        else -> 2
    }

    private fun httpGetText(urlStr: String, userAgent: String = "EinkNav/1.1 (https://trisanghy.github.io)"): String? {
        return try {
            val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 7000
                setRequestProperty("User-Agent", userAgent)
                setRequestProperty("Accept", "application/json")
            }
            val code = conn.responseCode
            val text = if (code in 200..299) conn.inputStream.bufferedReader().readText() else null
            conn.disconnect()
            text
        } catch (_: Throwable) {
            null
        }
    }

    private fun fetchFromOpenMeteo(pos: LatLng, now: Long): WeatherSnapshot? {
        val body = httpGetText(
            "https://api.open-meteo.com/v1/forecast?latitude=${pos.lat}&longitude=${pos.lng}&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code&hourly=temperature_2m,weather_code,precipitation_probability&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=8"
        ) ?: return null
        val root = JSONObject(body)
        val cur = root.optJSONObject("current") ?: return null
        val tempVal = cur.optDouble("temperature_2m")
        if (tempVal.isNaN()) return null
        val codeVal = cur.optInt("weather_code")
        val humVal = cur.optInt("relative_humidity_2m")
        val windVal = cur.optDouble("wind_speed_10m").roundToInt()
        val labelVal = weatherCodeToVi(codeVal)
        val nowHour = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)
        val hourlyList = mutableListOf<HourlyForecastItem>()
        val hourlyObj = root.optJSONObject("hourly")
        if (hourlyObj != null) {
            val times = hourlyObj.optJSONArray("time")
            val temps = hourlyObj.optJSONArray("temperature_2m")
            val codes = hourlyObj.optJSONArray("weather_code")
            val probs = hourlyObj.optJSONArray("precipitation_probability")
            if (times != null && temps != null && codes != null && probs != null) {
                var idx = (nowHour + 1).coerceAtLeast(0)
                while (idx < times.length() && hourlyList.size < 6) {
                    val ts = times.optString(idx)
                    val hr = if (ts.length >= 13) ts.substring(11, 13) + "h" else "${idx % 24}h"
                    hourlyList.add(
                        HourlyForecastItem(
                            hourLabel = hr,
                            tempC = temps.optDouble(idx).roundToInt(),
                            weatherCode = codes.optInt(idx),
                            precipProb = probs.optInt(idx)
                        )
                    )
                    idx += 2
                }
            }
        }
        val dailyList = mutableListOf<DailyForecastItem>()
        val dailyObj = root.optJSONObject("daily")
        if (dailyObj != null) {
            val times = dailyObj.optJSONArray("time")
            val codes = dailyObj.optJSONArray("weather_code")
            val maxs = dailyObj.optJSONArray("temperature_2m_max")
            val mins = dailyObj.optJSONArray("temperature_2m_min")
            val inFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            if (times != null && codes != null && maxs != null && mins != null) {
                for (i in 0 until minOf(7, times.length())) {
                    val dObj = try { inFmt.parse(times.optString(i)) } catch (_: Throwable) { null }
                    val c = java.util.Calendar.getInstance()
                    if (dObj != null) c.time = dObj
                    val dow = c.get(java.util.Calendar.DAY_OF_WEEK)
                    val dayLbl = when (dow) {
                        java.util.Calendar.MONDAY -> "T2"
                        java.util.Calendar.TUESDAY -> "T3"
                        java.util.Calendar.WEDNESDAY -> "T4"
                        java.util.Calendar.THURSDAY -> "T5"
                        java.util.Calendar.FRIDAY -> "T6"
                        java.util.Calendar.SATURDAY -> "T7"
                        else -> "CN"
                    }
                    val dateLbl = "${String.format(Locale.US, "%02d", c.get(java.util.Calendar.DAY_OF_MONTH))}/${c.get(java.util.Calendar.MONTH) + 1}"
                    dailyList.add(
                        DailyForecastItem(
                            dayLabel = dayLbl,
                            dateLabel = dateLbl,
                            isWeekend = (dow == java.util.Calendar.SATURDAY || dow == java.util.Calendar.SUNDAY),
                            weatherCode = codes.optInt(i),
                            highC = maxs.optDouble(i).roundToInt(),
                            lowC = mins.optDouble(i).roundToInt()
                        )
                    )
                }
            }
        }
        return WeatherSnapshot(
            tempC = tempVal,
            weatherCode = codeVal,
            label = labelVal,
            humidityPercent = humVal,
            windKmh = windVal,
            locationName = cachedLocationName,
            hourly = hourlyList,
            daily = dailyList,
            fetchedAtMs = now
        )
    }

    private fun fetchFromMetNorway(pos: LatLng, now: Long): WeatherSnapshot? {
        val lat = String.format(Locale.US, "%.4f", pos.lat)
        val lon = String.format(Locale.US, "%.4f", pos.lng)
        val body = httpGetText(
            "https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=$lat&lon=$lon"
        ) ?: return null
        val root = JSONObject(body)
        val series = root.optJSONObject("properties")?.optJSONArray("timeseries") ?: return null
        if (series.length() == 0) return null
        val first = series.optJSONObject(0) ?: return null
        val data = first.optJSONObject("data") ?: return null
        val inst = data.optJSONObject("instant")?.optJSONObject("details") ?: return null
        val tempVal = inst.optDouble("air_temperature")
        if (tempVal.isNaN()) return null
        val humVal = inst.optDouble("relative_humidity").roundToInt()
        val windVal = (inst.optDouble("wind_speed") * 3.6).roundToInt()
        val sym = data.optJSONObject("next_1_hours")?.optJSONObject("summary")?.optString("symbol_code")
            ?: data.optJSONObject("next_6_hours")?.optJSONObject("summary")?.optString("symbol_code")
            ?: "partlycloudy_day"
        val codeVal = metSymbolToWmo(sym)
        val hourlyList = mutableListOf<HourlyForecastItem>()
        val dayBuckets = linkedMapOf<String, MutableList<Pair<Double, Int>>>()
        val isoFmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
            timeZone = java.util.TimeZone.getTimeZone("UTC")
        }
        val hrFmt = SimpleDateFormat("HH", Locale.getDefault())
        val dayKeyFmt = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault())
        for (i in 0 until series.length()) {
            val item = series.optJSONObject(i) ?: continue
            val ts = item.optString("time")
            val dObj = try { isoFmt.parse(ts) } catch (_: Throwable) { null } ?: continue
            val itemData = item.optJSONObject("data") ?: continue
            val t = itemData.optJSONObject("instant")?.optJSONObject("details")?.optDouble("air_temperature") ?: continue
            if (t.isNaN()) continue
            val iSym = itemData.optJSONObject("next_1_hours")?.optJSONObject("summary")?.optString("symbol_code")
                ?: itemData.optJSONObject("next_6_hours")?.optJSONObject("summary")?.optString("symbol_code")
                ?: sym
            val cVal = metSymbolToWmo(iSym)
            if (i >= 1 && i <= 12 && i % 2 == 1 && hourlyList.size < 6) {
                hourlyList.add(
                    HourlyForecastItem(
                        hourLabel = hrFmt.format(dObj) + "h",
                        tempC = t.roundToInt(),
                        weatherCode = cVal,
                        precipProb = 0
                    )
                )
            }
            val dk = dayKeyFmt.format(dObj)
            dayBuckets.getOrPut(dk) { mutableListOf() }.add(t to cVal)
        }
        val dailyList = mutableListOf<DailyForecastItem>()
        val inFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        for ((dk, list) in dayBuckets) {
            if (dailyList.size >= 7) break
            val dObj = try { inFmt.parse(dk) } catch (_: Throwable) { null } ?: continue
            val c = java.util.Calendar.getInstance().apply { time = dObj }
            val dow = c.get(java.util.Calendar.DAY_OF_WEEK)
            val dayLbl = when (dow) {
                java.util.Calendar.MONDAY -> "T2"
                java.util.Calendar.TUESDAY -> "T3"
                java.util.Calendar.WEDNESDAY -> "T4"
                java.util.Calendar.THURSDAY -> "T5"
                java.util.Calendar.FRIDAY -> "T6"
                java.util.Calendar.SATURDAY -> "T7"
                else -> "CN"
            }
            val dateLbl = "${String.format(Locale.US, "%02d", c.get(java.util.Calendar.DAY_OF_MONTH))}/${c.get(java.util.Calendar.MONTH) + 1}"
            val hi = list.maxOf { it.first }.roundToInt()
            val lo = list.minOf { it.first }.roundToInt()
            val midCode = list[list.size / 2].second
            dailyList.add(
                DailyForecastItem(
                    dayLabel = dayLbl,
                    dateLabel = dateLbl,
                    isWeekend = (dow == java.util.Calendar.SATURDAY || dow == java.util.Calendar.SUNDAY),
                    weatherCode = midCode,
                    highC = hi,
                    lowC = lo
                )
            )
        }
        return WeatherSnapshot(
            tempC = tempVal,
            weatherCode = codeVal,
            label = weatherCodeToVi(codeVal),
            humidityPercent = humVal,
            windKmh = windVal,
            locationName = cachedLocationName,
            hourly = hourlyList,
            daily = dailyList,
            fetchedAtMs = now
        )
    }

    private fun fetchFromWttr(pos: LatLng, now: Long): WeatherSnapshot? {
        val lat = String.format(Locale.US, "%.4f", pos.lat)
        val lon = String.format(Locale.US, "%.4f", pos.lng)
        val body = httpGetText("https://wttr.in/$lat,$lon?format=j1") ?: return null
        val root = JSONObject(body)
        val cur = root.optJSONArray("current_condition")?.optJSONObject(0) ?: return null
        val tempVal = cur.optString("temp_C").toDoubleOrNull() ?: return null
        val codeVal = wwoCodeToWmo(cur.optString("weatherCode").toIntOrNull() ?: 116)
        val humVal = cur.optString("humidity").toIntOrNull() ?: 0
        val windVal = cur.optString("windspeedKmph").toIntOrNull() ?: 0
        val hourlyList = mutableListOf<HourlyForecastItem>()
        val dailyList = mutableListOf<DailyForecastItem>()
        val weatherArr = root.optJSONArray("weather")
        val inFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        if (weatherArr != null) {
            for (i in 0 until minOf(7, weatherArr.length())) {
                val wObj = weatherArr.optJSONObject(i) ?: continue
                val dObj = try { inFmt.parse(wObj.optString("date")) } catch (_: Throwable) { null }
                val c = java.util.Calendar.getInstance()
                if (dObj != null) c.time = dObj
                val dow = c.get(java.util.Calendar.DAY_OF_WEEK)
                val dayLbl = when (dow) {
                    java.util.Calendar.MONDAY -> "T2"
                    java.util.Calendar.TUESDAY -> "T3"
                    java.util.Calendar.WEDNESDAY -> "T4"
                    java.util.Calendar.FRIDAY -> "T6"
                    java.util.Calendar.THURSDAY -> "T5"
                    java.util.Calendar.SATURDAY -> "T7"
                    else -> "CN"
                }
                val dateLbl = "${String.format(Locale.US, "%02d", c.get(java.util.Calendar.DAY_OF_MONTH))}/${c.get(java.util.Calendar.MONTH) + 1}"
                val hi = wObj.optString("maxtempC").toIntOrNull() ?: tempVal.roundToInt()
                val lo = wObj.optString("mintempC").toIntOrNull() ?: tempVal.roundToInt()
                val hrs = wObj.optJSONArray("hourly")
                val midWwo = hrs?.optJSONObject(hrs.length() / 2)?.optString("weatherCode")?.toIntOrNull() ?: 116
                dailyList.add(
                    DailyForecastItem(
                        dayLabel = dayLbl,
                        dateLabel = dateLbl,
                        isWeekend = (dow == java.util.Calendar.SATURDAY || dow == java.util.Calendar.SUNDAY),
                        weatherCode = wwoCodeToWmo(midWwo),
                        highC = hi,
                        lowC = lo
                    )
                )
                if (i == 0 && hrs != null) {
                    for (j in 0 until minOf(6, hrs.length())) {
                        val h = hrs.optJSONObject(j) ?: continue
                        val hTime = (h.optString("time").toIntOrNull() ?: 0) / 100
                        hourlyList.add(
                            HourlyForecastItem(
                                hourLabel = "${String.format(Locale.US, "%02d", hTime)}h",
                                tempC = h.optString("tempC").toIntOrNull() ?: tempVal.roundToInt(),
                                weatherCode = wwoCodeToWmo(h.optString("weatherCode").toIntOrNull() ?: 116),
                                precipProb = h.optString("chanceofrain").toIntOrNull() ?: 0
                            )
                        )
                    }
                }
            }
        }
        return WeatherSnapshot(
            tempC = tempVal,
            weatherCode = codeVal,
            label = weatherCodeToVi(codeVal),
            humidityPercent = humVal,
            windKmh = windVal,
            locationName = cachedLocationName,
            hourly = hourlyList,
            daily = dailyList,
            fetchedAtMs = now
        )
    }

    private fun pushSmartClockBitmap(bmp: Bitmap, fullRefresh: Boolean, bwClearRefresh: Boolean = false) {
        if (!bleManager.state.value.isConnected) return
        val pixels = IntArray(CpuMapRenderer.WIDTH * CpuMapRenderer.HEIGHT)
        bmp.getPixels(pixels, 0, CpuMapRenderer.WIDTH, 0, 0, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT)
        if (fullRefresh) {
            val (bwPlane, redPlane) = EpdCodec.packArgbToBwrPlanes(pixels, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT, currentSettings.rotationDeg)
            // One-shot 3-color BWR refresh; subsequent ticks/switches/nav automatically return to fast B&W
            bleManager.enqueueBwrFrame(bwPlane, redPlane, renderMs = 12L)
        } else {
            // Fast 1-bit B&W: fold red pixels into solid black so colon, weekend dates & peak temps never disappear
            val fastBwPlane = EpdCodec.packArgbTo1BitBw(pixels, CpuMapRenderer.WIDTH, CpuMapRenderer.HEIGHT, currentSettings.rotationDeg)
            bleManager.enqueueBwFrame(fastBwPlane, fullRefresh = bwClearRefresh, renderMs = 12L)
        }
        if (!_state.value.isNavigating && activeRoute == null) {
            scheduleSmartClockMinuteTick()
        }
    }

    fun sendSmartStandbyClock(fullRefresh: Boolean = false, extraFastRefreshes: Int = 0, bwClearRefresh: Boolean = false) {
        scope.launch {
            val now = System.currentTimeMillis()
            val dateStr = SimpleDateFormat("dd/MM", Locale.getDefault()).format(Date())
            val hhmm = nowHHMM()
            smartClockLastMinute = hhmm
            // Render, update UI preview, AND push to BLE immediately so clock never stalls on weather/geocoding
            val initialBmp = CpuMapRenderer.renderSmartClock(
                timeText = hhmm,
                dateText = dateStr,
                batteryPercent = readBatteryPercent(),
                weatherTempText = cachedWeatherTemp,
                weatherLabel = cachedWeatherLabel,
                style = currentSettings.smartClockStyle,
                locationName = cachedLocationName,
                weather = cachedWeatherSnapshot
            )
            val initMode = if (fullRefresh) "3 màu" else if (bwClearRefresh) "B&W (xoá bóng)" else "B&W nhanh"
            val initSrc = if (cachedWeatherSource.isEmpty()) "" else " · $cachedWeatherSource"
            _state.value = _state.value.copy(
                previewBitmap = initialBmp,
                lastRefreshReason = "Mặt đồng hồ $initMode ($hhmm · $dateStr${if (cachedWeatherTemp.isEmpty()) "" else " · $cachedWeatherTemp"}$initSrc)"
            )
            pushSmartClockBitmap(initialBmp, fullRefresh = fullRefresh, bwClearRefresh = bwClearRefresh)

            val needWeather = true
            val isStaleOrMissing = cachedWeatherSnapshot == null ||
                cachedWeatherSnapshot?.hourly.isNullOrEmpty() ||
                cachedWeatherSnapshot?.daily.isNullOrEmpty() ||
                (now - cachedWeatherMs > 1_800_000L)
            var fetchedFresh = false
            var locUpdated = false
            withContext(Dispatchers.IO) {
                val pos = readLastKnownGps() ?: lastKnownLocation
                if (cachedLocationName.count { it == ',' } < 2) {
                    val locNow = runCatching { reverseGeocodeShort(pos) }.getOrDefault("")
                    if (locNow.isNotEmpty() && locNow != cachedLocationName) {
                        cachedLocationName = locNow
                        locUpdated = true
                    }
                }
                if (needWeather && isStaleOrMissing) {
                    var snap: WeatherSnapshot? = null
                    var sourceName = ""
                    val providers: List<Pair<String, () -> WeatherSnapshot?>> = listOf(
                        "Open-Meteo" to { fetchFromOpenMeteo(pos, now) },
                        "MET Norway" to { fetchFromMetNorway(pos, now) },
                        "wttr.in" to { fetchFromWttr(pos, now) }
                    )
                    for ((name, fn) in providers) {
                        val res = runCatching { fn() }.getOrNull()
                        if (res != null) {
                            snap = res
                            sourceName = name
                            break
                        }
                    }
                    if (snap != null) {
                        val loc = runCatching { reverseGeocodeShort(pos) }.getOrDefault("")
                        if (loc.isNotEmpty() && loc != cachedLocationName) {
                            cachedLocationName = loc
                            locUpdated = true
                        }
                        cachedWeatherTemp = "${snap.tempC.roundToInt()}°C"
                        cachedWeatherLabel = snap.label
                        cachedWeatherSource = sourceName
                        cachedWeatherSnapshot = snap.copy(locationName = cachedLocationName)
                        cachedWeatherMs = now
                        fetchedFresh = true
                    }
                }
            }
            if (fetchedFresh || locUpdated) {
                val freshBmp = CpuMapRenderer.renderSmartClock(
                    timeText = hhmm,
                    dateText = dateStr,
                    batteryPercent = readBatteryPercent(),
                    weatherTempText = cachedWeatherTemp,
                    weatherLabel = cachedWeatherLabel,
                    style = currentSettings.smartClockStyle,
                    locationName = cachedLocationName,
                    weather = cachedWeatherSnapshot
                )
                val srcSuffix = if (cachedWeatherSource.isEmpty()) "" else " · $cachedWeatherSource"
                _state.value = _state.value.copy(
                    previewBitmap = freshBmp,
                    lastRefreshReason = "Mặt đồng hồ $initMode ($hhmm · $dateStr${if (cachedWeatherTemp.isEmpty()) "" else " · $cachedWeatherTemp"}$srcSuffix)"
                )
                // Only re-push as fast B&W after fresh weather/location so we never fire two back-to-back 14s BWR refreshes
                pushSmartClockBitmap(freshBmp, fullRefresh = false)
            }
        }
    }

}
