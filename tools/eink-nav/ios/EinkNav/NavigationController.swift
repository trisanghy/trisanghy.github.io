import Foundation
import Combine
import CoreLocation
import CoreGraphics
import UIKit
import Speech
import AVFoundation

@MainActor
final class NavigationController: NSObject, ObservableObject {
    @Published var isNavigating = false
    @Published var isMockMode = false
    @Published var isRouting = false
    @Published var statusMessage = "Sẵn sàng"
    @Published var activeRoute: NavRoute?
    @Published var frameState = NavFrameState()
    @Published var previewImage: CGImage?
    @Published var lastRefreshReason = "Khởi tạo"
    @Published var searchResults: [PlaceResult] = []
    @Published var isSearching = false
    @Published var savedPlaces: [SavedPlace] = []
    @Published var recentPlaces: [SavedPlace] = []
    @Published var tripHistory: [TripRecord] = []
    @Published var quickConnectSuggestion: SavedPlace?
    @Published var activeWaypoint: PlaceResult?
    @Published var weatherSnapshot: WeatherSnapshot?
    @Published var gpsAccuracyMeters: Double = 0
    @Published var batteryLowAlertText: String?
    @Published var batteryLastPercent: Int = -1
    @Published var batteryFramesSinceRef: Int = 0
    @Published var batteryFramesPerPercent: Double = 0
    @Published var mockSpeedKmh: Double = 30 {
        didSet {
            if settings.mockSpeedKmh != mockSpeedKmh {
                settings.mockSpeedKmh = mockSpeedKmh
            }
        }
    }
    @Published var settings: AppSettings {
        didSet {
            if !settings.voiceAlertsEnabled && oldValue.voiceAlertsEnabled {
                speechSynthesizer.stopSpeaking(at: .immediate)
            }
            saveSettings()
            applySchedulerSettings()
            if (settings.smartClockStyle != oldValue.smartClockStyle || settings.smartClockWeatherEnabled != oldValue.smartClockWeatherEnabled) && !isNavigating && activeRoute == nil {
                sendSmartStandbyClock(fullRefresh: false)
            }
        }
    }

    let ble = EpdBleManager()
    private let api = ProxyApiClient()
    private let locationManager = CLLocationManager()
    private let scheduler = NavRefreshScheduler()
    private let offRouteDetector = OffRouteDetector()
    private struct PendingVoiceAlert {
        let priority: Int
        let typeKey: String
        let text: String
        let haptic: UINotificationFeedbackGenerator.FeedbackType
        let isCriticalTurn: Bool
        let enqueuedAt: TimeInterval
    }

