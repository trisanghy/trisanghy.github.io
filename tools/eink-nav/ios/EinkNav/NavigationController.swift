import Foundation
import CoreLocation
import CoreGraphics
import UIKit

@MainActor
final class NavigationController: NSObject, ObservableObject {
    @Published var isNavigating = false
    @Published var isMockMode = false
    @Published var statusMessage = "Sẵn sàng"
    @Published var activeRoute: NavRoute?
    @Published var frameState = NavFrameState()
    @Published var previewImage: CGImage?
    @Published var lastRefreshReason = "Khởi tạo"
    @Published var searchResults: [PlaceResult] = []
    @Published var isSearching = false
    @Published var mockSpeedKmh: Double = 30
    @Published var settings: AppSettings {
        didSet {
            saveSettings()
            applySchedulerSettings()
        }
    }

    let ble = EpdBleManager()
    private let api = ProxyApiClient()
    private let locationManager = CLLocationManager()
    private let scheduler = NavRefreshScheduler()
    private let offRouteDetector = OffRouteDetector()

    private var lastKnownLocation = LatLng(lat: 21.0285, lng: 105.8542)
    private var currentStepIdx = 0
    private var currentPolyIdx = 0
    private var routeCumDist: [Double] = []
    private var stepEndPolyIdx: [Int] = []
    private var cachedNearbyRoads: [[LatLng]] = []
    private var lastRoadsFetchPos: LatLng?
    private var lastRoadsFetchRadius: Int = 0
    private var roadsFetchTask: Task<Void, Never>?
    private var zoomRefetchTask: Task<Void, Never>?
    private var mockTask: Task<Void, Never>?
    private var frozenMapPos: LatLng?
    private var frozenMapBearing: Double?
    private var frozenMapDist: Int?

    private static let settingsKey = "eink_nav_settings_v2"

