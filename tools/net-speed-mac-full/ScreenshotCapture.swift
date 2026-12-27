import AppKit
import Foundation

// MARK: - Automated Headless Retina Screenshot Capture for CI Showcase

func runScreenshotCapture(outputDir: String) -> Int32 {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let fm = FileManager.default
    do {
        try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)
    } catch {
        fputs("CAPTURE_FAIL: Cannot create outputDir \(outputDir): \(error)\n", stderr)
        return 1
    }

    // Configure showcase settings (Vietnamese, Dark default, Auto-Temp Balanced fan preset)
    let settings = Settings.shared
    settings.language = .vi
    settings.theme = .dark
    settings.unit = .mbps
    settings.trackingMode = .sinceAppLaunch
    settings.showUpload = true
    settings.showDownload = true
    settings.showMenuCPU = true
    settings.showMenuRAM = true
    settings.pinMonitorOnTop = true
    settings.fanMode = .autoTemp
    settings.fanPreset = .balanced
    settings.fanManualPercent = 58
    settings.fanCurveMinTempC = 45
    settings.fanCurveMaxTempC = 82
    settings.fanCurveMinPercent = 30
    settings.fanCurveMaxPercent = 90

    KeepAwakeManager.shared.activate(preset: .hour1)

    let engine = SessionMonitorEngine()
    let sampleSnap = makeShowcaseSnapshot()
    engine.debugOverrideSnapshot = sampleSnap

    AppNetworkBlocker.shared.setDebugRecordsForCapture([
        BlockedAppRecord(
            key: "/Applications/Adobe Creative Cloud.app",
            displayName: "Adobe Creative Cloud",
            bundlePath: "/Applications/Adobe Creative Cloud.app",
            execPath: "/Applications/Adobe Creative Cloud.app/Contents/MacOS/Creative Cloud",
            blockedAt: Date().addingTimeInterval(-1420),
            mode: .sandboxIPDeny
        ),
        BlockedAppRecord(
            key: "/Applications/UE Boom Control.app",
            displayName: "UE Boom Control",
            bundlePath: "/Applications/UE Boom Control.app",
            execPath: "/Applications/UE Boom Control.app/Contents/MacOS/UEBoomControl",
            blockedAt: Date().addingTimeInterval(-640),
            mode: .sandboxIPDeny
        ),
        BlockedAppRecord(
            key: "/Applications/Dropbox.app",
            displayName: "Dropbox",
            bundlePath: "/Applications/Dropbox.app",
            execPath: "/Applications/Dropbox.app/Contents/MacOS/Dropbox",
            blockedAt: Date().addingTimeInterval(-185),
            mode: .strictProcessBlock
        )
    ])

    let popup = MonitorPopupController(sessionEngine: engine)
    let widget = DesktopWidgetController()
    let settingsWin = SettingsWindowController()

    widget.applyTheme()
    widget.update(
        downBps: sampleSnap.systemDownBps,
        upBps: sampleSnap.systemUpBps,
        totalBytes: sampleSnap.sessionTotalDownBytes &+ sampleSnap.sessionTotalUpBytes,
        cpuPercent: sampleSnap.systemCPUPercent,
        ramUsedBytes: sampleSnap.systemRAMUsedBytes,
        ramTotalBytes: sampleSnap.systemRAMTotalBytes,
        battery: sampleSnap.battery,
        sparklinePoints: sampleSnap.netSparkline,
        force: true
    )

    func renderViewBitmap(_ view: NSView, theme: AppTheme, cornerRadius: CGFloat = 18) -> NSImage {
        let size = view.bounds.size
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()

        let scale: CGFloat = 2.0
        let pxW = max(1, Int(size.width * scale))
        let pxH = max(1, Int(size.height * scale))

        guard let viewRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return NSImage(size: size)
        }
        viewRep.size = size
        view.cacheDisplay(in: view.bounds, to: viewRep)

        // Composite onto a realistic macOS frosted-glass backdrop matching the theme
        let composed = NSImage(size: size, flipped: false) { rect in
            let clipPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
            clipPath.addClip()
            showcaseBackdropColor(for: theme).setFill()
            rect.fill()
            viewRep.draw(in: rect)
            return true
        }
        return composed
    }

    func saveShowcaseCanvas(
        filename: String,
        title: String,
        subtitle: String,
        canvasBgTop: NSColor,
        canvasBgBottom: NSColor,
        cards: [(label: String, image: NSImage, cornerRadius: CGFloat)]
    ) -> Bool {
        let padX: CGFloat = 34
        let padTop: CGFloat = 78
        let padBottom: CGFloat = 34
        let gap: CGFloat = 28
        let labelH: CGFloat = 24

        let totalCardW = cards.reduce(CGFloat(0)) { $0 + $1.image.size.width } + gap * CGFloat(max(0, cards.count - 1))
        let maxCardH = cards.map { $0.image.size.height }.max() ?? 400
        let canvasW = max(620, totalCardW + padX * 2)
        let canvasH = padTop + labelH + maxCardH + padBottom

        let scale: CGFloat = 2.0
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvasW * scale),
            pixelsHigh: Int(canvasH * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return false }
        rep.size = NSSize(width: canvasW, height: canvasH)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high

        let fullRect = NSRect(x: 0, y: 0, width: canvasW, height: canvasH)
        if let grad = NSGradient(starting: canvasBgTop, ending: canvasBgBottom) {
            grad.draw(in: fullRect, angle: -90)
        } else {
            canvasBgTop.setFill()
            fullRect.fill()
        }

        // Title & Subtitle header
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.95)
        ]
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.68)
        ]
        NSAttributedString(string: title, attributes: titleAttrs)
            .draw(at: NSPoint(x: padX, y: canvasH - 40))
        NSAttributedString(string: subtitle, attributes: subAttrs)
            .draw(at: NSPoint(x: padX, y: canvasH - 61))

        // Cards row
        let startX = (canvasW - totalCardW) / 2.0
        var cursorX = startX
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.82)
        ]

        for card in cards {
            let w = card.image.size.width
            let h = card.image.size.height
            let cardY = padBottom + (maxCardH - h) / 2.0
            let cardRect = NSRect(x: cursorX, y: cardY, width: w, height: h)

            // Label above card
            let lbl = NSAttributedString(string: card.label, attributes: labelAttrs)
            lbl.draw(at: NSPoint(x: cursorX + 4, y: cardY + h + 7))

            // Soft macOS window shadow
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
            shadow.shadowBlurRadius = 24
            shadow.shadowOffset = NSSize(width: 0, height: -8)
            shadow.set()
            NSColor.black.withAlphaComponent(0.01).setFill()
            NSBezierPath(roundedRect: cardRect, xRadius: card.cornerRadius, yRadius: card.cornerRadius).fill()
            NSGraphicsContext.restoreGraphicsState()

            card.image.draw(in: cardRect)
            cursorX += w + gap
        }

        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else { return false }
        let outURL = URL(fileURLWithPath: outputDir).appendingPathComponent(filename)
        do {
            try pngData.write(to: outURL)
            print("CAPTURED: \(outURL.path) (\(Int(canvasW))x\(Int(canvasH)) @2x)")
            return true
        } catch {
            fputs("CAPTURE_FAIL: write \(filename): \(error)\n", stderr)
            return false
        }
    }

    func applyThemeAll(_ theme: AppTheme) {
        settings.theme = theme
        popup.applyTheme()
        widget.applyTheme()
        settingsWin.applyTheme()
    }

    // 1. Network + CPU (Keep Screen Awake) + Desktop Widget (Dark)
    settings.showMenuPing = true
    settings.showMenuCpuTemp = true
    settings.showMenuGpu = true
    settings.showMenuFan = true
    settings.showMenuPower = true
    settings.notchAwareCompact = true
    settings.showFloatingBar = true
    settings.overlayStyle = .singleLineBar
    settings.overlayClickThrough = true
    settings.pinnedTabs = [.gpu, .fan]
    settings.chargeLimitEnabled = true
    settings.chargeLimitPercent = 80
    settings.monthlyDataQuotaGB = 100

    let floatingBar = FloatingOverlayBarController()
    let pinnedGpu = PinnedTabCardController(tab: .gpu, offsetIndex: 0)
    let pinnedFan = PinnedTabCardController(tab: .fan, offsetIndex: 1)

    applyThemeAll(.dark)
    floatingBar.applyThemeAndOverlaySettings()
    floatingBar.update(snapshot: sampleSnap, force: true)
    pinnedGpu.applyThemeAndOverlaySettings()
    pinnedGpu.update(snapshot: sampleSnap)
    pinnedFan.applyThemeAndOverlaySettings()
    pinnedFan.update(snapshot: sampleSnap)

    popup.applyLocalization()
    popup.selectTabForCapture(.network)
    let imgNet = renderViewBitmap(popup.captureSurfaceView, theme: .dark)
    popup.selectTabForCapture(.cpu)
    let imgCpu = renderViewBitmap(popup.captureSurfaceView, theme: .dark)
    let imgWidget = renderViewBitmap(widget.captureSurfaceView, theme: .dark)
    let imgFloatBar = renderViewBitmap(floatingBar.captureSurfaceView, theme: .dark, cornerRadius: 17)
    let imgPinGpu = renderViewBitmap(pinnedGpu.captureSurfaceView, theme: .dark, cornerRadius: 15)
    let imgPinFan = renderViewBitmap(pinnedFan.captureSurfaceView, theme: .dark, cornerRadius: 15)

    // Stack Pro Menu Bar + Floating Bar + Pinned Cards + Widget in right column
    let menuBarImg = StatusBarRenderer.makeImage(
        uploadBps: sampleSnap.systemUpBps,
        downloadBps: sampleSnap.systemDownBps,
        cpuPercent: sampleSnap.systemCPUPercent,
        ramPercent: 62.5,
        showUpload: true,
        showDownload: true,
        hideArrows: false,
        hideUnit: false,
        unit: .mbps,
        showCPU: true,
        showRAM: true,
        hideCpuRamIcons: false,
        hideCpuRamPercent: false,
        pingMs: sampleSnap.ping.currentMs,
        cpuTempC: sampleSnap.fan.cpuTempC,
        gpuPercent: sampleSnap.gpu.utilizationPercent,
        fanRpm: sampleSnap.fan.fans.first?.currentRpm,
        powerWatts: abs(sampleSnap.battery.primaryPowerWatts),
        showPing: true,
        showCpuTemp: true,
        showGpu: true,
        showFan: true,
        showPower: true,
        notchAwareCompact: false,
        thermalAlertTempC: 85,
        showSparkline: true,
        sparklinePoints: sampleSnap.netSparkline
    )
    let rightColW: CGFloat = max(imgWidget.size.width + 20, min(520, imgFloatBar.size.width))
    let rightColH: CGFloat = 626
    let rightCol = NSImage(size: NSSize(width: rightColW, height: rightColH), flipped: false) { _ in
        // 1. Pro Notch-Aware Menu Bar preview at top
        let mbPill = NSRect(x: 0, y: rightColH - 42, width: rightColW, height: 34)
        NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.17, alpha: 0.96).setFill()
        NSBezierPath(roundedRect: mbPill, xRadius: 10, yRadius: 10).fill()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        NSBezierPath(roundedRect: mbPill.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10).stroke()
        let tintedMenu = NSImage(size: menuBarImg.size, flipped: false) { r in
            menuBarImg.draw(in: r)
            NSColor.white.set()
            r.fill(using: .sourceAtop)
            return true
        }
        let mScale = min(1.0, (rightColW - 20) / max(1, tintedMenu.size.width))
        let mw = tintedMenu.size.width * mScale
        let mh = tintedMenu.size.height * mScale
        tintedMenu.draw(in: NSRect(x: (rightColW - mw) / 2.0, y: mbPill.minY + (mbPill.height - mh) / 2.0, width: mw, height: mh))

        // 2. Single-Line Floating Overlay Bar (A1)
        let fbScale = min(1.0, rightColW / max(1, imgFloatBar.size.width))
        let fbw = imgFloatBar.size.width * fbScale
        let fbh = imgFloatBar.size.height * fbScale
        imgFloatBar.draw(in: NSRect(x: (rightColW - fbw) / 2.0, y: rightColH - 96, width: fbw, height: fbh))

        // 3. Two Pop-Out Pinned Tab Mini-HUDs side-by-side
        let cardGap: CGFloat = 12
        let pW = (rightColW - cardGap) / 2.0
        let pH = pW * (imgPinGpu.size.height / max(1, imgPinGpu.size.width))
        let pinY = rightColH - 118 - pH
        imgPinGpu.draw(in: NSRect(x: 0, y: pinY, width: pW, height: pH))
        imgPinFan.draw(in: NSRect(x: pW + cardGap, y: pinY, width: pW, height: pH))

        // 4. Desktop Widget centered below
        let wx = (rightColW - imgWidget.size.width) / 2.0
        imgWidget.draw(in: NSRect(x: wx, y: 12, width: imgWidget.size.width, height: imgWidget.size.height))
        return true
    }

    var ok = true
    ok = ok && saveShowcaseCanvas(
        filename: "01_network_cpu_widget_dark.png",
        title: "MacNetspeed Full v2.2.0 — Mạng (ICMP · VPN · Wi-Fi 6E) · CPU (IOReport W & GHz) · Menu Bar Sparkline",
        subtitle: "Native Swift / AppKit / IOReport (Zero-Root) / Apple SMC M1–M6 · macOS Universal (arm64 + x86_64)",
        canvasBgTop: NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.19, alpha: 1.0),
        canvasBgBottom: NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.09, alpha: 1.0),
        cards: [
            ("Tab Mạng (ICMP · VPN ON · Wi-Fi 6E 160MHz · 7 ngày)", imgNet, 18),
            ("Tab CPU (P/E-Core · Xung GHz & Công suất SoC IOReport)", imgCpu, 18),
            ("Menu Bar Sparkline · Thanh nổi ⌘⇧O · Thẻ Ghim · Widget", rightCol, 18)
        ]
    )

    // 2. GPU + RAM (Pressure & Trim) + Disk (NVMe SMART COM + Top Disk I/O Apps)
    popup.selectTabForCapture(.gpu)
    let imgGpu = renderViewBitmap(popup.captureSurfaceView, theme: .dark)
    popup.selectTabForCapture(.ram)
    let imgRam = renderViewBitmap(popup.captureSurfaceView, theme: .dark)
    popup.selectTabForCapture(.disk)
    let imgDisk = renderViewBitmap(popup.captureSurfaceView, theme: .dark)

    ok = ok && saveShowcaseCanvas(
        filename: "02_gpu_ram_disk_pro.png",
        title: "MacNetspeed Full v2.2.0 — GPU (IOAccelerator) · RAM (Áp lực & Dọn RAM) · Ổ đĩa (NVMe SMART & Top I/O)",
        subtitle: "NVMe SMART COM thật (TBW · Đọc TB · °C · Giờ chạy) + Top App đọc/ghi Ổ đĩa qua proc_pid_rusage không gọi CLI",
        canvasBgTop: NSColor(calibratedRed: 0.10, green: 0.09, blue: 0.20, alpha: 1.0),
        canvasBgBottom: NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.10, alpha: 1.0),
        cards: [
            ("Tab GPU (Renderer · Tiler · VRAM)", imgGpu, 18),
            ("Tab RAM (Áp lực RAM · Swap · ⚡ Dọn RAM)", imgRam, 18),
            ("Tab Ổ đĩa (NVMe SMART COM · Top App đọc/ghi)", imgDisk, 18)
        ]
    )

    // 3. Thermal/Fan (Vector Radial Gauges + SMC M1-M6) + Battery (Charge Limiter 80% + Bluetooth Batteries)
    popup.selectTabForCapture(.fan)
    let imgFan = renderViewBitmap(popup.captureSurfaceView, theme: .dark)
    popup.selectTabForCapture(.battery)
    let imgBat = renderViewBitmap(popup.captureSurfaceView, theme: .dark)

    ok = ok && saveShowcaseCanvas(
        filename: "03_fan_thermal_battery.png",
        title: "MacNetspeed Full v2.2.0 — Quạt Apple SMC (Ftst M1–M6) · Pin Sạc 80% & Pin Thiết bị Bluetooth",
        subtitle: "3 Đồng hồ vòng cung SVG · Mở khóa SMC Ftst=1 Apple Silicon · Pin AirPods L/R/Case, UE BOOM & Magic Mouse",
        canvasBgTop: NSColor(calibratedRed: 0.07, green: 0.14, blue: 0.16, alpha: 1.0),
        canvasBgBottom: NSColor(calibratedRed: 0.04, green: 0.06, blue: 0.09, alpha: 1.0),
        cards: [
            ("Tab Nhiệt/Quạt (SVG Gauge + Apple SMC M1–M6)", imgFan, 18),
            ("Tab Pin (Sạc 56W · Giới hạn 80% · Pin Bluetooth)", imgBat, 18)
        ]
    )

    // 4. Connections (Search + Direct Block) + Blocked (Seatbelt)
    popup.selectTabForCapture(.connections)
    let imgConn = renderViewBitmap(popup.captureSurfaceView, theme: .dark)
    popup.selectTabForCapture(.blocked)
    let imgBlocked = renderViewBitmap(popup.captureSurfaceView, theme: .dark)

    ok = ok && saveShowcaseCanvas(
        filename: "04_connections_and_blocked.png",
        title: "MacNetspeed Full v2.2.0 — Kết nối (Tìm nhanh · Copy IP · Chặn trực tiếp) · Đã chặn Seatbelt",
        subtitle: "Lọc tức thì PID/IP · Bấm Chặn mạng tầng kernel ngay trên từng dòng socket TCP/UDP",
        canvasBgTop: NSColor(calibratedRed: 0.14, green: 0.08, blue: 0.12, alpha: 1.0),
        canvasBgBottom: NSColor(calibratedRed: 0.05, green: 0.04, blue: 0.07, alpha: 1.0),
        cards: [
            ("Tab Kết nối (Tìm kiếm · Copy IP · Chặn trực tiếp)", imgConn, 18),
            ("Tab Đã chặn (Seatbelt IP/DNS + Mở ngoại tuyến)", imgBlocked, 18)
        ]
    )

    // 5. 5-Section macOS System Settings Sidebar (Section 2 Menu Bar Sparkline + Section 4 Alerts/SMC)
    settingsWin.selectSectionForCapture(1)
    let imgSet2 = renderViewBitmap(settingsWin.captureSurfaceView, theme: .dark)
    settingsWin.selectSectionForCapture(3)
    let imgSet4 = renderViewBitmap(settingsWin.captureSurfaceView, theme: .dark)

    ok = ok && saveShowcaseCanvas(
        filename: "05_settings_updater_credits.png",
        title: "MacNetspeed Full v2.2.0 — Cài đặt Sidebar 5 mục (Menu Bar Mini-Sparkline · Thông báo macOS)",
        subtitle: "Ghim & Thanh nổi · Menu Bar Sparkline & Tai thỏ · Mạng/Ping/Data · Pin 80% & Cảnh báo macOS · 5 App",
        canvasBgTop: NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.16, alpha: 1.0),
        canvasBgBottom: NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.08, alpha: 1.0),
        cards: [
            ("Mục 2: Menu Bar chống Tai thỏ · Biểu đồ Mini Sparkline", imgSet2, 18),
            ("Mục 4: Pin 80% (Apple SMC) · Thông báo macOS · SMAppService", imgSet4, 18)
        ]
    )

    // 6. Themes Showcase (Light, Midnight, Nord, Rose)
    var themeCards: [(String, NSImage, CGFloat)] = []
    let showcaseThemes: [(AppTheme, String, MonitorTab)] = [
        (.light, "Light · Mạng & VPN/Wi-Fi 6E", .network),
        (.midnight, "Midnight · CPU IOReport W/GHz", .cpu),
        (.nord, "Nord · Pin & Bluetooth", .battery),
        (.rose, "Rose · NVMe SMART & Top I/O", .disk)
    ]
    for (th, lbl, tab) in showcaseThemes {
        applyThemeAll(th)
        popup.selectTabForCapture(tab)
        themeCards.append((lbl, renderViewBitmap(popup.captureSurfaceView, theme: th), 18))
    }

    ok = ok && saveShowcaseCanvas(
        filename: "06_themes_showcase.png",
        title: "MacNetspeed Full v2.2.0 — Bộ 9 Giao diện (Light · Midnight · Nord · Rose)",
        subtitle: "Kính mờ native NSVisualEffectView không viền vuông góc · Hỗ trợ trọn vẹn IOReport, NVMe SMART & Bluetooth",
        canvasBgTop: NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.18, alpha: 1.0),
        canvasBgBottom: NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.10, alpha: 1.0),
        cards: themeCards
    )

    KeepAwakeManager.shared.deactivate()
    return ok ? 0 : 1
}

