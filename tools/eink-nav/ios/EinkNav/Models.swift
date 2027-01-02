import Foundation

struct LatLng: Codable, Equatable {
    let lat: Double
    let lng: Double
}

struct PlaceResult: Identifiable, Codable {
    var id: String { placeId.isEmpty ? "\(lat),\(lng),\(name)" : placeId }
    let name: String
    let address: String
    let lat: Double
    let lng: Double
    let placeId: String
}

struct SavedPlace: Identifiable, Codable, Equatable {
    let id: String
    let label: String
    let name: String
    let address: String
    let lat: Double
    let lng: Double
    let category: String // "home", "work", "saved", "recent"
}

struct RoadSegmentMeta {
    let points: [LatLng]
    let maxSpeedKmh: Int?
    let inResidentialZone: Bool
    let roadClass: String
    let isOneWay: Bool
}

struct TrafficCamera {
    let pos: LatLng
    let type: String
    let maxSpeedKmh: Int?
}

struct RouteStep: Codable {
    let index: Int
    let maneuver: String
    let instruction: String
    let shortLabel: String
    let streetName: String
    let currentRoadName: String
    let distanceMeters: Int
    let startLat: Double
    let startLng: Double
    let endLat: Double
    let endLng: Double
    let encodedPolyline: String

    var start: LatLng { LatLng(lat: startLat, lng: startLng) }
    var end: LatLng { LatLng(lat: endLat, lng: endLng) }

    init(index: Int, maneuver: String, instruction: String, shortLabel: String, streetName: String, currentRoadName: String = "", distanceMeters: Int, startLat: Double, startLng: Double, endLat: Double, endLng: Double, encodedPolyline: String) {
        self.index = index
        self.maneuver = maneuver
        self.instruction = instruction
        self.shortLabel = shortLabel
        self.streetName = streetName
        self.currentRoadName = currentRoadName
        self.distanceMeters = distanceMeters
        self.startLat = startLat
        self.startLng = startLng
        self.endLat = endLat
        self.endLng = endLng
        self.encodedPolyline = encodedPolyline
    }

    private enum ExtraKeys: String, CodingKey {
        case start, end
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let extra = try decoder.container(keyedBy: ExtraKeys.self)
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
        maneuver = try c.decodeIfPresent(String.self, forKey: .maneuver) ?? "STRAIGHT"
        instruction = try c.decodeIfPresent(String.self, forKey: .instruction) ?? ""
        shortLabel = try c.decodeIfPresent(String.self, forKey: .shortLabel) ?? "Đi thẳng"
        streetName = try c.decodeIfPresent(String.self, forKey: .streetName) ?? ""
        currentRoadName = try c.decodeIfPresent(String.self, forKey: .currentRoadName) ?? ""
        distanceMeters = try c.decodeIfPresent(Int.self, forKey: .distanceMeters) ?? 0
        encodedPolyline = try c.decodeIfPresent(String.self, forKey: .encodedPolyline) ?? ""

        let startObj = try extra.decodeIfPresent(LatLng.self, forKey: .start)
        let endObj = try extra.decodeIfPresent(LatLng.self, forKey: .end)
        var sLat = try c.decodeIfPresent(Double.self, forKey: .startLat) ?? startObj?.lat ?? 0
        var sLng = try c.decodeIfPresent(Double.self, forKey: .startLng) ?? startObj?.lng ?? 0
        var eLat = try c.decodeIfPresent(Double.self, forKey: .endLat) ?? endObj?.lat ?? 0
        var eLng = try c.decodeIfPresent(Double.self, forKey: .endLng) ?? endObj?.lng ?? 0