    override init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }
        super.init()

        UIDevice.current.isBatteryMonitoringEnabled = true
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false

        applySchedulerSettings()

        var initial = NavFrameState()
        initial.timeText = nowHHMM()
        initial.batteryPercent = readBatteryPercent()
        initial.minimapRadiusMeters = settings.minimapRadiusMeters
        renderAndOptionallySend(frame: initial, shouldSend: false, fullRefresh: true, reason: "Xem trước 250×128")
    }

    func requestLocationPermission() {
        locationManager.requestAlwaysAuthorization()
        locationManager.startUpdatingLocation()
    }

    func applySchedulerSettings() {
        scheduler.preferPartial = settings.fastPartialRefresh && settings.fastRefreshMode != 5
        scheduler.fullRefreshEveryN = settings.fullRefreshEveryN
        ble.fastRefreshMode = settings.fastRefreshMode
    }

    var fastRefreshModeShortLabel: String {
        switch settings.fastRefreshMode {
        case 0: return "0.25s"
        case 1: return "0.35s"
        case 2: return "0.55s"
        case 3: return "0.9s"
        case 4: return "5s"
        default: return "Full"
        }
    }

    func setFastRefreshMode(_ mode: Int) {
        let clamped = min(max(mode, 0), 5)
        settings.fastRefreshMode = clamped
        settings.fastPartialRefresh = (clamped != 5)
        applySchedulerSettings()
    }

    func cycleFastRefreshMode() {
        setFastRefreshMode((settings.fastRefreshMode + 1) % 6)
    }

    private func roadsZoomTier(_ rad: Int) -> Int {
        if rad <= 450 { return 0 }
        if rad <= 1200 { return 1 }
        if rad <= 2800 { return 2 }
        return 3
    }

    func setMinimapRadius(_ meters: Int) {
        let clamped = min(max(meters, 100), 5000)
        settings.minimapRadiusMeters = clamped
        var cur = frameState
        cur.minimapRadiusMeters = clamped
        renderAndOptionallySend(frame: cur, shouldSend: ble.isConnected, fullRefresh: false, reason: "Thu phóng \(clamped)m")
        let needRefetch = lastRoadsFetchRadius == 0 ||
            clamped > Int(Double(lastRoadsFetchRadius) * 1.15) ||
            roadsZoomTier(clamped) != roadsZoomTier(lastRoadsFetchRadius)
        if needRefetch {
            zoomRefetchTask?.cancel()
            let pos = cur.currentPos
            zoomRefetchTask = Task {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if !Task.isCancelled {
                    self.fetchBranchRoadsIfNeeded(around: pos, force: true)
                }
            }
        }
    }

    func sendTestFrameNow() {
        var f = NavFrameState()
        f.stepIndex = 0
        f.maneuver = "TURN_RIGHT"
        f.shortLabel = "Rẽ phải"
        f.streetName = "Phố Tràng Tiền"
        f.distanceToTurnMeters = 150
        f.remainingTotalMeters = 1450
        f.etaText = nowHHMM(addMinutes: 5)
        f.minimapRadiusMeters = settings.minimapRadiusMeters
        f.routePolyline = DemoRoutes.hanoiHoanKiemDemo().polyline
        f.currentPos = f.routePolyline.first ?? lastKnownLocation
        f.timeText = nowHHMM()
        f.batteryPercent = readBatteryPercent()
        renderAndOptionallySend(frame: f, shouldSend: true, fullRefresh: settings.fastRefreshMode == 5, reason: "Gửi test thủ công")
    }

    func search(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        isSearching = true
        Task {
            do {
                let results = try await api.searchPlaces(query: trimmed, bias: lastKnownLocation, settings: settings)
                if self.isNavigating {
                    self.searchResults = []
                } else {
                    self.searchResults = results
                    self.statusMessage = results.isEmpty ? "Không tìm thấy địa điểm" : "Tìm thấy \(results.count) kết quả"
                }
            } catch {
                self.statusMessage = "Lỗi tìm kiếm: \(error.localizedDescription)"
            }
            self.isSearching = false
        }
    }

    func previewRoute(to place: PlaceResult) {
        statusMessage = "Đang tính đường tới \(place.name)..."
        Task {
            do {
                let route = try await api.computeRoute(
                    origin: lastKnownLocation,
                    destination: LatLng(lat: place.lat, lng: place.lng),
                    destinationName: place.name,
                    settings: settings
                )
                self.activeRoute = route
                self.prepareRouteGeometry(route)
                self.statusMessage = "\(place.name) · \(GeoMath.formatDistanceCompact(route.distanceMeters))"
                var f = frameState
                f.routePolyline = route.polyline
                f.currentPos = lastKnownLocation
                f.remainingTotalMeters = route.distanceMeters
                if let first = route.steps.first {
                    f.maneuver = first.maneuver
                    f.shortLabel = first.shortLabel
                    f.streetName = first.streetName
                    f.distanceToTurnMeters = first.distanceMeters
                }
                renderAndOptionallySend(frame: f, shouldSend: false, fullRefresh: false, reason: "Xem trước tuyến")
                fetchBranchRoadsIfNeeded(around: route.polyline.first ?? lastKnownLocation, force: true)
            } catch {
                self.statusMessage = "Lỗi tính đường: \(error.localizedDescription)"
            }
        }
    }

    func startActiveRouteReal() {
        guard let r = activeRoute else { return }
        beginRoute(r, mockMode: false)
    }

    private var cachedOldQuarterDemoRoute: NavRoute?

    func startMockNavigation() {
        searchResults = []
        if let direct = activeRoute ?? cachedOldQuarterDemoRoute {
            beginRoute(direct, mockMode: true)
            return
        }
        statusMessage = "Đang tải tuyến mẫu ~3km Phố cổ Hà Nội..."
        Task {
            let origin = LatLng(lat: 21.0243, lng: 105.8576) // Nhà Hát Lớn
            let dest = LatLng(lat: 21.0402, lng: 105.8442)   // Phố cổ - Cửa Bắc / Phan Đình Phùng (~3km)
            let fetched = try? await api.computeRoute(
                origin: origin,
                destination: dest,
                destinationName: "Phố cổ Hà Nội (~3km)",
                settings: settings
            )
            let route: NavRoute
            if let f = fetched, f.polyline.count >= 4 {
                self.cachedOldQuarterDemoRoute = f
                route = f
            } else {
                route = DemoRoutes.hanoiHoanKiemDemo()
            }
            self.beginRoute(route, mockMode: true)
        }
    }

    private func beginRoute(_ route: NavRoute, mockMode: Bool) {
        stopNavigation(keepRoute: true)
        activeRoute = route
        prepareRouteGeometry(route)
        frozenMapPos = nil
        frozenMapBearing = nil
        frozenMapDist = nil
        scheduler.reset()
        offRouteDetector.reset()
        isNavigating = true
        isMockMode = mockMode
        statusMessage = mockMode ? "Đang chạy thử (\(route.destinationName))" : "Đang dẫn đường (\(route.destinationName))"
        locationManager.startUpdatingLocation()
        fetchBranchRoadsIfNeeded(around: mockMode ? (route.polyline.first ?? lastKnownLocation) : lastKnownLocation, force: true)

        if mockMode {
            launchMockTrip(route)
        } else if let first = route.polyline.first {
            let bearing = route.polyline.count >= 2 ? GeoMath.bearingDegrees(from: first, to: route.polyline[1]) : 0
            processPositionUpdate(pos: first, bearingDeg: bearing, speedKmh: 0)
        }
    }

    private func launchMockTrip(_ route: NavRoute) {
        let poly = route.polyline
        guard poly.count >= 2 else { return }
        mockTask = Task {
            var segIdx = 0
            var frac = 0.0
            while !Task.isCancelled && segIdx < poly.count - 1 {
                let a = poly[segIdx]
                let b = poly[segIdx + 1]
                let segDist = max(1.0, GeoMath.distanceMeters(a, b))
                let pos = LatLng(lat: a.lat + (b.lat - a.lat) * frac, lng: a.lng + (b.lng - a.lng) * frac)
                let bearing = GeoMath.bearingDegrees(from: a, to: b)
                let spd = Int(min(max(mockSpeedKmh, 10), 250))
                processPositionUpdate(pos: pos, bearingDeg: bearing, speedKmh: spd)

                try? await Task.sleep(nanoseconds: 1_000_000_000)
                frac += (Double(spd) / 3.6) / segDist
                while frac >= 1.0 && segIdx < poly.count - 1 {
                    frac -= 1.0
                    segIdx += 1
                }
            }
            if !Task.isCancelled, let end = poly.last {
                currentStepIdx = max(0, route.steps.count - 1)
                currentPolyIdx = max(0, poly.count - 1)
                processPositionUpdate(pos: end, bearingDeg: 0, speedKmh: 0)
            }
        }
    }

    func stopNavigation(keepRoute: Bool = false) {
        mockTask?.cancel()
        mockTask = nil
        if !keepRoute {
            activeRoute = nil
            frameState.routePolyline = []
            frameState.remainingTotalMeters = 0
            frameState.distanceToTurnMeters = 0
            frameState.shortLabel = "Sẵn sàng"
        }
        isNavigating = false
        isMockMode = false
        statusMessage = keepRoute ? "Đã dừng dẫn đường" : "Sẵn sàng"
        EinkNavLiveActivityManager.shared.end()
    }

    private func prepareRouteGeometry(_ route: NavRoute) {
        let poly = route.polyline
        let steps = route.steps
        currentStepIdx = 0
        currentPolyIdx = 0
        guard poly.count >= 2 else {
            routeCumDist = []
            stepEndPolyIdx = []
            return
        }
        var cum = Array(repeating: 0.0, count: poly.count)
        for i in 1..<poly.count {
            cum[i] = cum[i - 1] + GeoMath.distanceMeters(poly[i - 1], poly[i])
        }
        routeCumDist = cum

        var ends = Array(repeating: poly.count - 1, count: steps.count)
        var searchStart = 0
        var accStepDist = 0.0
        for sIdx in steps.indices {
            if sIdx == steps.count - 1 {
                ends[sIdx] = poly.count - 1
                break
            }
            accStepDist += Double(max(steps[sIdx].distanceMeters, 1))
            let target = steps[sIdx].end
            if abs(target.lat) < 0.001 && abs(target.lng) < 0.001 {
                var k = searchStart
                while k < poly.count - 1 && cum[k] < accStepDist { k += 1 }
                ends[sIdx] = k
                searchStart = k
                continue
            }
            var bestIdx = searchStart
            var bestDist = Double.greatestFiniteMagnitude
            for k in searchStart..<poly.count {
                let d = GeoMath.distanceMeters(poly[k], target)
                if d < bestDist { bestDist = d; bestIdx = k }
                if bestDist < 18.0 && d > 180.0 { break }
            }
            ends[sIdx] = bestIdx
            searchStart = bestIdx
        }
        stepEndPolyIdx = ends
    }

    private func projectPosition(_ pos: LatLng, poly: [LatLng]) -> Double {
        guard poly.count >= 2, routeCumDist.count == poly.count else { return 0 }
        let winStart = max(0, currentPolyIdx - 6)
        let winEnd = min(poly.count - 2, currentPolyIdx + 150)
        var bestSeg = winStart
        var bestT = 0.0
        var bestErr = Double.greatestFiniteMagnitude

        func proj(_ a: LatLng, _ b: LatLng) -> (Double, Double) {
            let cosLat = cos((a.lat + b.lat) * 0.5 * .pi / 180.0)
            let bx = (b.lng - a.lng) * 111412.84 * cosLat
            let by = (b.lat - a.lat) * 111132.92
            let px = (pos.lng - a.lng) * 111412.84 * cosLat
            let py = (pos.lat - a.lat) * 111132.92
            let lenSq = bx * bx + by * by
            let t = lenSq < 1e-6 ? 0.0 : min(max((px * bx + py * by) / lenSq, 0.0), 1.0)
            return (t, hypot(px - bx * t, py - by * t))
        }

        for i in winStart...winEnd {
            let (t, err) = proj(poly[i], poly[i + 1])
            if err < bestErr { bestErr = err; bestSeg = i; bestT = t }
        }
        if bestErr > 120.0 {
            for i in 0..<(poly.count - 1) {
                let (t, err) = proj(poly[i], poly[i + 1])
                if err < bestErr { bestErr = err; bestSeg = i; bestT = t }
            }
        }
        if bestErr <= 150.0 { currentPolyIdx = bestSeg }
        let segLen = routeCumDist[bestSeg + 1] - routeCumDist[bestSeg]
        return routeCumDist[bestSeg] + bestT * segLen
    }

    private func fetchBranchRoadsIfNeeded(around pos: LatLng, force: Bool) {
        let rad = min(max(settings.minimapRadiusMeters, 150), 5000)
        let moveThreshold = min(max(Double(lastRoadsFetchRadius) * 0.45, 220.0), 900.0)
        let movedFar = lastRoadsFetchPos.map { GeoMath.distanceMeters($0, pos) >= moveThreshold } ?? true
        let radiusChanged = lastRoadsFetchRadius == 0 ||
            rad > Int(Double(lastRoadsFetchRadius) * 1.15) ||
            roadsZoomTier(rad) != roadsZoomTier(lastRoadsFetchRadius)
        if !force && !movedFar && !radiusChanged { return }
        roadsFetchTask?.cancel()
        lastRoadsFetchPos = pos
        lastRoadsFetchRadius = rad
        roadsFetchTask = Task {
            let roads = await api.fetchNearbyBranchRoads(around: pos, radiusMeters: rad)
            if Task.isCancelled { return }
            if !roads.isEmpty {
                self.cachedNearbyRoads = roads
                var cur = self.frameState
                cur.nearbyRoads = roads
                self.renderAndOptionallySend(frame: cur, shouldSend: self.ble.isConnected, fullRefresh: false, reason: "Đã tải \(roads.count) đường bản đồ")
            } else {
                self.lastRoadsFetchRadius = 0
            }
        }
    }

    private func processPositionUpdate(pos: LatLng, bearingDeg: Double, speedKmh: Int) {
        guard let route = activeRoute, !route.steps.isEmpty else { return }
        if route.polyline.count >= 2 && routeCumDist.count != route.polyline.count {
            prepareRouteGeometry(route)
        }

        let distToTurn: Int
        let remainingTotal: Int
        let totalRoute = max(1.0, routeCumDist.last ?? Double(route.distanceMeters))

        if route.polyline.count >= 2, routeCumDist.count == route.polyline.count, stepEndPolyIdx.count == route.steps.count {
            let traveled = projectPosition(pos, poly: route.polyline)
            while currentStepIdx < route.steps.count - 1 {
                if traveled >= routeCumDist[stepEndPolyIdx[currentStepIdx]] - 12.0 {
                    currentStepIdx += 1
                } else {
                    break
                }
            }
            let stepEndM = routeCumDist[stepEndPolyIdx[currentStepIdx]]
            distToTurn = max(0, Int((stepEndM - traveled).rounded()))
            remainingTotal = max(0, Int((totalRoute - traveled).rounded()))
        } else {
            let s = route.steps[currentStepIdx]
            distToTurn = max(0, Int(GeoMath.distanceMeters(pos, s.end)))
            remainingTotal = distToTurn + route.steps.dropFirst(currentStepIdx + 1).reduce(0) { $0 + $1.distanceMeters }
        }

        fetchBranchRoadsIfNeeded(around: pos, force: false)
        let step = route.steps[currentStepIdx]
        let isArrived = step.maneuver.uppercased() == "ARRIVE" && distToTurn <= 35 && remainingTotal <= 35

        let avgKmh = isMockMode ? Double(min(max(speedKmh, 15), 120)) : (speedKmh >= 12 ? Double(speedKmh) : 32.0)
        let etaMins = max(1, Int(((Double(remainingTotal) / 1000.0) / avgKmh * 60.0).rounded()))
        let etaStr = isArrived ? "" : nowHHMM(addMinutes: etaMins)

        let now = Date().timeIntervalSince1970
        var isOffRoute = false
        if !isMockMode && speedKmh >= 8 && route.polyline.count >= 2 {
            let dev = GeoMath.minDistanceToPolylineMeters(pos, polyline: route.polyline)
            isOffRoute = dev > 65.0
            if isOffRoute && offRouteDetector.update(distanceToRouteMeters: dev, now: now) {
                triggerReroute(from: pos, oldRoute: route)
            }
        }

        let decision = scheduler.evaluate(
            stepIndex: currentStepIdx,
            distanceMeters: distToTurn,
            speedKmh: speedKmh,
            offRoute: isOffRoute,
            now: now,
            bearingDeg: bearingDeg
        )
        if frozenMapPos == nil || decision.updateMap {
            frozenMapPos = pos
            frozenMapBearing = bearingDeg
            frozenMapDist = distToTurn
        }

        let frame = NavFrameState(
            stepIndex: currentStepIdx,
            maneuver: step.maneuver,
            shortLabel: step.shortLabel,
            streetName: step.streetName,
            currentRoadName: step.currentRoadName,
            distanceToTurnMeters: distToTurn,
            remainingTotalMeters: remainingTotal,
            speedKmh: speedKmh,
            bearingDeg: bearingDeg,
            currentPos: pos,
            mapAnchorPos: frozenMapPos,
            mapAnchorBearing: frozenMapBearing,
            mapAnchorDistanceMeters: frozenMapDist,
            routePolyline: route.polyline,
            nearbyRoads: cachedNearbyRoads,
            minimapRadiusMeters: settings.minimapRadiusMeters,
            timeText: nowHHMM(),
            etaText: etaStr,
            batteryPercent: readBatteryPercent(),
            offRoute: isOffRoute
        )

        let progress = max(0.0, min(1.0, (totalRoute - Double(remainingTotal)) / totalRoute))
        EinkNavLiveActivityManager.shared.startOrUpdate(
            destinationName: route.destinationName,
            maneuver: step.maneuver,
            distanceText: isArrived ? "Đã đến" : GeoMath.formatDistanceCompact(distToTurn),
            shortLabel: isArrived ? "Bạn đã đến nơi" : step.shortLabel,
            streetName: step.streetName,
            remainingText: GeoMath.formatDistanceCompact(remainingTotal),
            etaText: etaStr,
            progress: progress
        )

        renderAndOptionallySend(frame: frame, shouldSend: decision.shouldSend, fullRefresh: decision.fullRefresh, reason: decision.reason)
    }

    private func triggerReroute(from origin: LatLng, oldRoute: NavRoute) {
        guard let dest = oldRoute.polyline.last else { return }
        statusMessage = "Lệch tuyến · Đang tìm lại đường..."
        Task {
            if let newRoute = try? await api.computeRoute(origin: origin, destination: dest, destinationName: oldRoute.destinationName, settings: settings) {
                activeRoute = newRoute
                prepareRouteGeometry(newRoute)
                scheduler.reset()
                statusMessage = "Đã cập nhật tuyến mới"
            }
        }
    }

    private func renderAndOptionallySend(frame: NavFrameState, shouldSend: Bool, fullRefresh: Bool, reason: String) {
        let rendered = CpuMapRenderer.render(state: frame)
        self.frameState = frame
        self.previewImage = rendered.cgImage
        self.lastRefreshReason = reason
        if shouldSend && ble.isConnected {
            let gray = stride(from: 0, to: rendered.rgbaBytes.count, by: 4).map { rendered.rgbaBytes[$0] }
            let bwPlane = EpdCodec.packGray8To1BitBw(gray: gray, width: CpuMapRenderer.width, height: CpuMapRenderer.height, rotationDeg: settings.rotationDeg)
            ble.enqueueBwFrame(bwPlane, fullRefresh: fullRefresh)
        }
    }

    private func nowHHMM(addMinutes: Int = 0) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date().addingTimeInterval(Double(addMinutes * 60)))
    }

    private func readBatteryPercent() -> Int {
        let level = UIDevice.current.batteryLevel
        return level < 0 ? 100 : Int((level * 100).rounded())
    }

    private func saveSettings() {
        applySchedulerSettings()
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }
}

extension NavigationController: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Pick the most accurate recent fix; ignore invalid or very coarse cell-tower fixes (> 65m)
        let valid = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }
        guard let loc = valid.last ?? locations.last(where: { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 150 }) else { return }
        let pos = LatLng(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude)
        let bearing = loc.course >= 0 ? loc.course : 0
        let speedKmh = max(0, Int(loc.speed * 3.6))
        Task { @MainActor in
            self.lastKnownLocation = pos
            if self.isNavigating && !self.isMockMode {
                self.processPositionUpdate(pos: pos, bearingDeg: bearing, speedKmh: speedKmh)
            } else if !self.isNavigating {
                self.frameState.currentPos = pos
                self.frameState.bearingDeg = bearing
            }
        }
    }
}