private func showcaseBackdropColor(for theme: AppTheme) -> NSColor {
    switch theme {
    case .light:
        return NSColor(calibratedRed: 0.94, green: 0.95, blue: 0.98, alpha: 1.0)
    case .rose:
        return NSColor(calibratedRed: 0.98, green: 0.93, blue: 0.95, alpha: 1.0)
    case .amoled:
        return NSColor(calibratedRed: 0.03, green: 0.03, blue: 0.04, alpha: 1.0)
    case .midnight:
        return NSColor(calibratedRed: 0.07, green: 0.10, blue: 0.17, alpha: 1.0)
    case .nord:
        return NSColor(calibratedRed: 0.15, green: 0.18, blue: 0.24, alpha: 1.0)
    case .emerald:
        return NSColor(calibratedRed: 0.06, green: 0.13, blue: 0.11, alpha: 1.0)
    case .dark, .transparent, .system:
        return NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.17, alpha: 1.0)
    }
}

private func makeShowcaseSnapshot() -> SessionMonitorSnapshot {
    let safari = AppTarget(key: "/Applications/Safari.app", displayName: "Safari", bundlePath: "/Applications/Safari.app", execPath: "/Applications/Safari.app/Contents/MacOS/Safari", pids: [412])
    let xcode = AppTarget(key: "/Applications/Xcode.app", displayName: "Xcode", bundlePath: "/Applications/Xcode.app", execPath: "/Applications/Xcode.app/Contents/MacOS/Xcode", pids: [819])
    let chrome = AppTarget(key: "/Applications/Google Chrome.app", displayName: "Google Chrome", bundlePath: "/Applications/Google Chrome.app", execPath: nil, pids: [1024])
    let zalo = AppTarget(key: "/Applications/Zalo.app", displayName: "Zalo", bundlePath: "/Applications/Zalo.app", execPath: nil, pids: [1488])
    let spotify = AppTarget(key: "/Applications/Spotify.app", displayName: "Spotify", bundlePath: "/Applications/Spotify.app", execPath: nil, pids: [2040])
    let windowServer = AppTarget(key: "proc:/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", displayName: "WindowServer", bundlePath: nil, execPath: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", pids: [152])

    let bat = BatteryStatus(
        hasBattery: true,
        percent: 80,
        isCharging: true,
        isPluggedIn: true,
        isFullyCharged: false,
        powerWatts: 38.4,
        batteryVoltageV: 12.62,
        batteryAmps: 3.04,
        adapterInputWatts: 56.2,
        adapterInputVoltageV: 20.0,
        adapterInputAmps: 2.81,
        systemLoadWatts: 17.8,
        adapterWatts: 67,
        healthPercent: 96,
        cycleCount: 118,
        temperatureC: 33.4,
        minutesRemaining: nil,
        minutesToFull: 28
    )

    let fan = FanTelemetrySnapshot(
        fans: [
            FanUnitReading(index: 0, name: "Quạt trái (CPU)", currentRpm: 3180, minRpm: 1200, maxRpm: 5800, isManual: true),
            FanUnitReading(index: 1, name: "Quạt phải (GPU)", currentRpm: 3040, minRpm: 1200, maxRpm: 5600, isManual: true)
        ],
        cpuTempC: 61.5,
        gpuTempC: 54.2,
        targetPercent: 55,
        hasSMC: true,
        needsAdminForWrite: false,
        sensorSource: "Apple SMC M1–M6 (Ftst Unlocked)"
    )

    let gpu = MacGpuSnapshot(
        modelName: "Apple M3 Max (40-core GPU)",
        utilizationPercent: 34.8,
        rendererPercent: 31.0,
        tilerPercent: 18.5,
        vramUsedBytes: 6_442_450_944,
        vramTotalBytes: 38_654_705_664
    )

    let disk = MacDiskSnapshot(
        readMBps: 412.6,
        writeMBps: 184.3,
        volumes: [
            MacVolumeInfo(name: "Macintosh HD", path: "/", totalBytes: 1_000_000_000_000, usedBytes: 618_000_000_000),
            MacVolumeInfo(name: "Data SSD (Thunderbolt)", path: "/Volumes/DataSSD", totalBytes: 2_000_000_000_000, usedBytes: 842_000_000_000)
        ]
    )

    let thermals: [MacThermalZoneItem] = [
        MacThermalZoneItem(zone: "SoC", name: "Apple Silicon Performance Core", tempC: 61.5, peakTempC: 74.2),
        MacThermalZoneItem(zone: "GPU", name: "GPU Core Die", tempC: 54.2, peakTempC: 66.8),
        MacThermalZoneItem(zone: "SSD", name: "NVMe NAND Flash A", tempC: 44.0, peakTempC: 49.5),
        MacThermalZoneItem(zone: "RAM", name: "Unified Memory Proximity", tempC: 41.8, peakTempC: 45.1),
        MacThermalZoneItem(zone: "Battery", name: "AppleSmartBattery", tempC: 33.4, peakTempC: 35.8)
    ]

    let connections: [MacConnectionEntry] = [
        MacConnectionEntry(pid: 412, appName: "Safari", proto: "TCP", endpoint: "192.168.1.18:54210->142.250.199.78:443", remoteIp: "142.250.199.78", state: "ESTABLISHED"),
        MacConnectionEntry(pid: 1024, appName: "Google Chrome", proto: "UDP", endpoint: "192.168.1.18:59102->172.217.24.14:443", remoteIp: "172.217.24.14", state: "QUIC"),
        MacConnectionEntry(pid: 819, appName: "Xcode", proto: "TCP", endpoint: "192.168.1.18:51884->140.82.114.4:443", remoteIp: "140.82.114.4", state: "ESTABLISHED"),
        MacConnectionEntry(pid: 1488, appName: "Zalo", proto: "TCP", endpoint: "192.168.1.18:50942->120.138.76.19:443", remoteIp: "120.138.76.19", state: "ESTABLISHED"),
        MacConnectionEntry(pid: 2040, appName: "Spotify", proto: "TCP", endpoint: "192.168.1.18:52310->35.186.224.25:4070", remoteIp: "35.186.224.25", state: "ESTABLISHED")
    ]

    let ping = PingSnapshot(host: "1.1.1.1", currentMs: 14.0, avgMs: 15.2, jitterMs: 0.9, lossPercent: 0.0, isOnline: true)
    let wifi = MacWifiSnapshot(
        interfaceName: "en0",
        isWifiConnected: true,
        rssiDbm: -52,
        noiseDbm: -91,
        transmitRateMbps: 2400,
        channelNumber: 149,
        bandLabel: "6 GHz",
        localIP: "192.168.1.18",
        isPersonalHotspot: false
    )
    let vpnWifi = VpnAndWifiExtras(
        isVpnActive: true,
        wifiPhyLabel: "Wi-Fi 6E",
        channelWidthMHz: "160 MHz",
        securityLabel: "WPA3",
        publicIP: "113.161.74.205"
    )
    let daily: [DailyUsagePoint] = [
        DailyUsagePoint(dayKey: "2026-12-21", shortLabel: "T2", downBytes: 8_200_000_000, upBytes: 1_400_000_000, isToday: false),
        DailyUsagePoint(dayKey: "2026-12-22", shortLabel: "T3", downBytes: 11_400_000_000, upBytes: 2_100_000_000, isToday: false),
        DailyUsagePoint(dayKey: "2026-12-23", shortLabel: "T4", downBytes: 6_800_000_000, upBytes: 1_100_000_000, isToday: false),
        DailyUsagePoint(dayKey: "2026-12-24", shortLabel: "T5", downBytes: 13_600_000_000, upBytes: 2_400_000_000, isToday: false),
        DailyUsagePoint(dayKey: "2026-12-25", shortLabel: "T6", downBytes: 5_100_000_000, upBytes: 900_000_000, isToday: false),
        DailyUsagePoint(dayKey: "2026-12-26", shortLabel: "T7", downBytes: 9_800_000_000, upBytes: 1_600_000_000, isToday: false),
        DailyUsagePoint(dayKey: "2026-12-27", shortLabel: "CN", downBytes: 12_400_000_000, upBytes: 2_200_000_000, isToday: true)
    ]
    let appleSi = AppleSiliconTelemetry(
        hasHybridCores: true,
        pCoreCount: 12,
        eCoreCount: 4,
        pCorePercent: 42.5,
        eCorePercent: 18.2,
        memoryPressure: .normal,
        swapUsedBytes: 536_870_912,
        swapTotalBytes: 2_147_483_648,
        isLowPowerMode: false,
        ssdSmartHealthPercent: 99,
        ssdTotalWrittenTB: 18.4
    )
    let ioRep = IOReportPowerAndFreq(
        cpuPowerW: 9.4,
        gpuPowerW: 6.2,
        anePowerW: 0.8,
        ramPowerW: 1.6,
        pciPowerW: 0.4,
        pCoreFreqMHz: 3680,
        eCoreFreqMHz: 2420,
        overallFreqMHz: 3050,
        available: true
    )
    let nvme = NvmeSmartDetails(
        healthPercent: 99,
        temperatureC: 42,
        totalReadTB: 31.6,
        totalWrittenTB: 18.4,
        powerOnHours: 1420,
        powerCycles: 286,
        availableSparePercent: 100
    )
    let diskApps: [AppDiskEntry] = [
        AppDiskEntry(pid: 819, appName: "Xcode", readBytesPerSec: 265_000_000, writeBytesPerSec: 124_000_000),
        AppDiskEntry(pid: 1024, appName: "Google Chrome", readBytesPerSec: 84_000_000, writeBytesPerSec: 36_000_000),
        AppDiskEntry(pid: 412, appName: "Safari", readBytesPerSec: 42_000_000, writeBytesPerSec: 18_500_000)
    ]
    let btBats: [BluetoothBatteryItem] = [
        BluetoothBatteryItem(name: "AirPods Pro 2", detail: "L 92% · R 88% · Case 100%", primaryPercent: 88, symbolName: "airpodspro"),
        BluetoothBatteryItem(name: "UE BOOM 3", detail: "74%", primaryPercent: 74, symbolName: "hifispeaker.fill"),
        BluetoothBatteryItem(name: "Magic Mouse", detail: "62%", primaryPercent: 62, symbolName: "magicmouse.fill")
    ]

    return SessionMonitorSnapshot(
        startTime: Date().addingTimeInterval(-3825),
        hasInitialized: true,
        systemDownBps: 18_450_000,
        systemUpBps: 3_120_000,
        sessionTotalDownBytes: 4_820_000_000,
        sessionTotalUpBytes: 642_000_000,
        systemCPUPercent: 28.4,
        peakSystemCPUPercent: 76.2,
        systemRAMUsedBytes: 24_159_191_040,
        systemRAMTotalBytes: 38_654_705_664,
        peakSystemRAMBytes: 27_917_287_424,
        battery: bat,
        fan: fan,
        gpu: gpu,
        disk: disk,
        thermals: thermals,
        connections: connections,
        netSparkline: [2_100_000, 4_400_000, 6_200_000, 11_800_000, 9_500_000, 14_200_000, 19_600_000, 15_100_000, 12_800_000, 17_900_000, 24_500_000, 21_300_000, 18_200_000, 16_400_000, 22_800_000, 26_100_000, 20_500_000, 18_900_000, 21_600_000],
        cpuSparkline: [14, 18, 22, 31, 45, 52, 38, 29, 26, 33, 41, 36, 28, 24, 30, 35, 31, 27, 28.4],
        gpuSparkline: [12, 15, 21, 29, 44, 51, 48, 36, 32, 39, 42, 37, 33, 28, 35, 41, 38, 36, 34.8],
        ramSparkline: [55, 56, 58, 59, 61, 63, 64, 62, 61, 62, 63, 64, 63, 62, 62, 63, 62, 62, 62.5],
        diskReadSparkline: [45, 82, 120, 260, 490, 610, 380, 240, 190, 320, 440, 510, 410, 350, 460, 520, 480, 430, 412.6],
        diskWriteSparkline: [18, 34, 52, 95, 180, 240, 165, 110, 88, 140, 210, 195, 170, 145, 190, 225, 205, 190, 184.3],
        batteryPercentHistory: [71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 80, 80, 80, 80, 80, 80, 80],
        batteryWattsHistory: [61, 60, 59, 58, 58, 57, 57, 56, 56, 57, 56, 55, 56, 56, 56, 56.2, 56.2],
        fanRpmHistory: [1800, 1950, 2200, 2600, 3100, 3550, 3400, 3200, 3050, 3120, 3280, 3320, 3240, 3190, 3180],
        cpuTempHistory: [48, 50, 54, 59, 64, 68, 66, 63, 61, 62, 64, 63, 62, 61.8, 61.5],
        networkApps: [
            AppNetworkEntry(target: safari, liveDownBps: 10_200_000, liveUpBps: 1_100_000, sessionDownBytes: 2_380_000_000, sessionUpBytes: 245_000_000),
            AppNetworkEntry(target: chrome, liveDownBps: 5_400_000, liveUpBps: 980_000, sessionDownBytes: 1_450_000_000, sessionUpBytes: 198_000_000),
            AppNetworkEntry(target: xcode, liveDownBps: 1_950_000, liveUpBps: 640_000, sessionDownBytes: 612_000_000, sessionUpBytes: 112_000_000),
            AppNetworkEntry(target: zalo, liveDownBps: 620_000, liveUpBps: 290_000, sessionDownBytes: 248_000_000, sessionUpBytes: 64_000_000),
            AppNetworkEntry(target: spotify, liveDownBps: 280_000, liveUpBps: 110_000, sessionDownBytes: 130_000_000, sessionUpBytes: 23_000_000)
        ],
        cpuApps: [
            AppCPUEntry(target: xcode, currentPercent: 14.2, peakPercent: 64.5),
            AppCPUEntry(target: safari, currentPercent: 6.8, peakPercent: 28.4),
            AppCPUEntry(target: chrome, currentPercent: 4.5, peakPercent: 22.1),
            AppCPUEntry(target: windowServer, currentPercent: 2.1, peakPercent: 11.8)
        ],
        ramApps: [
            AppRAMEntry(target: xcode, currentBytes: 6_840_000_000, peakBytes: 8_120_000_000),
            AppRAMEntry(target: chrome, currentBytes: 4_520_000_000, peakBytes: 5_210_000_000),
            AppRAMEntry(target: safari, currentBytes: 3_180_000_000, peakBytes: 3_640_000_000),
            AppRAMEntry(target: zalo, currentBytes: 1_120_000_000, peakBytes: 1_290_000_000),
            AppRAMEntry(target: spotify, currentBytes: 740_000_000, peakBytes: 820_000_000)
        ],
        energyApps: [
            AppEnergyEntry(target: xcode, energyImpact: 34.2, peakImpact: 82.0, cpuPercent: 14.2),
            AppEnergyEntry(target: safari, energyImpact: 14.8, peakImpact: 39.5, cpuPercent: 6.8),
            AppEnergyEntry(target: chrome, energyImpact: 11.4, peakImpact: 31.2, cpuPercent: 4.5),
            AppEnergyEntry(target: zalo, energyImpact: 4.2, peakImpact: 12.1, cpuPercent: 1.6)
        ],
        ping: ping,
        wifi: wifi,
        dailyUsage: daily,
        monthlyUsedBytes: 73_444_000_000,
        appleSilicon: appleSi,
        ioReport: ioRep,
        nvmeSmart: nvme,
        diskApps: diskApps,
        vpnWifi: vpnWifi,
        bluetoothBatteries: btBats,
        thermalThrottle: .normal
    )
}