        if !encodedPolyline.isEmpty && ((abs(sLat) < 0.001 && abs(sLng) < 0.001) || (abs(eLat) < 0.001 && abs(eLng) < 0.001)) {
            let pts = PolylineDecoder.decode(encodedPolyline)
            if abs(sLat) < 0.001 && abs(sLng) < 0.001, let f = pts.first {
                sLat = f.lat; sLng = f.lng
            }
            if abs(eLat) < 0.001 && abs(eLng) < 0.001, let l = pts.last {
                eLat = l.lat; eLng = l.lng
            }
        }
        startLat = sLat
        startLng = sLng
        endLat = eLat
        endLng = eLng
    }
}

struct NavRoute {
    let destinationName: String
    let distanceMeters: Int
    let durationSeconds: Int
    let travelMode: String
    let polyline: [LatLng]
    let steps: [RouteStep]
    var alternatives: [NavRoute] = []
}

struct NavFrameState {
    var stepIndex: Int = 0
    var maneuver: String = "TURN_RIGHT"
    var shortLabel: String = "Rẽ phải"
    var streetName: String = "Phố Tràng Tiền"
    var currentRoadName: String = ""
    var distanceToTurnMeters: Int = 150
    var remainingTotalMeters: Int = 1450
    var speedKmh: Int = 0
    var bearingDeg: Double = 0.0
    var currentPos: LatLng = LatLng(lat: 21.0285, lng: 105.8542)
    var mapAnchorPos: LatLng? = nil
    var mapAnchorBearing: Double? = nil
    var mapAnchorDistanceMeters: Int? = nil
    var routePolyline: [LatLng] = []
    var nearbyRoads: [[LatLng]] = []
    var minimapRadiusMeters: Int = 260
    var timeText: String = "14:08"
    var etaText: String = ""
    var batteryPercent: Int = 85
    var offRoute: Bool = false
    var speedLimitKmh: Int? = nil
    var inResidentialZone: Bool = false
    var nextSpeedLimitKmh: Int? = nil
    var nextSpeedLimitDistanceMeters: Int? = nil
    var nextCameraDistanceMeters: Int? = nil
    var nextCameraType: String? = nil
    var nextCameraSpeedKmh: Int? = nil
    var tripDistanceMeters: Int = 0
    var tripDurationSeconds: Int = 0
    var tripAvgSpeedKmh: Int = 0
    var tripMaxSpeedKmh: Int = 0
    var tripStartTimeText: String = ""
    var tripEndTimeText: String = ""
}

struct AppSettings: Codable {
    static let defaultProxyUrl = "https://eink-nav-proxy-1059329409677.asia-south1.run.app"
    static let defaultAppToken = "eink-nav-public-v1"

    var proxyBaseUrl: String = defaultProxyUrl
    var appToken: String = defaultAppToken
    var fastPartialRefresh: Bool = true
    var fullRefreshEveryN: Int = 6
    var rotationDeg: Int = 270
    var travelMode: String = "TWO_WHEELER"
    var partialIntervalMs: Int = 600
    var minimapRadiusMeters: Int = 260
    var themeMode: String = "AUTO"
    var fastRefreshMode: Int = 1
    var mockSpeedKmh: Double = 30
    var mapType: String = "m"
    var showTraffic: Bool = false
    var showTransit: Bool = false
    var showBike: Bool = false
    var autoClockOnArrive: Bool = true
    var autoClockDelaySec: Int = 20
    var smartZoomEnabled: Bool = false
    var voiceAlertsEnabled: Bool = true
    var vibrationAlertsEnabled: Bool = true
    var alertTurnsEnabled: Bool = true
    var alertOverspeedEnabled: Bool = true
    var alertCurrentSpeedLimitEnabled: Bool = true
    var alertNextSpeedLimitEnabled: Bool = true
    var alertResidentialEnabled: Bool = true
    var alertTrafficCameraEnabled: Bool = true
    var tripHistoryEnabled: Bool = true
    var smartClockWeatherEnabled: Bool = true
    var smartClockStyle: Int = 1 // 0=Cơ bản, 1=Đồng hồ lớn+GPS, 2=Trong ngày, 3=Trong tuần
    var avoidHighways: Bool = false
    var avoidTolls: Bool = false
    var avoidFerries: Bool = false

