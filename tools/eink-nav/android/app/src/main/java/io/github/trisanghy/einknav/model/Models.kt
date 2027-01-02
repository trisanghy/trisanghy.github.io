package io.github.trisanghy.einknav.model

data class LatLng(val lat: Double, val lng: Double)

data class PlaceResult(
    val name: String,
    val address: String,
    val lat: Double,
    val lng: Double,
    val placeId: String = ""
)

data class SavedPlace(
    val id: String,
    val label: String,
    val name: String,
    val address: String,
    val lat: Double,
    val lng: Double,
    val category: String = "saved" // "home", "work", "saved", "recent"
)

data class RoadSegmentMeta(
    val points: List<LatLng>,
    val maxSpeedKmh: Int? = null,
    val inResidentialZone: Boolean = false,
    val roadClass: String = "",
    val isOneWay: Boolean = false
)

data class TrafficCamera(
    val pos: LatLng,
    val type: String = "speed",
    val maxSpeedKmh: Int? = null
)

data class RouteStep(
    val index: Int,
    val maneuver: String,
    val instruction: String,
    val shortLabel: String,
    val streetName: String,
    val distanceMeters: Int,
    val currentRoadName: String = "",
    val start: LatLng,
    val end: LatLng,
    val encodedPolyline: String = ""
)

data class NavRoute(
    val destinationName: String,
    val distanceMeters: Int,
    val durationSeconds: Int,
    val travelMode: String,
    val polyline: List<LatLng>,
    val steps: List<RouteStep>,
    val alternatives: List<NavRoute> = emptyList()
)

data class NavFrameState(
    val stepIndex: Int = 0,
    val maneuver: String = "TURN_RIGHT",
    val shortLabel: String = "Rẽ phải",
    val streetName: String = "Phố Tràng Tiền",
    val currentRoadName: String = "",
    val distanceToTurnMeters: Int = 150,
    val remainingTotalMeters: Int = 1450,
    val speedKmh: Int = 0,
    val bearingDeg: Double = 0.0,
    val currentPos: LatLng = LatLng(21.0285, 105.8542),
    val mapAnchorPos: LatLng? = null,
    val mapAnchorBearing: Double? = null,
    val mapAnchorDistanceMeters: Int? = null,
    val routePolyline: List<LatLng> = emptyList(),
    val nearbyRoads: List<List<LatLng>> = emptyList(),
    val minimapRadiusMeters: Int = 260,
    val timeText: String = "14:08",
    val etaText: String = "",
    val batteryPercent: Int = 85,
    val offRoute: Boolean = false,
    val speedLimitKmh: Int? = null,
    val inResidentialZone: Boolean = false,
    val nextSpeedLimitKmh: Int? = null,
    val nextSpeedLimitDistanceMeters: Int? = null,
    val nextCameraDistanceMeters: Int? = null,
    val nextCameraType: String? = null,
    val nextCameraSpeedKmh: Int? = null,
    val tripDistanceMeters: Int = 0,
    val tripDurationSeconds: Int = 0,
    val tripAvgSpeedKmh: Int = 0,
    val tripMaxSpeedKmh: Int = 0,
    val tripStartTimeText: String = "",
    val tripEndTimeText: String = ""
)

data class AppSettings(
    val proxyBaseUrl: String = DEFAULT_PROXY_URL,
    val appToken: String = DEFAULT_APP_TOKEN,
    val fastPartialRefresh: Boolean = true,
    val fullRefreshEveryN: Int = 6,
    val rotationDeg: Int = 270,
    val travelMode: String = "TWO_WHEELER",
    val partialIntervalMs: Long = 600L,
    val minimapRadiusMeters: Int = 260,
    val themeMode: String = "AUTO",
    val fastRefreshMode: Int = 1,
    val mockSpeedKmh: Int = 40,
    val mapType: String = "m",
    val showTraffic: Boolean = false,
    val showTransit: Boolean = false,
    val showBike: Boolean = false,
    val autoClockOnArrive: Boolean = true,
    val autoClockDelaySec: Int = 20,
    val smartZoomEnabled: Boolean = false,
    val voiceAlertsEnabled: Boolean = true,
    val vibrationAlertsEnabled: Boolean = true,
    val alertTurnsEnabled: Boolean = true,
    val alertOverspeedEnabled: Boolean = true,
    val alertCurrentSpeedLimitEnabled: Boolean = true,
    val alertNextSpeedLimitEnabled: Boolean = true,
    val alertResidentialEnabled: Boolean = true,
    val alertTrafficCameraEnabled: Boolean = true,
    val tripHistoryEnabled: Boolean = true,
    val smartClockWeatherEnabled: Boolean = true,
    val smartClockStyle: Int = 1 // 0=Cơ bản, 1=Đồng hồ lớn+GPS, 2=Trong ngày, 3=Trong tuần
) {
    fun composeMapLyrs(): String {
        val base = when (mapType.lowercase()) {
            "y" -> "y"
            "p" -> "p"
            else -> "m"
        }
        val sb = StringBuilder(base)
        if (showTraffic) sb.append(",traffic")
        if (showTransit) sb.append(",transit")
        if (showBike) sb.append(",bike")
        return sb.toString()
    }
    companion object {
        const val DEFAULT_PROXY_URL = "https://eink-nav-proxy-1059329409677.asia-south1.run.app"
        const val DEFAULT_APP_TOKEN = "eink-nav-public-v1"
    }
}

