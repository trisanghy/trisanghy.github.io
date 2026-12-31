import SwiftUI

struct ContentView: View {
    @StateObject private var nav = NavigationController()
    @StateObject private var updater = SelfUpdater()
    @State private var searchQuery = ""
    @State private var showBleSheet = false

    var body: some View {
        NavigationStack {
            List {
                if let msg = updater.statusText {
                    Section("Cập nhật tự động") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(msg).font(.footnote.bold()).foregroundStyle(.green)
                            if let fileURL = updater.downloadedIpaURL {
                                HStack(spacing: 10) {
                                    Button("Cập nhật LiveContainer") {
                                        updater.triggerLiveContainerInstall()
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .font(.caption)

                                    ShareLink(item: fileURL) {
                                        Text("Gửi file .ipa")
                                    }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                                }
                            }
                        }
                    }
                }

                // 1. Live 250x128 1-bit Preview inside ESL Bezel
                Section("Xem trước trực tiếp 250×128 (1-bit CPU)") {
                    VStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(white: 0.92))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.45), lineWidth: 1.5))
                            if let cg = nav.previewImage {
                                Image(decorative: cg, scale: 1.0)
                                    .interpolation(.none)
                                    .resizable()
                                    .aspectRatio(250.0 / 128.0, contentMode: .fit)
                                    .border(Color.black, width: 1.5)
                                    .padding(10)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        HStack {
                            Text(nav.statusMessage)
                                .font(.caption.bold())
                            Spacer()
                            Text("\(nav.frameState.shortLabel) · \(GeoMath.formatDistanceCompact(nav.frameState.distanceToTurnMeters))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text("\(nav.ble.lastTransferInfo) · \(nav.lastRefreshReason)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 4)
                }

                // 2. BLE Tag Section
                Section("Thẻ E-Ink BLE (NRF_EPD)") {
                    HStack {
                        Circle()
                            .fill(nav.ble.isConnected ? Color.green : Color.gray)
                            .frame(width: 9, height: 9)
                        if nav.ble.isConnected {
                            Text("\(nav.ble.connectedName ?? "NRF_EPD") · MTU \(nav.ble.mtu) · \(nav.ble.rleSupport ? "RLE v1.6" : "Raw")")
                                .font(.subheadline)
                        } else {
                            Text(nav.ble.bluetoothStateText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        Button("Quét thẻ BLE") {
                            nav.ble.startScan()
                            showBleSheet = true
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Gửi test 1 chạm") {
                            nav.sendTestFrameNow()
                        }
                        .buttonStyle(.bordered)
                        .disabled(!nav.ble.isConnected)

                        Button("Về Đồng hồ") {
                            nav.ble.returnToClockMode()
                        }
                        .buttonStyle(.bordered)
                        .disabled(!nav.ble.isConnected)
                    }
                    .font(.caption)
                }

                // 3. Interactive Phone Map + Search & Mock Navigation
                Section("Bản đồ dẫn đường & Tìm địa điểm") {
                    PhoneNavMapView(
                        isNavigating: nav.isNavigating,
                        route: nav.activeRoute,
                        frame: nav.frameState
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))

                    HStack {
                        TextField("Nhập tên nơi đến hoặc dán link Google Maps...", text: $searchQuery)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { nav.search(query: searchQuery) }
                        Button("Tìm") {
                            nav.search(query: searchQuery)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(nav.isSearching)
                    }

                    if let err = nav.errorBanner {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    ForEach(nav.searchResults) { place in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(place.name).font(.subheadline.bold())
                            if !place.address.isEmpty {
                                Text(place.address).font(.caption).foregroundStyle(.secondary)
                            }
                            Button("▶ Bắt đầu đi tới đây") {
                                nav.searchResults = []
                                nav.startRealNavigation(to: place)
                            }
                            .buttonStyle(.borderedProminent)
                            .font(.caption)
                        }
                        .padding(.vertical, 2)
                    }

                    HStack(spacing: 10) {
                        Button(nav.isMockMode ? "Đang chạy thử..." : "▶ Chạy thử tại bàn") {
                            nav.startMockNavigation()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("■ Dừng") {
                            nav.stopNavigation()
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .disabled(!nav.isNavigating)
                    }
                    .font(.caption)
                }

                // 4. Quick Everyday Settings
                Section("Cài đặt nhanh") {
                    Toggle("Làm mới nhanh không chớp (Fast Partial)", isOn: $nav.settings.fastPartialRefresh)

                    Picker("Hướng xoay màn hình 2.13\"", selection: $nav.settings.rotationDeg) {
                        Text("270° (Đúng chiều chuẩn thẻ)").tag(270)
                        Text("90° (Đảo ngược 180°)").tag(90)
                        Text("0°").tag(0)
                        Text("180°").tag(180)
                    }

                    Picker("Khử bóng mờ (Full Refresh) sau", selection: $nav.settings.fullRefreshEveryN) {
                        ForEach(5...8, id: \.self) { n in
                            Text("\(n) lần cập nhật").tag(n)
                        }
                    }

                    Picker("Phương tiện", selection: $nav.settings.travelMode) {
                        Text("Xe máy").tag("TWO_WHEELER")
                        Text("Ô tô").tag("DRIVE")
                    }

                    Button("Lưu & Gửi lại khung hình") {
                        nav.saveSettings()
                        nav.requestLocationPermissions()
                        nav.sendTestFrameNow()
                    }

                    DisclosureGroup("Cài đặt nâng cao (Google Proxy riêng)") {
                        Text("Để trống = dùng tìm kiếm & định tuyến miễn phí tích hợp sẵn.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("URL Cloudflare Worker (tùy chọn)", text: $nav.settings.proxyBaseUrl)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote.monospaced())
                        TextField("X-App-Token (tùy chọn)", text: $nav.settings.appToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote.monospaced())
                    }
                }

                Section("Cập nhật ứng dụng (v\(updater.currentVersion))") {
                    Toggle("Cập nhật tự động (tự nghe bản mới)", isOn: $updater.autoUpdateEnabled)
                    Text(updater.hintText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Quét bản mới thủ công") {
                        Task { await updater.checkAndAutoDownload(silentIfUpToDate: false, forceFresh: true) }
                    }
                }
            }
            .navigationTitle("E-Ink Nav v\(updater.currentVersion)")
            .onAppear {
                updater.syncAutoListener()
            }
            .sheet(isPresented: $showBleSheet) {
                NavigationStack {
                    List(nav.ble.devices) { dev in
                        Button {
                            nav.ble.connect(device: dev)
                            showBleSheet = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text((dev.isNrfEpd ? "★ " : "") + dev.name).font(.headline)
                                    Text(dev.id.uuidString).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(dev.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationTitle("Chọn thẻ NRF_EPD")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Đóng") {
                                nav.ble.stopScan()
                                showBleSheet = false
                            }
                        }
                    }
                }
            }
        }
    }
}