    var composedMapLyrs: String {
        let base = (mapType == "y" || mapType == "p") ? mapType : "m"
        var parts = [base]
        if showTraffic { parts.append("traffic") }
        if showTransit { parts.append("transit") }
        if showBike { parts.append("bike") }
        return parts.joined(separator: ",")
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        proxyBaseUrl = try c.decodeIfPresent(String.self, forKey: .proxyBaseUrl) ?? Self.defaultProxyUrl
        appToken = try c.decodeIfPresent(String.self, forKey: .appToken) ?? Self.defaultAppToken
        fastPartialRefresh = try c.decodeIfPresent(Bool.self, forKey: .fastPartialRefresh) ?? true
        fullRefreshEveryN = try c.decodeIfPresent(Int.self, forKey: .fullRefreshEveryN) ?? 6
        rotationDeg = try c.decodeIfPresent(Int.self, forKey: .rotationDeg) ?? 270
        travelMode = try c.decodeIfPresent(String.self, forKey: .travelMode) ?? "TWO_WHEELER"
        partialIntervalMs = try c.decodeIfPresent(Int.self, forKey: .partialIntervalMs) ?? 600
        minimapRadiusMeters = try c.decodeIfPresent(Int.self, forKey: .minimapRadiusMeters) ?? 260
        themeMode = try c.decodeIfPresent(String.self, forKey: .themeMode) ?? "AUTO"
        fastRefreshMode = try c.decodeIfPresent(Int.self, forKey: .fastRefreshMode) ?? 1
        mockSpeedKmh = try c.decodeIfPresent(Double.self, forKey: .mockSpeedKmh) ?? 30
        mapType = try c.decodeIfPresent(String.self, forKey: .mapType) ?? "m"
        showTraffic = try c.decodeIfPresent(Bool.self, forKey: .showTraffic) ?? false
        showTransit = try c.decodeIfPresent(Bool.self, forKey: .showTransit) ?? false
        showBike = try c.decodeIfPresent(Bool.self, forKey: .showBike) ?? false
        autoClockOnArrive = try c.decodeIfPresent(Bool.self, forKey: .autoClockOnArrive) ?? true
        autoClockDelaySec = try c.decodeIfPresent(Int.self, forKey: .autoClockDelaySec) ?? 20
        smartZoomEnabled = try c.decodeIfPresent(Bool.self, forKey: .smartZoomEnabled) ?? false
        voiceAlertsEnabled = try c.decodeIfPresent(Bool.self, forKey: .voiceAlertsEnabled) ?? true
        vibrationAlertsEnabled = try c.decodeIfPresent(Bool.self, forKey: .vibrationAlertsEnabled) ?? true
        alertTurnsEnabled = try c.decodeIfPresent(Bool.self, forKey: .alertTurnsEnabled) ?? true
        alertOverspeedEnabled = try c.decodeIfPresent(Bool.self, forKey: .alertOverspeedEnabled) ?? true
        alertCurrentSpeedLimitEnabled = try c.decodeIfPresent(Bool.self, forKey: .alertCurrentSpeedLimitEnabled) ?? true
        alertNextSpeedLimitEnabled = try c.decodeIfPresent(Bool.self, forKey: .alertNextSpeedLimitEnabled) ?? true
        alertResidentialEnabled = try c.decodeIfPresent(Bool.self, forKey: .alertResidentialEnabled) ?? true
        alertTrafficCameraEnabled = try c.decodeIfPresent(Bool.self, forKey: .alertTrafficCameraEnabled) ?? true
        tripHistoryEnabled = try c.decodeIfPresent(Bool.self, forKey: .tripHistoryEnabled) ?? true
        smartClockWeatherEnabled = try c.decodeIfPresent(Bool.self, forKey: .smartClockWeatherEnabled) ?? true
        smartClockStyle = try c.decodeIfPresent(Int.self, forKey: .smartClockStyle) ?? 1
    }
}

