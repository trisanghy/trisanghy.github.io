import Foundation
import CoreLocation
import UIKit

@MainActor
final class NavigationController: NSObject, ObservableObject {
    @Published var settings: AppSettings
    @Published var isNavigating = false
    @Published var isMockMode = false
    @Published var statusMessage = "Sẵn sàng"
    @Published var lastRefreshReason = "Xem trước 250×128"
    @Published var frameState = NavFrameState()
    @Published var previewImage: CGImage?
    @Published var searchResults: [PlaceResult] = []
    @Published var isSearching = false
    @Published var errorBanner: String?
    @Published var activeRoute: NavRoute?

    let ble = EpdBleManager()
    private let api = ProxyApiClient()
    private let locationManager = CLLocationManager()
    private let scheduler = NavRefreshScheduler()
    private let offRouteDetector = OffRouteDetector()

    private var currentStepIdx = 0
    private var mockTask: Task<Void, Never>?
    private var lastKnownLocation = LatLng(lat: 21.0285, lng: 105.8542)

    private let settingsKey = "eink_nav_settings_v2"
    private let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()

    override init() {
        if let data = UserDefaults.standard.data(forKey: "eink_nav_settings_v2"),
           var decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            if decoded.proxyBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                decoded.proxyBaseUrl = AppSettings.defaultProxyUrl
            }
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }
        super.init()

        UIDevice.current.isBatteryMonitoringEnabled = true
        scheduler.preferPartial = settings.fastPartialRefresh
        scheduler.fullRefreshEveryN = settings.fullRefreshEveryN

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true

        renderAndOptionallySend(
            frame: NavFrameState(timeText: nowHHMM(), batteryPercent: readBatteryPercent()),
            shouldSend: false,
            fullRefresh: true,
            reason: "Xem trước 250×128"
        )
    }

    func requestLocationPermissions() {
        locationManager.requestAlwaysAuthorization()
    }

    func saveSettings() {
        scheduler.preferPartial = settings.fastPartialRefresh
        scheduler.fullRefreshEveryN = settings.fullRefreshEveryN
        if let encoded = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(encoded, forKey: settingsKey)
        }
    }

    func sendTestFrameNow() {
        let f = NavFrameState(
            stepIndex: 0,
            maneuver: "TURN_RIGHT",
            shortLabel: "Rẽ phải",
            streetName: "Phố Tràng Tiền",
            distanceToTurnMeters: 150,
            timeText: nowHHMM(),
            batteryPercent: readBatteryPercent()
        )
        renderAndOptionallySend(frame: f, shouldSend: true, fullRefresh: true, reason: "Ảnh test B&W (Full)")
    }

    func search(query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return }
        saveSettings()
        isSearching = true
        errorBanner = nil
        Task {
            do {
                let res = try await api.searchPlaces(query: q, bias: lastKnownLocation, settings: settings)
                self.searchResults = res
                if res.isEmpty {
                    self.errorBanner = "Không tìm thấy địa điểm phù hợp."
                }
            } catch {
                self.errorBanner = error.localizedDescription
            }
            self.isSearching = false
        }
    }

    func startRealNavigation(to place: PlaceResult) {
        saveSettings()
        requestLocationPermissions()
        statusMessage = "Đang tính tuyến Google Maps..."
        errorBanner = nil

        Task {
            do {
                let origin = lastKnownLocation
                let route = try await api.computeRoute(
                    origin: origin,
                    destination: LatLng(lat: place.lat, lng: place.lng),
                    destinationName: place.name,
                    settings: settings
                )
                beginRoute(route, mockMode: false)
            } catch {
                errorBanner = error.localizedDescription
                statusMessage = "Không tính được tuyến"
            }
        }
    }

    func startMockNavigation() {
        saveSettings()
        requestLocationPermissions()
        let route = activeRoute ?? DemoRoutes.hanoiHoanKiemDemo()
        beginRoute(route, mockMode: true)
    }

    private var frozenMapPos: LatLng?
    private var frozenMapBearing: Double?
    private var frozenMapDist: Int?

    private func beginRoute(_ route: NavRoute, mockMode: Bool) {
        stopNavigation(keepRoute: true)
        activeRoute = route
        currentStepIdx = 0
        frozenMapPos = nil
        frozenMapBearing = nil
        frozenMapDist = nil
        scheduler.reset()
        offRouteDetector.reset()

        isNavigating = true
        isMockMode = mockMode
        statusMessage = mockMode
            ? "Chạy thử: \(route.destinationName)"
            : "Đang dẫn đường: \(route.destinationName)"

        // Keep CoreLocation active in both live and mock mode so iOS keeps CPU + BLE alive when screen locks!
        locationManager.startUpdatingLocation()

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
            let stepMetersPerTick = 6.8 // ~16 km/h desk-test pace so E-Ink Partial updates are crystal clear
            while !Task.isCancelled && segIdx < poly.count - 1 {
                let a = poly[segIdx]
                let b = poly[segIdx + 1]
                let segDist = max(1.0, GeoMath.distanceMeters(a, b))
                let pos = LatLng(
                    lat: a.lat + (b.lat - a.lat) * frac,
                    lng: a.lng + (b.lng - a.lng) * frac
                )
                let bearing = GeoMath.bearingDegrees(from: a, to: b)
                processPositionUpdate(pos: pos, bearingDeg: bearing, speedKmh: 16)

                try? await Task.sleep(nanoseconds: 1_500_000_000)
                frac += stepMetersPerTick / segDist
                while frac >= 1.0 && segIdx < poly.count - 1 {
                    frac -= 1.0
                    segIdx += 1
                }
            }
            if !Task.isCancelled, let end = poly.last {
                currentStepIdx = max(0, route.steps.count - 1)
                processPositionUpdate(pos: end, bearingDeg: 0, speedKmh: 0)
            }
        }
    }

    func stopNavigation(keepRoute: Bool = false) {
        mockTask?.cancel()
        mockTask = nil
        locationManager.stopUpdatingLocation()
        if !keepRoute { activeRoute = nil }
        isNavigating = false
        isMockMode = false
        statusMessage = "Đã dừng dẫn đường"
        EinkNavLiveActivityManager.shared.end()
    }

    private func processPositionUpdate(pos: LatLng, bearingDeg: Double, speedKmh: Int) {
        guard let route = activeRoute, !route.steps.isEmpty else { return }

        while currentStepIdx < route.steps.count - 1 {
            if GeoMath.distanceMeters(pos, route.steps[currentStepIdx].end) < 25.0 {
                currentStepIdx += 1
            } else {
                break
            }
        }

        let step = route.steps[currentStepIdx]
        let distToTurn = Int(GeoMath.distanceMeters(pos, step.end))
        let remainingAfter = route.steps.dropFirst(currentStepIdx + 1).reduce(0) { $0 + $1.distanceMeters }

        let now = Date().timeIntervalSince1970
        var isOffRoute = false
        if !isMockMode && route.polyline.count >= 2 {
            let dev = GeoMath.minDistanceToPolylineMeters(pos, polyline: route.polyline)
            isOffRoute = dev > 40.0
            if offRouteDetector.update(distanceToRouteMeters: dev, now: now) {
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
            distanceToTurnMeters: distToTurn,
            remainingTotalMeters: distToTurn + remainingAfter,
            speedKmh: speedKmh,
            bearingDeg: bearingDeg,
            currentPos: pos,
            mapAnchorPos: frozenMapPos,
            mapAnchorBearing: frozenMapBearing,
            mapAnchorDistanceMeters: frozenMapDist,
            routePolyline: route.polyline,
            timeText: nowHHMM(),
            batteryPercent: readBatteryPercent(),
            offRoute: isOffRoute
        )

        let totalDist = max(1.0, Double(route.distanceMeters))
        let remTotal = distToTurn + remainingAfter
        let progress = max(0.0, min(1.0, (totalDist - Double(remTotal)) / totalDist))
        EinkNavLiveActivityManager.shared.startOrUpdate(
            destinationName: route.destinationName,
            maneuver: step.maneuver,
            distanceText: GeoMath.formatDistanceCompact(distToTurn),
            shortLabel: step.shortLabel,
            streetName: step.streetName,
            remainingText: GeoMath.formatDistanceCompact(remTotal),
            etaText: nowHHMM(),
            progress: progress
        )

        renderAndOptionallySend(
            frame: frame,
            shouldSend: decision.shouldSend,
            fullRefresh: decision.fullRefresh,
            reason: decision.reason
        )
    }

    private func triggerReroute(from origin: LatLng, oldRoute: NavRoute) {
        guard let dest = oldRoute.polyline.last else { return }
        statusMessage = "Lệch tuyến >40m · Đang tìm lại đường..."
        Task {
            if let newRoute = try? await api.computeRoute(
                origin: origin,
                destination: dest,
                destinationName: oldRoute.destinationName,
                settings: settings
            ) {
                activeRoute = newRoute
                currentStepIdx = 0
                scheduler.reset()
                statusMessage = "Đã cập nhật tuyến mới"
            }
        }
    }

    private func renderAndOptionallySend(frame: NavFrameState, shouldSend: Bool, fullRefresh: Bool, reason: String) {
        // 100% Pure CPU rendering — safe even when app is in background with screen locked
        let rendered = CpuMapRenderer.render(state: frame)
        frameState = frame
        previewImage = rendered.previewImage
        lastRefreshReason = reason

        if shouldSend && ble.isConnected {
            let bwPlane = EpdCodec.packGray8To1BitBw(
                gray: rendered.gray8,
                width: CpuMapRenderer.width,
                height: CpuMapRenderer.height,
                rotationDeg: settings.rotationDeg
            )
            ble.enqueueBwFrame(bwPlane, fullRefresh: fullRefresh)
        }
    }

    private func nowHHMM() -> String {
        timeFormatter.string(from: Date())
    }

    private func readBatteryPercent() -> Int {
        let lvl = UIDevice.current.batteryLevel
        return lvl < 0 ? 85 : Int((lvl * 100).rounded())
    }
}

extension NavigationController: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            let pos = LatLng(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude)
            self.lastKnownLocation = pos
            guard self.isNavigating && !self.isMockMode else { return }
            let bearing = loc.course >= 0 ? loc.course : self.frameState.bearingDeg
            let speedKmh = max(0, Int((loc.speed * 3.6).rounded()))
            self.processPositionUpdate(pos: pos, bearingDeg: bearing, speedKmh: speedKmh)
        }
    }
}
