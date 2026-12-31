import SwiftUI

struct ContentView: View {
    @StateObject private var nav = NavigationController()
    @State private var searchQuery = ""
    @State private var showBleSheet = false

    var body: some View {
        NavigationStack {
            List {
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

                // 3. Google Maps Search & Mock Navigation
                Section("Dẫn đường Google Maps & Giả lập tại bàn") {
                    HStack {
                        TextField("Tìm điểm đến (vd: Hồ Gươm)...", text: $searchQuery)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { nav.search(query: searchQuery) }
                        Button("Tìm") {
                            nav.search(query: searchQuery)
                        }
                        .buttonStyle(.bordered)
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
                            Button("Bắt đầu đi (GPS thật)") {
                                nav.startRealNavigation(to: place)
                            }
                            .buttonStyle(.borderedProminent)
                            .font(.caption)
                        }
                        .padding(.vertical, 2)
                    }

                    HStack(spacing: 10) {
                        Button(nav.isMockMode ? "Đang giả lập..." : "▶ Giả lập GPS tại bàn") {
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

                // 4. Quick Settings
                Section("Cài đặt nhanh") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("URL Cloudflare Worker Proxy").font(.caption).foregroundStyle(.secondary)
                        TextField("https://...", text: $nav.settings.proxyBaseUrl)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote.monospaced())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("X-App-Token").font(.caption).foregroundStyle(.secondary)
                        TextField("Token", text: $nav.settings.appToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote.monospaced())
                    }

                    Toggle("Ưu tiên B&W Fast / Partial Refresh", isOn: $nav.settings.fastPartialRefresh)

                    Picker("Khử bóng mờ Full Refresh sau", selection: $nav.settings.fullRefreshEveryN) {
                        ForEach(5...8, id: \.self) { n in
                            Text("\(n) lần cập nhật").tag(n)
                        }
                    }

                    Picker("Góc xoay RAM 2.13\"", selection: $nav.settings.rotationDeg) {
                        Text("90° (mặc định ESL)").tag(90)
                        Text("270°").tag(270)
                        Text("0°").tag(0)
                        Text("180°").tag(180)
                    }

                    Picker("Phương tiện", selection: $nav.settings.travelMode) {
                        Text("Xe máy (TWO_WHEELER)").tag("TWO_WHEELER")
                        Text("Ô tô (DRIVE)").tag("DRIVE")
                    }

                    Button("Lưu cài đặt & Xin quyền GPS nền") {
                        nav.saveSettings()
                        nav.requestLocationPermissions()
                    }
                }
            }
            .navigationTitle("E-Ink Nav")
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