    private final class VoiceQueueDelegate: NSObject, AVSpeechSynthesizerDelegate {
        var onFinished: (() -> Void)?
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            Task { @MainActor [weak self] in self?.onFinished?() }
        }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            Task { @MainActor [weak self] in self?.onFinished?() }
        }
    }

    private let speechSynthesizer = AVSpeechSynthesizer()
    private let speechDelegate = VoiceQueueDelegate()
    private var speechDelegateBound = false
    private var voiceActivePriority: Int = Int.max
    private var voiceActiveTypeKey: String = ""
    private var voiceActiveCriticalTurn: Bool = false
    private var voiceActiveStartedAt: TimeInterval = 0
    private var voiceLastFinishedAt: TimeInterval = 0
    private var voiceLastFinishedTypeKey: String = ""
    private var voicePendingAlert: PendingVoiceAlert? = nil
    private var voiceDrainTask: Task<Void, Never>? = nil
    private static let voiceGapSeconds: TimeInterval = 1.8
    private static let voiceSameTypeGapSeconds: TimeInterval = 0.8
    private static let voiceTtlSeconds: TimeInterval = 3.0
    private static let voiceMaxSpeakSeconds: TimeInterval = 4.5
    private var bleSub: AnyCancellable?
    private var wasBleConnected = false
    private var pendingFinalDestination: PlaceResult?
    private var lastSpokenStepKey = ""
    private var lastSpeedAlertAt: TimeInterval = 0
    private var lastRerouteAlertAt: TimeInterval = 0
    private var lastSpokenSpeedLimit: Int? = nil
    private var lastSpokenSpeedLimitAt: TimeInterval = 0
    private var candidateSpeedLimit: Int? = nil
    private var candidateSpeedLimitSince: TimeInterval = 0
    private var cachedWeatherSource: String = ""
    private var lastSpokenNextSpeedKey = ""
    private var lastSpokenNextSpeedAt: TimeInterval = 0
    private var lastSpokenResidentialState: Bool? = nil
    private var lastSpokenResidentialAt: TimeInterval = 0
    private var candidateResidentialState: Bool? = nil
    private var candidateResidentialSince: TimeInterval = 0
    private var lastSpokenCameraKey = ""
    private var idleClockTask: Task<Void, Never>?
    private var smartClockTickTask: Task<Void, Never>?
    private var smartClockLastMinute: String = ""
    private var lastBleDisconnectedAt: TimeInterval = 0
    private var lastRecordedTripKey = ""
    private var batteryWarnedLow = false
    private static let tripHistoryKey = "eink_nav_trip_history_v1"
    private static let batteryStatsKey = "eink_nav_battery_stats_v1"

    private var lastKnownLocation = LatLng(lat: 21.0285, lng: 105.8542)
    private var currentStepIdx = 0
    private var currentPolyIdx = 0
    private var routeCumDist: [Double] = []
    private var stepEndPolyIdx: [Int] = []
    private var cachedNearbyRoads: [[LatLng]] = []
    private var cachedRoadMetas: [RoadSegmentMeta] = []
    private var cachedCameras: [TrafficCamera] = []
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

    // Compass + Movement History heading fusion & wrong-way U-turn detection
    private var headingTrail: [(pos: LatLng, time: TimeInterval)] = []
    private var compassHeadingDeg: Double?
    private var compassHeadingTime: TimeInterval = 0
    private var lastValidBearingDeg: Double = 0
    private var hasValidBearing: Bool = false
    private var lastSpeedMs: Double = 0
    private var lastCompassUiPushTime: TimeInterval = 0
    private var isWrongWay: Bool = false
    private var wrongWayStreak: Int = 0
    private var wrongWayStartPos: LatLng?
    private var wrongWayStartTime: TimeInterval = 0
    private var lastWrongWayRerouteTime: TimeInterval = 0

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
        locationManager.headingFilter = 3.0

        applySchedulerSettings()
        loadTripHistoryAndBatteryStats()
        observeBleQuickConnect()
        Task { await self.fetchWeatherIfNeeded(at: self.lastKnownLocation) }

        var initial = NavFrameState()
        initial.timeText = nowHHMM()
        initial.batteryPercent = readBatteryPercent()
        initial.minimapRadiusMeters = settings.minimapRadiusMeters
        renderAndOptionallySend(frame: initial, shouldSend: false, fullRefresh: true, reason: "Xem trước 250×128")
    }

    func requestLocationPermission() {
        locationManager.requestAlwaysAuthorization()
        locationManager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            locationManager.startUpdatingHeading()
        }
    }

    func applySchedulerSettings() {
        scheduler.preferPartial = settings.fastPartialRefresh
        scheduler.fullRefreshEveryN = settings.fullRefreshEveryN
        scheduler.minPartialIntervalSec = max(0.3, Double(settings.partialIntervalMs) / 1000.0)
        ble.fastRefreshMode = settings.fastRefreshMode
    }

    var fastRefreshModeShortLabel: String {
        switch settings.fastRefreshMode {
        case 0: return "0.2s"
        case 1: return "0.5s"
        case 2: return "1.0s"
        case 3: return "3.0s"
        default: return "5.0s"
        }
    }

    func setFastRefreshMode(_ mode: Int) {
        let clamped = min(max(mode, 0), 4)
        settings.fastRefreshMode = clamped
        settings.fastPartialRefresh = true
        ble.onRefreshModeChanged()
        applySchedulerSettings()
    }

    func cycleFastRefreshMode() {
        setFastRefreshMode((settings.fastRefreshMode + 1) % 5)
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

    func removeSavedPlaces(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        savedPlaces.removeAll { ids.contains($0.id) }
        persistAddressBook()
    }

    func addCustomSavedPlace(name: String, address: String, lat: Double, lng: Double, category: String = "saved") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? (category == "home" ? "Nhà riêng" : (category == "work" ? "Nơi làm việc" : "Địa điểm đã lưu")) : trimmed
        let finalAddr = address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(format: "%.5f, %.5f", lat, lng)
            : address.trimmingCharacters(in: .whitespacesAndNewlines)
        if category == "home" || category == "work" {
            savedPlaces.removeAll { $0.category == category }
        }
        let item = SavedPlace(
            id: UUID().uuidString,
            label: category == "home" ? "Nhà riêng" : (category == "work" ? "Nơi làm việc" : finalName),
            name: finalName,
            address: finalAddr,
            lat: lat,
            lng: lng,
            category: category
        )
        savedPlaces.insert(item, at: 0)
        persistAddressBook()
    }

    func updateSavedPlace(id: String, name: String, address: String, lat: Double, lng: Double, category: String? = nil) {
        guard let idx = savedPlaces.firstIndex(where: { $0.id == id }) else { return }
        let old = savedPlaces[idx]
        let newCat = category ?? old.category
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? old.name : trimmed
        let finalAddr = address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(format: "%.5f, %.5f", lat, lng)
            : address.trimmingCharacters(in: .whitespacesAndNewlines)
        if (newCat == "home" || newCat == "work") && newCat != old.category {
            savedPlaces.removeAll { $0.category == newCat && $0.id != id }
        }
        if let curIdx = savedPlaces.firstIndex(where: { $0.id == id }) {
            savedPlaces[curIdx] = SavedPlace(
                id: old.id,
                label: newCat == "home" ? "Nhà riêng" : (newCat == "work" ? "Nơi làm việc" : finalName),
                name: finalName,
                address: finalAddr,
                lat: lat,
                lng: lng,
                category: newCat
            )
        }
        persistAddressBook()
    }

    func searchPlacesForAddressBook(query: String) async -> [PlaceResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        // Direct lat,lng paste support
        let parts = q.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let lat = Double(parts[0]), let lng = Double(parts[1]), abs(lat) <= 90, abs(lng) <= 180 {
            return [PlaceResult(name: String(format: "%.5f, %.5f", lat, lng), address: String(format: "%.5f, %.5f", lat, lng), lat: lat, lng: lng, placeId: "")]
        }
        return (try? await api.searchPlaces(query: q, bias: lastKnownLocation, settings: settings)) ?? []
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
        if recentPlaces.count > 15 {
            recentPlaces = Array(recentPlaces.prefix(15))
        }
        persistAddressBook()
    }

    func removeRecentPlace(id: String) {
        recentPlaces.removeAll { $0.id == id }
        persistAddressBook()
    }

    func clearRecentPlaces() {
        recentPlaces.removeAll()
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

    private func foldSearchVi(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
            .lowercased()
    }

    func formattedDistanceText(to lat: Double, lng: Double) -> String? {
        guard abs(lat) > 0.001, abs(lng) > 0.001 else { return nil }
        let meters = GeoMath.distanceMeters(lastKnownLocation, LatLng(lat: lat, lng: lng))
        if meters < 1000.0 {
            return "\(max(1, Int(meters))) m"
        } else if meters < 10000.0 {
            return String(format: "%.1f km", meters / 1000.0)
        } else {
            return "\(Int(meters / 1000.0)) km"
        }
    }

    private func matchingLocalPlaces(for query: String) -> [PlaceResult] {
        let tokens = foldSearchVi(query)
            .components(separatedBy: CharacterSet(charactersIn: " ,.;/"))
            .filter { $0.count >= 2 }
        guard !tokens.isEmpty else { return [] }
        let ordered: [(SavedPlace, Int)] =
            savedPlaces.map { ($0, $0.category == "home" ? 0 : ($0.category == "work" ? 1 : 2)) } +
            recentPlaces.map { ($0, 3) }
        var seen = Set<String>()
        var matched: [(Int, PlaceResult)] = []
        for (sp, priority) in ordered {
            let catTitle = sp.category == "home" ? "nha rieng" : (sp.category == "work" ? "noi lam viec co quan" : sp.category)
            let hay = foldSearchVi("\(sp.label) \(sp.name) \(sp.address) \(catTitle)")
            if tokens.allSatisfy({ hay.contains($0) }) {
                let key = String(format: "%.4f,%.4f", sp.lat, sp.lng)
                guard seen.insert(key).inserted else { continue }
                let displayName = sp.category == "home" ? "Nhà riêng" : (sp.category == "work" ? "Nơi làm việc" : (sp.name.isEmpty ? sp.label : sp.name))
                let displayAddr: String
                if sp.category == "home" || sp.category == "work" {
                    let parts = [sp.name, sp.address].filter { !$0.isEmpty && $0.caseInsensitiveCompare(displayName) != .orderedSame }
                    displayAddr = Array(NSOrderedSet(array: parts)).compactMap { $0 as? String }.joined(separator: " · ")
                } else {
                    displayAddr = sp.address
                }
                let prefix = sp.category == "home" ? "local_home:" : (sp.category == "work" ? "local_work:" : (priority == 2 ? "local_saved:" : "local_recent:"))
                matched.append((priority, PlaceResult(name: displayName, address: displayAddr, lat: sp.lat, lng: sp.lng, placeId: "\(prefix)\(sp.id)")))
            }
        }
        return matched.sorted { $0.0 < $1.0 }.prefix(3).map { $0.1 }
    }

    func handleIncomingSharedText(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        statusMessage = "Đang nhận vị trí từ Google Maps..."
        Task {
            let results = (try? await api.searchPlaces(query: trimmed, bias: lastKnownLocation, settings: settings)) ?? []
            if let target = results.first {
                self.searchResults = []
                self.addRecentPlace(target)
                self.statusMessage = "Đã nhận: \(target.name)"
                self.previewRoute(to: target)
            } else {
                self.statusMessage = "Không đọc được tọa độ từ liên kết đã chia sẻ"
            }
        }
    }

    func search(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        let pinned = matchingLocalPlaces(for: trimmed)
        if !pinned.isEmpty && !isNavigating {
            searchResults = pinned
        }
        isSearching = true
        Task {
            do {
                let results = try await api.searchPlaces(query: trimmed, bias: lastKnownLocation, settings: settings)
                if self.isNavigating {
                    self.searchResults = []
                } else {
                    let pinnedKeys = Set(pinned.map { String(format: "%.4f,%.4f", $0.lat, $0.lng) })
                    let online = results.filter { !pinnedKeys.contains(String(format: "%.4f,%.4f", $0.lat, $0.lng)) }
                    let merged = pinned + online.prefix(max(3, 8 - pinned.count))
                    self.searchResults = merged
                    self.statusMessage = merged.isEmpty ? "Không tìm thấy địa điểm" : "Tìm thấy \(merged.count) kết quả"
                }
            } catch {
                if !pinned.isEmpty && !self.isNavigating {
                    self.searchResults = pinned
                } else {
                    self.statusMessage = "Lỗi tìm kiếm: \(error.localizedDescription)"
                }
            }
            self.isSearching = false
        }
    }

    func setTravelMode(_ mode: String) {
        let norm = (mode == "DRIVE") ? "DRIVE" : "TWO_WHEELER"
        if settings.travelMode == norm { return }
        settings.travelMode = norm
        recomputeActivePreviewIfNeeded()
    }

    func toggleRouteOption(_ option: String) {
        switch option {
        case "highways": settings.avoidHighways.toggle()
        case "tolls": settings.avoidTolls.toggle()
        case "ferries": settings.avoidFerries.toggle()
        default: return
        }
        recomputeActivePreviewIfNeeded()
    }

    private func recomputeActivePreviewIfNeeded() {
        if !isNavigating, let route = activeRoute {
            if let p = lastPreviewPlace {
                previewRoute(to: p)
            } else if let dest = route.polyline.last {
                previewRoute(to: PlaceResult(name: route.destinationName, address: "", lat: dest.lat, lng: dest.lng, placeId: "reroute"))
            }
        }
    }

    func selectAlternativeRoute(index: Int) {
        guard let current = activeRoute, index >= 0 && index < current.alternatives.count else { return }
        var chosen = current.alternatives[index]
        var remaining: [NavRoute] = []
        var prevPrimary = current
        prevPrimary.alternatives = []
        remaining.append(prevPrimary)
        for (i, r) in current.alternatives.enumerated() where i != index {
            var copy = r
            copy.alternatives = []
            remaining.append(copy)
        }
        chosen.alternatives = remaining
        self.activeRoute = chosen
        self.prepareRouteGeometry(chosen)
    }

    func previewRoute(to place: PlaceResult, originOverride: PlaceResult? = nil, waypoints: [PlaceResult] = [], displayTitle: String? = nil) {
        if isRouting { return }
        isRouting = true
        lastPreviewPlace = place
        let title = displayTitle ?? place.name
        statusMessage = "Đang tính đường tới \(title)..."
        Task {
            defer { self.isRouting = false }
            do {
                let origin = originOverride.map { LatLng(lat: $0.lat, lng: $0.lng) } ?? lastKnownLocation
                let route = try await api.computeRoute(
                    origin: origin,
                    destination: LatLng(lat: place.lat, lng: place.lng),
                    destinationName: title,
                    settings: settings,
                    waypoints: waypoints.map { LatLng(lat: $0.lat, lng: $0.lng) }
                )
                self.activeRoute = route
                self.prepareRouteGeometry(route)
                self.statusMessage = "\(title) · \(GeoMath.formatDistanceCompact(route.distanceMeters))"
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                var f = frameState
                f.routePolyline = route.polyline
                f.currentPos = origin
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
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    func startActiveRouteReal() {
        guard let r = activeRoute else { return }
        beginRoute(r, mockMode: false)
    }

    private var cachedOldQuarterDemoRoute: NavRoute?
    private var cachedOldQuarter5kmDemoRoute: NavRoute?

    func startOldQuarterDemo5km() {
        searchResults = []
        if let cached = cachedOldQuarter5kmDemoRoute {
            beginRoute(cached, mockMode: true)
            return
        }
        statusMessage = "Đang tải chạy thử Phố cổ ~5km (3 điểm dừng)..."
        Task {
            let waypoints: [(LatLng, String)] = [
                (LatLng(lat: 21.02430, lng: 105.85760), "Nhà Hát Lớn"),
                (LatLng(lat: 21.03095, lng: 105.85240), "Điểm dừng 1: Đền Ngọc Sơn"),
                (LatLng(lat: 21.03810, lng: 105.84950), "Điểm dừng 2: Chợ Đồng Xuân"),
                (LatLng(lat: 21.04020, lng: 105.84420), "Điểm dừng 3: Cửa Bắc")
            ]
            var allPts: [LatLng] = []
            var allSteps: [RouteStep] = []
            var totalDist = 0
            var totalDur = 0
            var okAll = true
            for i in 0..<(waypoints.count - 1) {
                guard let leg = try? await api.computeRoute(
                    origin: waypoints[i].0,
                    destination: waypoints[i + 1].0,
                    destinationName: waypoints[i + 1].1,
                    settings: settings
                ), leg.polyline.count >= 2 else {
                    okAll = false
                    break
                }
                if allPts.isEmpty {
                    allPts.append(contentsOf: leg.polyline)
                } else {
                    allPts.append(contentsOf: leg.polyline.dropFirst())
                }
                let isLastLeg = (i == waypoints.count - 2)
                for st in leg.steps {
                    let isMidArrive = !isLastLeg && st.maneuver == "ARRIVE"
                    allSteps.append(RouteStep(
                        index: allSteps.count,
                        maneuver: isMidArrive ? "STRAIGHT" : st.maneuver,
                        instruction: st.instruction,
                        shortLabel: isMidArrive ? "Điểm dừng \(i + 1)" : st.shortLabel,
                        streetName: isMidArrive ? waypoints[i + 1].1 : st.streetName,
                        currentRoadName: st.currentRoadName,
                        distanceMeters: st.distanceMeters,
                        startLat: st.startLat,
                        startLng: st.startLng,
                        endLat: st.endLat,
                        endLng: st.endLng,
                        encodedPolyline: st.encodedPolyline
                    ))
                }
                totalDist += leg.distanceMeters
                totalDur += leg.durationSeconds
            }
            let route: NavRoute
            if okAll && allPts.count >= 4 && !allSteps.isEmpty {
                let built = NavRoute(
                    destinationName: "Phố cổ Hà Nội (~5km · 3 điểm dừng)",
                    distanceMeters: totalDist,
                    durationSeconds: totalDur,
                    travelMode: settings.travelMode,
                    polyline: allPts,
                    steps: allSteps
                )
                self.cachedOldQuarter5kmDemoRoute = built
                route = built
            } else {
                route = DemoRoutes.hanoiOldQuarter5kmDemo()
            }
            self.beginRoute(route, mockMode: true)
        }
    }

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
                let spd = Int(min(max(mockSpeedKmh, 10), 2000))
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
        idleClockTask?.cancel()
        idleClockTask = nil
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
        let sec = max(5, min(600, settings.autoClockDelaySec))
        idleClockTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(sec) * 1_000_000_000)
            guard let self = self, !Task.isCancelled, !self.isNavigating else { return }
            self.sendSmartStandbyClock(fullRefresh: false, bwClearRefresh: true)
            self.lastRefreshReason = "Đã dừng \(sec)s → Mặt đồng hồ thông minh (B/W)"
        }
    }

    private func prepareRouteGeometry(_ route: NavRoute) {
        let poly = route.polyline
        let steps = route.steps
        currentStepIdx = 0
        currentPolyIdx = 0
        isWrongWay = false
        wrongWayStreak = 0
        wrongWayStartPos = nil
        wrongWayStartTime = 0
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
            // 1. Instant 0ms load from persistent grid cache (weekly purge for infrequent cells)
            if let cached = NearbyRoadCache.shared.get(at: pos, radiusMeters: rad), !cached.isEmpty {
                if Task.isCancelled { return }
                self.cachedRoadMetas = cached
                let roads = cached.map { $0.points }
                self.cachedNearbyRoads = roads
                let signs = self.resolveRoadSigns(at: self.frameState.currentPos)
                let nextSign = self.resolveNextSpeedLimit(at: self.frameState.currentPos, currentLimit: signs.0, route: self.activeRoute)
                let nextCam = self.resolveNextCamera(at: self.frameState.currentPos, route: self.activeRoute)
                var cur = self.frameState
                cur.nearbyRoads = roads
                cur.speedLimitKmh = signs.0
                cur.inResidentialZone = signs.1
                cur.nextSpeedLimitKmh = nextSign.0
                cur.nextSpeedLimitDistanceMeters = nextSign.1
                cur.nextCameraDistanceMeters = nextCam.0
                cur.nextCameraType = nextCam.1
                cur.nextCameraSpeedKmh = nextCam.2
                self.renderAndOptionallySend(frame: cur, shouldSend: self.ble.isConnected, fullRefresh: false, reason: "Cache: \(roads.count) đường nhánh")
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    let cams = await api.fetchTrafficCameras(around: pos, radiusMeters: min(max(rad, 1500), 3500))
                    if !Task.isCancelled && !cams.isEmpty {
                        self.cachedCameras = cams
                    }
                }
                return
            }
            // 2. Cache miss -> delay camera query by 2s so it never competes with minimap side roads
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let cams = await api.fetchTrafficCameras(around: pos, radiusMeters: min(max(rad, 1500), 3500))
                if !Task.isCancelled && !cams.isEmpty {
                    self.cachedCameras = cams
                }
            }
            let metas = await api.fetchNearbyRoadsWithMeta(around: pos, radiusMeters: rad)
            if Task.isCancelled { return }
            if !metas.isEmpty {
                NearbyRoadCache.shared.put(at: pos, radiusMeters: rad, roads: metas)
                self.cachedRoadMetas = metas
                let roads = metas.map { $0.points }
                self.cachedNearbyRoads = roads
                let signs = self.resolveRoadSigns(at: self.frameState.currentPos)
                let nextSign = self.resolveNextSpeedLimit(at: self.frameState.currentPos, currentLimit: signs.0, route: self.activeRoute)
                let nextCam = self.resolveNextCamera(at: self.frameState.currentPos, route: self.activeRoute)
                var cur = self.frameState
                cur.nearbyRoads = roads
                cur.speedLimitKmh = signs.0
                cur.inResidentialZone = signs.1
                cur.nextSpeedLimitKmh = nextSign.0
                cur.nextSpeedLimitDistanceMeters = nextSign.1
                cur.nextCameraDistanceMeters = nextCam.0
                cur.nextCameraType = nextCam.1
                cur.nextCameraSpeedKmh = nextCam.2
                self.renderAndOptionallySend(frame: cur, shouldSend: self.ble.isConnected, fullRefresh: false, reason: "Đã tải \(roads.count) đường bản đồ")
            } else {
                self.lastRoadsFetchRadius = 0
            }
        }
    }

    private func isNoUturnRoad(at pos: LatLng) -> Bool {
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
        guard let m = bestMeta else { return false }
        if m.isOneWay { return true }
        let rc = m.roadClass.lowercased()
        if rc == "motorway" || rc == "motorway_link" || rc == "trunk" || rc == "trunk_link" {
            return true
        }
        if let lim = m.maxSpeedKmh, lim >= 80 {
            return true
        }
        return false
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

    private func resolveNextCamera(at pos: LatLng, route: NavRoute?) -> (Int?, String?, Int?) {
        guard let poly = route?.polyline, poly.count >= 2, !cachedCameras.isEmpty else { return (nil, nil, nil) }
        var startIdx = 0
        var bestD = Double.greatestFiniteMagnitude
        for i in 0..<poly.count {
            let d = GeoMath.distanceMeters(pos, poly[i])
            if d < bestD {
                bestD = d
                startIdx = i
            }
        }
        var bestCamDist = Double.greatestFiniteMagnitude
        var bestCam: TrafficCamera? = nil
        var segCumDist = 0.0
        for i in startIdx..<(poly.count - 1) {
            let p1 = poly[i]
            let p2 = poly[i + 1]
            let segLen = GeoMath.distanceMeters(p1, p2)
            let segList = [p1, p2]
            for cam in cachedCameras {
                let perp = GeoMath.minDistanceToPolylineMeters(cam.pos, polyline: segList)
                if perp > 35.0 { continue }
                let along = segCumDist + GeoMath.distanceMeters(p1, cam.pos)
                if along >= 1.0 && along <= 1000.0 && along < bestCamDist {
                    bestCamDist = along
                    bestCam = cam
                }
            }
            segCumDist += segLen
            if segCumDist > 1200.0 { break }
        }
        guard let found = bestCam else { return (nil, nil, nil) }
        return (Int(bestCamDist), found.type, found.maxSpeedKmh)
    }

    private func normalizeDeg(_ deg: Double) -> Double {
        let m = deg.truncatingRemainder(dividingBy: 360.0)
        return m < 0 ? m + 360.0 : m
    }

    private func shortestAngleDiff(_ from: Double, _ to: Double) -> Double {
        var d = (to - from).truncatingRemainder(dividingBy: 360.0)
        if d > 180.0 { d -= 360.0 }
        if d < -180.0 { d += 360.0 }
        return d
    }

    private func circularLerp(_ from: Double, _ to: Double, alpha: Double) -> Double {
        return normalizeDeg(from + shortestAngleDiff(from, to) * alpha)
    }

    private func computeMovementHistoryBearing(pos: LatLng, accuracy: Double, now: TimeInterval) -> (bearing: Double?, dispMeters: Double) {
        if accuracy > 0 && accuracy <= 35.0 {
            if let last = headingTrail.last {
                if GeoMath.distanceMeters(last.pos, pos) >= 1.5 || (now - last.time) >= 1.5 {
                    headingTrail.append((pos, now))
                }
            } else {
                headingTrail.append((pos, now))
            }
            headingTrail.removeAll { now - $0.time > 18.0 }
            if headingTrail.count > 10 {
                headingTrail.removeFirst(headingTrail.count - 10)
            }
        }
        guard headingTrail.count >= 2 else { return (nil, 0) }
        // Pick an anchor point 6..45m behind current pos for stable track vector
        var bestAnchor: LatLng?
        var bestDist: Double = 0
        for pt in headingTrail.reversed().dropFirst() {
            let d = GeoMath.distanceMeters(pt.pos, pos)
            if d >= 5.0 {
                bestAnchor = pt.pos
                bestDist = d
                if d >= 10.0 { break }
            }
        }
        guard let anchor = bestAnchor else { return (nil, 0) }
        return (GeoMath.bearingDegrees(from: anchor, to: pos), bestDist)
    }

    private func resolveFusedBearing(pos: LatLng, rawCourse: Double, speedMs: Double, accuracy: Double, now: TimeInterval) -> Double {
        let trail = computeMovementHistoryBearing(pos: pos, accuracy: accuracy, now: now)
        let hasCourse = rawCourse >= 0 && rawCourse <= 360 && speedMs >= 1.3
        let hasTrail = trail.bearing != nil && trail.dispMeters >= 5.0
        let hasCompass = compassHeadingDeg != nil && (now - compassHeadingTime) <= 6.0

        var target: Double?
        if speedMs >= 3.3 {
            // Fast movement (>= 12 km/h): movement history + GPS course (immune to magnetic interference)
            if hasCourse && hasTrail, let tb = trail.bearing {
                target = circularLerp(tb, rawCourse, alpha: 0.65)
            } else if hasCourse {
                target = rawCourse
            } else if let tb = trail.bearing {
                target = tb
            }
        } else if speedMs >= 1.0 || hasTrail {
            // Slow/medium movement (4..11 km/h): fuse movement history + phone compass
            let moveB: Double? = (hasCourse && hasTrail) ? circularLerp(trail.bearing!, rawCourse, alpha: 0.5) : (trail.bearing ?? (hasCourse ? rawCourse : nil))
            if let mb = moveB, let cb = compassHeadingDeg, hasCompass {
                let conflict = abs(shortestAngleDiff(mb, cb))
                if conflict > 85.0 && trail.dispMeters >= 6.0 {
                    // Phone mounted sideways or magnetic interference -> trust actual displacement
                    target = mb
                } else {
                    target = circularLerp(cb, mb, alpha: 0.65)
                }
            } else if let mb = moveB {
                target = mb
            } else if hasCompass {
                target = compassHeadingDeg
            }
        } else {
            // Stationary (< 4 km/h): use phone compass if fresh; otherwise keep last valid heading
            if hasCompass {
                target = compassHeadingDeg
            } else if hasValidBearing {
                target = lastValidBearingDeg
            } else if let route = activeRoute, route.polyline.count >= 2 {
                target = GeoMath.bearingDegrees(from: route.polyline[0], to: route.polyline[1])
            }
        }

        if let t = target {
            if hasValidBearing {
                let alpha = speedMs >= 3.3 ? 0.50 : 0.35
                lastValidBearingDeg = circularLerp(lastValidBearingDeg, t, alpha: alpha)
            } else {
                lastValidBearingDeg = normalizeDeg(t)
                hasValidBearing = true
            }
        }
        return lastValidBearingDeg
    }

    private func routeTangentBearingAhead(pos: LatLng, poly: [LatLng]) -> (bearing: Double, distToRoute: Double)? {
        guard poly.count >= 2 else { return nil }
        var bestSeg = 0
        var bestD = Double.greatestFiniteMagnitude
        for i in 0..<(poly.count - 1) {
            let a = poly[i], b = poly[i + 1]
            let dx = b.lng - a.lng, dy = b.lat - a.lat
            let len2 = dx * dx + dy * dy
            let t = len2 > 1e-12 ? max(0.0, min(1.0, ((pos.lng - a.lng) * dx + (pos.lat - a.lat) * dy) / len2)) : 0.0
            let proj = LatLng(lat: a.lat + t * dy, lng: a.lng + t * dx)
            let d = GeoMath.distanceMeters(pos, proj)
            if d < bestD {
                bestD = d
                bestSeg = i
            }
        }
        // Look ahead ~20m along polyline for stable road tangent
        var aheadIdx = min(bestSeg + 1, poly.count - 1)
        var acc = 0.0
        while aheadIdx < poly.count - 1 && acc < 20.0 {
            acc += GeoMath.distanceMeters(poly[aheadIdx], poly[aheadIdx + 1])
            aheadIdx += 1
        }
        let fromPt = poly[bestSeg]
        let toPt = poly[aheadIdx]
        if GeoMath.distanceMeters(fromPt, toPt) < 1.5 { return nil }
        return (GeoMath.bearingDegrees(from: fromPt, to: toPt), bestD)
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

        // Wrong-way detection: if heading opposes route tangent by >=125 deg -> prompt U-turn ("Quay đầu")
        let prevWrongWay = isWrongWay
        if !isMockMode && !isArrived && route.polyline.count >= 2 {
            if let tan = routeTangentBearingAhead(pos: pos, poly: route.polyline), tan.distToRoute <= 85.0 {
                let diff = abs(shortestAngleDiff(bearingDeg, tan.bearing))
                let hasCompassFresh = compassHeadingDeg != nil && (now - compassHeadingTime) <= 5.0
                let oppositeMove = diff >= 125.0 && speedKmh >= 4
                let oppositeCompass = diff >= 135.0 && hasCompassFresh
                if oppositeMove || oppositeCompass {
                    wrongWayStreak += 1
                    if wrongWayStreak >= 2 {
                        if !isWrongWay {
                            isWrongWay = true
                            wrongWayStartPos = pos
                            wrongWayStartTime = now
                        }
                    }
                } else if diff <= 85.0 {
                    wrongWayStreak = 0
                    isWrongWay = false
                    wrongWayStartPos = nil
                }
            } else {
                wrongWayStreak = 0
                isWrongWay = false
                wrongWayStartPos = nil
            }
            let noUturnHere = isWrongWay && isNoUturnRoad(at: pos)
            if isWrongWay, let wwStart = wrongWayStartPos {
                let minSec = noUturnHere ? 3.5 : 12.0
                let minCooldown = noUturnHere ? 12.0 : 22.0
                let minDisp = noUturnHere ? 12.0 : 35.0
                if (now - wrongWayStartTime) >= minSec &&
                   (now - lastWrongWayRerouteTime) >= minCooldown &&
                   GeoMath.distanceMeters(wwStart, pos) >= minDisp {
                    lastWrongWayRerouteTime = now
                    triggerReroute(from: pos, oldRoute: route)
                }
            }
        } else {
            wrongWayStreak = 0
            isWrongWay = false
        }
        let wrongWayChanged = isWrongWay != prevWrongWay
        let noUturnRoad = isWrongWay && isNoUturnRoad(at: pos)

        // Never suggest U-turn on one-way roads or expressways/highways; instead keep going & reroute!
        let displayManeuver = isWrongWay ? (noUturnRoad ? "STRAIGHT" : "UTURN_LEFT") : step.maneuver
        let displayShortLabel = isWrongWay ? (noUturnRoad ? "Tìm lại đường" : "Quay đầu") : step.shortLabel
        let displayDistToTurn = isWrongWay ? (noUturnRoad ? distToTurn : 0) : distToTurn
        let displayStreetName = isWrongWay ? (step.currentRoadName.isEmpty ? route.destinationName : step.currentRoadName) : step.streetName

        let stepChanged = currentStepIdx != prevStepIdx || wrongWayChanged
        let decision = scheduler.evaluate(
            stepIndex: currentStepIdx,
            distanceMeters: displayDistToTurn,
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
            let carX = 50.0 + rx * scale
            let carY = 98.0 - ry * scale
            arrowLeftFrame = (carX < 14.0 || carX > 86.0 || carY < 22.0 || carY > 112.0)
        }
        if frozenMapPos == nil || decision.updateMap || stepChanged || arrowLeftFrame {
            frozenMapPos = pos
            frozenMapBearing = bearingDeg
            frozenMapDist = distToTurn
        }
        let signs = resolveRoadSigns(at: pos)
        let nextSign = resolveNextSpeedLimit(at: pos, currentLimit: signs.0, route: route)
        let nextCam = resolveNextCamera(at: pos, route: route)

        let frame = NavFrameState(
            stepIndex: currentStepIdx,
            maneuver: displayManeuver,
            shortLabel: displayShortLabel,
            streetName: displayStreetName,
            currentRoadName: step.currentRoadName,
            distanceToTurnMeters: displayDistToTurn,
            remainingTotalMeters: remainingTotal,
            speedKmh: speedKmh,
            bearingDeg: bearingDeg,
            currentPos: pos,
            mapAnchorPos: frozenMapPos,
            mapAnchorBearing: frozenMapBearing,
            mapAnchorDistanceMeters: frozenMapDist,
            routePolyline: route.polyline,
            nearbyRoads: cachedNearbyRoads,
            minimapRadiusMeters: effectiveMinimapRadius(distToTurn: displayDistToTurn, maneuver: displayManeuver, speedKmh: speedKmh),
            timeText: nowHHMM(),
            etaText: etaStr,
            batteryPercent: readBatteryPercent(),
            offRoute: isOffRoute,
            speedLimitKmh: signs.0,
            inResidentialZone: signs.1,
            nextSpeedLimitKmh: nextSign.0,
            nextSpeedLimitDistanceMeters: nextSign.1,
            nextCameraDistanceMeters: nextCam.0,
            nextCameraType: nextCam.1,
            nextCameraSpeedKmh: nextCam.2,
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
            maneuver: displayManeuver,
            distanceText: isArrived ? "Đã đến" : ((isWrongWay && !noUturnRoad) ? "NGAY" : GeoMath.formatDistanceCompact(displayDistToTurn)),
            shortLabel: isArrived ? "Bạn đã đến nơi" : displayShortLabel,
            streetName: displayStreetName,
            remainingText: GeoMath.formatDistanceCompact(remainingTotal),
            etaText: etaStr,
            progress: progress
        )

        handleVoiceAndHapticAlerts(
            stepIdx: currentStepIdx,
            distToTurn: displayDistToTurn,
            maneuver: displayManeuver,
            shortLabel: displayShortLabel,
            streetName: displayStreetName,
            speedKmh: speedKmh,
            speedLimit: signs.0,
            nextSpeedLimit: nextSign.0,
            nextSpeedDist: nextSign.1,
            inResidential: signs.1,
            camDist: nextCam.0,
            camType: nextCam.1,
            camSpeed: nextCam.2,
            isOffRoute: isOffRoute,
            isArrived: isArrived
        )
        renderAndOptionallySend(frame: frame, shouldSend: decision.shouldSend || stepChanged, fullRefresh: decision.fullRefresh, reason: wrongWayChanged ? (isWrongWay ? (noUturnRoad ? "Đường 1 chiều/Cao tốc → Tìm lại đường" : "Đi ngược chiều → Quay đầu") : "Đã quay đúng hướng") : (stepChanged ? "Vừa qua lối rẽ" : decision.reason))

        let stoppedAtDest = isArrived || (currentStepIdx >= activeSteps.count - 1 && distToTurn <= 30 && speedKmh <= 3)
        if stoppedAtDest {
            if let finalDest = pendingFinalDestination {
                let wpName = activeWaypoint?.name ?? "điểm dừng"
                pendingFinalDestination = nil
                activeWaypoint = nil
                speakAndHaptic("Đã tới \(wpName). Tiếp tục đi tới \(finalDest.name)", haptic: .success)
                statusMessage = "Qua điểm dừng → Đang dẫn tới \(finalDest.name)"
                previewRoute(to: finalDest)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    self?.startActiveRouteReal()
                }
                return
            }
            recordTripHistoryIfNeeded(route: route, distanceMeters: tripDistMeters, durationSeconds: tripDurSec, avgSpeedKmh: tripAvgKmh, maxSpeedKmh: tripMaxSpeedKmh)
            if arrivedActionTask == nil {
                arrivedActionTask = Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    // Run B&W anti-ghosting flash 5s after arrival (NO hardwareFull 0x05 to avoid red panel fill)
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled, self.activeRoute != nil else { return }
                    var cleanFrame = self.frameState
                    cleanFrame.timeText = self.nowHHMM()
                    cleanFrame.batteryPercent = self.readBatteryPercent()
                    self.renderAndOptionallySend(frame: cleanFrame, shouldSend: true, fullRefresh: true, reason: "Đến nơi 5s → Nháy B&W xóa bóng mờ", hardwareFull: false)
                    if self.settings.autoClockOnArrive {
                        try? await Task.sleep(nanoseconds: 300_000_000_000)
                        guard !Task.isCancelled, self.activeRoute != nil else { return }
                        self.sendSmartStandbyClock(fullRefresh: false, bwClearRefresh: true)
                        self.lastRefreshReason = "Tổng kết hành trình 5p → Mặt đồng hồ thông minh (B/W)"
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
            trackBatteryDrainOnFrameSent(percent: frame.batteryPercent)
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
        let rawCourse = loc.course
        let speedMs = max(0.0, loc.speed)
        let acc = loc.horizontalAccuracy
        let speedKmh = max(0, Int((speedMs * 3.6).rounded()))
        let now = Date().timeIntervalSince1970
        Task { @MainActor in
            self.lastKnownLocation = pos
            self.lastSpeedMs = speedMs
            self.gpsAccuracyMeters = acc
            let bearing = self.resolveFusedBearing(pos: pos, rawCourse: rawCourse, speedMs: speedMs, accuracy: acc, now: now)
            if self.isNavigating && !self.isMockMode {
                self.processPositionUpdate(pos: pos, bearingDeg: bearing, speedKmh: speedKmh)
            } else if !self.isNavigating {
                self.frameState.currentPos = pos
                self.frameState.bearingDeg = bearing
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 && newHeading.headingAccuracy <= 65 else { return }
        let raw = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        guard raw >= 0 && raw <= 360 else { return }
        let now = Date().timeIntervalSince1970
        Task { @MainActor in
            if let prev = self.compassHeadingDeg {
                self.compassHeadingDeg = self.circularLerp(prev, raw, alpha: 0.30)
            } else {
                self.compassHeadingDeg = self.normalizeDeg(raw)
            }
            self.compassHeadingTime = now
            // Smoothly rotate arrow at standstill / slow speed using compass
            if !self.isMockMode && self.lastSpeedMs < 1.2, let cb = self.compassHeadingDeg {
                let diff = abs(self.shortestAngleDiff(self.lastValidBearingDeg, cb))
                if (!self.hasValidBearing || diff >= 6.0) && (now - self.lastCompassUiPushTime) >= 0.25 {
                    self.lastCompassUiPushTime = now
                    self.lastValidBearingDeg = cb
                    self.hasValidBearing = true
                    self.frameState.bearingDeg = cb
                }
            }
        }
    }

    // MARK: - v1.0.61 Features

    private func effectiveMinimapRadius(distToTurn: Int, maneuver: String, speedKmh: Int) -> Int {
        let base = min(max(settings.minimapRadiusMeters, 100), 5000)
        guard settings.smartZoomEnabled else { return base }
        let m = maneuver.uppercased()
        if (m.contains("ROUNDABOUT") || m.contains("ROTARY") || m.contains("UTURN")) && distToTurn <= 250 {
            return max(120, min(base, 180))
        }
        if distToTurn <= 120 { return max(140, min(base, 220)) }
        if distToTurn <= 250 { return max(180, min(base, 300)) }
        if distToTurn >= 700 && speedKmh >= 45 { return min(1500, max(base, base * 3 / 2)) }
        return base
    }

    private func handleVoiceAndHapticAlerts(
        stepIdx: Int,
        distToTurn: Int,
        maneuver: String,
        shortLabel: String,
        streetName: String,
        speedKmh: Int,
        speedLimit: Int?,
        nextSpeedLimit: Int?,
        nextSpeedDist: Int?,
        inResidential: Bool,
        camDist: Int?,
        camType: String?,
        camSpeed: Int?,
        isOffRoute: Bool,
        isArrived: Bool
    ) {
        guard settings.voiceAlertsEnabled || settings.vibrationAlertsEnabled else { return }
        let now = Date().timeIntervalSince1970
        flushPendingVoiceAlert(now: now)

        // P0: Khẩn cấp (Đến nơi, Tìm lại đường, Quá tốc độ, Camera phạt nguội)
        if isArrived {
            if settings.alertTurnsEnabled {
                let key = "arrived-\(activeRoute?.destinationName ?? "")"
                if lastSpokenStepKey != key {
                    lastSpokenStepKey = key
                    enqueueVoiceAlert(priority: 0, typeKey: "arrived", text: "Đã đến nơi", haptic: .success, isCriticalTurn: false, now: now)
                }
            }
            return
        }
        if isOffRoute && settings.alertTurnsEnabled && now - lastRerouteAlertAt >= 15 {
            lastRerouteAlertAt = now
            enqueueVoiceAlert(priority: 0, typeKey: "reroute", text: "Tìm lại đường", haptic: .warning, isCriticalTurn: false, now: now)
            return
        }
        if settings.alertOverspeedEnabled, let limit = speedLimit, limit > 0, speedKmh > limit + 3, now - lastSpeedAlertAt >= 12 {
            lastSpeedAlertAt = now
            enqueueVoiceAlert(priority: 0, typeKey: "overspeed", text: "Quá tốc độ \(limit)", haptic: .warning, isCriticalTurn: false, now: now)
        }
        if settings.alertTrafficCameraEnabled, let cd = camDist, cd >= 1 && cd <= 500 {
            let band = cd <= 250 ? 250 : 500
            let key = "\(camType ?? "cam")-\(camSpeed ?? 0)-\(band)"
            if lastSpokenCameraKey != key {
                lastSpokenCameraKey = key
                let text = (camSpeed ?? 0) > 0 ? "\(band) mét, camera \(camSpeed!)" : "\(band) mét, camera phạt nguội"
                enqueueVoiceAlert(priority: 0, typeKey: "camera", text: text, haptic: .warning, isCriticalTurn: false, now: now)
            }
        } else if camDist == nil || (camDist ?? 0) > 600 {
            lastSpokenCameraKey = ""
        }

        // P1: Dẫn đường (không bị P2/P3 nuốt mất)
        if settings.alertTurnsEnabled {
            let roadClean = streetName.trimmingCharacters(in: .whitespacesAndNewlines)
            if distToTurn <= 35 {
                let key = "now-\(stepIdx)"
                if lastSpokenStepKey != key {
                    lastSpokenStepKey = key
                    let phrase = roadClean.isEmpty ? shortLabel : "\(shortLabel) \(roadClean)"
                    enqueueVoiceAlert(priority: 1, typeKey: "turn", text: phrase, haptic: .warning, isCriticalTurn: true, now: now)
                }
            } else if distToTurn <= 160 && distToTurn >= 80 {
                let key = "soon-\(stepIdx)"
                if lastSpokenStepKey != key {
                    lastSpokenStepKey = key
                    let rounded = max(50, (distToTurn / 10) * 10)
                    let phrase = roadClean.isEmpty ? "\(rounded) mét, \(shortLabel)" : "\(rounded) mét, \(shortLabel) vào \(roadClean)"
                    enqueueVoiceAlert(priority: 1, typeKey: "turn", text: phrase, haptic: .success, isCriticalTurn: distToTurn < 50, now: now)
                }
            }
        }

        // P2: Biển báo tốc độ (lọc nhiễu >= 2.5s, cooldown 15s)
        if settings.alertNextSpeedLimitEnabled, let nextLim = nextSpeedLimit, nextLim > 0, let nd = nextSpeedDist, nd >= 1 && nd <= 250, nextLim != speedLimit {
            let key = "next-\(nextLim)-\(stepIdx)"
            if lastSpokenNextSpeedKey != key && now - lastSpokenNextSpeedAt >= 15 {
                lastSpokenNextSpeedKey = key
                lastSpokenNextSpeedAt = now
                enqueueVoiceAlert(priority: 2, typeKey: "next_speed", text: "Sắp đến \(nextLim)", haptic: .warning, isCriticalTurn: false, now: now)
            }
        }
        if settings.alertCurrentSpeedLimitEnabled, let limit = speedLimit, limit > 0 {
            if candidateSpeedLimit != limit {
                candidateSpeedLimit = limit
                candidateSpeedLimitSince = now
            } else if now - candidateSpeedLimitSince >= 2.5 {
                let sameAsLast = (limit == lastSpokenSpeedLimit)
                if !sameAsLast && now - lastSpokenSpeedLimitAt >= 15 {
                    lastSpokenSpeedLimit = limit
                    lastSpokenSpeedLimitAt = now
                    enqueueVoiceAlert(priority: 2, typeKey: "speed_limit", text: "Giới hạn \(limit)", haptic: .success, isCriticalTurn: false, now: now)
                }
            }
        } else {
            candidateSpeedLimit = nil
            candidateSpeedLimitSince = 0
        }

        // P3: Vùng khu đông dân cư (ổn định >= 5s, cooldown 30s)
        if settings.alertResidentialEnabled {
            if lastSpokenResidentialState == nil {
                lastSpokenResidentialState = inResidential
                candidateResidentialState = inResidential
                candidateResidentialSince = now
            } else if candidateResidentialState != inResidential {
                candidateResidentialState = inResidential
                candidateResidentialSince = now
            } else if lastSpokenResidentialState != inResidential && now - candidateResidentialSince >= 5.0 && now - lastSpokenResidentialAt >= 30 {
                lastSpokenResidentialState = inResidential
                lastSpokenResidentialAt = now
                enqueueVoiceAlert(priority: 3, typeKey: "residential", text: inResidential ? "Khu đông dân cư" : "Hết đông dân cư", haptic: .warning, isCriticalTurn: false, now: now)
            }
        }
    }

    private func enqueueVoiceAlert(priority: Int, typeKey: String, text: String, haptic: UINotificationFeedbackGenerator.FeedbackType, isCriticalTurn: Bool, now: TimeInterval) {
        let isSpeaking = voiceActiveStartedAt > 0 && (now - voiceActiveStartedAt) < Self.voiceMaxSpeakSeconds
        if voiceActiveStartedAt > 0 && !isSpeaking {
            voiceLastFinishedAt = now
            voiceLastFinishedTypeKey = voiceActiveTypeKey
            voiceActiveStartedAt = 0
            voiceActivePriority = Int.max
            voiceActiveCriticalTurn = false
        }

        if isSpeaking {
            let canInterrupt = (priority == 0 && (voiceActivePriority >= 2 || (voiceActivePriority == 1 && !voiceActiveCriticalTurn))) ||
                (priority == 1 && voiceActivePriority >= 2)
            if canInterrupt {
                voicePendingAlert = nil
                speakNow(priority: priority, typeKey: typeKey, text: text, haptic: haptic, isCriticalTurn: isCriticalTurn, now: now)
                return
            }
            if priority >= 3 && (voiceActivePriority <= 2 || (voicePendingAlert?.priority ?? 99) <= 2) { return }
            if priority >= 2 && (voiceActivePriority <= 1 || (voicePendingAlert?.priority ?? 99) <= 1) { return }
            if voicePendingAlert == nil || priority <= voicePendingAlert!.priority {
                voicePendingAlert = PendingVoiceAlert(priority: priority, typeKey: typeKey, text: text, haptic: haptic, isCriticalTurn: isCriticalTurn, enqueuedAt: now)
                scheduleVoiceDrain(delaySeconds: Self.voiceGapSeconds)
            }
            return
        }

        let minGap = (typeKey != voiceLastFinishedTypeKey) ? Self.voiceGapSeconds : Self.voiceSameTypeGapSeconds
        let elapsed = now - voiceLastFinishedAt
        if voiceLastFinishedAt > 0 && elapsed < minGap {
            if voicePendingAlert == nil || priority <= voicePendingAlert!.priority {
                voicePendingAlert = PendingVoiceAlert(priority: priority, typeKey: typeKey, text: text, haptic: haptic, isCriticalTurn: isCriticalTurn, enqueuedAt: now)
                scheduleVoiceDrain(delaySeconds: max(0.25, minGap - elapsed))
            }
            return
        }

        speakNow(priority: priority, typeKey: typeKey, text: text, haptic: haptic, isCriticalTurn: isCriticalTurn, now: now)
    }

    private func flushPendingVoiceAlert(now: TimeInterval) {
        guard let pending = voicePendingAlert else { return }
        if now - pending.enqueuedAt > Self.voiceTtlSeconds {
            voicePendingAlert = nil
            return
        }
        let isSpeaking = voiceActiveStartedAt > 0 && (now - voiceActiveStartedAt) < Self.voiceMaxSpeakSeconds
        if isSpeaking { return }
        let minGap = (pending.typeKey != voiceLastFinishedTypeKey) ? Self.voiceGapSeconds : Self.voiceSameTypeGapSeconds
        let elapsed = now - voiceLastFinishedAt
        if voiceLastFinishedAt > 0 && elapsed < minGap {
            scheduleVoiceDrain(delaySeconds: max(0.25, minGap - elapsed))
            return
        }
        voicePendingAlert = nil
        speakNow(priority: pending.priority, typeKey: pending.typeKey, text: pending.text, haptic: pending.haptic, isCriticalTurn: pending.isCriticalTurn, now: now)
    }

    private func scheduleVoiceDrain(delaySeconds: TimeInterval) {
        voiceDrainTask?.cancel()
        let clamped = min(max(delaySeconds, 0.2), Self.voiceTtlSeconds + 0.2)
        voiceDrainTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
            guard let self = self, !Task.isCancelled else { return }
            self.flushPendingVoiceAlert(now: Date().timeIntervalSince1970)
        }
    }

    private func speakNow(priority: Int, typeKey: String, text: String, haptic: UINotificationFeedbackGenerator.FeedbackType, isCriticalTurn: Bool, now: TimeInterval) {
        voiceActivePriority = priority
        voiceActiveTypeKey = typeKey
        voiceActiveCriticalTurn = isCriticalTurn
        voiceActiveStartedAt = now
        speakAndHaptic(text, haptic: haptic)
    }

    private func speakAndHaptic(_ text: String, haptic: UINotificationFeedbackGenerator.FeedbackType) {
        if settings.vibrationAlertsEnabled {
            let gen = UINotificationFeedbackGenerator()
            gen.notificationOccurred(haptic)
        }
        if settings.voiceAlertsEnabled {
            if !speechDelegateBound {
                speechDelegateBound = true
                speechDelegate.onFinished = { [weak self] in
                    guard let self = self else { return }
                    let now = Date().timeIntervalSince1970
                    self.voiceLastFinishedAt = now
                    self.voiceLastFinishedTypeKey = self.voiceActiveTypeKey
                    self.voiceActiveStartedAt = 0
                    self.voiceActivePriority = Int.max
                    self.voiceActiveCriticalTurn = false
                    if self.voicePendingAlert != nil {
                        self.scheduleVoiceDrain(delaySeconds: Self.voiceGapSeconds)
                    }
                }
                speechSynthesizer.delegate = speechDelegate
            }
            if speechSynthesizer.isSpeaking {
                speechSynthesizer.stopSpeaking(at: .immediate)
            }
            let utt = AVSpeechUtterance(string: text)
            utt.voice = AVSpeechSynthesisVoice(language: "vi-VN")
            utt.rate = 0.50
            speechSynthesizer.speak(utt)
        } else {
            voiceActiveStartedAt = 0
            voiceActivePriority = Int.max
            voiceActiveCriticalTurn = false
        }
    }

    private func observeBleQuickConnect() {
        bleSub = ble.$isConnected
            .receive(on: DispatchQueue.main)
            .sink { [weak self] connected in
                guard let self = self else { return }
                if connected && !self.wasBleConnected && !self.isNavigating {
                    if self.activeRoute == nil {
                        self.sendSmartStandbyClock(fullRefresh: false, bwClearRefresh: true)
                        self.lastRefreshReason = "Mở app / kết nối thẻ → Mặt đồng hồ thông minh (B/W)"
                    }
                    self.lastBleDisconnectedAt = 0
                    self.updateQuickConnectSuggestion()
                }
                if !connected {
                    if self.wasBleConnected {
                        self.lastBleDisconnectedAt = Date().timeIntervalSince1970
                    }
                    self.quickConnectSuggestion = nil
                }
                self.wasBleConnected = connected
            }
    }

    private func updateQuickConnectSuggestion() {
        let hour = Calendar.current.component(.hour, from: Date())
        let preferCat = (hour >= 5 && hour < 16) ? "work" : "home"
        let altCat = (preferCat == "work") ? "home" : "work"
        if let hit = savedPlaces.first(where: { $0.category == preferCat }) ?? savedPlaces.first(where: { $0.category == altCat }) {
            quickConnectSuggestion = hit
        }
    }

    func acceptQuickConnectSuggestion() {
        guard let sp = quickConnectSuggestion else { return }
        quickConnectSuggestion = nil
        let p = PlaceResult(name: sp.name, address: sp.address, lat: sp.lat, lng: sp.lng, placeId: "")
        previewRoute(to: p)
    }

    func dismissQuickConnectSuggestion() {
        quickConnectSuggestion = nil
    }

    func setWaypoint(_ place: PlaceResult) {
        guard let currentRoute = activeRoute, let finalPt = currentRoute.polyline.last else {
            previewRoute(to: place)
            return
        }
        pendingFinalDestination = PlaceResult(name: currentRoute.destinationName, address: "", lat: finalPt.lat, lng: finalPt.lng, placeId: "")
        activeWaypoint = place
        statusMessage = "Đã thêm điểm dừng: \(place.name)"
        previewRoute(to: place)
    }

    func clearWaypoint() {
        let finalDest = pendingFinalDestination
        activeWaypoint = nil
        pendingFinalDestination = nil
        if let d = finalDest {
            previewRoute(to: d)
        }
    }

    private func loadTripHistoryAndBatteryStats() {
        if let data = UserDefaults.standard.data(forKey: Self.tripHistoryKey),
           let decoded = try? JSONDecoder().decode([TripRecord].self, from: data) {
            tripHistory = decoded
        }
        if let dict = UserDefaults.standard.dictionary(forKey: Self.batteryStatsKey) {
            batteryLastPercent = dict["lastPct"] as? Int ?? -1
            batteryFramesSinceRef = dict["frames"] as? Int ?? 0
            batteryFramesPerPercent = dict["fpp"] as? Double ?? 0
        }
    }

    private func recordTripHistoryIfNeeded(route: NavRoute, distanceMeters: Int, durationSeconds: Int, avgSpeedKmh: Int, maxSpeedKmh: Int) {
        guard settings.tripHistoryEnabled else { return }
        let key = "\(route.destinationName)-\(tripStartTimeText)"
        guard !key.isEmpty, lastRecordedTripKey != key, distanceMeters >= 50 else { return }
        lastRecordedTripKey = key
        let df = DateFormatter()
        df.dateFormat = "dd/MM"
        let endPt = route.polyline.last ?? lastKnownLocation
        let rec = TripRecord(
            startedAtText: tripStartTimeText.isEmpty ? nowHHMM() : tripStartTimeText,
            endedAtText: tripEndTimeText.isEmpty ? nowHHMM() : tripEndTimeText,
            dateText: df.string(from: Date()),
            startLabel: "Vị trí xuất phát",
            endLabel: route.destinationName,
            destLat: endPt.lat,
            destLng: endPt.lng,
            distanceMeters: distanceMeters,
            durationSeconds: max(1, durationSeconds),
            avgSpeedKmh: avgSpeedKmh,
            maxSpeedKmh: maxSpeedKmh,
            travelMode: settings.travelMode
        )
        tripHistory.insert(rec, at: 0)
        if tripHistory.count > 50 { tripHistory = Array(tripHistory.prefix(50)) }
        if let data = try? JSONEncoder().encode(tripHistory) {
            UserDefaults.standard.set(data, forKey: Self.tripHistoryKey)
        }
    }

    func deleteTripRecord(id: String) {
        tripHistory.removeAll { $0.id == id }
        if let data = try? JSONEncoder().encode(tripHistory) {
            UserDefaults.standard.set(data, forKey: Self.tripHistoryKey)
        }
    }

    func clearTripHistory() {
        tripHistory.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.tripHistoryKey)
    }

    func replayTrip(_ trip: TripRecord) {
        let p = PlaceResult(name: trip.endLabel, address: "", lat: trip.destLat, lng: trip.destLng, placeId: "")
        previewRoute(to: p)
    }

    private func trackBatteryDrainOnFrameSent(percent: Int) {
        guard percent > 0 && percent <= 100 else { return }
        if batteryLastPercent <= 0 || percent > batteryLastPercent + 5 {
            batteryLastPercent = percent
            batteryFramesSinceRef = 1
            if percent > 25 { batteryWarnedLow = false; batteryLowAlertText = nil }
        } else if percent < batteryLastPercent {
            let deltaPct = batteryLastPercent - percent
            if batteryFramesSinceRef >= 1 {
                let sample = Double(batteryFramesSinceRef) / Double(max(1, deltaPct))
                batteryFramesPerPercent = batteryFramesPerPercent > 0 ? (batteryFramesPerPercent * 0.7 + sample * 0.3) : sample
            }
            batteryLastPercent = percent
            batteryFramesSinceRef = 1
        } else {
            batteryFramesSinceRef += 1
        }
        UserDefaults.standard.set([
            "lastPct": batteryLastPercent,
            "frames": batteryFramesSinceRef,
            "fpp": batteryFramesPerPercent
        ], forKey: Self.batteryStatsKey)
        if percent <= 20 && !batteryWarnedLow {
            batteryWarnedLow = true
            batteryLowAlertText = "Pin thẻ còn \(percent)% — nên sạc sớm"
        }
    }

    func batteryStatsSummary() -> String {
        guard let pct = ble.batteryPercent else {
            return "Pin thẻ: --% (FW chưa phát 0x180F)"
        }
        if batteryFramesPerPercent > 0 {
            let est = Int(Double(max(0, pct)) * batteryFramesPerPercent)
            return "Pin thẻ: \(pct)% · ~\(String(format: "%.1f", batteryFramesPerPercent)) khung/% · còn ~\(est) khung"
        }
        return "Pin thẻ: \(pct)% · Đang đo hao pin (\(batteryFramesSinceRef) khung)"
    }

    private static func metSymbolToWmo(_ symbol: String) -> Int {
        let s = symbol.lowercased()
        if s.contains("thunder") { return 95 }
        if s.contains("heavyrain") || s.contains("rainshowers") { return 80 }
        if s.contains("rain") || s.contains("sleet") { return 61 }
        if s.contains("drizzle") { return 51 }
        if s.contains("snow") { return 71 }
        if s.contains("fog") { return 45 }
        if s.contains("cloudy") { return 3 }
        if s.contains("partlycloudy") || s.contains("fair") { return 2 }
        return 0
    }

    private static func wwoCodeToWmo(_ code: Int) -> Int {
        switch code {
        case 113: return 0
        case 116: return 2
        case 119, 122: return 3
        case 143, 248, 260: return 45
        case 176, 263, 266, 281, 284: return 51
        case 293, 296, 299, 302, 305, 308, 311, 314: return 61
        case 353, 356, 359: return 80
        case 200, 386, 389, 392, 395: return 95
        case 179, 182, 185, 227, 230, 317, 320, 323, 326, 329, 332, 335, 338: return 71
        default: return 2
        }
    }

    private func fetchData(urlStr: String) async -> Data? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 7)
        req.setValue("EinkNav/1.1 (https://trisanghy.github.io)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return nil }
        return data
    }

    private func fetchOpenMeteo(pos: LatLng, now: TimeInterval, locName: String) async -> WeatherSnapshot? {
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(pos.lat)&longitude=\(pos.lng)&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code&hourly=temperature_2m,weather_code,precipitation_probability&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=8"
        guard let data = await fetchData(urlStr: urlStr),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = obj["current"] as? [String: Any],
              let temp = cur["temperature_2m"] as? Double else { return nil }
        let code = (cur["weather_code"] as? Int) ?? 0
        let hum = (cur["relative_humidity_2m"] as? Int) ?? Int((cur["relative_humidity_2m"] as? Double ?? 0).rounded())
        let wind = Int((cur["wind_speed_10m"] as? Double ?? 0).rounded())
        var hourlyItems: [HourlyForecastItem] = []
        if let hObj = obj["hourly"] as? [String: Any],
           let times = hObj["time"] as? [String],
           let temps = hObj["temperature_2m"] as? [Double],
           let codes = hObj["weather_code"] as? [Int],
           let probs = hObj["precipitation_probability"] as? [Int] {
            var idx = Calendar.current.component(.hour, from: Date()) + 1
            while idx < times.count && idx < temps.count && idx < codes.count && idx < probs.count && hourlyItems.count < 6 {
                let ts = times[idx]
                let hr: String
                if ts.count >= 13 {
                    let sIdx = ts.index(ts.startIndex, offsetBy: 11)
                    let eIdx = ts.index(ts.startIndex, offsetBy: 13)
                    hr = String(ts[sIdx..<eIdx]) + "h"
                } else {
                    hr = "\(idx % 24)h"
                }
                hourlyItems.append(HourlyForecastItem(hourLabel: hr, tempC: Int(temps[idx].rounded()), weatherCode: codes[idx], precipProb: probs[idx]))
                idx += 2
            }
        }
        var dailyItems: [DailyForecastItem] = []
        if let dObj = obj["daily"] as? [String: Any],
           let times = dObj["time"] as? [String],
           let codes = dObj["weather_code"] as? [Int],
           let maxs = dObj["temperature_2m_max"] as? [Double],
           let mins = dObj["temperature_2m_min"] as? [Double] {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            for i in 0..<min(7, min(times.count, min(codes.count, min(maxs.count, mins.count)))) {
                let dateObj = df.date(from: times[i]) ?? Date()
                let c = Calendar.current
                let wd = c.component(.weekday, from: dateObj)
                let dayLbl: String = {
                    switch wd {
                    case 2: return "T2"
                    case 3: return "T3"
                    case 4: return "T4"
                    case 5: return "T5"
                    case 6: return "T6"
                    case 7: return "T7"
                    default: return "CN"
                    }
                }()
                let dateLbl = String(format: "%02d/%d", c.component(.day, from: dateObj), c.component(.month, from: dateObj))
                dailyItems.append(DailyForecastItem(
                    dayLabel: dayLbl,
                    dateLabel: dateLbl,
                    isWeekend: (wd == 1 || wd == 7),
                    weatherCode: codes[i],
                    highC: Int(maxs[i].rounded()),
                    lowC: Int(mins[i].rounded())
                ))
            }
        }
        return WeatherSnapshot(
            tempC: temp,
            weatherCode: code,
            label: Self.weatherCodeToVietnamese(code),
            fetchedAt: now,
            humidityPercent: hum,
            windKmh: wind,
            locationName: locName,
            hourly: hourlyItems,
            daily: dailyItems
        )
    }

    private func fetchMetNorway(pos: LatLng, now: TimeInterval, locName: String) async -> WeatherSnapshot? {
        let urlStr = String(format: "https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=%.4f&lon=%.4f", pos.lat, pos.lng)
        guard let data = await fetchData(urlStr: urlStr),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let props = obj["properties"] as? [String: Any],
              let series = props["timeseries"] as? [[String: Any]],
              let first = series.first,
              let fData = first["data"] as? [String: Any],
              let inst = (fData["instant"] as? [String: Any])?["details"] as? [String: Any],
              let temp = inst["air_temperature"] as? Double else { return nil }
        let hum = Int((inst["relative_humidity"] as? Double ?? 0).rounded())
        let wind = Int(((inst["wind_speed"] as? Double ?? 0) * 3.6).rounded())
        let sym = (((fData["next_1_hours"] as? [String: Any])?["summary"] as? [String: Any])?["symbol_code"] as? String)
            ?? (((fData["next_6_hours"] as? [String: Any])?["summary"] as? [String: Any])?["symbol_code"] as? String)
            ?? "partlycloudy_day"
        let code = Self.metSymbolToWmo(sym)
        let iso = ISO8601DateFormatter()
        let hrDf = DateFormatter(); hrDf.dateFormat = "HH"
        let dkDf = DateFormatter(); dkDf.dateFormat = "yyyy-MM-dd"
        var hourlyItems: [HourlyForecastItem] = []
        var dayOrder: [String] = []
        var dayBuckets: [String: [(Double, Int)]] = [:]
        for (i, item) in series.enumerated() {
            guard let ts = item["time"] as? String,
                  let dObj = iso.date(from: ts),
                  let iData = item["data"] as? [String: Any],
                  let t = ((iData["instant"] as? [String: Any])?["details"] as? [String: Any])?["air_temperature"] as? Double else { continue }
            let iSym = (((iData["next_1_hours"] as? [String: Any])?["summary"] as? [String: Any])?["symbol_code"] as? String)
                ?? (((iData["next_6_hours"] as? [String: Any])?["summary"] as? [String: Any])?["symbol_code"] as? String)
                ?? sym
            let cVal = Self.metSymbolToWmo(iSym)
            if i >= 1 && i <= 12 && i % 2 == 1 && hourlyItems.count < 6 {
                hourlyItems.append(HourlyForecastItem(hourLabel: hrDf.string(from: dObj) + "h", tempC: Int(t.rounded()), weatherCode: cVal, precipProb: 0))
            }
            let dk = dkDf.string(from: dObj)
            if dayBuckets[dk] == nil { dayOrder.append(dk); dayBuckets[dk] = [] }
            dayBuckets[dk]?.append((t, cVal))
        }
        var dailyItems: [DailyForecastItem] = []
        for dk in dayOrder.prefix(7) {
            guard let list = dayBuckets[dk], !list.isEmpty, let dateObj = dkDf.date(from: dk) else { continue }
            let c = Calendar.current
            let wd = c.component(.weekday, from: dateObj)
            let dayLbl: String = {
                switch wd {
                case 2: return "T2"
                case 3: return "T3"
                case 4: return "T4"
                case 5: return "T5"
                case 6: return "T6"
                case 7: return "T7"
                default: return "CN"
                }
            }()
            let dateLbl = String(format: "%02d/%d", c.component(.day, from: dateObj), c.component(.month, from: dateObj))
            let hi = Int((list.map { $0.0 }.max() ?? temp).rounded())
            let lo = Int((list.map { $0.0 }.min() ?? temp).rounded())
            let midCode = list[list.count / 2].1
            dailyItems.append(DailyForecastItem(dayLabel: dayLbl, dateLabel: dateLbl, isWeekend: (wd == 1 || wd == 7), weatherCode: midCode, highC: hi, lowC: lo))
        }
        return WeatherSnapshot(tempC: temp, weatherCode: code, label: Self.weatherCodeToVietnamese(code), fetchedAt: now, humidityPercent: hum, windKmh: wind, locationName: locName, hourly: hourlyItems, daily: dailyItems)
    }

    private func fetchWttr(pos: LatLng, now: TimeInterval, locName: String) async -> WeatherSnapshot? {
        let urlStr = String(format: "https://wttr.in/%.4f,%.4f?format=j1", pos.lat, pos.lng)
        guard let data = await fetchData(urlStr: urlStr),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let curArr = obj["current_condition"] as? [[String: Any]],
              let cur = curArr.first,
              let temp = Double((cur["temp_C"] as? String) ?? "") else { return nil }
        let code = Self.wwoCodeToWmo(Int((cur["weatherCode"] as? String) ?? "") ?? 116)
        let hum = Int((cur["humidity"] as? String) ?? "") ?? 0
        let wind = Int((cur["windspeedKmph"] as? String) ?? "") ?? 0
        var hourlyItems: [HourlyForecastItem] = []
        var dailyItems: [DailyForecastItem] = []
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        if let wArr = obj["weather"] as? [[String: Any]] {
            for (i, w) in wArr.prefix(7).enumerated() {
                let dateObj = df.date(from: (w["date"] as? String) ?? "") ?? Date()
                let c = Calendar.current
                let wd = c.component(.weekday, from: dateObj)
                let dayLbl: String = {
                    switch wd {
                    case 2: return "T2"
                    case 3: return "T3"
                    case 4: return "T4"
                    case 5: return "T5"
                    case 6: return "T6"
                    case 7: return "T7"
                    default: return "CN"
                    }
                }()
                let dateLbl = String(format: "%02d/%d", c.component(.day, from: dateObj), c.component(.month, from: dateObj))
                let hi = Int((w["maxtempC"] as? String) ?? "") ?? Int(temp.rounded())
                let lo = Int((w["mintempC"] as? String) ?? "") ?? Int(temp.rounded())
                let hrs = w["hourly"] as? [[String: Any]] ?? []
                let midWwo = hrs.isEmpty ? 116 : (Int((hrs[hrs.count / 2]["weatherCode"] as? String) ?? "") ?? 116)
                dailyItems.append(DailyForecastItem(dayLabel: dayLbl, dateLabel: dateLbl, isWeekend: (wd == 1 || wd == 7), weatherCode: Self.wwoCodeToWmo(midWwo), highC: hi, lowC: lo))
                if i == 0 {
                    for h in hrs.prefix(6) {
                        let hrInt = (Int((h["time"] as? String) ?? "") ?? 0) / 100
                        hourlyItems.append(HourlyForecastItem(
                            hourLabel: String(format: "%02dh", hrInt),
                            tempC: Int((h["tempC"] as? String) ?? "") ?? Int(temp.rounded()),
                            weatherCode: Self.wwoCodeToWmo(Int((h["weatherCode"] as? String) ?? "") ?? 116),
                            precipProb: Int((h["chanceofrain"] as? String) ?? "") ?? 0
                        ))
                    }
                }
            }
        }
        return WeatherSnapshot(tempC: temp, weatherCode: code, label: Self.weatherCodeToVietnamese(code), fetchedAt: now, humidityPercent: hum, windKmh: wind, locationName: locName, hourly: hourlyItems, daily: dailyItems)
    }

    private func reverseGeocodeNominatim(pos: LatLng) async -> String {
        guard let url = URL(string: "https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=\(pos.lat)&lon=\(pos.lng)&zoom=18&addressdetails=1&accept-language=vi") else { return "" }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("EinkNav/1.1.60 (https://github.com/trisanghy/trisanghy.github.io)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let code = (resp as? HTTPURLResponse)?.statusCode,
              (200...299).contains(code),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let addr = root["address"] as? [String: Any] else { return "" }
        let cleanAdmin: (String?) -> String = { raw in
            guard let s = raw else { return "" }
            return s
                .replacingOccurrences(of: "Tỉnh ", with: "")
                .replacingOccurrences(of: "Thành phố ", with: "")
                .replacingOccurrences(of: "TP. ", with: "")
                .replacingOccurrences(of: "Quận ", with: "")
                .replacingOccurrences(of: "Huyện ", with: "")
                .replacingOccurrences(of: "Thị xã ", with: "")
                .replacingOccurrences(of: "Xã ", with: "")
                .replacingOccurrences(of: "Phường ", with: "")
                .replacingOccurrences(of: "Thị trấn ", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        var seen = Set<String>()
        var parts: [String] = []
        for k in ["road", "hamlet", "village", "neighbourhood", "quarter", "suburb", "residential", "town", "city_district", "county", "city", "state"] {
            let v = cleanAdmin(addr[k] as? String)
            if !v.isEmpty && Int(v) == nil && seen.insert(v.lowercased()).inserted {
                parts.append(v)
            }
        }
        return parts.joined(separator: ", ")
    }

    private func reverseGeocodeBigDataCloud(pos: LatLng) async -> String {
        guard let url = URL(string: "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=\(pos.lat)&longitude=\(pos.lng)&localityLanguage=vi") else { return "" }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("EinkNav/1.1.59", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let code = (resp as? HTTPURLResponse)?.statusCode,
              (200...299).contains(code),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        let cleanAdmin: (String?) -> String = { raw in
            guard let s = raw else { return "" }
            return s
                .replacingOccurrences(of: "Tỉnh ", with: "")
                .replacingOccurrences(of: "Thành phố ", with: "")
                .replacingOccurrences(of: "TP. ", with: "")
                .replacingOccurrences(of: "Quận ", with: "")
                .replacingOccurrences(of: "Huyện ", with: "")
                .replacingOccurrences(of: "Thị xã ", with: "")
                .replacingOccurrences(of: "Xã ", with: "")
                .replacingOccurrences(of: "Phường ", with: "")
                .replacingOccurrences(of: "Thị trấn ", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        var seen = Set<String>()
        var parts: [String] = []
        func addPart(_ raw: String?) {
            let v = cleanAdmin(raw)
            let low = v.lowercased()
            if !v.isEmpty && low != "việt nam" && low != "vietnam" && Int(v) == nil && seen.insert(low).inserted {
                parts.append(v)
            }
        }
        addPart(root["locality"] as? String)
        if let info = root["localityInfo"] as? [String: Any],
           let adminArr = info["administrative"] as? [[String: Any]] {
            let sorted = adminArr
                .compactMap { item -> (Int, String)? in
                    let lvl = (item["adminLevel"] as? Int) ?? 0
                    let nm = (item["name"] as? String) ?? ""
                    return (lvl >= 4 && !nm.isEmpty) ? (lvl, nm) : nil
                }
                .sorted { $0.0 > $1.0 }
            for (_, nm) in sorted { addPart(nm) }
        }
        addPart(root["city"] as? String)
        addPart(root["principalSubdivision"] as? String)
        return parts.joined(separator: ", ")
    }

    private func reverseGeocodeShort(pos: LatLng, fallback: String) async -> String {
        var candidates: [String] = []
        if let pm = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: pos.lat, longitude: pos.lng)).first {
            let cleanAdmin: (String?) -> String = { raw in
                guard let s = raw else { return "" }
                return s
                    .replacingOccurrences(of: "Tỉnh ", with: "")
                    .replacingOccurrences(of: "Thành phố ", with: "")
                    .replacingOccurrences(of: "TP. ", with: "")
                    .replacingOccurrences(of: "Quận ", with: "")
                    .replacingOccurrences(of: "Huyện ", with: "")
                    .replacingOccurrences(of: "Thị xã ", with: "")
                    .replacingOccurrences(of: "Xã ", with: "")
                    .replacingOccurrences(of: "Phường ", with: "")
                    .replacingOccurrences(of: "Thị trấn ", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
            var seen = Set<String>()
            var parts: [String] = []
            for raw in [pm.thoroughfare, pm.subLocality, pm.locality, pm.subAdministrativeArea, pm.administrativeArea] {
                let v = cleanAdmin(raw)
                if !v.isEmpty && Int(v) == nil && seen.insert(v.lowercased()).inserted {
                    parts.append(v)
                }
            }
            let joined = parts.joined(separator: ", ")
            if !joined.isEmpty { candidates.append(joined) }
        }
        let score: (String) -> Int = { s in s.filter { $0 == "," }.count * 100 + s.count }
        if let best = candidates.max(by: { score($0) < score($1) }), best.filter({ $0 == "," }).count >= 2 {
            return best
        }
        let nom = await reverseGeocodeNominatim(pos: pos)
        if !nom.isEmpty { candidates.append(nom) }
        if let best = candidates.max(by: { score($0) < score($1) }), best.filter({ $0 == "," }).count >= 2 {
            return best
        }
        let bdc = await reverseGeocodeBigDataCloud(pos: pos)
        if !bdc.isEmpty { candidates.append(bdc) }
        return candidates.max(by: { score($0) < score($1) }) ?? fallback
    }

    func fetchWeatherIfNeeded(at pos: LatLng, force: Bool = false) async {
        let now = Date().timeIntervalSince1970
        let existingLoc = weatherSnapshot?.locationName ?? ""
        let missingLists = (weatherSnapshot?.hourly.isEmpty ?? true) || (weatherSnapshot?.daily.isEmpty ?? true)
        if !force, !missingLists, let cached = weatherSnapshot, now - cached.fetchedAt < 1800 {
            if existingLoc.filter({ $0 == "," }).count < 2 {
                let refined = await reverseGeocodeShort(pos: pos, fallback: existingLoc)
                if !refined.isEmpty && refined != existingLoc {
                    self.weatherSnapshot = WeatherSnapshot(
                        tempC: cached.tempC, weatherCode: cached.weatherCode, label: cached.label,
                        fetchedAt: cached.fetchedAt, humidityPercent: cached.humidityPercent, windKmh: cached.windKmh,
                        locationName: refined, hourly: cached.hourly, daily: cached.daily
                    )
                }
            }
            return
        }
        var snap: WeatherSnapshot? = nil
        var source = ""
        if let om = await fetchOpenMeteo(pos: pos, now: now, locName: existingLoc) {
            snap = om; source = "Open-Meteo"
        } else if let mn = await fetchMetNorway(pos: pos, now: now, locName: existingLoc) {
            snap = mn; source = "MET Norway"
        } else if let wt = await fetchWttr(pos: pos, now: now, locName: existingLoc) {
            snap = wt; source = "wttr.in"
        }
        guard let finalSnap = snap else { return }
        let locName = await reverseGeocodeShort(pos: pos, fallback: existingLoc)
        cachedWeatherSource = source
        self.weatherSnapshot = WeatherSnapshot(
            tempC: finalSnap.tempC,
            weatherCode: finalSnap.weatherCode,
            label: finalSnap.label,
            fetchedAt: finalSnap.fetchedAt,
            humidityPercent: finalSnap.humidityPercent,
            windKmh: finalSnap.windKmh,
            locationName: locName,
            hourly: finalSnap.hourly,
            daily: finalSnap.daily
        )
    }

    private static func weatherCodeToVietnamese(_ code: Int) -> String {
        switch code {
        case 0: return "Trời quang"
        case 1, 2: return "Ít mây"
        case 3: return "Nhiều mây"
        case 45, 48: return "Sương mù"
        case 51...57: return "Mưa phùn"
        case 61...67: return "Có mưa"
        case 71...77: return "Tuyết"
        case 80...82: return "Mưa rào"
        case 95...99: return "Có giông"
        default: return "Thời tiết"
        }
    }

    private func scheduleSmartClockMinuteTick() {
        smartClockTickTask?.cancel()
        smartClockTickTask = Task { @MainActor [weak self] in
            while let self = self, !Task.isCancelled, !self.isNavigating, self.activeRoute == nil, self.ble.isConnected {
                let sec = Calendar.current.component(.second, from: Date())
                let waitSec = max(1, min(61, 60 - sec))
                try? await Task.sleep(nanoseconds: UInt64(waitSec) * 1_000_000_000 + 350_000_000)
                guard !Task.isCancelled, !self.isNavigating, self.activeRoute == nil, self.ble.isConnected else { break }
                let hhmm = self.nowHHMM()
                if hhmm != self.smartClockLastMinute {
                    self.sendSmartStandbyClock(fullRefresh: false)
                }
            }
        }
    }

    func returnToNativeClock() {
        smartClockTickTask?.cancel()
        ble.returnToClockMode()
    }

    func sendSmartStandbyClock(fullRefresh: Bool = false, extraFastRefreshes: Int = 0, bwClearRefresh: Bool = false) {
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            self.renderAndPushSmartStandbyClock(fullRefresh: false, extraFastRefreshes: 0, bwClearRefresh: bwClearRefresh)
            await self.fetchWeatherIfNeeded(at: self.lastKnownLocation, force: false)
            self.renderAndPushSmartStandbyClock(fullRefresh: fullRefresh, extraFastRefreshes: extraFastRefreshes, bwClearRefresh: false)
        }
    }

    private func renderAndPushSmartStandbyClock(fullRefresh: Bool, extraFastRefreshes: Int = 0, bwClearRefresh: Bool = false) {
        let df = DateFormatter()
        df.dateFormat = "dd/MM"
        let dateStr = df.string(from: Date())
        let hhmm = nowHHMM()
        smartClockLastMinute = hhmm
        let tempStr = weatherSnapshot.map { "\(Int($0.tempC.rounded()))°C" } ?? ""
        let wLabel = weatherSnapshot?.label ?? ""
        let styleVal = settings.smartClockStyle
        let rendered = CpuMapRenderer.renderSmartClock(
            timeText: hhmm,
            dateText: dateStr,
            batteryPercent: readBatteryPercent(),
            weatherTempText: tempStr,
            weatherLabel: wLabel,
            style: styleVal,
            locationName: weatherSnapshot?.locationName ?? "",
            weather: weatherSnapshot
        )
        previewImage = rendered.cgImage
        let suffix = tempStr.isEmpty ? "" : " · \(tempStr)"
        let srcSuffix = cachedWeatherSource.isEmpty ? "" : " · \(cachedWeatherSource)"
        let modeLabel = fullRefresh ? "3 màu" : (bwClearRefresh ? "B&W (xoá bóng)" : "B&W nhanh")
        lastRefreshReason = "Mặt đồng hồ \(modeLabel) (\(hhmm) · \(dateStr)\(suffix)\(srcSuffix))"
        guard ble.isConnected else { return }
        let planes = EpdCodec.packRgbaToBwrPlanes(rgba: rendered.rgbaBytes, width: CpuMapRenderer.width, height: CpuMapRenderer.height, rotationDeg: settings.rotationDeg)
        if fullRefresh {
            ble.enqueueBwrFrame(bwPlane: planes.bw, redPlane: planes.red, renderMs: 12)
        } else {
            ble.enqueueBwFrame(planes.bw, fullRefresh: bwClearRefresh, renderMs: 12)
        }
        if !isNavigating && activeRoute == nil {
            scheduleSmartClockMinuteTick()
        }
    }

}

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