object DemoRoutes {
    /**
     * Built-in realistic Hanoi route so Mock Navigation works immediately at your desk
     * even before deploying the Cloudflare Worker proxy.
     */
    fun hanoiHoanKiemDemo(): NavRoute {
        val pts = listOf(
            LatLng(21.02980, 105.85240),
            LatLng(21.02850, 105.85242),
            LatLng(21.02680, 105.85245),
            LatLng(21.02520, 105.85248),
            LatLng(21.02430, 105.85250), // Turn right onto Trang Tien
            LatLng(21.02432, 105.85410),
            LatLng(21.02435, 105.85620),
            LatLng(21.02438, 105.85760), // Roundabout Opera House
            LatLng(21.02540, 105.85820),
            LatLng(21.02690, 105.85815),
            LatLng(21.02840, 105.85810), // Turn left toward Tran Quang Khai
            LatLng(21.02845, 105.85630),
            LatLng(21.02850, 105.85480)  // Arrive
        )
        val steps = listOf(
            RouteStep(
                index = 0,
                maneuver = "TURN_RIGHT",
                instruction = "Đi thẳng rồi rẽ phải vào Phố Tràng Tiền",
                shortLabel = "Rẽ phải",
                streetName = "Phố Tràng Tiền",
                distanceMeters = 610,
                currentRoadName = "Phố Đinh Tiên Hoàng",
                start = pts[0],
                end = pts[4]
            ),
            RouteStep(
                index = 1,
                maneuver = "ROUNDABOUT_RIGHT",
                instruction = "Vào vòng xuyến Nhà Hát Lớn lối ra thứ 2",
                shortLabel = "Vòng xuyến 2",
                streetName = "Nhà Hát Lớn",
                distanceMeters = 530,
                currentRoadName = "Phố Tràng Tiền",
                start = pts[4],
                end = pts[7]
            ),
            RouteStep(
                index = 2,
                maneuver = "TURN_LEFT",
                instruction = "Rẽ trái vào Phố Lý Thái Tổ",
                shortLabel = "Rẽ trái",
                streetName = "Phố Lý Thái Tổ",
                distanceMeters = 450,
                currentRoadName = "Vòng xuyến Nhà Hát Lớn",
                start = pts[7],
                end = pts[10]
            ),
            RouteStep(
                index = 3,
                maneuver = "ARRIVE",
                instruction = "Đích đến ở phía trước",
                shortLabel = "Đến đích",
                streetName = "Hồ Hoàn Kiếm",
                distanceMeters = 340,
                start = pts[10],
                end = pts.last()
            )
        )
        return NavRoute(
            destinationName = "Tuyến mẫu Hoàn Kiếm (Mock GPS)",
            distanceMeters = 1930,
            durationSeconds = 360,
            travelMode = "TWO_WHEELER",
            polyline = pts,
            steps = steps
        )
    }
}


data class TripRecord(
    val id: String,
    val startedAtText: String,
    val endedAtText: String,
    val dateText: String,
    val startLabel: String,
    val endLabel: String,
    val destLat: Double,
    val destLng: Double,
    val distanceMeters: Int,
    val durationSeconds: Int,
    val avgSpeedKmh: Int,
    val maxSpeedKmh: Int,
    val travelMode: String
)

data class HourlyForecastItem(
    val hourLabel: String,
    val tempC: Int,
    val weatherCode: Int,
    val precipProb: Int
)

data class DailyForecastItem(
    val dayLabel: String,
    val dateLabel: String,
    val isWeekend: Boolean,
    val weatherCode: Int,
    val highC: Int,
    val lowC: Int
)

data class WeatherSnapshot(
    val tempC: Double = 0.0,
    val weatherCode: Int = 0,
    val label: String = "",
    val humidityPercent: Int = 0,
    val windKmh: Int = 0,
    val locationName: String = "",
    val hourly: List<HourlyForecastItem> = emptyList(),
    val daily: List<DailyForecastItem> = emptyList(),
    val fetchedAtMs: Long = 0L
)
