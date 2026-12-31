package io.github.trisanghy.einknav.nav

import io.github.trisanghy.einknav.model.LatLng
import kotlin.math.*

object PolylineDecoder {
    fun decode(encoded: String): List<LatLng> {
        val poly = mutableListOf<LatLng>()
        var index = 0
        val len = encoded.length
        var lat = 0
        var lng = 0

        while (index < len) {
            var b: Int
            var shift = 0
            var result = 0
            do {
                b = encoded[index++].code - 63
                result = result or ((b and 0x1F) shl shift)
                shift += 5
            } while (b >= 0x20 && index < len)
            val dLat = if ((result and 1) != 0) (result ushr 1).inv() else (result ushr 1)
            lat += dLat

            shift = 0
            result = 0
            while (index < len) {
                b = encoded[index++].code - 63
                result = result or ((b and 0x1F) shl shift)
                shift += 5
                if (b < 0x20) break
            }
            val dLng = if ((result and 1) != 0) (result ushr 1).inv() else (result ushr 1)
            lng += dLng

            poly.add(LatLng(lat / 1E5, lng / 1E5))
        }
        return poly
    }
}

object GeoMath {
    private const val EARTH_RADIUS_M = 6371000.0

    fun distanceMeters(a: LatLng, b: LatLng): Double {
        val dLat = Math.toRadians(b.lat - a.lat)
        val dLng = Math.toRadians(b.lng - a.lng)
        val lat1 = Math.toRadians(a.lat)
        val lat2 = Math.toRadians(b.lat)
        val sinLat = sin(dLat / 2)
        val sinLng = sin(dLng / 2)
        val h = sinLat * sinLat + cos(lat1) * cos(lat2) * sinLng * sinLng
        return 2 * EARTH_RADIUS_M * asin(min(1.0, sqrt(h)))
    }

    fun bearingDegrees(from: LatLng, to: LatLng): Double {
        val lat1 = Math.toRadians(from.lat)
        val lat2 = Math.toRadians(to.lat)
        val dLng = Math.toRadians(to.lng - from.lng)
        val y = sin(dLng) * cos(lat2)
        val x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng)
        return (Math.toDegrees(atan2(y, x)) + 360.0) % 360.0
    }

    /**
     * Approximate local flat-Earth perpendicular distance (meters) from point p to polyline.
     */
    fun minDistanceToPolylineMeters(p: LatLng, polyline: List<LatLng>): Double {
        if (polyline.isEmpty()) return 0.0
        if (polyline.size == 1) return distanceMeters(p, polyline[0])
        val cosLat = cos(Math.toRadians(p.lat))
        val mPerDegLat = 111132.92
        val mPerDegLng = 111412.84 * cosLat

        var best = Double.MAX_VALUE
        for (i in 0 until polyline.size - 1) {
            val a = polyline[i]
            val b = polyline[i + 1]
            val ax = (a.lng - p.lng) * mPerDegLng
            val ay = (a.lat - p.lat) * mPerDegLat
            val bx = (b.lng - p.lng) * mPerDegLng
            val by = (b.lat - p.lat) * mPerDegLat

            val dx = bx - ax
            val dy = by - ay
            val lenSq = dx * dx + dy * dy
            val t = if (lenSq < 1e-6) 0.0 else ((-ax * dx - ay * dy) / lenSq).coerceIn(0.0, 1.0)
            val cx = ax + t * dx
            val cy = ay + t * dy
            val d = hypot(cx, cy)
            if (d < best) best = d
        }
        return best
    }

    fun formatDistanceCompact(meters: Int): String {
        return when {
            meters <= 15 -> "NGAY"
            meters < 100 -> "${((meters + 2) / 5) * 5}m"
            meters < 1000 -> "${((meters + 5) / 10) * 10}m"
            else -> String.format("%.1fkm", (meters / 100.0).roundToInt() / 10.0)
        }
    }
}

/**
 * Tracks off-route condition (>40m continuously for >5 seconds) to minimize /route API quota.
 */
class OffRouteDetector(
    private val thresholdMeters: Double = 40.0,
    private val sustainedMs: Long = 5000L,
    private val rerouteCooldownMs: Long = 15000L
) {
    private var offRouteSinceMs: Long = -1L
    private var lastRerouteMs: Long = -rerouteCooldownMs

    fun reset() {
        offRouteSinceMs = -1L
    }

    fun update(distanceToRouteMeters: Double, nowMs: Long): Boolean {
        if (distanceToRouteMeters > thresholdMeters) {
            if (offRouteSinceMs < 0L) offRouteSinceMs = nowMs
            if (nowMs - offRouteSinceMs >= sustainedMs && nowMs - lastRerouteMs >= rerouteCooldownMs) {
                lastRerouteMs = nowMs
                offRouteSinceMs = -1L
                return true
            }
        } else {
            offRouteSinceMs = -1L
        }
        return false
    }
}

data class RefreshDecision(
    val shouldSend: Boolean,
    val fullRefresh: Boolean,
    val updateMap: Boolean,
    val reason: String
)

/**
 * Event-driven E-Ink refresh scheduler:
 * - Left map updates ONLY on step change, entering close-up (<150m), sharp heading change (>28°), or Full Refresh
 * - Right distance (m/km) updates fast via Partial Refresh (only digits change pixels on E-Ink!)
 * - Auto Full Refresh anti-ghosting every N updates (default 6)
 */