enum DemoRoutes {
    static func hanoiHoanKiemDemo() -> NavRoute {
        let pts: [LatLng] = [
            LatLng(lat: 21.02980, lng: 105.85240),
            LatLng(lat: 21.02850, lng: 105.85242),
            LatLng(lat: 21.02680, lng: 105.85245),
            LatLng(lat: 21.02520, lng: 105.85248),
            LatLng(lat: 21.02430, lng: 105.85250),
            LatLng(lat: 21.02432, lng: 105.85410),
            LatLng(lat: 21.02435, lng: 105.85620),
            LatLng(lat: 21.02438, lng: 105.85760),
            LatLng(lat: 21.02540, lng: 105.85820),
            LatLng(lat: 21.02690, lng: 105.85815),
            LatLng(lat: 21.02840, lng: 105.85810),
            LatLng(lat: 21.02845, lng: 105.85630),
            LatLng(lat: 21.02850, lng: 105.85480)
        ]
        let steps: [RouteStep] = [
            RouteStep(index: 0, maneuver: "TURN_RIGHT", instruction: "Đi thẳng rồi rẽ phải vào Phố Tràng Tiền", shortLabel: "Rẽ phải", streetName: "Phố Tràng Tiền", currentRoadName: "Phố Đinh Tiên Hoàng", distanceMeters: 610, startLat: pts[0].lat, startLng: pts[0].lng, endLat: pts[4].lat, endLng: pts[4].lng, encodedPolyline: ""),
            RouteStep(index: 1, maneuver: "ROUNDABOUT_RIGHT", instruction: "Vào vòng xuyến Nhà Hát Lớn lối ra thứ 2", shortLabel: "Vòng xuyến 2", streetName: "Nhà Hát Lớn", currentRoadName: "Phố Tràng Tiền", distanceMeters: 530, startLat: pts[4].lat, startLng: pts[4].lng, endLat: pts[7].lat, endLng: pts[7].lng, encodedPolyline: ""),
            RouteStep(index: 2, maneuver: "TURN_LEFT", instruction: "Rẽ trái vào Phố Lý Thái Tổ", shortLabel: "Rẽ trái", streetName: "Phố Lý Thái Tổ", currentRoadName: "Vòng xuyến Nhà Hát Lớn", distanceMeters: 450, startLat: pts[7].lat, startLng: pts[7].lng, endLat: pts[10].lat, endLng: pts[10].lng, encodedPolyline: ""),
            RouteStep(index: 3, maneuver: "ARRIVE", instruction: "Đích đến ở phía trước", shortLabel: "Đến đích", streetName: "Hồ Hoàn Kiếm", distanceMeters: 340, startLat: pts[10].lat, startLng: pts[10].lng, endLat: pts[12].lat, endLng: pts[12].lng, encodedPolyline: "")
        ]
        return NavRoute(
            destinationName: "Tuyến mẫu Hoàn Kiếm (Mock GPS)",
            distanceMeters: 1930,
            durationSeconds: 360,
            travelMode: "TWO_WHEELER",
            polyline: pts,
            steps: steps
        )
    }

