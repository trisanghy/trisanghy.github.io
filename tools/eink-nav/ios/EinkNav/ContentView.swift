import SwiftUI
import MapKit

struct ContentView: View {
    @StateObject private var nav = NavigationController()
    @StateObject private var updater = SelfUpdater()
    @StateObject private var voice = VoiceSearchManager()
    @Environment(\.colorScheme) private var systemScheme

    @State private var searchQuery = ""
    @FocusState private var isSearchFocused: Bool
    @State private var showSettings = false
    @State private var showAudioAlertsSheet = false
    @State private var showAutoClockSheet = false
    @State private var showProxySheet = false
    @State private var showTestToolsSheet = false
    @State private var showCreditsSheet = false
    @State private var showBleSheet = false
    @State private var showMapLayers = false
    @State private var showAddressBook = false
    @State private var abMultiSelect = false
    @State private var abSelectedIds: Set<String> = []
    @State private var abCategoryFilter = "all"
    @State private var showAddressEditor = false
    @State private var showEditorMapPicker = false
    @State private var editorPickerRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 21.0285, longitude: 105.8542),
        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
    )
    @State private var editingPlace: SavedPlace?
    @State private var editorName = ""
    @State private var editorAddress = ""
    @State private var editorCategory = "saved"
    @State private var editorLat: Double = 21.0285
    @State private var editorLng: Double = 105.8542
    @State private var editorSearchQuery = ""
    @State private var editorSearchResults: [PlaceResult] = []
    @State private var editorSearching = false
    @State private var pipExpanded = false
    @AppStorage("showMiniPip") private var showMiniPip = true
    @AppStorage("map_engine") private var mapEngine = "google"
    @AppStorage("show_road_signs") private var showRoadSigns = true
    @State private var showMiniPipSheet = false
    @AppStorage("pipOffsetX") private var pipOffsetX: Double = 0
    @AppStorage("pipOffsetY") private var pipOffsetY: Double = 0
    @State private var pipDragOffset: CGSize = .zero
    @State private var pipDragAccum: CGSize = .zero
    @State private var pinMode = false
    @State private var pinCoords = LatLng(lat: 21.0285, lng: 105.8542)
    @State private var zoomTrigger = 0
    @State private var zoomDelta = 1
    @State private var recenterTrigger = 0
    @State private var northUpTrigger = 0
    @State private var fitTrigger = 0
    @State private var showMockSpeedDrawer = false
    @State private var pinchBaseRadius = 260
    @State private var searchTask: Task<Void, Never>?
    @State private var suppressNextSearch = false
    @State private var clockPressActive = false
    @State private var clockHoldStage = 0
    @State private var clockHoldTask: Task<Void, Never>?
    @State private var showMultiStopPlanner = false
    @State private var routeOriginPlace: PlaceResult? = nil
    @State private var routeStopPlaces: [PlaceResult?] = [nil]
    @State private var editingRouteSlot: Int? = nil

    private var effectiveDark: Bool {
        switch nav.settings.themeMode.uppercased() {
        case "DARK": return true
        case "LIGHT": return false
        default:
            let hr = Calendar.current.component(.hour, from: Date())
            return systemScheme == .dark || hr >= 18 || hr < 6
        }
    }

    private var preferredScheme: ColorScheme? {
        switch nav.settings.themeMode.uppercased() {
        case "DARK": return .dark
        case "LIGHT": return .light
        default: return effectiveDark ? .dark : .light
        }
    }

    private var surfaceBg: Color {
        effectiveDark ? Color(red: 0.118, green: 0.125, blue: 0.141).opacity(0.97) : Color.white.opacity(0.97)
    }

    private var surfaceBorder: Color {
        effectiveDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    private var accentColor: Color {
        effectiveDark ? Color(red: 0.10, green: 0.58, blue: 0.51) : Color(red: 0.06, green: 0.48, blue: 0.42)
    }

    private var secondaryPillBg: Color {
        effectiveDark ? Color(red: 0.18, green: 0.19, blue: 0.22) : Color(red: 0.945, green: 0.953, blue: 0.96)
    }

    private var isArrived: Bool {
        nav.isNavigating &&
        nav.frameState.maneuver.uppercased() == "ARRIVE" &&
        nav.frameState.distanceToTurnMeters <= 35 &&
        nav.frameState.remainingTotalMeters <= 35
    }

    private var isOverspeed: Bool {
        if let lim = nav.frameState.speedLimitKmh {
            return nav.frameState.speedKmh > lim
        }
        return false
    }

    var body: some View {
        ZStack {
            PhoneNavMapView(
                isNavigating: nav.isNavigating,
                route: nav.activeRoute,
                frame: nav.frameState,
                isDark: effectiveDark,
                mapLyrs: nav.settings.composedMapLyrs,
                mapEngine: mapEngine,
                showRoadSigns: showRoadSigns,
                pinMode: pinMode,
                zoomTrigger: zoomTrigger,
                zoomDelta: zoomDelta,
                recenterTrigger: recenterTrigger,
                northUpTrigger: northUpTrigger,
                fitTrigger: fitTrigger,
                onPickPin: { lat, lng in
                    nav.previewRoute(to: PlaceResult(name: "Điểm ghim trên bản đồ", address: "", lat: lat, lng: lng, placeId: ""))
                },
                onPinCenterMoved: { lat, lng in
                    pinCoords = LatLng(lat: lat, lng: lng)
                },
                onSelectAltRoute: { idx in
                    nav.selectAlternativeRoute(index: idx)
                }
            )
            .ignoresSafeArea()

            if pinMode {
                MapCrosshairPin()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 8) {
                if nav.isNavigating {
                    navTurnBanner
                } else {
                    exploreTopBar
                }

                if !nav.isNavigating {
                    nearbyChipsBar
                }

                if let qc = nav.quickConnectSuggestion {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill").foregroundStyle(.green)
                        Text("Đã nối thẻ · Đi tới \(qc.name)")
                            .font(.caption.bold())
                            .lineLimit(1)
                        Spacer()
                        Button("Đi ngay") { nav.acceptQuickConnectSuggestion() }
                            .font(.caption.bold())
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.blue, in: Capsule())
                            .foregroundStyle(.white)
                            .buttonStyle(.plain)
                        Button { nav.dismissQuickConnectSuggestion() } label: {
                            Image(systemName: "xmark").font(.caption2.bold())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 12)
                }

                if let wp = nav.activeWaypoint {
                    HStack(spacing: 6) {
                        Image(systemName: "flag.checkered").font(.caption2)
                        Text("Điểm dừng: \(wp.name)").font(.caption.bold()).lineLimit(1)
                        Spacer()
                        Button { nav.clearWaypoint() } label: {
                            Image(systemName: "xmark.circle.fill").font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.orange.opacity(0.9), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                }

                if let lowBat = nav.batteryLowAlertText {
                    HStack(spacing: 6) {
                        Image(systemName: "battery.25").font(.caption2)
                        Text(lowBat).font(.caption.bold())
                        Spacer()
                        Button { nav.batteryLowAlertText = nil } label: {
                            Image(systemName: "xmark").font(.caption2.bold())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.red.opacity(0.88), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                }

                HStack {
                    Spacer()
                    if !pipExpanded {
                        VStack(spacing: 10) {
                            mapFab(icon: "square.3.layers.3d") { showMapLayers = true }
                            Image(systemName: nav.settings.voiceAlertsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(nav.settings.voiceAlertsEnabled ? Color.white : Color.primary)
                                .frame(width: 40, height: 40)
                                .background(nav.settings.voiceAlertsEnabled ? Color(red: 0.145, green: 0.388, blue: 0.922) : surfaceBg, in: Circle())
                                .overlay(Circle().stroke(nav.settings.voiceAlertsEnabled ? Color.blue.opacity(0.6) : surfaceBorder, lineWidth: 0.7))
                                .shadow(color: .black.opacity(effectiveDark ? 0.35 : 0.12), radius: 6, y: 2)
                                .contentShape(Circle())
                                .onTapGesture { nav.settings.voiceAlertsEnabled.toggle() }
                                .onLongPressGesture(minimumDuration: 0.6) {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    showAudioAlertsSheet = true
                                }
                        }
                    }
                }
                .padding(.horizontal, 12)

                Spacer()

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        if showMiniPip {
                            einkLivePipCard
                        }
                        if nav.isNavigating {
                            HStack(spacing: 8) {
                                VStack(spacing: 0) {
                                    Text("\(nav.frameState.speedKmh)")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(isOverspeed ? Color.red : Color.white)
                                    Text("km/h")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.white.opacity(0.8))
                                }
                                .frame(width: 48, height: 48)
                                .background(isOverspeed ? Color.red.opacity(0.28) : Color.black.opacity(0.82), in: Circle())
                                .overlay(Circle().stroke(isOverspeed ? Color.red : Color.white.opacity(0.2), lineWidth: isOverspeed ? 2.5 : 1))

                                if let lim = nav.frameState.speedLimitKmh {
                                    ZStack {
                                        Circle().fill(Color.white)
                                        Circle().stroke(Color(red: 0.85, green: 0.14, blue: 0.14), lineWidth: 4.5)
                                        Text("\(lim)")
                                            .font(.system(size: 16, weight: .heavy))
                                            .foregroundStyle(.black)
                                    }
                                    .frame(width: 44, height: 44)
                                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                                }

                                if nav.frameState.inResidentialZone {
                                    // Official QCVN 41 R.420 (blue plate, thin white border, solid white 6-building skyline)
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(Color(red: 0.0, green: 0.40, blue: 0.72))
                                        RoundedRectangle(cornerRadius: 4.5)
                                            .stroke(Color.white, lineWidth: 1.5)
                                            .padding(3)
                                        GeometryReader { geo in
                                            let w = geo.size.width
                                            let h = geo.size.height
                                            let baseY = h * 0.78
                                            Path { p in
                                                p.move(to: CGPoint(x: w * 0.12, y: baseY))
                                                p.addLine(to: CGPoint(x: w * 0.12, y: h * 0.56))
                                                p.addLine(to: CGPoint(x: w * 0.20, y: h * 0.44))
                                                p.addLine(to: CGPoint(x: w * 0.28, y: h * 0.56))
                                                p.addLine(to: CGPoint(x: w * 0.28, y: h * 0.47))
                                                p.addLine(to: CGPoint(x: w * 0.31, y: h * 0.47))
                                                p.addLine(to: CGPoint(x: w * 0.31, y: h * 0.31))
                                                p.addLine(to: CGPoint(x: w * 0.35, y: h * 0.19))
                                                p.addLine(to: CGPoint(x: w * 0.39, y: h * 0.31))
                                                p.addLine(to: CGPoint(x: w * 0.39, y: h * 0.56))
                                                p.addLine(to: CGPoint(x: w * 0.46, y: h * 0.48))
                                                p.addLine(to: CGPoint(x: w * 0.54, y: h * 0.56))
                                                p.addLine(to: CGPoint(x: w * 0.54, y: h * 0.30))
                                                p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.30))
                                                p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.22))
                                                p.addLine(to: CGPoint(x: w * 0.65, y: h * 0.22))
                                                p.addLine(to: CGPoint(x: w * 0.65, y: h * 0.34))
                                                p.addLine(to: CGPoint(x: w * 0.67, y: h * 0.34))
                                                p.addLine(to: CGPoint(x: w * 0.67, y: h * 0.58))
                                                p.addLine(to: CGPoint(x: w * 0.71, y: h * 0.58))
                                                p.addLine(to: CGPoint(x: w * 0.71, y: h * 0.48))
                                                p.addLine(to: CGPoint(x: w * 0.79, y: h * 0.37))
                                                p.addLine(to: CGPoint(x: w * 0.87, y: h * 0.48))
                                                p.addLine(to: CGPoint(x: w * 0.87, y: h * 0.60))
                                                p.addLine(to: CGPoint(x: w * 0.88, y: h * 0.60))
                                                p.addLine(to: CGPoint(x: w * 0.88, y: baseY))
                                                p.closeSubpath()
                                            }
                                            .fill(Color.white)
                                        }
                                    }
                                    .frame(width: 46, height: 34)
                                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                                }

                                if let nextLim = nav.frameState.nextSpeedLimitKmh,
                                   let nextDist = nav.frameState.nextSpeedLimitDistanceMeters,
                                   nextDist > 0 {
                                    HStack(spacing: 5) {
                                        ZStack {
                                            Circle().fill(Color.white)
                                            Circle().stroke(Color(red: 0.85, green: 0.14, blue: 0.14), lineWidth: 3.0)
                                            Text("\(nextLim)")
                                                .font(.system(size: 12, weight: .heavy))
                                                .foregroundStyle(.black)
                                        }
                                        .frame(width: 30, height: 30)
                                        Text(GeoMath.formatDistanceCompact(nextDist))
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                    .padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 4)
                                    .background(Color.black.opacity(0.78), in: Capsule())
                                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                                }

                                if let camDist = nav.frameState.nextCameraDistanceMeters, camDist > 0 {
                                    VStack(spacing: 1) {
                                        Image(systemName: "video.fill")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                        Text(GeoMath.formatDistanceCompact(camDist))
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                    .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
                                }
                            }
                        }
                    }
                    Spacer()
                    if !pipExpanded {
                        VStack(spacing: 10) {
                            if nav.activeRoute != nil {
                                mapFab(icon: "arrow.up.left.and.arrow.down.right") { fitTrigger += 1 }
                            }
                            mapFab(icon: "location.north.fill") { recenterTrigger += 1 }
                            mapFab(icon: "location.fill") { northUpTrigger += 1 }
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, pinMode ? 4 : 12)

                if pinMode {
                    HStack(spacing: 8) {
                        Image(systemName: "scope")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(red: 0.918, green: 0.263, blue: 0.208))
                        Text(String(format: "%.5f, %.5f", pinCoords.lat, pinCoords.lng))
                            .font(.caption.monospacedDigit().bold())
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button("Chọn điểm này") {
                            pinMode = false
                            nav.previewRoute(to: PlaceResult(name: "Điểm ghim trên bản đồ", address: "", lat: pinCoords.lat, lng: pinCoords.lng, placeId: ""))
                        }
                        .font(.caption.bold())
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.blue, in: Capsule())
                        .foregroundStyle(.white)
                        .buttonStyle(.plain)
                        Button {
                            pinMode = false
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.bold())
                                .frame(width: 28, height: 28)
                                .background(Color.gray.opacity(0.18), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    .padding(.horizontal, 12)
                }

                bottomSheetView
            }
        }
        .preferredColorScheme(preferredScheme)
        .onReceive(NotificationCenter.default.publisher(for: .einkNavOpenURL)) { note in
            guard let url = note.object as? URL else { return }
            let raw = url.absoluteString
            if url.scheme?.lowercased() == "einknav",
               let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let q = comps.queryItems?.first(where: { $0.name == "q" || $0.name == "url" })?.value {
                searchQuery = q
                nav.handleIncomingSharedText(q)
            } else {
                searchQuery = raw
                nav.handleIncomingSharedText(raw)
            }
        }
        .onAppear {
            nav.requestLocationPermission()
            updater.syncAutoListener()
        }
        .onChange(of: nav.isNavigating) { active in
            if active {
                withAnimation(.spring(response: 0.28)) {
                    pipExpanded = false
                }
                northUpTrigger += 1
            }
        }
        .sheet(isPresented: $showSettings) { settingsSheet.preferredColorScheme(preferredScheme) }
        .sheet(isPresented: $showBleSheet) { bleScannerSheet.preferredColorScheme(preferredScheme) }
        .sheet(isPresented: $showMapLayers) { mapLayersSheet.preferredColorScheme(preferredScheme) }
        .sheet(isPresented: $showAddressBook) { addressBookSheet.preferredColorScheme(preferredScheme) }
    }

    private var nearbyChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipButton(label: pinMode ? "Đang chọn" : "Chọn điểm đến", icon: "mappin.and.ellipse", active: pinMode) {
                    pinMode.toggle()
                }
                Button {
                    if let home = nav.savedPlaces.first(where: { $0.category == "home" }) {
                        nav.previewRoute(to: PlaceResult(name: home.name, address: home.address, lat: home.lat, lng: home.lng, placeId: home.id))
                    } else {
                        showAddressBook = true
                    }
                } label: {
                    Text("Nhà riêng").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(surfaceBg, in: Capsule())
                        .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.7))
                        .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
                Button {
                    if let work = nav.savedPlaces.first(where: { $0.category == "work" }) {
                        nav.previewRoute(to: PlaceResult(name: work.name, address: work.address, lat: work.lat, lng: work.lng, placeId: work.id))
                    } else {
                        showAddressBook = true
                    }
                } label: {
                    Text("Cơ quan").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(surfaceBg, in: Capsule())
                        .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.7))
                        .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
                Button { showAddressBook = true } label: {
                    Text("Đã lưu").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(surfaceBg, in: Capsule())
                        .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.7))
                        .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
                chipButton(label: "Trạm sạc", icon: "bolt.car.fill", active: false) {
                    nav.searchNearbyPoi(categoryKey: "ev_charge", label: "trạm sạc")
                }
                chipButton(label: "Trạm xăng", icon: "fuelpump.fill", active: false) {
                    nav.searchNearbyPoi(categoryKey: "fuel", label: "trạm xăng")
                }
                chipButton(label: "Quán ăn", icon: "fork.knife", active: false) {
                    nav.searchNearbyPoi(categoryKey: "food", label: "quán ăn")
                }
                chipButton(label: "Chợ", icon: "basket.fill", active: false) {
                    nav.searchNearbyPoi(categoryKey: "market", label: "chợ")
                }
                chipButton(label: "Trường học", icon: "graduationcap.fill", active: false) {
                    nav.searchNearbyPoi(categoryKey: "school", label: "trường học")
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func chipButton(label: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(label).font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 11).frame(height: 30)
            .background(surfaceBg, in: Capsule())
            .overlay(Capsule().stroke(active ? accentColor : surfaceBorder, lineWidth: active ? 1.4 : 0.7))
            .shadow(color: .black.opacity(effectiveDark ? 0.25 : 0.08), radius: 4, y: 1.5)
        }
        .foregroundStyle(active ? accentColor : Color.primary)
    }

    private func pickPlaceForRoute(_ place: PlaceResult) {
        if let slot = editingRouteSlot {
            if slot == -1 {
                routeOriginPlace = place
            } else if routeStopPlaces.indices.contains(slot) {
                routeStopPlaces[slot] = place
            }
            editingRouteSlot = nil
            suppressNextSearch = true
            searchQuery = ""
            runMultiStopRouteIfReady()
            return
        }
        nav.previewRoute(to: place)
    }

    private func runMultiStopRouteIfReady() {
        let validStops = routeStopPlaces.compactMap { $0 }
        guard let dest = validStops.last else { return }
        let wps = Array(validStops.dropLast())
        let title = wps.isEmpty ? dest.name : "\(dest.name) (\(validStops.count) điểm)"
        nav.previewRoute(to: dest, originOverride: routeOriginPlace, waypoints: wps, displayTitle: title)
    }

    private var multiStopCardView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("○").font(.subheadline.bold()).foregroundStyle(Color.blue).frame(width: 20)
                Button {
                    editingRouteSlot = -1
                    searchQuery = ""
                    isSearchFocused = true
                } label: {
                    Text(routeOriginPlace?.name ?? "Vị trí hiện tại (GPS)")
                        .font(.subheadline)
                        .foregroundStyle(routeOriginPlace == nil ? .secondary : .primary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if routeOriginPlace != nil {
                    Button { routeOriginPlace = nil } label: {
                        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(.secondary).padding(4)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(secondaryPillBg, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(editingRouteSlot == -1 ? Color.blue : Color.clear, lineWidth: 1.4))

            ForEach(Array(routeStopPlaces.enumerated()), id: \.offset) { idx, place in
                HStack(spacing: 6) {
                    let isLast = idx == routeStopPlaces.count - 1
                    Text(isLast ? "●" : "\(idx + 1)")
                        .font(.caption.bold())
                        .foregroundStyle(isLast ? Color.red : Color.orange)
                        .frame(width: 20)
                    Button {
                        editingRouteSlot = idx
                        searchQuery = ""
                        isSearchFocused = true
                    } label: {
                        Text(place?.name ?? "Chọn điểm đến \(idx + 1)...")
                            .font(.subheadline)
                            .foregroundStyle(place == nil ? .secondary : .primary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if routeStopPlaces.count > 1 && idx > 0 {
                        Button { routeStopPlaces.swapAt(idx, idx - 1) } label: {
                            Image(systemName: "arrow.up").font(.caption2.bold()).foregroundStyle(.secondary).padding(4)
                        }
                    }
                    if routeStopPlaces.count > 1 && idx < routeStopPlaces.count - 1 {
                        Button { routeStopPlaces.swapAt(idx, idx + 1) } label: {
                            Image(systemName: "arrow.down").font(.caption2.bold()).foregroundStyle(.secondary).padding(4)
                        }
                    }
                    Button {
                        if routeStopPlaces.count > 1 {
                            routeStopPlaces.remove(at: idx)
                        } else {
                            routeStopPlaces[0] = nil
                        }
                        if editingRouteSlot == idx { editingRouteSlot = nil }
                    } label: {
                        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(.secondary).padding(4)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(secondaryPillBg, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(editingRouteSlot == idx ? Color.blue : Color.clear, lineWidth: 1.4))
            }

            HStack(spacing: 6) {
                Button {
                    routeStopPlaces.append(nil)
                    editingRouteSlot = routeStopPlaces.count - 1
                    searchQuery = ""
                    isSearchFocused = true
                } label: {
                    Text("+ Điểm đến")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(secondaryPillBg, in: Capsule())
                        .foregroundStyle(.primary)
                }
                Button {
                    if routeStopPlaces.count >= 2 {
                        routeStopPlaces.reverse()
                    } else if routeStopPlaces.count == 1 {
                        let oldOrigin = routeOriginPlace
                        routeOriginPlace = routeStopPlaces[0]
                        routeStopPlaces[0] = oldOrigin
                    }
                } label: {
                    Text("⇅ Đảo")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(secondaryPillBg, in: Capsule())
                        .foregroundStyle(.primary)
                }
                Spacer()
                Button { runMultiStopRouteIfReady() } label: {
                    Text("Tìm đường")
                        .font(.caption.bold())
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.blue, in: Capsule())
                        .foregroundStyle(.white)
                }
                Button {
                    showMultiStopPlanner = false
                    editingRouteSlot = nil
                } label: {
                    Text("Ẩn")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(secondaryPillBg, in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 2)
        }
        .padding(10)
        .background(surfaceBg, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(surfaceBorder, lineWidth: 0.7))
        .shadow(color: .black.opacity(effectiveDark ? 0.35 : 0.12), radius: 8, y: 2)
    }

    private var exploreTopBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Bạn muốn đi đâu?", text: $searchQuery)
                    .focused($isSearchFocused)
                    .submitLabel(.search)
                    .onSubmit {
                        isSearchFocused = false
                        nav.search(query: searchQuery)
                    }
                    .onChange(of: searchQuery) { newVal in
                        searchTask?.cancel()
                        if suppressNextSearch { suppressNextSearch = false; return }
                        if nav.isNavigating { nav.searchResults = []; return }
                        let trimmed = newVal.trimmingCharacters(in: .whitespaces)
                        if trimmed.count < 2 { nav.searchResults = []; return }
                        searchTask = Task {
                            try? await Task.sleep(nanoseconds: 420_000_000)
                            if !Task.isCancelled { nav.search(query: trimmed) }
                        }
                    }
                if !searchQuery.isEmpty {
                    Button { searchQuery = ""; nav.searchResults = [] } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
                Button {
                    voice.toggleListening { spoken in
                        searchQuery = spoken
                        nav.search(query: spoken)
                    }
                } label: {
                    Image(systemName: voice.isListening ? "stop.circle.fill" : "mic.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(voice.isListening ? Color.red : Color.primary)
                        .frame(width: 32, height: 32)
                        .background((voice.isListening ? Color.red.opacity(0.16) : Color.gray.opacity(0.14)), in: Circle())
                }
                Button { nav.ble.startScan(); showBleSheet = true } label: {
                    HStack(spacing: 5) {
                        Circle().fill(nav.ble.isConnected ? Color(red: 0.20, green: 0.78, blue: 0.45) : Color.secondary).frame(width: 6.5, height: 6.5)
                        Text("E-Ink").font(.system(size: 11.5, weight: .semibold))
                    }
                    .frame(height: 30)
                    .padding(.horizontal, 9)
                    .background(secondaryPillBg, in: Capsule())
                    .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.6))
                    .foregroundStyle(Color.primary)
                }
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.primary)
                        .frame(width: 32, height: 32)
                        .background(secondaryPillBg, in: Circle())
                        .overlay(Circle().stroke(surfaceBorder, lineWidth: 0.6))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(surfaceBg, in: Capsule())
            .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.7))
            .shadow(color: .black.opacity(effectiveDark ? 0.35 : 0.12), radius: 8, y: 2)

            if showMultiStopPlanner && !nav.isNavigating {
                multiStopCardView
            }

            if !nav.isNavigating {
                HStack {
                    Spacer()
                    Button {
                        showMultiStopPlanner.toggle()
                        if !showMultiStopPlanner {
                            editingRouteSlot = nil
                        } else if routeStopPlaces.isEmpty {
                            routeStopPlaces = [nil]
                        }
                    } label: {
                        Image(systemName: showMultiStopPlanner ? "minus" : "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.blue)
                            .frame(width: 40, height: 40)
                            .background(surfaceBg, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.blue.opacity(0.45), lineWidth: 1))
                            .shadow(color: .black.opacity(effectiveDark ? 0.35 : 0.14), radius: 5, y: 2)
                    }
                }
            }

            if updater.availableVersion != nil, updater.remoteIpaURLString != nil {
                HStack(spacing: 8) {
                    Label("Có bản mới", systemImage: "arrow.down.circle.fill")
                        .font(.caption.bold()).foregroundStyle(.green)
                    Spacer()
                    Button("Cập nhật LiveContainer") { updater.triggerLiveContainerInstall() }
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.green, in: Capsule()).foregroundStyle(.white)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            }

            if isSearchFocused && searchQuery.trimmingCharacters(in: .whitespaces).isEmpty && nav.searchResults.isEmpty && !nav.isNavigating && !nav.recentPlaces.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Label("Tìm kiếm gần đây", systemImage: "clock.arrow.circlepath")
                                .font(.caption.bold()).foregroundStyle(.secondary)
                            Spacer()
                            Button("Xóa tất cả") {
                                nav.clearRecentPlaces()
                            }
                            .font(.caption.bold()).foregroundStyle(.red)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        Divider()
                        ForEach(nav.recentPlaces.prefix(8)) { recent in
                            HStack(spacing: 8) {
                                Button {
                                    searchTask?.cancel()
                                    suppressNextSearch = true
                                    isSearchFocused = false
                                    searchQuery = recent.name
                                    nav.searchResults = []
                                    let p = PlaceResult(name: recent.name, address: recent.address, lat: recent.lat, lng: recent.lng, placeId: recent.id)
                                    nav.addRecentPlace(p)
                                    pickPlaceForRoute(p)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "clock")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(recent.name).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                            if !recent.address.isEmpty {
                                                Text(recent.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                Button {
                                    nav.removeRecentPlace(id: recent.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption.bold()).foregroundStyle(.secondary)
                                        .padding(6)
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 260)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }

            if !nav.searchResults.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(nav.searchResults.prefix(8)) { place in
                            HStack(spacing: 8) {
                                Button {
                                    searchTask?.cancel()
                                    suppressNextSearch = true
                                    isSearchFocused = false
                                    searchQuery = place.name
                                    nav.searchResults = []
                                    nav.addRecentPlace(place)
                                    pickPlaceForRoute(place)
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(spacing: 2) {
                                            let isHome = place.placeId.hasPrefix("local_home:")
                                            let isWork = place.placeId.hasPrefix("local_work:")
                                            let isSaved = place.placeId.hasPrefix("local_saved:")
                                            let isRecent = place.placeId.hasPrefix("local_recent:")
                                            let iconName = isHome ? "house.fill" : (isWork ? "briefcase.fill" : (isSaved ? "bookmark.fill" : (isRecent ? "clock.arrow.circlepath" : "mappin.circle.fill")))
                                            Image(systemName: iconName)
                                                .font(.system(size: 16))
                                                .foregroundStyle((isHome || isWork) ? Color.blue : Color.secondary)
                                            if let dist = nav.formattedDistanceText(to: place.lat, lng: place.lng) {
                                                Text(dist)
                                                    .font(.system(size: 9.5, weight: .medium))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(width: 46)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(place.name).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                            if !place.address.isEmpty {
                                                Text(place.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                Button {
                                    nav.toggleSavePlace(place)
                                } label: {
                                    Image(systemName: nav.isPlaceSaved(place) ? "bookmark.fill" : "bookmark")
                                        .font(.system(size: 15))
                                        .foregroundStyle(nav.isPlaceSaved(place) ? Color.blue : Color.secondary)
                                        .padding(6)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 240)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }
        }
        .padding(.horizontal, 12).padding(.top, 6)
    }

    private var navTurnBanner: some View {
        let curRoad = nav.frameState.currentRoadName.isEmpty ? nav.frameState.streetName : nav.frameState.currentRoadName
        let targetRoad = nav.frameState.streetName
        let nextStep: RouteStep? = {
            guard let route = nav.activeRoute, nav.frameState.stepIndex + 1 < route.steps.count else { return nil }
            return route.steps[nav.frameState.stepIndex + 1]
        }()
        let useTarget = !targetRoad.isEmpty && targetRoad.lowercased() != curRoad.lowercased()
        let cmd2Text: String = {
            if useTarget { return "\(maneuverArrow(nav.frameState.maneuver)) \(targetRoad)" }
            if let nxt = nextStep {
                return nxt.streetName.isEmpty
                    ? "\(maneuverArrow(nxt.maneuver)) \(nxt.shortLabel)"
                    : "\(maneuverArrow(nxt.maneuver)) \(nxt.streetName)"
            }
            return ""
        }()

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 12) {
                Text(maneuverArrow(nav.frameState.maneuver))
                    .font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(isArrived ? "Bạn đã đến nơi" : "\(GeoMath.formatDistanceCompact(nav.frameState.distanceToTurnMeters)) · \(nav.frameState.shortLabel)")
                        .font(.title3.bold()).foregroundStyle(.white).lineLimit(1)
                    let roadLine = isArrived ? (nav.activeRoute?.destinationName ?? "") : (curRoad.isEmpty ? (nav.activeRoute?.destinationName ?? "") : curRoad)
                    if !roadLine.isEmpty {
                        Text(roadLine)
                            .font(.subheadline.bold()).foregroundStyle(.white.opacity(0.92)).lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(Color(red: 0.0, green: 0.357, blue: 0.31), in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.22), radius: 8, y: 3)

            if !isArrived && !cmd2Text.isEmpty {
                Text(cmd2Text)
                    .font(.subheadline.bold()).foregroundStyle(.white).lineLimit(2)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.0, green: 0.25, blue: 0.215), in: RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }

            // Status strip below turn banner: ● [batt] Thẻ xx% | GPS ±Xm | ⚙ Cài đặt
            HStack(spacing: 6) {
                Button { nav.ble.startScan(); showBleSheet = true } label: {
                    HStack(spacing: 4) {
                        Circle().fill(nav.ble.isConnected ? Color.green : Color.gray).frame(width: 7, height: 7)
                        Image(systemName: "battery.75").font(.system(size: 11, weight: .semibold)).foregroundStyle(.green)
                        Text(nav.ble.isConnected ? (nav.ble.batteryPercent.map { "Thẻ \($0)%" } ?? "Thẻ") : "Thẻ")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(surfaceBg, in: Capsule())
                    .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.7))
                    .shadow(color: .black.opacity(0.14), radius: 4, y: 1.5)
                }
                .buttonStyle(.plain)

                Text(nav.gpsAccuracyMeters > 0 ? "GPS ±\(Int(nav.gpsAccuracyMeters.rounded()))m" : "GPS --")
                    .font(.system(size: 11.5, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(surfaceBg, in: Capsule())
                    .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.7))
                    .shadow(color: .black.opacity(0.14), radius: 4, y: 1.5)

                Spacer(minLength: 4)

                Button { showSettings = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "gearshape.fill").font(.system(size: 11, weight: .semibold))
                        Text("Cài đặt").font(.system(size: 11.5, weight: .bold))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(surfaceBg, in: Capsule())
                    .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.7))
                    .shadow(color: .black.opacity(0.14), radius: 4, y: 1.5)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 3)
        }
        .padding(.horizontal, 12).padding(.top, 4)
    }

    private var einkLivePipCard: some View {
        VStack(spacing: 4) {
            if let cg = nav.previewImage {
                Image(decorative: cg, scale: 1.0)
                    .interpolation(.none).resizable()
                    .aspectRatio(250.0 / 128.0, contentMode: .fit)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black, lineWidth: 1.5))
            }
            HStack(spacing: 5) {
                Text("\(nav.isNavigating ? "Dẫn đường" : "Đồng hồ chờ") · \(formatRadius(nav.frameState.minimapRadiusMeters))")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Button(nav.fastRefreshModeShortLabel) {
                    nav.cycleFastRefreshMode()
                }
                .font(.system(size: 10, weight: .bold))
                .frame(height: 20).padding(.horizontal, 7)
                .foregroundStyle(Color.cyan)
                .background(Color.cyan.opacity(0.16), in: Capsule())
            }
        }
        .padding(6)
        .frame(maxWidth: pipExpanded ? .infinity : 186)
        .background(surfaceBg, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(surfaceBorder, lineWidth: 0.7))
        .shadow(color: .black.opacity(effectiveDark ? 0.35 : 0.14), radius: 8, y: 2)
        .offset(x: pipExpanded ? 0 : pipDragOffset.width, y: pipDragOffset.height)
        .onTapGesture { withAnimation(.spring(response: 0.28)) { pipExpanded.toggle() } }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.65)
                .onEnded { _ in
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    showMiniPipSheet = true
                }
        )
        .confirmationDialog("Cài đặt màn hình mini E-Ink", isPresented: $showMiniPipSheet, titleVisibility: .visible) {
            Button(showMiniPip ? "Ẩn màn hình mini nổi" : "Hiện màn hình mini nổi") {
                showMiniPip.toggle()
            }
            Button("Mở Cài đặt đầy đủ") {
                showSettings = true
            }
            Button("Đóng", role: .cancel) {}
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    pipDragOffset = CGSize(
                        width: pipExpanded ? 0 : (pipDragAccum.width + value.translation.width),
                        height: pipDragAccum.height + value.translation.height
                    )
                }
                .onEnded { value in
                    pipDragAccum = CGSize(
                        width: pipExpanded ? pipDragAccum.width : (pipDragAccum.width + value.translation.width),
                        height: pipDragAccum.height + value.translation.height
                    )
                    pipDragOffset = pipDragAccum
                    pipOffsetX = Double(pipDragAccum.width)
                    pipOffsetY = Double(pipDragAccum.height)
                }
        )
        .gesture(
            MagnificationGesture()
                .onChanged { scale in
                    let next = Int(Double(pinchBaseRadius) / Double(scale))
                    nav.setMinimapRadius(min(max(next, 100), 5000))
                }
                .onEnded { _ in pinchBaseRadius = nav.frameState.minimapRadiusMeters }
        )
        .onAppear {
            pinchBaseRadius = nav.frameState.minimapRadiusMeters
            let saved = CGSize(width: pipOffsetX, height: pipOffsetY)
            pipDragAccum = saved
            pipDragOffset = saved
        }
    }

    private var bottomSheetView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if nav.isNavigating && !isArrived {
                HStack(spacing: 10) {
                    Button {
                        showMockSpeedDrawer = false
                        nav.stopNavigation(keepRoute: false)
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.red)
                            .frame(width: 42, height: 42)
                            .background(Color.red.opacity(effectiveDark ? 0.18 : 0.10), in: Circle())
                            .overlay(Circle().stroke(Color.red.opacity(0.45), lineWidth: 1))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        let mins = max(1, Int(((Double(nav.frameState.remainingTotalMeters) / 1000.0) / 30.0 * 60.0).rounded()))
                        Text(isArrived ? "Bạn đã đến nơi" : (mins >= 60 ? "\(mins / 60) giờ \(mins % 60) phút" : "\(mins) phút"))
                            .font(.title3.bold()).foregroundStyle(.green)
                        Text(isArrived ? "Hoàn tất hành trình" : "\(GeoMath.formatDistanceCompact(nav.frameState.remainingTotalMeters)) · \(nav.frameState.etaText)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !isArrived {
                        Button {
                            if !nav.isMockMode {
                                pipExpanded = false
                                northUpTrigger += 1
                                showMockSpeedDrawer = true
                                nav.startMockNavigation()
                            } else {
                                showMockSpeedDrawer.toggle()
                            }
                        } label: {
                            Text(nav.isMockMode && showMockSpeedDrawer ? "Ẩn thanh" : "Mô phỏng")
                                .font(.caption.bold())
                                .foregroundStyle(Color.primary)
                                .padding(.horizontal, 13).padding(.vertical, 9)
                                .background(secondaryPillBg, in: Capsule())
                                .overlay(Capsule().stroke(surfaceBorder, lineWidth: 0.8))
                        }
                    }
                    if isArrived {
                        Image(systemName: "clock").font(.system(size: 18, weight: .semibold))
                            .frame(width: 42, height: 42).background(Color.gray.opacity(0.16), in: Circle())
                            .foregroundStyle(Color.accentColor)
                            .contentShape(Circle())
                            .onTapGesture {
                                nav.stopNavigation(keepRoute: false)
                                nav.ble.returnToClockMode()
                            }
                            .onLongPressGesture(minimumDuration: 2.0) {
                                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                nav.ble.triggerGhostClearFullRefresh()
                            }
                    }
                }
                if nav.isMockMode && showMockSpeedDrawer && !isArrived {
                    HStack {
                        Text("Tốc độ chạy thử: \(Int(nav.mockSpeedKmh)) km/h").font(.caption).foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: {
                                    let k = min(max(nav.mockSpeedKmh, 10), 2000)
                                    return k <= 200
                                        ? (k - 10) / 190.0 * (2.0 / 3.0)
                                        : (2.0 / 3.0) + (k - 200) / 1800.0 * (1.0 / 3.0)
                                },
                                set: { t in
                                    let c = min(max(t, 0), 1)
                                    if c <= (2.0 / 3.0) {
                                        let raw = 10.0 + (c / (2.0 / 3.0)) * 190.0
                                        nav.mockSpeedKmh = max(10, min(200, (raw / 5.0).rounded() * 5.0))
                                    } else {
                                        let raw = 200.0 + ((c - 2.0 / 3.0) / (1.0 / 3.0)) * 1800.0
                                        nav.mockSpeedKmh = max(200, min(2000, (raw / 10.0).rounded() * 10.0))
                                    }
                                }
                            ),
                            in: 0...1
                        )
                    }
                }
            } else {
                Capsule()
                    .fill(Color.gray.opacity(0.45))
                    .frame(width: 38, height: 4)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 4)

                if nav.activeRoute != nil && !isArrived {
                    // Header row shown only when previewing a route
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                if nav.isRouting {
                                    ProgressView().scaleEffect(0.75)
                                }
                                Text(nav.statusMessage).font(.headline).lineLimit(1)
                            }
                            Text("\(nav.ble.lastTransferInfo) · \(nav.lastRefreshReason)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button { nav.stopNavigation(keepRoute: false) } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.red)
                                .frame(width: 36, height: 36).background(Color.red.opacity(0.15), in: Circle())
                        }
                    }

                    let isMoto = nav.settings.travelMode != "DRIVE"
                    HStack(spacing: 3) {
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.72)) {
                                nav.setTravelMode("TWO_WHEELER")
                            }
                        } label: {
                            HStack(spacing: 6) {
                                MotorcycleIcon().frame(width: 18, height: 12)
                                Text("Xe máy")
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 32)
                            .background(isMoto ? Color(red: 0.10, green: 0.45, blue: 0.91) : Color.clear, in: Capsule())
                            .foregroundStyle(isMoto ? Color.white : Color.secondary)
                            .scaleEffect(isMoto ? 1.0 : 0.96)
                            .shadow(color: isMoto ? .black.opacity(0.18) : .clear, radius: 2, y: 1)
                        }
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.72)) {
                                nav.setTravelMode("DRIVE")
                            }
                        } label: {
                            Label("Ô tô", systemImage: "car.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity).frame(height: 32)
                                .background(!isMoto ? Color(red: 0.10, green: 0.45, blue: 0.91) : Color.clear, in: Capsule())
                                .foregroundStyle(!isMoto ? Color.white : Color.secondary)
                                .scaleEffect(!isMoto ? 1.0 : 0.96)
                                .shadow(color: !isMoto ? .black.opacity(0.18) : .clear, radius: 2, y: 1)
                        }
                    }
                    .padding(3)
                    .background(secondaryPillBg, in: Capsule())
                }

                // Exact demo action row: big blue primary CTA + quiet "Đồng hồ" pill
                HStack(spacing: 10) {
                    Label("Bắt đầu dẫn đường", systemImage: "paperplane.fill")
                        .font(.system(size: 14.5, weight: .bold))
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(Color(red: 0.145, green: 0.388, blue: 0.922), in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                        .onTapGesture {
                            if nav.activeRoute != nil {
                                withAnimation(.spring(response: 0.28)) { pipExpanded = false }
                                northUpTrigger += 1
                                nav.startActiveRouteReal()
                            } else if !searchQuery.isEmpty {
                                nav.search(query: searchQuery)
                            } else {
                                isSearchFocused = true
                            }
                        }
                        .onLongPressGesture(minimumDuration: 3.0) {
                            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                            withAnimation(.spring(response: 0.28)) { pipExpanded = false }
                            northUpTrigger += 1
                            nav.startOldQuarterDemo5km()
                        }
                    Text("Đồng hồ")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 18).frame(height: 46)
                        .background(secondaryPillBg, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(surfaceBorder, lineWidth: 0.8))
                        .foregroundStyle(Color.primary)
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    if !clockPressActive {
                                        clockPressActive = true
                                        clockHoldStage = 0
                                        clockHoldTask?.cancel()
                                        clockHoldTask = Task { @MainActor in
                                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                                            guard !Task.isCancelled else { return }
                                            clockHoldStage = 1
                                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                                            guard !Task.isCancelled else { return }
                                            clockHoldStage = 2
                                            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                                            nav.returnToNativeClock()
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    clockHoldTask?.cancel()
                                    clockPressActive = false
                                    let stage = clockHoldStage
                                    clockHoldStage = 0
                                    if stage == 0 {
                                        nav.sendSmartStandbyClock(fullRefresh: false, bwClearRefresh: true)
                                    } else if stage == 1 {
                                        nav.sendSmartStandbyClock(fullRefresh: true, extraFastRefreshes: 2)
                                    }
                                }
                        )
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 20)
        .background(surfaceBg, in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(surfaceBorder, lineWidth: 0.7))
        .shadow(color: .black.opacity(effectiveDark ? 0.40 : 0.16), radius: 14, y: -3)
        .padding(.horizontal, 8).padding(.bottom, 8)
    }

    private func mapFab(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.primary)
                .frame(width: 40, height: 40)
                .background(surfaceBg, in: Circle())
                .overlay(Circle().stroke(surfaceBorder, lineWidth: 0.7))
                .shadow(color: .black.opacity(effectiveDark ? 0.35 : 0.12), radius: 6, y: 2)
        }
    }

    private var mapLayersSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Loại bản đồ").font(.headline)
                    HStack(spacing: 12) {
                        mapTypeCard(code: "m", title: "Mặc định", icon: "map.fill", tint: .blue)
                        mapTypeCard(code: "y", title: "Vệ tinh", icon: "globe.asia.australia.fill", tint: .teal)
                        mapTypeCard(code: "p", title: "Địa hình", icon: "mountain.2.fill", tint: .green)
                    }

                    Divider()

                    Text("Thông tin chi tiết trên bản đồ").font(.headline)
                    HStack(spacing: 12) {
                        mapDetailToggle(title: "Giao thông", icon: "car.2.fill", isOn: $nav.settings.showTraffic)
                        mapDetailToggle(title: "Công cộng", icon: "tram.fill", isOn: $nav.settings.showTransit)
                        mapDetailToggle(title: "Đi xe đạp", icon: "bicycle", isOn: $nav.settings.showBike)
                    }

                    Divider()

                    Text("Tùy chọn tuyến đường").font(.headline)
                    HStack(spacing: 8) {
                        routeAvoidGridBtn("Tránh cao tốc", active: nav.settings.avoidHighways) {
                            nav.toggleRouteOption("highways")
                        }
                        routeAvoidGridBtn("Tránh thu phí", active: nav.settings.avoidTolls) {
                            nav.toggleRouteOption("tolls")
                        }
                        routeAvoidGridBtn("Tránh phà", active: nav.settings.avoidFerries) {
                            nav.toggleRouteOption("ferries")
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Lớp bản đồ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showMapLayers = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func routeAvoidGridBtn(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(active ? Color.blue.opacity(0.18) : Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? Color.blue : surfaceBorder, lineWidth: active ? 1.8 : 0.8))
                .foregroundStyle(active ? Color.blue : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func mapTypeCard(code: String, title: String, icon: String, tint: Color) -> some View {
        let active = nav.settings.mapType == code
        return Button {
            nav.settings.mapType = code
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(tint.opacity(active ? 0.22 : 0.12))
                        .frame(height: 62)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(active ? Color.blue : Color.clear, lineWidth: 2.5))
                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(active ? Color.blue : tint)
                }
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(active ? Color.blue : Color.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func mapDetailToggle(title: String, icon: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(isOn.wrappedValue ? Color.blue.opacity(0.2) : Color.gray.opacity(0.14))
                        .frame(height: 58)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(isOn.wrappedValue ? Color.blue : Color.clear, lineWidth: 2.5))
                    Image(systemName: icon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(isOn.wrappedValue ? Color.blue : Color.secondary)
                }
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(isOn.wrappedValue ? Color.blue : Color.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private static let placeCategories: [(id: String, title: String, icon: String)] = [
        ("saved", "Địa điểm đã lưu", "bookmark.fill"),
        ("home", "Nhà riêng", "house.fill"),
        ("work", "Nơi làm việc", "briefcase.fill"),
        ("food", "Quán ăn / Cafe", "fork.knife"),
        ("family", "Gia đình / Bạn bè", "person.2.fill"),
        ("shopping", "Mua sắm", "bag.fill"),
        ("health", "Y tế / Bệnh viện", "cross.case.fill"),
        ("travel", "Du lịch / Vui chơi", "airplane"),
        ("parking", "Gửi xe / Trạm sạc", "car.fill")
    ]

    private func categoryMeta(_ id: String) -> (title: String, icon: String) {
        if let found = Self.placeCategories.first(where: { $0.id == id }) {
            return (found.title, found.icon)
        }
        return ("Địa điểm đã lưu", "bookmark.fill")
    }

    private func openAddressEditor(existing: SavedPlace?, defaultCategory: String = "saved") {
        editingPlace = existing
        if let ex = existing {
            editorName = ex.name
            editorAddress = ex.address
            editorCategory = ex.category
            editorLat = ex.lat
            editorLng = ex.lng
        } else {
            let pos = nav.frameState.currentPos
            editorName = defaultCategory == "home" ? "Nhà riêng" : (defaultCategory == "work" ? "Nơi làm việc" : "")
            editorAddress = String(format: "%.5f, %.5f", pos.lat, pos.lng)
            editorCategory = defaultCategory
            editorLat = pos.lat
            editorLng = pos.lng
        }
        editorSearchQuery = ""
        editorSearchResults = []
        showAddressEditor = true
    }

    private var addressBookSheet: some View {
        let allSaved = nav.savedPlaces.filter { $0.category != "home" && $0.category != "work" && $0.category != "recent" }
        let saved = abCategoryFilter == "all" ? allSaved : allSaved.filter { $0.category == abCategoryFilter }
        let filterCats = Self.placeCategories.filter { $0.id != "home" && $0.id != "work" }
        return NavigationStack {
            List {
                Section("Địa chỉ cố định") {
                    quickFixedRow(category: "home", title: "Nhà riêng", icon: "house.fill")
                    quickFixedRow(category: "work", title: "Nơi làm việc", icon: "briefcase.fill")
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button { abCategoryFilter = "all" } label: {
                                Text("Tất cả (\(allSaved.count))")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(abCategoryFilter == "all" ? Color.blue : Color.gray.opacity(0.18), in: Capsule())
                                    .foregroundStyle(abCategoryFilter == "all" ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                            ForEach(filterCats, id: \.id) { cat in
                                let cnt = allSaved.filter { $0.category == cat.id }.count
                                Button { abCategoryFilter = cat.id } label: {
                                    Label(cnt > 0 ? "\(cat.title) (\(cnt))" : cat.title, systemImage: cat.icon)
                                        .font(.caption.bold())
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(abCategoryFilter == cat.id ? Color.blue : Color.gray.opacity(0.18), in: Capsule())
                                        .foregroundStyle(abCategoryFilter == cat.id ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

                    if saved.isEmpty {
                        Text(allSaved.isEmpty ? "Chưa có địa điểm đã lưu — bấm + Thêm ở góc trên để lưu nhiều địa chỉ." : "Chưa có địa điểm nào trong phân loại này.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(saved) { item in
                            let meta = categoryMeta(item.category)
                            HStack(spacing: 10) {
                                if abMultiSelect {
                                    Image(systemName: abSelectedIds.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(abSelectedIds.contains(item.id) ? .red : .secondary)
                                        .font(.title3)
                                } else {
                                    Image(systemName: meta.icon)
                                        .font(.subheadline)
                                        .foregroundStyle(.blue)
                                        .frame(width: 22)
                                }
                                Button {
                                    if abMultiSelect {
                                        if abSelectedIds.contains(item.id) { abSelectedIds.remove(item.id) } else { abSelectedIds.insert(item.id) }
                                    } else {
                                        showAddressBook = false
                                        nav.previewRoute(to: PlaceResult(name: item.name, address: item.address, lat: item.lat, lng: item.lng, placeId: item.id))
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(item.name).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                            if item.category != "saved" {
                                                Text(meta.title)
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(Color.blue.opacity(0.14), in: Capsule())
                                                    .foregroundStyle(.blue)
                                            }
                                        }
                                        if !item.address.isEmpty {
                                            Text(item.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                if !abMultiSelect {
                                    Button {
                                        openAddressEditor(existing: item, defaultCategory: "saved")
                                    } label: {
                                        Image(systemName: "pencil").font(.subheadline).foregroundStyle(.blue)
                                    }
                                    .buttonStyle(.borderless)
                                    Button(role: .destructive) {
                                        nav.removeSavedPlace(id: item.id)
                                    } label: {
                                        Image(systemName: "trash").font(.subheadline).foregroundStyle(.red)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { nav.removeSavedPlace(id: item.id) } label: {
                                    Label("Xóa", systemImage: "trash")
                                }
                                Button { openAddressEditor(existing: item, defaultCategory: "saved") } label: {
                                    Label("Sửa", systemImage: "pencil")
                                }.tint(.blue)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Địa điểm đã lưu (\(saved.count))")
                        Spacer()
                        if !saved.isEmpty {
                            Button(abMultiSelect ? "Xong" : "Chọn xóa") {
                                abMultiSelect.toggle()
                                if !abMultiSelect { abSelectedIds.removeAll() }
                            }
                            .font(.caption.bold())
                        }
                    }
                }

                if abMultiSelect && !abSelectedIds.isEmpty {
                    Section {
                        Button(role: .destructive) {
                            nav.removeSavedPlaces(ids: abSelectedIds)
                            abSelectedIds.removeAll()
                            abMultiSelect = false
                        } label: {
                            HStack {
                                Spacer()
                                Label("Xóa \(abSelectedIds.count) địa điểm đã chọn", systemImage: "trash.fill")
                                    .font(.subheadline.bold())
                                Spacer()
                            }
                        }
                    }
                }

                Section {
                    if nav.recentPlaces.isEmpty {
                        Text("Chưa có lịch sử tìm kiếm gần đây.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(nav.recentPlaces) { item in
                            Button {
                                showAddressBook = false
                                nav.previewRoute(to: PlaceResult(name: item.name, address: item.address, lat: item.lat, lng: item.lng, placeId: item.id))
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(.subheadline.bold()).foregroundStyle(.primary)
                                        if !item.address.isEmpty {
                                            Text(item.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Gần đây")
                        Spacer()
                        if !nav.recentPlaces.isEmpty {
                            Button("Xóa lịch sử") { nav.clearRecentPlaces() }.font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Sổ địa chỉ")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        openAddressEditor(existing: nil, defaultCategory: "saved")
                    } label: {
                        Label("Thêm", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") {
                        abMultiSelect = false
                        abSelectedIds.removeAll()
                        showAddressBook = false
                    }
                }
            }
            .sheet(isPresented: $showAddressEditor) {
                addressEditorSheet
            }
        }
    }

    private var addressEditorSheet: some View {
        NavigationStack {
            Form {
                Section("Thông tin địa điểm") {
                    TextField("Tên địa điểm (VD: Quán ăn, Bố mẹ...)", text: $editorName)
                    Picker("Phân loại", selection: $editorCategory) {
                        ForEach(Self.placeCategories, id: \.id) { cat in
                            Label(cat.title, systemImage: cat.icon).tag(cat.id)
                        }
                    }
                }

                Section("Chọn nhanh tọa độ") {
                    Button {
                        editorPickerRegion = MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: editorLat, longitude: editorLng),
                            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                        )
                        showEditorMapPicker = true
                    } label: {
                        Label("Chọn trên bản đồ", systemImage: "mappin.and.ellipse")
                    }
                    Button {
                        let pos = nav.frameState.currentPos
                        editorLat = pos.lat
                        editorLng = pos.lng
                        editorAddress = String(format: "%.5f, %.5f", pos.lat, pos.lng)
                    } label: {
                        Label("Lấy vị trí GPS hiện tại", systemImage: "location.fill")
                    }
                    if let route = nav.activeRoute, let dest = route.polyline.last {
                        Button {
                            editorLat = dest.lat
                            editorLng = dest.lng
                            if editorName.trimmingCharacters(in: .whitespaces).isEmpty {
                                editorName = route.destinationName
                            }
                            editorAddress = route.destinationName
                        } label: {
                            Label("Lấy điểm đích tuyến đang chọn (\(route.destinationName))", systemImage: "flag.fill")
                        }
                    }
                    Text(String(format: "Tọa độ: %.5f, %.5f", editorLat, editorLng))
                        .font(.caption).foregroundStyle(.secondary)
                    if !editorAddress.isEmpty {
                        Text(editorAddress).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("Tìm kiếm địa chỉ hoặc dán tọa độ (lat, lng)") {
                    HStack {
                        TextField("Nhập tên đường, địa điểm hoặc 21.028, 105.854", text: $editorSearchQuery)
                            .submitLabel(.search)
                            .onSubmit { runEditorSearch() }
                        Button("Tìm") { runEditorSearch() }
                            .buttonStyle(.borderedProminent)
                            .disabled(editorSearching)
                    }
                    if editorSearching {
                        ProgressView("Đang tìm...")
                    }
                    ForEach(editorSearchResults) { res in
                        Button {
                            editorLat = res.lat
                            editorLng = res.lng
                            if editorName.trimmingCharacters(in: .whitespaces).isEmpty {
                                editorName = res.name
                            }
                            editorAddress = res.address.isEmpty ? res.name : res.address
                            editorSearchResults = []
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(res.name).font(.subheadline.bold()).foregroundStyle(.primary)
                                if !res.address.isEmpty {
                                    Text(res.address).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(editingPlace == nil ? "Thêm địa chỉ" : "Sửa địa chỉ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { showAddressEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        if let ex = editingPlace {
                            nav.updateSavedPlace(id: ex.id, name: editorName, address: editorAddress, lat: editorLat, lng: editorLng, category: editorCategory)
                        } else {
                            nav.addCustomSavedPlace(name: editorName, address: editorAddress, lat: editorLat, lng: editorLng, category: editorCategory)
                        }
                        showAddressEditor = false
                    }
                    .bold()
                }
            }
            .sheet(isPresented: $showEditorMapPicker) {
                NavigationStack {
                    ZStack {
                        Map(coordinateRegion: $editorPickerRegion)
                            .ignoresSafeArea(edges: .bottom)
                        MapCrosshairPin()
                            .allowsHitTesting(false)
                        VStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Text(String(format: "Tọa độ: %.5f, %.5f", editorPickerRegion.center.latitude, editorPickerRegion.center.longitude))
                                    .font(.caption.monospacedDigit().bold())
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(.regularMaterial, in: Capsule())
                                Button {
                                    editorLat = editorPickerRegion.center.latitude
                                    editorLng = editorPickerRegion.center.longitude
                                    editorAddress = String(format: "%.5f, %.5f", editorLat, editorLng)
                                    showEditorMapPicker = false
                                } label: {
                                    Label("Xác nhận vị trí này", systemImage: "checkmark.circle.fill")
                                        .font(.subheadline.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 12))
                                        .foregroundStyle(.white)
                                }
                            }
                            .padding(16)
                        }
                    }
                    .navigationTitle("Chọn vị trí trên bản đồ")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Hủy") { showEditorMapPicker = false }
                        }
                    }
                }
            }
        }
    }

    private func runEditorSearch() {
        let q = editorSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        editorSearching = true
        Task {
            let res = await nav.searchPlacesForAddressBook(query: q)
            await MainActor.run {
                editorSearchResults = res
                editorSearching = false
            }
        }
    }

    private func quickFixedRow(category: String, title: String, icon: String) -> some View {
        let existing = nav.savedPlaces.first { $0.category == category }
        return HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.blue).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(existing?.address.isEmpty == false ? (existing?.address ?? "") : (existing?.name ?? "Chưa thiết lập"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let item = existing {
                Button("Đi tới") {
                    showAddressBook = false
                    nav.previewRoute(to: PlaceResult(name: item.name, address: item.address, lat: item.lat, lng: item.lng, placeId: item.id))
                }
                .font(.caption.bold())
                .buttonStyle(.borderedProminent)
                Button {
                    openAddressEditor(existing: item, defaultCategory: category)
                } label: {
                    Image(systemName: "pencil").font(.subheadline).foregroundStyle(.blue)
                }
                .buttonStyle(.borderless)
                Button(role: .destructive) {
                    nav.removeSavedPlace(id: item.id)
                } label: {
                    Image(systemName: "trash").font(.subheadline).foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
            } else {
                Button("Lưu GPS") {
                    let pos = nav.frameState.currentPos
                    nav.savePlace(PlaceResult(name: title, address: String(format: "%.5f, %.5f", pos.lat, pos.lng), lat: pos.lat, lng: pos.lng, placeId: category), category: category, label: title)
                }
                .font(.caption.bold())
                .buttonStyle(.bordered)
                Button {
                    openAddressEditor(existing: nil, defaultCategory: category)
                } label: {
                    Image(systemName: "plus.circle").font(.subheadline).foregroundStyle(.blue)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var settingsDeviceSection: some View {
        Section {
            HStack(spacing: 10) {
                Circle()
                    .fill(nav.ble.isConnected ? Color.green : Color.gray)
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nav.ble.isConnected ? (nav.ble.connectedName ?? "Thẻ E-Ink") : "Chưa kết nối thẻ")
                        .font(.headline.bold())
                        .lineLimit(1)
                    Text(nav.ble.isConnected ? (nav.ble.batteryPercent == nil && (nav.ble.batteryProbeStatus?.isEmpty == false) ? "MTU \(nav.ble.mtu) · \(nav.ble.batteryProbeStatus ?? "")" : "MTU \(nav.ble.mtu) · \(nav.batteryStatsSummary())") : "Bấm Quét để tìm thẻ E-Ink")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("Quét") {
                    showSettings = false
                    nav.ble.startScan()
                    showBleSheet = true
                }
                .font(.subheadline.bold())
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Color.blue, in: RoundedRectangle(cornerRadius: 11))
                .foregroundStyle(.white)
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                if let cg = nav.previewImage {
                    Image(decorative: cg, scale: 1.0)
                        .interpolation(.none).resizable()
                        .aspectRatio(250.0 / 128.0, contentMode: .fit)
                        .frame(width: 116)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.4), lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Đồng hồ: \(["Cơ bản", "Lớn + GPS", "Giờ", "7 ngày"][min(max(nav.settings.smartClockStyle, 0), 3)])")
                        .font(.subheadline.bold())
                    Text("B&W nhanh · 250×128")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Xoay \(nav.settings.rotationDeg)°")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(Color.gray.opacity(effectiveDark ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 12))
        } header: {
            HStack {
                Text("THIẾT BỊ E-INK")
                Spacer()
                Button {
                    nav.ble.readBatteryManually()
                } label: {
                    Text(nav.ble.batteryPercent.map { "PIN \($0)%" } ?? "PIN --%")
                        .font(.caption.bold())
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(effectiveDark ? 0.22 : 0.12), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(Color.blue)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var settingsDisplaySegmentedControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mặt đồng hồ chờ").font(.subheadline.bold())
            let clockOptions = [(0, "Cơ bản"), (1, "Lớn"), (2, "Giờ"), (3, "7 ngày")]
            HStack(spacing: 0) {
                ForEach(clockOptions, id: \.0) { val, lbl in
                    let active = nav.settings.smartClockStyle == val
                    Button(lbl) {
                        nav.settings.smartClockStyle = val
                        nav.sendSmartStandbyClock(fullRefresh: false, bwClearRefresh: true)
                    }
                    .font(.caption.bold())
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(active ? Color.blue : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                    .foregroundStyle(active ? Color.white : Color.secondary)
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color.gray.opacity(effectiveDark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 12))
        }

        VStack(alignment: .leading, spacing: 6) {
            Text("Tốc độ làm mới").font(.subheadline.bold())
            let modes = [(0, "0.2s"), (1, "0.5s"), (2, "1.0s"), (3, "3.0s"), (4, "5.0s")]
            HStack(spacing: 0) {
                ForEach(modes, id: \.0) { idx, lbl in
                    let active = nav.settings.fastRefreshMode == idx
                    Button(lbl) { nav.setFastRefreshMode(idx) }
                        .font(.caption.bold())
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(active ? Color.blue : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(active ? Color.white : Color.secondary)
                        .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color.gray.opacity(effectiveDark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                settingsDeviceSection

                Section("Giao diện & Màn hình") {
                    Picker("Chủ đề", selection: $nav.settings.themeMode) {
                        Text("Sáng").tag("LIGHT")
                        Text("Tối").tag("DARK")
                        Text("Tự động").tag("AUTO")
                    }
                    .pickerStyle(.segmented)

                    settingsDisplaySegmentedControls

                    Toggle("Màn hình mini E-Ink nổi", isOn: $showMiniPip)

                    Picker("Khử bóng mờ (Full)", selection: $nav.settings.fullRefreshEveryN) {
                        Text("Tắt").tag(0)
                        Text("6 lần").tag(6)
                        Text("10 lần").tag(10)
                        Text("15 lần").tag(15)
                        Text("20 lần").tag(20)
                        Text("30 lần").tag(30)
                        Text("50 lần").tag(50)
                        Text("75 lần").tag(75)
                        Text("100 lần").tag(100)
                    }
                    Picker("Hướng xoay thẻ", selection: $nav.settings.rotationDeg) {
                        Text("270° (Chuẩn)").tag(270)
                        Text("90°").tag(90)
                        Text("0°").tag(0)
                        Text("180°").tag(180)
                    }
                }

                Section("Bản đồ & Chuyến đi") {
                    Picker("Bản đồ điện thoại", selection: $mapEngine) {
                        Text("Google Maps").tag("google")
                        Text("OpenMap").tag("vector")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mapEngine) { next in
                        if next == "vector" {
                            nav.settings.mapType = "m"
                            nav.settings.showTraffic = false
                            nav.settings.showTransit = false
                            nav.settings.showBike = false
                        }
                    }
                    Toggle("Biển báo & ETC trên bản đồ", isOn: $showRoadSigns)
                    VStack(alignment: .leading) {
                        Text("Bán kính minimap: \(formatRadius(nav.settings.minimapRadiusMeters))")
                        Slider(value: Binding(get: { Double(nav.settings.minimapRadiusMeters) }, set: { nav.setMinimapRadius(Int($0)) }), in: 100...5000, step: 50)
                    }
                    Toggle("Smart Zoom minimap", isOn: $nav.settings.smartZoomEnabled)
                    Button {
                        showAutoClockSheet = true
                    } label: {
                        HStack {
                            Text("Tự về đồng hồ khi dừng").foregroundStyle(.primary)
                            Spacer()
                            Text(autoClockSummary).font(.caption).foregroundStyle(.blue)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Ghi nhật ký chuyến đi (\(nav.tripHistory.count))", isOn: $nav.settings.tripHistoryEnabled)
                    if !nav.tripHistory.isEmpty {
                        Button("Xoá tất cả lịch sử", role: .destructive) {
                            nav.clearTripHistory()
                        }
                        .font(.caption.bold())
                        ForEach(Array(nav.tripHistory.prefix(15))) { trip in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(trip.endLabel).font(.subheadline.bold()).lineLimit(1)
                                    Text("\(trip.dateText) · \(trip.startedAtText)→\(trip.endedAtText) · \(String(format: "%.1f", Double(trip.distanceMeters) / 1000.0)) km · TB \(trip.avgSpeedKmh) km/h")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Chạy lại") {
                                    showSettings = false
                                    nav.replayTrip(trip)
                                }
                                .font(.caption.bold())
                                Button(role: .destructive) {
                                    nav.deleteTripRecord(id: trip.id)
                                } label: {
                                    Image(systemName: "trash").font(.caption)
                                }
                            }
                        }
                    }
                }

                Section("Cảnh báo & Tích hợp") {
                    Button {
                        showAudioAlertsSheet = true
                    } label: {
                        HStack {
                            Text("Âm thanh & cảnh báo").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Hệ thống") {
                    Toggle("Cập nhật tự động", isOn: $updater.autoUpdateEnabled)
                    Button(updater.isChecking ? "Đang kiểm tra..." : "Kiểm tra bản mới") {
                        Task { await updater.checkAndAutoDownload(silentIfUpToDate: false, forceFresh: true) }
                    }
                    .disabled(updater.isChecking)
                    Button(updater.isDownloading ? "Đang tải .ipa..." : "Tải bản mới lưu vào máy (.ipa)") {
                        Task { await updater.downloadIpaAndSaveToDevice() }
                    }
                    .disabled(updater.isDownloading || updater.isChecking)
                    Text(updater.hintText).font(.caption).foregroundStyle(.secondary)
                    if updater.remoteIpaURLString != nil {
                        Button("Cập nhật LiveContainer") { updater.triggerLiveContainerInstall() }
                    }
                    Button {
                        showProxySheet = true
                    } label: {
                        HStack {
                            Text("Nâng cao (Proxy & Hướng dẫn)").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Chẩn đoán") {
                    Button {
                        showTestToolsSheet = true
                    } label: {
                        HStack {
                            Text("Công cụ thử nghiệm thẻ").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Thông tin & Ứng dụng khác") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("E-Ink Nav · v\(updater.currentVersion)").font(.subheadline.bold())
                        Text("Thiết kế & phát triển bởi Nguyễn Trí Sang · trisanghy")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        showCreditsSheet = true
                    } label: {
                        HStack {
                            Text("Credits & Khám phá ứng dụng").foregroundStyle(.primary)
                            Spacer()
                            Text("8 ứng dụng").font(.caption).foregroundStyle(.blue)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let siteUrl = URL(string: "https://trisanghy.github.io/") {
                        Link("Website dự án", destination: siteUrl)
                    }
                    if let ghUrl = URL(string: "https://github.com/trisanghy/trisanghy.github.io") {
                        Link("GitHub mã nguồn", destination: ghUrl)
                    }
                    if let prUrl = URL(string: "https://github.com/trisanghy/trisanghy.github.io/pulls") {
                        Link("Đóng góp / Pull request", destination: prUrl)
                    }
                    if let shareUrl = URL(string: "https://trisanghy.github.io/") {
                        ShareLink("Chia sẻ ứng dụng", item: shareUrl)
                    }
                    Text("© 2027 trisanghy · trisanghy.github.io")
                        .font(.caption2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .navigationTitle("Cài đặt")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showSettings = false }
                }
            }
            .sheet(isPresented: $showAudioAlertsSheet) { audioAlertsSheet }
            .sheet(isPresented: $showAutoClockSheet) { autoClockSheet }
            .sheet(isPresented: $showProxySheet) { proxySettingsSheet }
            .sheet(isPresented: $showTestToolsSheet) { testToolsSheet }
            .sheet(isPresented: $showCreditsSheet) { creditsSheet }
        }
    }

    private var autoClockSummary: String {
        guard nav.settings.autoClockOnArrive else { return "Tắt" }
        switch nav.settings.autoClockDelaySec {
        case 10: return "10s"
        case 20: return "20s"
        case 30: return "30s"
        case 60: return "1p"
        case 120: return "2p"
        case 300: return "5p"
        default: return "\(nav.settings.autoClockDelaySec)s"
        }
    }

    private var audioAlertsSheet: some View {
        NavigationStack {
            Form {
                Section("Âm thanh & Rung") {
                    Toggle("Cảnh báo giọng nói (tổng)", isOn: $nav.settings.voiceAlertsEnabled)
                    Toggle("Cảnh báo rung", isOn: $nav.settings.vibrationAlertsEnabled)
                }
                Section("Loại cảnh báo") {
                    Toggle("Chỉ dẫn rẽ / đến nơi / tìm lại đường", isOn: $nav.settings.alertTurnsEnabled)
                    Toggle("Cảnh báo quá tốc độ", isOn: $nav.settings.alertOverspeedEnabled)
                    Toggle("Đọc biển tốc độ giới hạn hiện tại", isOn: $nav.settings.alertCurrentSpeedLimitEnabled)
                    Toggle("Báo trước tốc độ giới hạn (250m)", isOn: $nav.settings.alertNextSpeedLimitEnabled)
                    Toggle("Biển khu dân cư (vào / ra)", isOn: $nav.settings.alertResidentialEnabled)
                    Toggle("Camera phạt nguội (500m / 250m)", isOn: $nav.settings.alertTrafficCameraEnabled)
                }
            }
            .navigationTitle("Âm thanh & cảnh báo")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showAudioAlertsSheet = false }
                }
            }
        }
    }

    private var autoClockSheet: some View {
        NavigationStack {
            Form {
                Section {
                    let options = [(0, "Tắt"), (10, "10 giây"), (20, "20 giây"), (30, "30 giây"), (60, "1 phút"), (120, "2 phút"), (300, "5 phút")]
                    ForEach(options, id: \.0) { sec, lbl in
                        let active = sec == 0 ? !nav.settings.autoClockOnArrive : (nav.settings.autoClockOnArrive && nav.settings.autoClockDelaySec == sec)
                        Button {
                            if sec == 0 {
                                nav.settings.autoClockOnArrive = false
                            } else {
                                nav.settings.autoClockOnArrive = true
                                nav.settings.autoClockDelaySec = sec
                            }
                            showAutoClockSheet = false
                        } label: {
                            HStack {
                                Text(lbl).foregroundStyle(.primary)
                                Spacer()
                                if active { Image(systemName: "checkmark").foregroundStyle(.blue) }
                            }
                        }
                    }
                } header: {
                    Text("Tự chuyển về mặt đồng hồ chờ sau khi dừng")
                }
            }
            .navigationTitle("Tự về đồng hồ")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { showAutoClockSheet = false }
                }
            }
        }
    }

    private var proxySettingsSheet: some View {
        NavigationStack {
            Form {
                Section("Cấu hình Proxy (tùy chọn)") {
                    TextField("URL Proxy (để trống = 100% Free)", text: $nav.settings.proxyBaseUrl)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("X-App-Token", text: $nav.settings.appToken)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Dùng 100% Free (Không cần Proxy)") {
                        nav.settings.proxyBaseUrl = ""
                        nav.settings.appToken = ""
                    }
                }
                Section("Hướng dẫn cài đặt Proxy") {
                    Text("1. Vào Google Cloud Console, bật Places API (New) và Routes API rồi tạo API Key.")
                        .font(.caption)
                    Text("2. Mở Terminal trên máy tính (Node.js 18+) và chạy lệnh tạo Cloudflare Worker:")
                        .font(.caption)
                    Text("curl -fsSL https://raw.githubusercontent.com/trisanghy/trisanghy.github.io/tools/eink-nav/tools/eink-nav/scripts/setup-proxy.sh | bash")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                    Text("3. Dán URL Proxy và X-App-Token vào 2 ô phía trên.")
                        .font(.caption)
                }
            }
            .navigationTitle("Proxy nâng cao")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showProxySheet = false }
                }
            }
        }
    }

    private var testToolsSheet: some View {
        NavigationStack {
            Form {
                Section("Thử nghiệm thẻ E-Ink") {
                    Button("Gửi ảnh thử 1 chạm") { nav.sendTestFrameNow() }
                        .disabled(!nav.ble.isConnected)
                    Button("Về mặt đồng hồ chờ") { nav.sendSmartStandbyClock(fullRefresh: false) }
                        .disabled(!nav.ble.isConnected)
                }
            }
            .navigationTitle("Công cụ thử nghiệm")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showTestToolsSheet = false }
                }
            }
        }
    }

    private var creditsSheet: some View {
        let apps: [(name: String, badge: String, desc: String, url: String)] = [
            ("Open Car Auto", "Mới", "Thay thế Android Auto toàn diện (Banking Shield, OEM Coach, đa màn hình)", "https://github.com/trisanghy/open-car-auto"),
            ("Netspeed", "Mới", "Theo dõi tốc độ mạng, phần cứng, quạt PWM & Firewall (Windows 11 / macOS)", "https://github.com/trisanghy/netspeed"),
            ("Android Deep Optimizer", "Công cụ", "Tối ưu sâu Android qua ADB không cần root (macOS & Windows)", "https://trisanghy.github.io/#du-an"),
            ("Open Media Player", "Media", "Trình phát nhạc, video & IPTV đa nền tảng đồng bộ lời LRCLIB", "https://trisanghy.github.io/#du-an"),
            ("Open IPTV Pro", "TV", "Xem truyền hình IPTV hiện đại, nhẹ và mượt mà", "https://trisanghy.github.io/projects/open-iptv-pro/"),
            ("Keep Screen On", "Tiện ích", "Giữ sáng màn hình thông minh theo ứng dụng & lịch hẹn", "https://trisanghy.github.io/projects/open-awake/"),
            ("UE BOOM Control", "Âm thanh", "Điều khiển loa UE BOOM / MEGABOOM & tinh chỉnh EQ", "https://trisanghy.github.io/ue/"),
            ("Open Clipboard Pro", "Tiện ích", "Quản lý lịch sử clipboard & đồng bộ thông minh", "https://trisanghy.github.io/projects/open-clipboard-pro/")
        ]
        return NavigationStack {
            List {
                ForEach(Array(apps.enumerated()), id: \.offset) { _, app in
                    if let url = URL(string: app.url) {
                        Link(destination: url) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(app.name) · \(app.badge)")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)
                                Text(app.desc)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Hệ sinh thái trisanghy")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showCreditsSheet = false }
                }
            }
        }
    }

    private var bleScannerSheet: some View {
        NavigationStack {
            List {
                if nav.ble.isConnected {
                    Section("Đang kết nối") {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(nav.ble.connectedName ?? "Thẻ E-Ink").font(.headline)
                                Text("Đã kết nối · MTU \(nav.ble.mtu)").font(.caption).foregroundStyle(.green)
                            }
                            Spacer()
                            Button("Ngắt kết nối", role: .destructive) {
                                nav.ble.disconnect()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                        }
                    }
                }

                Section(nav.ble.isScanning ? "Đang quét thiết bị..." : "Thiết bị tìm thấy") {
                    if nav.ble.devices.isEmpty {
                        Text(nav.ble.isScanning ? "Đang tìm thẻ NRF_EPD gần đây..." : "Chưa thấy thẻ nào — bấm Quét lại")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(nav.ble.devices) { dev in
                        Button {
                            nav.ble.connect(device: dev)
                            showBleSheet = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text((dev.isNrfEpd ? "★ [E-Ink] " : "") + dev.name).font(.headline)
                                    Text("RSSI: \(dev.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Kết nối").foregroundStyle(.blue)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chọn thẻ E-Ink")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { nav.ble.stopScan(); showBleSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Quét lại") { nav.ble.startScan() }
                }
            }
            .onDisappear { nav.ble.stopScan() }
        }
    }

    private func formatRadius(_ m: Int) -> String {
        m >= 1000 ? String(format: "%.1fkm", Double(m) / 1000.0) : "\(m)m"
    }

    private func maneuverArrow(_ m: String) -> String {
        switch m.uppercased() {
        case "TURN_LEFT", "TURN_SHARP_LEFT": return "↰"
        case "TURN_RIGHT", "TURN_SHARP_RIGHT": return "↱"
        case "TURN_SLIGHT_LEFT", "FORK_LEFT", "RAMP_LEFT": return "↖"
        case "TURN_SLIGHT_RIGHT", "FORK_RIGHT", "RAMP_RIGHT": return "↗"
        case "UTURN_LEFT", "UTURN_RIGHT": return "↶"
        case "ROUNDABOUT_LEFT", "ROUNDABOUT_RIGHT": return "⟳"
        case "ARRIVE": return "⚑"
        default: return "↑"
        }
    }
}

private struct TeardropPinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let cx = rect.midX
        let r = w * 0.48
        let cy = rect.minY + r
        var p = Path()
        p.move(to: CGPoint(x: cx, y: rect.maxY))
        p.addCurve(
            to: CGPoint(x: cx - r, y: cy),
            control1: CGPoint(x: cx - w * 0.14, y: rect.maxY - h * 0.28),
            control2: CGPoint(x: cx - r, y: cy + r * 0.72)
        )
        p.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addCurve(
            to: CGPoint(x: cx, y: rect.maxY),
            control1: CGPoint(x: cx + r, y: cy + r * 0.72),
            control2: CGPoint(x: cx + w * 0.14, y: rect.maxY - h * 0.28)
        )
        p.closeSubpath()
        return p
    }
}

private struct MapCrosshairPin: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.black.opacity(0.42))
                .frame(width: 24, height: 1)
            Rectangle()
                .fill(Color.black.opacity(0.42))
                .frame(width: 1, height: 24)
            Ellipse()
                .fill(Color.black.opacity(0.28))
                .frame(width: 14, height: 5)
            Circle()
                .fill(Color.white)
                .frame(width: 10, height: 10)
                .shadow(color: .black.opacity(0.35), radius: 1.5)
            Circle()
                .fill(Color(red: 0.918, green: 0.263, blue: 0.208))
                .frame(width: 5.5, height: 5.5)
            ZStack {
                TeardropPinShape()
                    .fill(Color(red: 0.918, green: 0.263, blue: 0.208))
                    .overlay(TeardropPinShape().stroke(Color.white, lineWidth: 2))
                Circle()
                    .fill(Color.white)
                    .frame(width: 11, height: 11)
                    .offset(y: -8)
            }
            .frame(width: 30, height: 42)
            .shadow(color: .black.opacity(0.32), radius: 4, y: 2)
            .offset(y: -21)
        }
    }
}

private struct MotorcycleIcon: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let sx = w / 24.0
            let sy = h / 16.0
            ZStack {
                // Rear & front wheels
                Circle()
                    .stroke(lineWidth: max(1.5, 1.8 * sx))
                    .frame(width: 6.2 * sx, height: 6.2 * sy)
                    .position(x: 5.0 * sx, y: 12.2 * sy)
                Circle()
                    .stroke(lineWidth: max(1.5, 1.8 * sx))
                    .frame(width: 6.2 * sx, height: 6.2 * sy)
                    .position(x: 19.0 * sx, y: 12.2 * sy)
                // Motorcycle body: rear fender, seat, fuel tank, handlebar, front fork
                Path { path in
                    path.move(to: CGPoint(x: 3.5 * sx, y: 7.2 * sy))
                    path.addLine(to: CGPoint(x: 9.8 * sx, y: 7.2 * sy))
                    path.addLine(to: CGPoint(x: 12.4 * sx, y: 4.5 * sy))
                    path.addLine(to: CGPoint(x: 16.6 * sx, y: 4.5 * sy))
                    path.addLine(to: CGPoint(x: 15.2 * sx, y: 2.2 * sy))
                    path.addLine(to: CGPoint(x: 13.4 * sx, y: 2.2 * sy))
                }
                .stroke(style: StrokeStyle(lineWidth: max(1.5, 1.8 * sx), lineCap: .round, lineJoin: .round))
                Path { path in
                    // Engine/chassis triangle + front fork to front wheel
                    path.move(to: CGPoint(x: 5.0 * sx, y: 12.2 * sy))
                    path.addLine(to: CGPoint(x: 11.5 * sx, y: 11.6 * sy))
                    path.addLine(to: CGPoint(x: 15.8 * sx, y: 6.4 * sy))
                    path.addLine(to: CGPoint(x: 19.0 * sx, y: 12.2 * sy))
                }
                .stroke(style: StrokeStyle(lineWidth: max(1.4, 1.6 * sx), lineCap: .round, lineJoin: .round))
                Path { path in
                    // Headlight + front shield
                    path.move(to: CGPoint(x: 16.2 * sx, y: 4.5 * sy))
                    path.addLine(to: CGPoint(x: 18.8 * sx, y: 5.4 * sy))
                }
                .stroke(style: StrokeStyle(lineWidth: max(1.6, 2.0 * sx), lineCap: .round))
            }
        }
    }
}
