import SwiftUI

struct ContentView: View {
    @StateObject private var nav = NavigationController()
    @StateObject private var updater = SelfUpdater()
    @Environment(\.colorScheme) private var systemScheme

    @State private var searchQuery = ""
    @State private var showSettings = false
    @State private var showBleSheet = false
    @State private var pipExpanded = false
    @State private var satelliteMode = false
    @State private var pinMode = false
    @State private var pinCoords = LatLng(lat: 21.0285, lng: 105.8542)
    @State private var zoomTrigger = 0
    @State private var zoomDelta = 1
    @State private var recenterTrigger = 0
    @State private var fitTrigger = 0
    @State private var pinchBaseRadius = 260
    @State private var searchTask: Task<Void, Never>?
    @State private var suppressNextSearch = false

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

    private var isArrived: Bool {
        nav.isNavigating &&
        nav.frameState.maneuver.uppercased() == "ARRIVE" &&
        nav.frameState.distanceToTurnMeters <= 35 &&
        nav.frameState.remainingTotalMeters <= 35
    }

    var body: some View {
        ZStack {
            PhoneNavMapView(
                isNavigating: nav.isNavigating,
                route: nav.activeRoute,
                frame: nav.frameState,
                isDark: effectiveDark,
                satellite: satelliteMode,
                pinMode: pinMode,
                zoomTrigger: zoomTrigger,
                zoomDelta: zoomDelta,
                recenterTrigger: recenterTrigger,
                fitTrigger: fitTrigger,
                onPickPin: { lat, lng in
                    nav.previewRoute(to: PlaceResult(name: "Điểm ghim trên bản đồ", address: "", lat: lat, lng: lng, placeId: ""))
                },
                onPinCenterMoved: { lat, lng in
                    pinCoords = LatLng(lat: lat, lng: lng)
                }
            )
            .ignoresSafeArea()

            if pinMode {
                VStack(spacing: 4) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(.red)
                        .shadow(radius: 3)
                    Button("Chọn điểm này") {
                        pinMode = false
                        nav.previewRoute(to: PlaceResult(name: "Điểm ghim trên bản đồ", address: "", lat: pinCoords.lat, lng: pinCoords.lng, placeId: ""))
                    }
                    .buttonStyle(.borderedProminent)
                    .font(.caption.bold())
                }
            }

            VStack(spacing: 8) {
                if nav.isNavigating {
                    navTurnBanner
                } else {
                    exploreTopBar
                }

                if !nav.isNavigating {
                    HStack {
                        Button { pinMode.toggle() } label: {
                            Label(pinMode ? "Đang ghim" : "Ghim điểm", systemImage: "mappin.and.ellipse")
                                .font(.caption.bold())
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                }

                Spacer()

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        if nav.isNavigating {
                            VStack(spacing: 0) {
                                Text("\(nav.frameState.speedKmh)").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                                Text("km/h").font(.system(size: 9)).foregroundStyle(.white.opacity(0.8))
                            }
                            .frame(width: 48, height: 48)
                            .background(Color.black.opacity(0.82), in: Circle())
                        }
                        einkLivePipCard
                    }
                    Spacer()
                    if !pipExpanded {
                        VStack(spacing: 8) {
                            mapFab(icon: satelliteMode ? "map" : "globe.asia.australia.fill") { satelliteMode.toggle() }
                            mapFab(icon: "plus") { zoomDelta = 1; zoomTrigger += 1 }
                            mapFab(icon: "minus") { zoomDelta = -1; zoomTrigger += 1 }
                            if nav.activeRoute != nil {
                                mapFab(icon: "arrow.up.left.and.arrow.down.right") { fitTrigger += 1 }
                            }
                            mapFab(icon: "location.fill") { recenterTrigger += 1 }
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 12)

                bottomSheetView
            }
        }
        .preferredColorScheme(preferredScheme)
        .onAppear {
            nav.requestLocationPermission()
            updater.syncAutoListener()
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showBleSheet) { bleScannerSheet }
    }

    private var exploreTopBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Tìm kiếm trên bản đồ...", text: $searchQuery)
                    .submitLabel(.search)
                    .onSubmit { nav.search(query: searchQuery) }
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
                Button { nav.ble.startScan(); showBleSheet = true } label: {
                    HStack(spacing: 4) {
                        Circle().fill(nav.ble.isConnected ? Color.green : Color.gray).frame(width: 7, height: 7)
                        Text("E-Ink").font(.caption.bold())
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background((nav.ble.isConnected ? Color.green.opacity(0.16) : Color.gray.opacity(0.16)), in: Capsule())
                }
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 16))
                        .padding(7)
                        .background(Color.gray.opacity(0.16), in: Circle())
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)

            if updater.downloadedIpaURL != nil, let ver = updater.availableVersion {
                HStack(spacing: 8) {
                    Text("✓ Đã tải bản v\(ver)").font(.caption.bold()).foregroundStyle(.green)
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

            if !nav.searchResults.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(nav.searchResults.prefix(6)) { place in
                            Button {
                                searchTask?.cancel()
                                suppressNextSearch = true
                                searchQuery = place.name
                                nav.searchResults = []
                                nav.previewRoute(to: place)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name).font(.subheadline.bold()).foregroundStyle(.primary)
                                    if !place.address.isEmpty {
                                        Text(place.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                            }
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 230)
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
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill").foregroundStyle(.white)
                        .padding(8).background(Color.white.opacity(0.18), in: Circle())
                }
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
            HStack {
                Text(formatRadius(nav.frameState.minimapRadiusMeters))
                    .font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.blue.opacity(0.15), in: Capsule())
                Text("Mở rộng").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button(nav.fastRefreshModeShortLabel) {
                    nav.cycleFastRefreshMode()
                }
                .font(.caption2.bold())
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.gray.opacity(0.18), in: Capsule())
            }
        }
        .padding(7)
        .frame(maxWidth: pipExpanded ? .infinity : 206)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .onTapGesture { withAnimation(.spring(response: 0.28)) { pipExpanded.toggle() } }
        .gesture(
            MagnificationGesture()
                .onChanged { scale in
                    let next = Int(Double(pinchBaseRadius) / Double(scale))
                    nav.setMinimapRadius(min(max(next, 100), 5000))
                }
                .onEnded { _ in pinchBaseRadius = nav.frameState.minimapRadiusMeters }
        )
        .onAppear { pinchBaseRadius = nav.frameState.minimapRadiusMeters }
    }

    private var bottomSheetView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if nav.isNavigating {
                HStack(spacing: 10) {
                    Button { nav.stopNavigation(keepRoute: false) } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                            .frame(width: 42, height: 42).background(Color.gray.opacity(0.16), in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        let mins = max(1, Int(((Double(nav.frameState.remainingTotalMeters) / 1000.0) / 30.0 * 60.0).rounded()))
                        Text(isArrived ? "Bạn đã đến nơi" : (mins >= 60 ? "\(mins / 60) giờ \(mins % 60) phút" : "\(mins) phút"))
                            .font(.title3.bold()).foregroundStyle(.green)
                        Text("\(GeoMath.formatDistanceCompact(nav.frameState.remainingTotalMeters)) · \(nav.frameState.etaText)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !nav.isMockMode && !isArrived {
                        Button("▶ Thử") { nav.startMockNavigation() }
                            .font(.caption.bold()).padding(.horizontal, 12).padding(.vertical, 9)
                            .background(Color.blue.opacity(0.16), in: Capsule())
                    }
                    if isArrived {
                        Button {
                            nav.stopNavigation(keepRoute: false)
                            nav.ble.returnToClockMode()
                        } label: {
                            Text("🕐").font(.system(size: 19))
                                .frame(width: 42, height: 42).background(Color.gray.opacity(0.16), in: Circle())
                        }
                    }
                }
                if nav.isMockMode {
                    HStack {
                        Text("Tốc độ chạy thử: \(Int(nav.mockSpeedKmh)) km/h").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $nav.mockSpeedKmh, in: 10...250, step: 10)
                    }
                }
            } else {
                Text(nav.statusMessage).font(.headline).lineLimit(1)
                Text("\(nav.ble.lastTransferInfo) · \(nav.lastRefreshReason)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 8) {
                    Button {
                        if nav.activeRoute != nil { nav.startActiveRouteReal() }
                        else if !searchQuery.isEmpty { nav.search(query: searchQuery) }
                    } label: {
                        Label("Bắt đầu", systemImage: "play.fill")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(Color.blue, in: Capsule()).foregroundStyle(.white)
                    }
                    Button { searchTask?.cancel(); nav.searchResults = []; nav.startMockNavigation() } label: {
                        Text("Chạy thử").font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(Color.blue.opacity(0.16), in: Capsule())
                    }
                    Button { nav.ble.returnToClockMode() } label: {
                        Text("🕐").font(.system(size: 18))
                            .frame(width: 42, height: 42).background(Color.gray.opacity(0.16), in: Circle())
                    }
                    if nav.activeRoute != nil {
                        Button { nav.stopNavigation(keepRoute: false) } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.red)
                                .frame(width: 42, height: 42).background(Color.red.opacity(0.15), in: Circle())
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26))
        .shadow(color: .black.opacity(0.18), radius: 12, y: -2)
        .padding(.horizontal, 8).padding(.bottom, 10)
    }

    private func mapFab(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                .frame(width: 40, height: 40).background(.regularMaterial, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 5, y: 2)
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("Giao diện (Sáng / Tối / Tự động)") {
                    Picker("Giao diện", selection: $nav.settings.themeMode) {
                        Text("☀ Sáng").tag("LIGHT")
                        Text("🌙 Tối").tag("DARK")
                        Text("⚡ Tự động").tag("AUTO")
                    }
                    .pickerStyle(.segmented)
                    Text("Tự động theo chế độ tối của máy hoặc ban đêm (18:00 – 06:00).")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Chế độ làm mới E-Ink (6 mức)") {
                    let modes = [
                        (0, "Siêu tốc 0.25s"), (1, "Cục bộ 0.35s"), (2, "Rõ nét 0.55s"),
                        (3, "Đậm 0.9s"), (4, "Khử mờ 5s"), (5, "Full 0x05")
                    ]
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(modes, id: \.0) { idx, label in
                            let active = nav.settings.fastRefreshMode == idx
                            Button(label) { nav.setFastRefreshMode(idx) }
                                .font(.caption2.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(active ? Color.blue : Color.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(active ? Color.white : Color.primary)
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    Picker("Khử bóng mờ (Full) sau mỗi", selection: $nav.settings.fullRefreshEveryN) {
                        Text("Tắt").tag(0)
                        Text("6 lần (khuyên dùng)").tag(6)
                        Text("10 lần").tag(10)
                        Text("15 lần").tag(15)
                        Text("30 lần").tag(30)
                    }
                }

                Section("Bản đồ & Thẻ E-Ink BLE") {
                    VStack(alignment: .leading) {
                        Text("Bán kính minimap E-Ink: \(formatRadius(nav.settings.minimapRadiusMeters))")
                        Slider(value: Binding(get: { Double(nav.settings.minimapRadiusMeters) }, set: { nav.setMinimapRadius(Int($0)) }), in: 100...5000, step: 50)
                    }
                    Picker("Phương tiện", selection: $nav.settings.travelMode) {
                        Text("Xe máy").tag("TWO_WHEELER")
                        Text("Ô tô").tag("DRIVE")
                    }
                    Picker("Hướng xoay thẻ", selection: $nav.settings.rotationDeg) {
                        Text("270° (Chuẩn)").tag(270)
                        Text("90°").tag(90)
                        Text("0°").tag(0)
                        Text("180°").tag(180)
                    }
                    Button("Quét thẻ BLE") { showSettings = false; nav.ble.startScan(); showBleSheet = true }
                    Button("Gửi test 1 chạm") { nav.sendTestFrameNow() }.disabled(!nav.ble.isConnected)
                }

                Section("Cập nhật & Proxy (v\(updater.currentVersion))") {
                    Toggle("Cập nhật tự động (nghe mỗi 8s)", isOn: $updater.autoUpdateEnabled)
                    Button(updater.isChecking ? "Đang kiểm tra..." : "Quét bản mới") {
                        Task { await updater.checkAndAutoDownload(silentIfUpToDate: false, forceFresh: true) }
                    }
                    .disabled(updater.isChecking)
                    Text(updater.hintText).font(.caption).foregroundStyle(.secondary)
                    if updater.downloadedIpaURL != nil {
                        Button("Cập nhật LiveContainer") { updater.triggerLiveContainerInstall() }
                    }
                    TextField("URL Proxy (để trống = 100% Free)", text: $nav.settings.proxyBaseUrl)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("X-App-Token", text: $nav.settings.appToken)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Dùng 100% Free (Không cần Proxy)") {
                        nav.settings.proxyBaseUrl = ""
                        nav.settings.appToken = ""
                    }
                }
            }
            .navigationTitle("Cài đặt E-Ink Nav")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showSettings = false }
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
                                    Text(dev.name).font(.headline)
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
            }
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