class NavRefreshScheduler(
    var preferPartial: Boolean = true,
    var fullRefreshEveryN: Int = 6,
    var minPartialIntervalMs: Long = 2000L
) {
    private var lastStepIndex: Int = -1
    private var lastBucket: String? = null
    private var lastSendMs: Long = Long.MIN_VALUE / 2
    private var lastMapUpdateMs: Long = Long.MIN_VALUE / 2
    private var lastMapBearingDeg: Double = Double.NaN
    private var enteredCloseUpForStep: Boolean = false
    private var partialStreak: Int = 0
    private var postTurnMapPending: Boolean = false
    private var stepChangedMs: Long = Long.MIN_VALUE / 2

    fun reset() {
        lastStepIndex = -1
        lastBucket = null
        lastSendMs = Long.MIN_VALUE / 2
        lastMapUpdateMs = Long.MIN_VALUE / 2
        lastMapBearingDeg = Double.NaN
        enteredCloseUpForStep = false
        partialStreak = 0
        postTurnMapPending = false
        stepChangedMs = Long.MIN_VALUE / 2
    }

    private fun distanceBucket(meters: Int): String = when {
        meters > 500 -> "far_${meters / 100}"
        meters >= 150 -> "mid_${meters / 50}"
        meters > 20 -> "near_${meters / 20}"
        else -> "now"
    }

    private fun angleDelta(a: Double, b: Double): Double {
        if (a.isNaN() || b.isNaN()) return 0.0
        val d = abs(a - b) % 360.0
        return if (d > 180.0) 360.0 - d else d
    }

    fun evaluate(
        stepIndex: Int,
        distanceMeters: Int,
        speedKmh: Int,
        offRoute: Boolean,
        nowMs: Long,
        bearingDeg: Double = 0.0
    ): RefreshDecision {
        val bucket = distanceBucket(distanceMeters)

        val allowAntiGhostFull = fullRefreshEveryN > 0
        if (lastStepIndex == -1) {
            enteredCloseUpForStep = distanceMeters < 150
            return commit(full = !preferPartial || allowAntiGhostFull, updateMap = true, stepIndex, bucket, nowMs, bearingDeg, "Khởi tạo bản đồ & số mét")
        }
        if (stepIndex != lastStepIndex) {
            enteredCloseUpForStep = distanceMeters < 150
            postTurnMapPending = true
            stepChangedMs = nowMs
            val useFull = !preferPartial || allowAntiGhostFull
            return commit(full = useFull, updateMap = true, stepIndex, bucket, nowMs, bearingDeg, if (useFull) "Đổi bước rẽ → Full Refresh" else "Đổi bước rẽ → Cập nhật nhanh")
        }
        if (offRoute && nowMs - lastSendMs >= 3000L) {
            return commit(full = !preferPartial || allowAntiGhostFull, updateMap = true, stepIndex, bucket, nowMs, bearingDeg, "Lệch tuyến → Cập nhật ngay")
        }

        val bucketChanged = bucket != lastBucket
        val justEnteredCloseUp = distanceMeters < 150 && !enteredCloseUpForStep
        val headingShifted = angleDelta(bearingDeg, lastMapBearingDeg) > 28.0 && (nowMs - lastMapUpdateMs >= 4500L)
        val closeUpMapTick = distanceMeters < 120 && speedKmh >= 4 && (nowMs - lastMapUpdateMs >= 5000L)
        val postTurnMapReady = postTurnMapPending && (nowMs - stepChangedMs >= 5000L)
        val shouldUpdateMap = justEnteredCloseUp || headingShifted || closeUpMapTick || postTurnMapReady

        if (!bucketChanged && !shouldUpdateMap) {
            return RefreshDecision(false, false, false, "Giữ khung hình")
        }
        if (nowMs - lastSendMs < minPartialIntervalMs) {
            return RefreshDecision(false, false, false, "Chờ chống nghẽn BLE")
        }

        val needAntiGhostFull = !preferPartial || (allowAntiGhostFull && partialStreak >= maxOf(fullRefreshEveryN, 2))
        val finalUpdateMap = shouldUpdateMap || needAntiGhostFull
        if (justEnteredCloseUp) enteredCloseUpForStep = true
        if (postTurnMapReady) postTurnMapPending = false

        val reason = when {
            !preferPartial -> "Full Refresh (cấu hình)"
            needAntiGhostFull -> "Khử bóng mờ định kỳ (${fullRefreshEveryN} lần)"
            postTurnMapReady -> "Cập nhật bản đồ sau khúc rẽ (5s)"
            finalUpdateMap -> "Cập nhật bản đồ gần lối rẽ (${distanceMeters}m)"
            else -> "Cập nhật 1 phần số mét (${distanceMeters}m)"
        }
        return commit(full = needAntiGhostFull, updateMap = finalUpdateMap, stepIndex, bucket, nowMs, bearingDeg, reason)
    }

    private fun commit(
        full: Boolean,
        updateMap: Boolean,
        stepIndex: Int,
        bucket: String,
        nowMs: Long,
        bearingDeg: Double,
        reason: String
    ): RefreshDecision {
        lastStepIndex = stepIndex
        lastBucket = bucket
        lastSendMs = nowMs
        if (updateMap) {
            lastMapUpdateMs = nowMs
            lastMapBearingDeg = bearingDeg
        }
        partialStreak = if (full) 0 else partialStreak + 1
        return RefreshDecision(true, full, updateMap, reason)
    }
}
