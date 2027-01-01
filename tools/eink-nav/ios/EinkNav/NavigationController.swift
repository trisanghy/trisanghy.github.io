import Foundation
import CoreLocation
import CoreGraphics
import UIKit
import Speech
import AVFoundation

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
    @Published var savedPlaces: [SavedPlace] = []
    @Published var recentPlaces: [SavedPlace] = []
    @Published var mockSpeedKmh: Double = 30 {
        didSet {
            if settings.mockSpeedKmh != mockSpeedKmh {
                settings.mockSpeedKmh = mockSpeedKmh
            }
        }
    }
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
    private var cachedRoadMetas: [RoadSegmentMeta] = []
    private var lastRoadsFetchPos: LatLng?
    private var lastRoadsFetchRadius: Int = 0
    private var roadsFetchTask: Task<Void, Never>?
    private var zoomRefetchTask: Task<Void, Never>?
    private var mockTask: Task<Void, Never>?
    private var arrivedActionTask: Task<Void, Never>?
    private var frozenMapPos: LatLng?
    private var frozenMapBearing: Double?
    private var frozenMapDist: Int?
    private var tripStartDate: Date?
    private var tripStartTimeText: String = ""
    private var tripEndTimeText: String = ""
    private var tripFinalDurationSec: Int = 0
    private var tripDistanceAccumMeters: Double = 0.0
    private var tripLastPos: LatLng?
    private var tripMaxSpeedKmh: Int = 0
    private var lastPreviewPlace: PlaceResult?

    private static let settingsKey = "eink_nav_settings_v2"
    private static let savedPlacesKey = "eink_nav_saved_places_v1"
    private static let recentPlacesKey = "eink_nav_recent_places_v1"

    override init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }
        if let sData = UserDefaults.standard.data(forKey: Self.savedPlacesKey),
           let sDecoded = try? JSONDecoder().decode([SavedPlace].self, from: sData) {
            self.savedPlaces = sDecoded
        }
        if let rData = UserDefaults.standard.data(forKey: Self.recentPlacesKey),
           let rDecoded = try? JSONDecoder().decode([SavedPlace].self, from: rData) {
            self.recentPlaces = rDecoded
        }
        super.init()
        self.mockSpeedKmh = self.settings.mockSpeedKmh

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
        scheduler.preferPartial = settings.fastPartialRefresh && settings.fastRefreshMode != 6
        scheduler.fullRefreshEveryN = settings.fullRefreshEveryN
        scheduler.minPartialIntervalSec = max(0.3, Double(settings.partialIntervalMs) / 1000.0)
        ble.fastRefreshMode = settings.fastRefreshMode
    }

    var fastRefreshModeShortLabel: String {
        switch settings.fastRefreshMode {
        case 0: return "0.25s"
        case 1: return "0.35s"
        case 2: return "0.55s"
        case 3: return "0.9s"
        case 4: return "3s"
        case 5: return "5s"
        default: return "Full"
        }
    }

    func setFastRefreshMode(_ mode: Int) {
        let clamped = min(max(mode, 0), 6)
        settings.fastRefreshMode = clamped
        settings.fastPartialRefresh = (clamped != 6)
        ble.onRefreshModeChanged()
        applySchedulerSettings()
    }

    func cycleFastRefreshMode() {
        setFastRefreshMode((settings.fastRefreshMode + 1) % 7)
    }

    private func roadsZoomTier(_ rad: Int) -> Int {
        if rad <= 500 { return 0 }
        if rad <= 1000 { return 1 }
        if rad <= 1600 { return 2 }
        if rad <= 2600 { return 3 }
        return 4
    }

    func savePlace(_ place: PlaceResult, category: String = "saved", label: String? = nil) {
        let cat = category
        let resolvedLabel = label ?? (cat == "home" ? "Nhà riêng" : (cat == "work" ? "Nơi làm việc" : place.name))
        if cat == "home" || cat == "work" {
            savedPlaces.removeAll { $0.category == cat }
        } else {
            savedPlaces.removeAll { abs($0.lat - place.lat) < 0.0002 && abs($0.lng - place.lng) < 0.0002 && $0.category == "saved" }
        }
        let item = SavedPlace(
            id: place.placeId.isEmpty ? UUID().uuidString : place.placeId,
            label: resolvedLabel,
            name: place.name,
            address: place.address,
            lat: place.lat,
            lng: place.lng,
            category: cat
        )
        savedPlaces.insert(item, at: 0)
        persistAddressBook()
    }

    func removeSavedPlace(id: String) {
        savedPlaces.removeAll { $0.id == id }
        persistAddressBook()
    }

    func isPlaceSaved(_ place: PlaceResult) -> Bool {
        savedPlaces.contains { abs($0.lat - place.lat) < 0.0002 && abs($0.lng - place.lng) < 0.0002 }
    }

    func toggleSavePlace(_ place: PlaceResult) {
        if let existing = savedPlaces.first(where: { abs($0.lat - place.lat) < 0.0002 && abs($0.lng - place.lng) < 0.0002 }) {
            removeSavedPlace(id: existing.id)
        } else {
            savePlace(place, category: "saved")
        }
    }

    func addRecentPlace(_ place: PlaceResult) {
        recentPlaces.removeAll { abs($0.lat - place.lat) < 0.0002 && abs($0.lng - place.lng) < 0.0002 }
        let item = SavedPlace(
            id: UUID().uuidString,
            label: place.name,
            name: place.name,
            address: place.address,
            lat: place.lat,
            lng: place.lng,
            category: "recent"
        )
        recentPlaces.insert(item, at: 0)
        if recentPlaces.count > 10 {
            recentPlaces = Array(recentPlaces.prefix(10))
        }
        persistAddressBook()
    }

    func clearRecentPlaces() {
        recentPlaces = []
        persistAddressBook()
    }

    private func persistAddressBook() {
        if let sData = try? JSONEncoder().encode(savedPlaces) {
            UserDefaults.standard.set(sData, forKey: Self.savedPlacesKey)
        }
        if let rData = try? JSONEncoder().encode(recentPlaces) {
            UserDefaults.standard.set(rData, forKey: Self.recentPlacesKey)
        }
    }

    func searchNearbyPoi(categoryKey: String, label: String) {
        isSearching = true
        statusMessage = "Đang tìm \(label) gần đây..."
        Task {
            let results = await api.searchNearbyPoi(categoryKey: categoryKey, near: lastKnownLocation, settings: settings)
            if !self.isNavigating {
                self.searchResults = results
                self.statusMessage = results.isEmpty ? "Không tìm thấy \(label) gần đây" : "Tìm thấy \(results.count) \(label) gần đây"
            }
            self.isSearching = false
        }
    }

    func setMinimapRadius(_ meters: Int) {
        let clamped = min(max(meters, 100), 5000)
        settings.minimapRadiusMeters = clamped
        var cur = frameState
        frozenMapPos = cur.currentPos
        frozenMapBearing = cur.bearingDeg
        frozenMapDist = cur.distanceToTurnMeters
        cur.minimapRadiusMeters = clamped
        cur.mapAnchorPos = cur.currentPos
        cur.mapAnchorBearing = cur.bearingDeg
        cur.mapAnchorDistanceMeters = cur.distanceToTurnMeters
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
        renderAndOptionallySend(frame: f, shouldSend: true, fullRefresh: settings.fastRefreshMode == 6, reason: "Gửi test thủ công")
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

    func setTravelMode(_ mode: String) {
        let norm = (mode == "DRIVE") ? "DRIVE" : "TWO_WHEELER"
        if settings.travelMode == norm { return }
        settings.travelMode = norm
        if !isNavigating, let p = lastPreviewPlace, activeRoute != nil {
            previewRoute(to: p)
        }
    }

    func previewRoute(to place: PlaceResult) {
        lastPreviewPlace = place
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
                if let first = (self.activeRoute?.steps ?? route.steps).first {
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
        tripStartDate = Date()
        tripStartTimeText = nowHHMM()
        tripEndTimeText = ""
        tripFinalDurationSec = 0
        tripDistanceAccumMeters = 0.0
        tripLastPos = nil
        tripMaxSpeedKmh = 0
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
        arrivedActionTask?.cancel()
        arrivedActionTask = nil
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
        let (enrichedSteps, enrichedEnds) = enrichStepsWithSharpTurns(route: route, cum: cum, existingEnds: ends)
        if enrichedSteps.count != steps.count || zip(enrichedSteps, steps).contains(where: { $0.maneuver != $1.maneuver }) {
            activeRoute = NavRoute(
                destinationName: route.destinationName,
                distanceMeters: route.distanceMeters,
                durationSeconds: route.durationSeconds,
                travelMode: route.travelMode,
                polyline: route.polyline,
                steps: enrichedSteps
            )
        }
        stepEndPolyIdx = enrichedEnds
    }

    private func normalizeSignedAngle(_ deg: Double) -> Double {
        var a = deg.truncatingRemainder(dividingBy: 360.0)
        if a > 180.0 { a -= 360.0 }
        if a <= -180.0 { a += 360.0 }
        return a
    }

    private func enrichStepsWithSharpTurns(route: NavRoute, cum: [Double], existingEnds: [Int]) -> ([RouteStep], [Int]) {
        let poly = route.polyline
        guard poly.count >= 4, cum.count == poly.count, existingEnds.count == route.steps.count, !route.steps.isEmpty else {
            return (route.steps, existingEnds)
        }
        let totalLen = cum.last ?? 0.0
        guard totalLen >= 50.0 else { return (route.steps, existingEnds) }

        // 1. Detect sharp bends along polyline using ~20m entry/exit chords
        var rawCandidates: [(idx: Int, dist: Double, delta: Double)] = []
        for i in 1..<(poly.count - 1) {
            let d = cum[i]
            if d < 20.0 || (totalLen - d) < 20.0 { continue }
            var bIdx = i - 1
            while bIdx > 0 && (d - cum[bIdx]) < 20.0 { bIdx -= 1 }
            var fIdx = i + 1
            while fIdx < poly.count - 1 && (cum[fIdx] - d) < 20.0 { fIdx += 1 }
            if GeoMath.distanceMeters(poly[bIdx], poly[i]) < 5.0 || GeoMath.distanceMeters(poly[i], poly[fIdx]) < 5.0 { continue }
            let inB = GeoMath.bearingDegrees(from: poly[bIdx], to: poly[i])
            let outB = GeoMath.bearingDegrees(from: poly[i], to: poly[fIdx])
            let delta = normalizeSignedAngle(outB - inB)
            if abs(delta) >= 50.0 {
                rawCandidates.append((idx: i, dist: d, delta: delta))
            }
        }
        if rawCandidates.isEmpty { return (route.steps, existingEnds) }

        // 2. Keep local maxima separated by >= 35m
        var peaks: [(idx: Int, dist: Double, delta: Double)] = []
        for c in rawCandidates {
            if let last = peaks.last, (c.dist - last.dist) < 35.0 {
                if abs(c.delta) > abs(last.delta) {
                    peaks[peaks.count - 1] = c
                }
            } else {
                peaks.append(c)
            }
        }

        func turnForDelta(_ delta: Double) -> (String, String) {
            if delta > 125.0 { return ("TURN_SHARP_RIGHT", "Rẽ gấp phải") }
            if delta > 0.0 { return ("TURN_RIGHT", "Rẽ phải") }
            if delta < -125.0 { return ("TURN_SHARP_LEFT", "Rẽ gấp trái") }
            return ("TURN_LEFT", "Rẽ trái")
        }

        var outSteps = route.steps
        var outEnds = existingEnds

        for pk in peaks {
            // Check if an existing step end is already within 30m of this corner
            var nearIdx: Int? = nil
            var bestDiff = 30.0
            for sIdx in outEnds.indices {
                let diff = abs(cum[outEnds[sIdx]] - pk.dist)
                if diff <= bestDiff {
                    bestDiff = diff
                    nearIdx = sIdx
                }
            }
            if let sIdx = nearIdx {
                let mUp = outSteps[sIdx].maneuver.uppercased()
                if mUp.isEmpty || mUp == "STRAIGHT" || mUp == "DEPART" || mUp == "CONTINUE" {
                    let (mCode, mLabel) = turnForDelta(pk.delta)
                    let cur = outSteps[sIdx]
                    outSteps[sIdx] = RouteStep(
                        index: cur.index,
                        maneuver: mCode,
                        instruction: cur.streetName.isEmpty ? mLabel : "\(mLabel) · \(cur.streetName)",
                        shortLabel: mLabel,
                        streetName: cur.streetName,
                        currentRoadName: cur.currentRoadName,
                        distanceMeters: cur.distanceMeters,
                        startLat: cur.startLat,
                        startLng: cur.startLng,
                        endLat: cur.endLat,
                        endLng: cur.endLng,
                        encodedPolyline: cur.encodedPolyline
                    )
                }
                continue
            }

            // Otherwise split the step that contains pk.idx
            var containerIdx: Int? = nil
            for sIdx in outEnds.indices {
                let prevEnd = sIdx == 0 ? 0 : outEnds[sIdx - 1]
                if pk.idx > prevEnd && pk.idx < outEnds[sIdx] {
                    containerIdx = sIdx
                    break
                }
            }
            guard let cIdx = containerIdx else { continue }
            let orig = outSteps[cIdx]
            let prevEnd = cIdx == 0 ? 0 : outEnds[cIdx - 1]
            let seg1Dist = max(1, Int((cum[pk.idx] - cum[prevEnd]).rounded()))
            let seg2Dist = max(1, Int((cum[outEnds[cIdx]] - cum[pk.idx]).rounded()))
            let cornerPt = poly[pk.idx]
            let (mCode, mLabel) = turnForDelta(pk.delta)
            let firstHalf = RouteStep(
                index: cIdx,
                maneuver: mCode,
                instruction: orig.streetName.isEmpty ? mLabel : "\(mLabel) · \(orig.streetName)",
                shortLabel: mLabel,
                streetName: orig.streetName,
                currentRoadName: orig.currentRoadName,
                distanceMeters: seg1Dist,
                startLat: orig.startLat,
                startLng: orig.startLng,
                endLat: cornerPt.lat,
                endLng: cornerPt.lng,
                encodedPolyline: ""
            )
            let secondHalf = RouteStep(
                index: cIdx + 1,
                maneuver: orig.maneuver,
                instruction: orig.instruction,
                shortLabel: orig.shortLabel,
                streetName: orig.streetName,
                currentRoadName: orig.currentRoadName,
                distanceMeters: seg2Dist,
                startLat: cornerPt.lat,
                startLng: cornerPt.lng,
                endLat: orig.endLat,
                endLng: orig.endLng,
                encodedPolyline: ""
            )
            outSteps[cIdx] = firstHalf
            outSteps.insert(secondHalf, at: cIdx + 1)
            let origEnd = outEnds[cIdx]
            outEnds[cIdx] = pk.idx
            outEnds.insert(origEnd, at: cIdx + 1)
        }

        // Re-index cleanly
        let finalSteps = outSteps.enumerated().map { idx, st in
            RouteStep(
                index: idx,
                maneuver: st.maneuver,
                instruction: st.instruction,
                shortLabel: st.shortLabel,
                streetName: st.streetName,
                currentRoadName: st.currentRoadName,
                distanceMeters: st.distanceMeters,
                startLat: st.startLat,
                startLng: st.startLng,
                endLat: st.endLat,
                endLng: st.endLng,
                encodedPolyline: st.encodedPolyline
            )
        }
        return (finalSteps, outEnds)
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
        let rad = min(max(settings.minimapRadiusMeters, 150), 5500)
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
            let metas = await api.fetchNearbyRoadsWithMeta(around: pos, radiusMeters: rad)
            if Task.isCancelled { return }
            if !metas.isEmpty {
                self.cachedRoadMetas = metas
                let roads = metas.map { $0.points }
                self.cachedNearbyRoads = roads
                let signs = self.resolveRoadSigns(at: self.frameState.currentPos)
                let nextSign = self.resolveNextSpeedLimit(at: self.frameState.currentPos, currentLimit: signs.0, route: self.activeRoute)
                var cur = self.frameState
                cur.nearbyRoads = roads
                cur.speedLimitKmh = signs.0
                cur.inResidentialZone = signs.1
                cur.nextSpeedLimitKmh = nextSign.0
                cur.nextSpeedLimitDistanceMeters = nextSign.1
                self.renderAndOptionallySend(frame: cur, shouldSend: self.ble.isConnected, fullRefresh: false, reason: "Đã tải \(roads.count) đường bản đồ")
            } else {
                self.lastRoadsFetchRadius = 0
            }
        }
    }

    private func resolveRoadSigns(at pos: LatLng) -> (Int?, Bool) {
        var bestDist = 38.0
        var bestMeta: RoadSegmentMeta? = nil
        for meta in cachedRoadMetas {
            guard meta.points.count >= 2 else { continue }
            let d = GeoMath.minDistanceToPolylineMeters(pos, polyline: meta.points)
            if d < bestDist {
                bestDist = d
                bestMeta = meta
            }
        }
        let adj = adjustSpeedLimitForVehicle(bestMeta?.maxSpeedKmh, travelMode: settings.travelMode)
        return (adj, bestMeta?.inResidentialZone ?? false)
    }

    private func adjustSpeedLimitForVehicle(_ rawLimit: Int?, travelMode: String) -> Int? {
        guard let raw = rawLimit, travelMode != "DRIVE" else { return rawLimit }
        if raw >= 90 { return 70 }
        if raw >= 70 { return 60 }
        return raw
    }

    private func resolveNextSpeedLimit(at pos: LatLng, currentLimit: Int?, route: NavRoute?) -> (Int?, Int?) {
        guard let poly = route?.polyline, poly.count >= 2, !cachedRoadMetas.isEmpty else { return (nil, nil) }
        var startIdx = 0
        var bestD = Double.greatestFiniteMagnitude
        for i in 0..<poly.count {
            let d = GeoMath.distanceMeters(pos, poly[i])
            if d < bestD {
                bestD = d
                startIdx = i
            }
        }
        var aheadMeters = 0.0
        var lastSampleMeters = -60.0
        var prev = pos
        if startIdx + 1 < poly.count {
            for i in (startIdx + 1)..<poly.count {
                let pt = poly[i]
                aheadMeters += GeoMath.distanceMeters(prev, pt)
                prev = pt
                if aheadMeters > 3000.0 { break }
                if aheadMeters < 35.0 || (aheadMeters - lastSampleMeters) < 55.0 { continue }
                lastSampleMeters = aheadMeters
                let cand = resolveRoadSigns(at: pt).0
                if let candLim = cand, candLim != currentLimit {
                    return (candLim, Int(aheadMeters))
                }
            }
        }
        return (nil, nil)
    }

    private func processPositionUpdate(pos: LatLng, bearingDeg: Double, speedKmh: Int) {
        guard let route = activeRoute, !route.steps.isEmpty else { return }
        if route.polyline.count >= 2 && routeCumDist.count != route.polyline.count {
            prepareRouteGeometry(route)
        }
        let activeSteps = activeRoute?.steps ?? route.steps

        let prevStepIdx = currentStepIdx
        let distToTurn: Int
        let remainingTotal: Int
        let totalRoute = max(1.0, routeCumDist.last ?? Double(route.distanceMeters))

        if route.polyline.count >= 2, routeCumDist.count == route.polyline.count, stepEndPolyIdx.count == activeSteps.count {
            let traveled = projectPosition(pos, poly: route.polyline)
            while currentStepIdx < activeSteps.count - 1 {
                let stepEndM = routeCumDist[stepEndPolyIdx[currentStepIdx]]
                let nextEndM = routeCumDist[stepEndPolyIdx[currentStepIdx + 1]]
                let passBuf = min(5.0, max(0.0, (nextEndM - stepEndM) * 0.25))
                if traveled >= stepEndM + passBuf {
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
        let step = activeSteps[min(currentStepIdx, activeSteps.count - 1)]
        let isArrived = step.maneuver.uppercased() == "ARRIVE" && distToTurn <= 35 && remainingTotal <= 35

        let avgKmh = isMockMode ? Double(min(max(speedKmh, 15), 120)) : (speedKmh >= 12 ? Double(speedKmh) : 32.0)
        let etaMins = max(1, Int(((Double(remainingTotal) / 1000.0) / avgKmh * 60.0).rounded()))
        let etaStr = isArrived ? "" : nowHHMM(addMinutes: etaMins)
        if let prevP = tripLastPos {
            let stepD = GeoMath.distanceMeters(prevP, pos)
            if stepD >= 1.0 && stepD <= 150.0 {
                tripDistanceAccumMeters += stepD
            }
        }
        tripLastPos = pos
        if speedKmh > tripMaxSpeedKmh { tripMaxSpeedKmh = speedKmh }
        if tripStartDate == nil {
            tripStartDate = Date()
            tripStartTimeText = nowHHMM()
        }
        if isArrived && tripEndTimeText.isEmpty {
            tripEndTimeText = nowHHMM()
            tripFinalDurationSec = max(1, Int(Date().timeIntervalSince(tripStartDate ?? Date()).rounded()))
        }
        let tripDurSec = tripFinalDurationSec > 0 ? tripFinalDurationSec : max(1, Int(Date().timeIntervalSince(tripStartDate ?? Date()).rounded()))
        let tripDistMeters = tripDistanceAccumMeters >= Double(route.distanceMeters) * 0.5
            ? Int(tripDistanceAccumMeters.rounded())
            : max(route.distanceMeters, Int(tripDistanceAccumMeters.rounded()))
        let rawAvgKmh = tripDurSec >= 3 && tripDistMeters > 0
            ? Int(((Double(tripDistMeters) / Double(tripDurSec)) * 3.6).rounded())
            : max(0, speedKmh)
        let tripAvgKmh = tripMaxSpeedKmh > 0 ? min(rawAvgKmh, tripMaxSpeedKmh) : rawAvgKmh

        let now = Date().timeIntervalSince1970
        var isOffRoute = false
        if !isMockMode && speedKmh >= 8 && route.polyline.count >= 2 {
            let dev = GeoMath.minDistanceToPolylineMeters(pos, polyline: route.polyline)
            isOffRoute = dev > 65.0
            if isOffRoute && offRouteDetector.update(distanceToRouteMeters: dev, now: now) {
                triggerReroute(from: pos, oldRoute: route)
            }
        }

        let stepChanged = currentStepIdx != prevStepIdx
        let decision = scheduler.evaluate(
            stepIndex: currentStepIdx,
            distanceMeters: distToTurn,
            speedKmh: speedKmh,
            offRoute: isOffRoute,
            now: now,
            bearingDeg: bearingDeg
        )
        var arrowLeftFrame = false
        if let anc = frozenMapPos {
            let ancB = (frozenMapBearing ?? bearingDeg) * .pi / 180.0
            let cosLat = cos(anc.lat * .pi / 180.0)
            let eastM = (pos.lng - anc.lng) * 111412.84 * cosLat
            let northM = (pos.lat - anc.lat) * 111132.92
            let rx = eastM * cos(ancB) - northM * sin(ancB)
            let ry = eastM * sin(ancB) + northM * cos(ancB)
            let scale = 88.0 / Double(min(max(settings.minimapRadiusMeters, 100), 5000))
            let carX = 64.0 + rx * scale
            let carY = 98.0 - ry * scale
            arrowLeftFrame = (carX < 18.0 || carX > 110.0 || carY < 22.0 || carY > 112.0)
        }
        if frozenMapPos == nil || decision.updateMap || stepChanged || arrowLeftFrame {
            frozenMapPos = pos
            frozenMapBearing = bearingDeg
            frozenMapDist = distToTurn
        }
        let signs = resolveRoadSigns(at: pos)
        let nextSign = resolveNextSpeedLimit(at: pos, currentLimit: signs.0, route: route)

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
            offRoute: isOffRoute,
            speedLimitKmh: signs.0,
            inResidentialZone: signs.1,
            nextSpeedLimitKmh: nextSign.0,
            nextSpeedLimitDistanceMeters: nextSign.1,
            tripDistanceMeters: tripDistMeters,
            tripDurationSeconds: tripDurSec,
            tripAvgSpeedKmh: tripAvgKmh,
            tripMaxSpeedKmh: tripMaxSpeedKmh,
            tripStartTimeText: tripStartTimeText,
            tripEndTimeText: tripEndTimeText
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

        renderAndOptionallySend(frame: frame, shouldSend: decision.shouldSend || stepChanged, fullRefresh: decision.fullRefresh, reason: stepChanged ? "Vừa qua lối rẽ" : decision.reason)

        let stoppedAtDest = isArrived || (currentStepIdx >= activeSteps.count - 1 && distToTurn <= 30 && speedKmh <= 3)
        if stoppedAtDest {
            if arrivedActionTask == nil {
                arrivedActionTask = Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    if self.settings.autoClockOnArrive {
                        try? await Task.sleep(nanoseconds: 20_000_000_000)
                        guard !Task.isCancelled, self.activeRoute != nil else { return }
                        self.ble.returnToClockMode()
                        self.lastRefreshReason = "Đã đến nơi → Tự chuyển về đồng hồ"
                    } else {
                        try? await Task.sleep(nanoseconds: 20_000_000_000)
                        guard !Task.isCancelled, self.activeRoute != nil else { return }
                        var cleanFrame = self.frameState
                        cleanFrame.timeText = self.nowHHMM()
                        cleanFrame.batteryPercent = self.readBatteryPercent()
                        self.renderAndOptionallySend(frame: cleanFrame, shouldSend: true, fullRefresh: true, reason: "Đến nơi 20s → Full 0x05 xóa sạch bóng", hardwareFull: true)
                    }
                }
            }
        } else if arrivedActionTask != nil {
            arrivedActionTask?.cancel()
            arrivedActionTask = nil
        }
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

    private func renderAndOptionallySend(frame: NavFrameState, shouldSend: Bool, fullRefresh: Bool, reason: String, hardwareFull: Bool = false) {
        let rendered = CpuMapRenderer.render(state: frame)
        self.frameState = frame
        self.previewImage = rendered.cgImage
        self.lastRefreshReason = reason
        if shouldSend && ble.isConnected {
            let tPack = Date()
            let gray = stride(from: 0, to: rendered.rgbaBytes.count, by: 4).map { rendered.rgbaBytes[$0] }
            let bwPlane = EpdCodec.packGray8To1BitBw(gray: gray, width: CpuMapRenderer.width, height: CpuMapRenderer.height, rotationDeg: settings.rotationDeg)
            let packMs = Int(Date().timeIntervalSince(tPack) * 1000.0)
            ble.enqueueBwFrame(bwPlane, fullRefresh: fullRefresh, renderMs: packMs, hardwareFull: hardwareFull)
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


@MainActor
final class VoiceSearchManager: ObservableObject {
    @Published var isListening = false
    @Published var errorMessage: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var onFinalText: ((String) -> Void)?

    func toggleListening(onResult: @escaping (String) -> Void) {
        if isListening {
            stop()
            return
        }
        onFinalText = onResult
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.errorMessage = "Cần cấp quyền nhận dạng giọng nói"
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    Task { @MainActor in
                        guard granted else {
                            self.errorMessage = "Cần cấp quyền micro"
                            return
                        }
                        self.startSession()
                    }
                }
            }
        }
    }

    private func startSession() {
        stop()
        guard let recognizer = recognizer, recognizer.isAvailable else {
            errorMessage = "Nhận dạng giọng nói tạm chưa sẵn sàng"
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            self.recognitionRequest = req

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                req.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            errorMessage = nil

            var latestText = ""
            recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, err in
                Task { @MainActor in
                    guard let self = self else { return }
                    if let r = result {
                        latestText = r.bestTranscription.formattedString
                        if r.isFinal {
                            let finalStr = latestText
                            self.stop()
                            if !finalStr.isEmpty { self.onFinalText?(finalStr) }
                        }
                    }
                    if err != nil {
                        let fallback = latestText
                        self.stop()
                        if !fallback.isEmpty { self.onFinalText?(fallback) }
                    }
                }
            }
        } catch {
            errorMessage = "Không mở được micro"
            stop()
        }
    }

    func stop() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