    static func hanoiOldQuarter5kmDemo() -> NavRoute {
        let pts: [LatLng] = [
            LatLng(lat: 21.02430, lng: 105.85760),
            LatLng(lat: 21.02435, lng: 105.85520),
            LatLng(lat: 21.02438, lng: 105.85250),
            LatLng(lat: 21.02680, lng: 105.85245),
            LatLng(lat: 21.02920, lng: 105.85242),
            LatLng(lat: 21.03095, lng: 105.85240),
            LatLng(lat: 21.03240, lng: 105.85180),
            LatLng(lat: 21.03420, lng: 105.85090),
            LatLng(lat: 21.03610, lng: 105.85020),
            LatLng(lat: 21.03810, lng: 105.84950),
            LatLng(lat: 21.03940, lng: 105.84820),
            LatLng(lat: 21.04050, lng: 105.84640),
            LatLng(lat: 21.04020, lng: 105.84420)
        ]
        let steps: [RouteStep] = [
            RouteStep(index: 0, maneuver: "STRAIGHT", instruction: "Đi thẳng Phố Tràng Tiền về Hồ Hoàn Kiếm", shortLabel: "Đi thẳng", streetName: "Phố Tràng Tiền", currentRoadName: "Nhà Hát Lớn", distanceMeters: 850, startLat: pts[0].lat, startLng: pts[0].lng, endLat: pts[2].lat, endLng: pts[2].lng, encodedPolyline: ""),
            RouteStep(index: 1, maneuver: "TURN_RIGHT", instruction: "Rẽ phải vào Phố Đinh Tiên Hoàng (Điểm dừng 1: Đền Ngọc Sơn)", shortLabel: "Điểm dừng 1", streetName: "Đền Ngọc Sơn", currentRoadName: "Phố Đinh Tiên Hoàng", distanceMeters: 1050, startLat: pts[2].lat, startLng: pts[2].lng, endLat: pts[5].lat, endLng: pts[5].lng, encodedPolyline: ""),
            RouteStep(index: 2, maneuver: "TURN_LEFT", instruction: "Tiếp tục qua Hàng Đào - Hàng Ngang tới Chợ Đồng Xuân (Điểm dừng 2)", shortLabel: "Điểm dừng 2", streetName: "Chợ Đồng Xuân", currentRoadName: "Phố Hàng Đào", distanceMeters: 1650, startLat: pts[5].lat, startLng: pts[5].lng, endLat: pts[9].lat, endLng: pts[9].lng, encodedPolyline: ""),
            RouteStep(index: 3, maneuver: "TURN_LEFT", instruction: "Rẽ trái vào Phố Phan Đình Phùng đến Cửa Bắc (Điểm dừng 3)", shortLabel: "Điểm dừng 3", streetName: "Cửa Bắc", currentRoadName: "Phố Phan Đình Phùng", distanceMeters: 1450, startLat: pts[9].lat, startLng: pts[9].lng, endLat: pts[12].lat, endLng: pts[12].lng, encodedPolyline: ""),
            RouteStep(index: 4, maneuver: "ARRIVE", instruction: "Hoàn thành chạy thử Phố cổ ~5km (3 điểm dừng)", shortLabel: "Đến đích", streetName: "Cửa Bắc", distanceMeters: 0, startLat: pts[11].lat, startLng: pts[11].lng, endLat: pts[12].lat, endLng: pts[12].lng, encodedPolyline: "")
        ]
        return NavRoute(
            destinationName: "Phố cổ Hà Nội (~5km · 3 điểm dừng)",
            distanceMeters: 5000,
            durationSeconds: 600,
            travelMode: "TWO_WHEELER",
            polyline: pts,
            steps: steps
        )
    }
}


struct TripRecord: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var startedAtText: String
    var endedAtText: String
    var dateText: String
    var startLabel: String
    var endLabel: String
    var destLat: Double
    var destLng: Double
    var distanceMeters: Int
    var durationSeconds: Int
    var avgSpeedKmh: Int
    var maxSpeedKmh: Int
    var travelMode: String
}

struct HourlyForecastItem: Codable, Equatable {
    var hourLabel: String
    var tempC: Int
    var weatherCode: Int
    var precipProb: Int
}

struct DailyForecastItem: Codable, Equatable {
    var dayLabel: String
    var dateLabel: String
    var isWeekend: Bool
    var weatherCode: Int
    var highC: Int
    var lowC: Int
}

struct WeatherSnapshot: Codable, Equatable {
    var tempC: Double
    var weatherCode: Int
    var label: String
    var fetchedAt: TimeInterval
    var humidityPercent: Int = 0
    var windKmh: Int = 0
    var locationName: String = ""
    var hourly: [HourlyForecastItem] = []
    var daily: [DailyForecastItem] = []
}
