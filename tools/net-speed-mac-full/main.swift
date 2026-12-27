import AppKit
import Foundation

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let mainMenu = NSMenu()

    private let menuNetMonitor = SystemNetworkMonitor()
    private let menuResSampler = SystemResourceSampler()
    private let sessionEngine = SessionMonitorEngine()

    private var monitorPopup: MonitorPopupController!
    private var desktopWidget: DesktopWidgetController!
    private var settingsWindow: SettingsWindowController!
    private var floatingBar: FloatingOverlayBarController!
    private let pinnedTabManager = PinnedTabOverlayManager()

    private var menuBarTimer: Timer?
    private var deepPollTimer: Timer?
    private var clockTimer: Timer?

    private var latestDownBps: Double = 0
    private var latestUpBps: Double = 0
    private var latestCpuPct: Double = 0
    private var latestRamUsed: UInt64 = 0
    private var latestRamTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    private var latestBattery: BatteryStatus = BatteryMonitor.read()
    private var widgetNetSparkline: [Double] = [0, 0]

    // Streamlined Menu Items (all options live inside Settings!)
    private let openMonitorItem = NSMenuItem()
    private let floatingBarItem = NSMenuItem()
    private let widgetItem = NSMenuItem()
    private let settingsItem = NSMenuItem()
    private let quitItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        monitorPopup = MonitorPopupController(sessionEngine: sessionEngine)
        desktopWidget = DesktopWidgetController()
        settingsWindow = SettingsWindowController()
        floatingBar = FloatingOverlayBarController()

        wireCallbacks()
        setupMenu()

        _ = menuNetMonitor.sample()
        _ = menuResSampler.sampleCPUUsagePercent()
        let mem = menuResSampler.sampleMemory()
        latestRamUsed = mem.usedBytes
        latestRamTotal = mem.totalBytes
        latestBattery = BatteryMonitor.read()
        PingMonitor.shared.probeIfNeeded(force: true)
        updateStatusBarImage()

        AppNetworkBlocker.shared.startLaunchGuard()
        GlobalHotkeyManager.shared.registerDefaultHotKey()

        let needContinuousSession = (Settings.shared.trackingMode == .sinceAppLaunch)
            || Settings.shared.showFloatingBar
            || !Settings.shared.pinnedTabs.isEmpty
        if needContinuousSession {
            sessionEngine.startOrResetSession(restorePersisted: true) { [weak self] in
                self?.refreshAllViews()
            }
        }

        if Settings.shared.showDesktopWidget {
            desktopWidget.show()
        }
        syncOverlaysWithSettings()

        rescheduleTimers()
    }

    func applicationWillTerminate(_ notification: Notification) {
        GlobalHotkeyManager.shared.unregister()
        FanControlEngine.shared.restoreSystemAutoOnQuit()
        KeepAwakeManager.shared.deactivate()
        DailyDataUsageStore.shared.persistNow()
        sessionEngine.persistNowIfNeeded(force: true)
    }

    private func wireCallbacks() {
        KeepAwakeManager.shared.onStateChanged = { [weak self] in
            self?.monitorPopup.renderSnapshot()
        }
        FanControlEngine.shared.onStateChanged = { [weak self] in
            self?.monitorPopup.renderSnapshot()
        }
        BatteryChargeLimiter.shared.onStateChanged = { [weak self] in
            self?.monitorPopup.renderSnapshot()
            self?.settingsWindow.rebuildControls()
        }
        GlobalHotkeyManager.shared.onToggleOverlayClickThrough = { [weak self] in
            Settings.shared.overlayClickThrough.toggle()
            self?.floatingBar.applyThemeAndOverlaySettings()
            self?.pinnedTabManager.applyThemeAndOverlaySettings()
            self?.floatingBar.update(snapshot: self?.sessionEngine.snapshot() ?? SessionMonitorEngine().snapshot())
            self?.settingsWindow.rebuildControls()
        }
        GlobalHotkeyManager.shared.onTogglePopup = { [weak self] in
            guard let self = self else { return }
            if self.monitorPopup.isVisible {
                self.monitorPopup.close()
            } else {
                self.openMonitorPopup()
            }
        }
        GlobalHotkeyManager.shared.onTrimRamNow = { [weak self] in
            MacPowerAndRamActions.trimRamNow { _ in
                self?.monitorPopup.renderSnapshot()
            }
        }
        AutoContextProfileController.shared.onRequestIntervalChange = { [weak self] in
            self?.rescheduleTimers()
        }
        AutoContextProfileController.shared.onRequestFloatingBarChange = { [weak self] show in
            guard let self = self else { return }
            if show {
                if !self.sessionEngine.active {
                    self.sessionEngine.startOrResetSession(restorePersisted: true) { [weak self] in self?.refreshAllViews() }
                }
                self.floatingBar.update(snapshot: self.sessionEngine.snapshot(), force: true)
                self.floatingBar.show()
            } else if !Settings.shared.showFloatingBar {
                self.floatingBar.hide()
            }
        }
        pinnedTabManager.onPinnedTabsChanged = { [weak self] in
            self?.monitorPopup.renderSnapshot()
            self?.settingsWindow.rebuildControls()
        }

        monitorPopup.onOpenSettings = { [weak self] in
            self?.settingsWindow.open()
        }
        monitorPopup.onToggleWidget = { [weak self] in
            self?.toggleDesktopWidget()
        }
        monitorPopup.onTogglePinMonitor = { [weak self] in
            Settings.shared.pinMonitorOnTop.toggle()
            self?.monitorPopup.applyWindowLevel()
            self?.settingsWindow.rebuildControls()
        }
        monitorPopup.onTogglePinTab = { [weak self] tab in
            var list = Settings.shared.pinnedTabs
            if list.contains(tab) {
                list.removeAll { $0 == tab }
            } else {
                list.append(tab)
            }
            Settings.shared.pinnedTabs = list
            self?.syncOverlaysWithSettings()
            self?.settingsWindow.rebuildControls()
        }
        monitorPopup.onResetSession = { [weak self] in
            self?.resetAndClearLog()
        }
        monitorPopup.onPopupVisibilityChanged = { [weak self] visible, hardClose in
            self?.handlePopupVisibility(visible, hardClose: hardClose)
        }

        desktopWidget.onOpenMonitor = { [weak self] in
            self?.openMonitorPopup()
        }
        desktopWidget.onCloseWidget = { [weak self] in
            Settings.shared.showDesktopWidget = false
            self?.desktopWidget.hide()
            self?.settingsWindow.rebuildControls()
            self?.refreshMenuTitles()
        }

        settingsWindow.onSettingsChanged = { [weak self] in
            self?.updateStatusBarImage()
            self?.refreshAllViews()
        }
        settingsWindow.onSamplingIntervalChanged = { [weak self] in
            self?.rescheduleTimers()
        }
        settingsWindow.onTrackingModeChanged = { [weak self] in
            self?.applyTrackingModeChange()
        }
        settingsWindow.onMonitorPinChanged = { [weak self] in
            self?.monitorPopup.applyWindowLevel()
        }
        settingsWindow.onClearLogNow = { [weak self] in
            self?.resetAndClearLog()
        }
        settingsWindow.onWidgetSettingChanged = { [weak self] in
            guard let self = self else { return }
            if Settings.shared.showDesktopWidget {
                self.desktopWidget.show()
            } else {
                self.desktopWidget.hide()
            }
            self.refreshMenuTitles()
            self.refreshAllViews()
        }
        settingsWindow.onOverlaySettingsChanged = { [weak self] in
            self?.syncOverlaysWithSettings()
            self?.refreshMenuTitles()
            self?.refreshAllViews()
        }
        settingsWindow.onThemeChanged = { [weak self] in
            self?.monitorPopup.applyTheme()
            self?.desktopWidget.applyTheme()
            self?.floatingBar.applyThemeAndOverlaySettings()
            self?.pinnedTabManager.applyThemeAndOverlaySettings()
            self?.settingsWindow.applyTheme()
            self?.refreshAllViews()
        }
        settingsWindow.onLanguageChanged = { [weak self] in
            self?.refreshMenuTitles()
            self?.monitorPopup.applyLocalization()
            self?.refreshAllViews()
        }

        AppNetworkBlocker.shared.onBlockedListChanged = { [weak self] in
            self?.monitorPopup.renderSnapshot()
        }

        AppUpdater.shared.onStateChanged = { [weak self] _ in
            self?.settingsWindow.rebuildControls()
        }
    }

    private func syncOverlaysWithSettings() {
        let snap = sessionEngine.snapshot()
        let needSession = Settings.shared.showFloatingBar || !Settings.shared.pinnedTabs.isEmpty
        if needSession && !sessionEngine.active {
            sessionEngine.startOrResetSession(restorePersisted: true) { [weak self] in
                self?.refreshAllViews()
            }
        }
        if Settings.shared.showFloatingBar {
            floatingBar.applyThemeAndOverlaySettings()
            floatingBar.update(snapshot: snap, force: true)
            floatingBar.show()
        } else {
            floatingBar.hide()
        }
        pinnedTabManager.syncWithSettings(snapshot: snap)
        pinnedTabManager.applyThemeAndOverlaySettings()
    }

    private func setupMenu() {
        mainMenu.delegate = self

        openMonitorItem.target = self
        openMonitorItem.action = #selector(openMonitorPopup)

        floatingBarItem.target = self
        floatingBarItem.action = #selector(toggleFloatingBar)

        widgetItem.target = self
        widgetItem.action = #selector(toggleDesktopWidget)

        settingsItem.target = self
        settingsItem.action = #selector(openSettings)
        settingsItem.keyEquivalent = ","
        settingsItem.keyEquivalentModifierMask = .command

        quitItem.target = self
        quitItem.action = #selector(quitApp)
        quitItem.keyEquivalent = "q"
        quitItem.keyEquivalentModifierMask = .command

        mainMenu.addItem(openMonitorItem)
        mainMenu.addItem(floatingBarItem)
        mainMenu.addItem(widgetItem)
        mainMenu.addItem(.separator())
        mainMenu.addItem(settingsItem)
        mainMenu.addItem(.separator())
        mainMenu.addItem(quitItem)

        refreshMenuTitles()
        statusItem.menu = mainMenu
    }

    private func refreshMenuTitles() {
        let isVi = Settings.shared.language == .vi
        openMonitorItem.title = L10n.s(.openMonitor)
        floatingBarItem.title = isVi ? "Thanh nổi 1 dòng (Overlay Bar)" : "Single-Line Overlay Bar"
        floatingBarItem.state = Settings.shared.showFloatingBar ? .on : .off
        widgetItem.title = L10n.s(.desktopWidget)
        widgetItem.state = Settings.shared.showDesktopWidget ? .on : .off
        settingsItem.title = L10n.s(.settings)
        quitItem.title = L10n.s(.quit)
    }

    private func rescheduleTimers() {
        menuBarTimer?.invalidate()
        deepPollTimer?.invalidate()
        clockTimer?.invalidate()

        let interval = Settings.shared.samplingInterval

        let mTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.tickMenuBarAndWidget()
        }
        RunLoop.main.add(mTimer, forMode: .common)
        menuBarTimer = mTimer

        let deepInterval = max(1.0, interval)
        let dTimer = Timer(timeInterval: deepInterval, repeats: true) { [weak self] _ in
            self?.tickDeepSession()
        }
        RunLoop.main.add(dTimer, forMode: .common)
        deepPollTimer = dTimer

        let cTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.monitorPopup.updateElapsedClock()
        }
        RunLoop.main.add(cTimer, forMode: .common)
        clockTimer = cTimer
    }

    private func handlePopupVisibility(_ visible: Bool, hardClose: Bool) {
        if visible {
            if !sessionEngine.active {
                sessionEngine.startOrResetSession(
                    restorePersisted: Settings.shared.trackingMode == .sinceAppLaunch
                ) { [weak self] in
                    self?.refreshAllViews()
                }
            } else {
                sessionEngine.pollIfActive { [weak self] in
                    self?.refreshAllViews()
                }
            }
        } else if hardClose {
            // `✕` button stops popup-only session; `−` Hide button (`hardClose == false`) keeps session alive!
            let keepForOverlays = Settings.shared.showFloatingBar || !Settings.shared.pinnedTabs.isEmpty
            if Settings.shared.trackingMode == .sincePopupOpen && !keepForOverlays {
                sessionEngine.stopSession()
            } else {
                sessionEngine.persistNowIfNeeded(force: true)
            }
        }
    }

    private func applyTrackingModeChange() {
        let mode = Settings.shared.trackingMode
        if mode == .sinceAppLaunch {
            sessionEngine.startOrResetSession(restorePersisted: true) { [weak self] in
                self?.refreshAllViews()
            }
        } else {
            if monitorPopup.isVisible || Settings.shared.showFloatingBar || !Settings.shared.pinnedTabs.isEmpty {
                sessionEngine.startOrResetSession(restorePersisted: false) { [weak self] in
                    self?.refreshAllViews()
                }
            } else {
                sessionEngine.stopSession()
            }
        }
        refreshAllViews()
    }

    private func resetAndClearLog() {
        let shouldRun = (Settings.shared.trackingMode == .sinceAppLaunch) || monitorPopup.isVisible || sessionEngine.active
        if shouldRun {
            sessionEngine.startOrResetSession(restorePersisted: false, clearDisk: true) { [weak self] in
                self?.refreshAllViews()
            }
        } else {
            sessionEngine.startOrResetSession(restorePersisted: false, clearDisk: true) { [weak self] in
                self?.sessionEngine.stopSession()
                self?.refreshAllViews()
            }
        }
        widgetNetSparkline = [0, 0]
        refreshAllViews()
    }

    private func tickMenuBarAndWidget() {
        let s = Settings.shared
        let net = menuNetMonitor.sample()
        latestDownBps = net.downloadBytesPerSec
        latestUpBps = net.uploadBytesPerSec

        widgetNetSparkline.append(latestDownBps + latestUpBps)
        if widgetNetSparkline.count > 36 { widgetNetSparkline.removeFirst() }

        let needRes = s.showMenuCPU || s.showMenuRAM || desktopWidget.isVisible
        if needRes {
            latestCpuPct = menuResSampler.sampleCPUUsagePercent()
            let mem = menuResSampler.sampleMemory()
            latestRamUsed = mem.usedBytes
            latestRamTotal = mem.totalBytes
        }
        if desktopWidget.isVisible || s.showMenuPower || s.autoBatteryProfile || s.chargeLimitEnabled {
            latestBattery = BatteryMonitor.read()
        }
        if s.showMenuPing {
            PingMonitor.shared.probeIfNeeded()
        }
        AutoContextProfileController.shared.evaluate(battery: latestBattery)

        updateStatusBarImage()
        updateDesktopWidget()
    }

    private func tickDeepSession() {
        guard sessionEngine.active else { return }
        sessionEngine.pollIfActive { [weak self] in
            self?.refreshAllViews()
        }
    }

    private func refreshAllViews() {
        let snap = sessionEngine.snapshot()
        SmartNotificationManager.shared.evaluate(snapshot: snap)
        if monitorPopup.isVisible {
            monitorPopup.renderSnapshot()
        }
        if floatingBar.isVisible {
            floatingBar.update(snapshot: snap)
        }
        pinnedTabManager.updateAll(snapshot: snap)
        updateDesktopWidget()
    }

    private func updateDesktopWidget() {
        guard desktopWidget.isVisible else { return }
        let snap = sessionEngine.snapshot()
        let totalBytes = snap.sessionTotalDownBytes &+ snap.sessionTotalUpBytes
        let points = sessionEngine.active ? snap.netSparkline : widgetNetSparkline
        let bat = sessionEngine.active ? snap.battery : latestBattery
        desktopWidget.update(
            downBps: latestDownBps,
            upBps: latestUpBps,
            totalBytes: totalBytes,
            cpuPercent: latestCpuPct,
            ramUsedBytes: latestRamUsed,
            ramTotalBytes: latestRamTotal,
            battery: bat,
            sparklinePoints: points
        )
    }

    private func updateStatusBarImage() {
        guard let button = statusItem.button else { return }
        let s = Settings.shared
        let snap = sessionEngine.snapshot()
        let ramPct = latestRamTotal > 0 ? (Double(latestRamUsed) / Double(latestRamTotal)) * 100.0 : 0
        button.image = StatusBarRenderer.makeImage(
            uploadBps: latestUpBps,
            downloadBps: latestDownBps,
            cpuPercent: latestCpuPct,
            ramPercent: ramPct,
            showUpload: s.showUpload,
            showDownload: s.showDownload,
            hideArrows: s.hideArrows,
            hideUnit: s.hideUnit,
            unit: s.unit,
            showCPU: s.showMenuCPU,
            showRAM: s.showMenuRAM,
            hideCpuRamIcons: s.hideCpuRamIcons,
            hideCpuRamPercent: s.hideCpuRamPercent,
            pingMs: PingMonitor.shared.snapshot().currentMs,
            cpuTempC: snap.fan.cpuTempC,
            gpuPercent: snap.gpu.utilizationPercent,
            fanRpm: snap.fan.fans.first?.currentRpm,
            powerWatts: latestBattery.hasBattery ? abs(latestBattery.primaryPowerWatts) : nil,
            showPing: s.showMenuPing,
            showCpuTemp: s.showMenuCpuTemp,
            showGpu: s.showMenuGpu,
            showFan: s.showMenuFan,
            showPower: s.showMenuPower,
            notchAwareCompact: s.notchAwareCompact,
            thermalAlertTempC: s.thermalAlertTempC,
            showSparkline: s.showMenuSparkline,
            sparklinePoints: sessionEngine.active ? snap.netSparkline : widgetNetSparkline
        )
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        if menu === mainMenu { refreshMenuTitles() }
    }

    // MARK: - Menu Actions

    @objc private func openMonitorPopup() {
        let anchor = statusItem.button?.window?.frame
        monitorPopup.open(anchorWindowFrame: anchor)
    }

    @objc private func toggleFloatingBar() {
        Settings.shared.showFloatingBar.toggle()
        syncOverlaysWithSettings()
        settingsWindow.rebuildControls()
        refreshMenuTitles()
    }

    @objc private func toggleDesktopWidget() {
        Settings.shared.showDesktopWidget.toggle()
        if Settings.shared.showDesktopWidget {
            latestBattery = BatteryMonitor.read()
            desktopWidget.show()
            updateDesktopWidget()
        } else {
            desktopWidget.hide()
        }
        settingsWindow.rebuildControls()
        refreshMenuTitles()
    }

    @objc private func openSettings() {
        settingsWindow.open()
    }

    @objc private func quitApp() {
        GlobalHotkeyManager.shared.unregister()
        KeepAwakeManager.shared.deactivate()
        DailyDataUsageStore.shared.persistNow()
        sessionEngine.persistNowIfNeeded(force: true)
        monitorPopup.closePopup()
        floatingBar.hide()
        pinnedTabManager.hideAll()
        desktopWidget.hide()
        settingsWindow.closeSettings()
        NSApp.terminate(nil)
    }
}

// MARK: - Comprehensive Self-Test for CI

func runSelfTest() -> Int32 {
    // 1. Formatters, LogRetention, AppTheme, Fan Presets, SMC 80-byte ABI, KeepAwake
    guard SpeedFormatter.menuBarValue(bytesPerSec: 37_500, unit: .mbps, hideUnit: false) == "0.30 Mbps",
          SpeedFormatter.menuBarValue(bytesPerSec: 37_500, unit: .mbps, hideUnit: true) == "0.30",
          SpeedFormatter.menuBarValue(bytesPerSec: 250_000, unit: .mbs, hideUnit: false) == "0.25 MB/s",
          SpeedFormatter.menuBarValue(bytesPerSec: 250_000, unit: .mbs, hideUnit: true) == "0.25",
          SpeedFormatter.dataSize(bytes: 1_572_864) == "1.50 MB",
          SpeedFormatter.duration(65) == "01:05",
          SpeedFormatter.etaMinutes(342, lang: .vi) == "5g 42p",
          SpeedFormatter.etaMinutes(48, lang: .vi) == "48 phút",
          LogRetention.oneHour.seconds == 3600,
          LogRetention.oneWeek.seconds == 604_800,
          AppTheme.allCases.count == 9,
          AppUpdater.compareVersions("2.0.0", "1.5.0") == 1,
          AppUpdater.compareVersions("2.0.0", "2.0.0") == 0,
          AppUpdater.compareVersions("1.5.0", "2.0.0") == -1,
          MacConnectionInspector.parseLsof("p123\ncSafari\nPTCP\nn127.0.0.1:5000->1.1.1.1:443\nTST=ESTABLISHED\n").count == 1,
          MemoryLayout<SMCKeyData_t>.size == 80,
          MemoryLayout<SMCKeyData_t>.stride == 80,
          FanPresetSpec.builtIn.count == 5,
          FanControlEngine.computeCurvePercent(tempC: 40, minTempC: 45, maxTempC: 82, minPct: 30, maxPct: 90) == 30,
          FanControlEngine.computeCurvePercent(tempC: 85, minTempC: 45, maxTempC: 82, minPct: 30, maxPct: 90) == 90,
          KeepAwakePreset.min15.durationSeconds == 900,
          KeepAwakePreset.indefinite.durationSeconds == 0,
          AppNetworkBlocker.blackholeProxyEnv["http_proxy"] != nil,
          ShowcaseApp.catalog.count == 5 else {
        fputs("FAIL: Formatters / LogRetention / AppTheme / Updater / Fan / SMC check failed\n", stderr)
        return 1
    }

    // 2. All 11 languages have complete keys including Battery, Theme, Fan, KeepAwake & Updater
    let requiredKeys: [L10nKey] = [
        .openMonitor, .desktopWidget, .settings, .tabNetwork, .tabCPU, .tabGpu, .tabRAM, .tabDisk, .tabFan, .tabBattery, .tabConnections, .tabBlocked,
        .showMenuCPU, .showMenuRAM, .hideCpuRamIcons, .hideCpuRamPercent,
        .logAutoClear, .clearLogNow, .ret1h, .ret1d, .ret1w, .retNever,
        .themeLabel, .themeSystem, .themeLight, .themeDark, .themeTransparent,
        .batteryChart, .chargingPowerChart, .estUsageTime, .estChargeTime, .hidePopupTooltip,
        .pinMonitorOnTop, .pinMonitorTooltip, .intoBattery, .systemDraw,
        .fanSpeedTitle, .cpuTempTitle, .fanPresetSystem, .fanPresetSilent, .fanPresetBalanced, .fanPresetPerformance, .fanPresetMaxCool,
        .keepScreenAwake,
        .sectionUpdateAbout, .sectionMoreApps, .checkUpdateBtn, .updateNowBtn, .developedBy, .openLinkBtn, .unblockButton,
        .blockedSandboxBadge, .blockedRestrictedBadge, .blockedStrictBadge, .openOfflineTooltip
    ]
    for lang in AppLanguage.allCases {
        for key in requiredKeys {
            guard !L10n.s(key, lang: lang).isEmpty else {
                fputs("FAIL: Missing \(key.rawValue) for \(lang.rawValue)\n", stderr)
                return 1
            }
        }
    }

    // 3. Halo-free GlassSurface maskImage & all 9 Themes
    let mask = GlassSurface.roundedMaskImage(cornerRadius: 18)
    guard mask.size.width > 0 && mask.size.height > 0 && mask.resizingMode == .stretch else {
        fputs("FAIL: GlassSurface maskImage invalid\n", stderr)
        return 1
    }
    let testSurface = GlassSurface.makeSurfaceView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    for th in AppTheme.allCases {
        testSurface.applyTheme(th, to: nil)
    }

    // 4. Critical macOS system protection guard & idle user-app blockability
    let idleUserApp = AppTarget(
        key: "/Applications/UE Boom Control.app",
        displayName: "UE Boom Control",
        bundlePath: "/Applications/UE Boom Control.app",
        execPath: "/Applications/UE Boom Control.app/Contents/MacOS/UEBoomControl",
        pids: []
    )
    let protectedDaemon = AppTarget(
        key: "proc:/System/Library/PrivateFrameworks/ApplePushService.framework/apsd",
        displayName: "apsd",
        bundlePath: nil,
        execPath: "/System/Library/PrivateFrameworks/ApplePushService.framework/apsd",
        pids: [202]
    )
    guard SystemSafetyGuard.isProtectedSystemTarget(displayName: "WindowServer", bundlePath: nil, execPath: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", pids: [120]),
          SystemSafetyGuard.isProtectedSystemTarget(displayName: "syspolicyd", bundlePath: nil, execPath: "/usr/libexec/syspolicyd", pids: [200]),
          SystemSafetyGuard.isProtectedSystemTarget(displayName: "usbmuxd", bundlePath: nil, execPath: "/System/Library/PrivateFrameworks/MobileDevice.framework/Resources/usbmuxd", pids: [201]),
          SystemSafetyGuard.isProtectedSystemTarget(displayName: "apsd", bundlePath: nil, execPath: "/System/Library/PrivateFrameworks/ApplePushService.framework/apsd", pids: [202]),
          SystemSafetyGuard.isProtectedSystemTarget(displayName: "MacNetspeed", bundlePath: "/Applications/MacNetspeed.app", execPath: nil, pids: [ProcessInfo.processInfo.processIdentifier]),
          !SystemSafetyGuard.isProtectedSystemTarget(displayName: "Zalo", bundlePath: "/Applications/Zalo.app", execPath: "/Applications/Zalo.app/Contents/MacOS/Zalo", pids: [55555]),
          !idleUserApp.isProtectedSystem && idleUserApp.canBlock && !idleUserApp.canClose,
          protectedDaemon.isProtectedSystem && !protectedDaemon.canBlock && !protectedDaemon.canClose else {
        fputs("FAIL: SystemSafetyGuard / AppTarget classification failed\n", stderr)
        return 1
    }

    // 5. System samplers (Network, Mach CPU, Mach RAM, IOKit Battery)
    let sysNet = SystemNetworkMonitor()
    _ = sysNet.sample()
    let netSample = sysNet.sample()
    guard netSample.downloadBytesPerSec >= 0 && netSample.uploadBytesPerSec >= 0 else {
        fputs("FAIL: SystemNetworkMonitor negative\n", stderr)
        return 1
    }

    let res = SystemResourceSampler()
    _ = res.sampleCPUUsagePercent()
    let cpuPct = res.sampleCPUUsagePercent()
    let mem = res.sampleMemory()
    let bat = BatteryMonitor.read()
    guard cpuPct >= 0 && mem.totalBytes > 0 && mem.usedBytes <= mem.totalBytes && bat.percent >= 0 && bat.percent <= 100 else {
        fputs("FAIL: SystemResourceSampler / BatteryMonitor invalid\n", stderr)
        return 1
    }
    print("SELFTEST: BatteryMonitor hasBattery=\(bat.hasBattery) pct=\(bat.percent)% watts=\(bat.powerWatts)")

    // 6. Nettop & ps parsers
    let syntheticNettop = """
    time,,bytes_in,bytes_out,
    07:55:00.000,Zalo.1234,1048576,262144,
    07:55:00.000,Safari.5678,5242880,102400,
    """
    let netRows = SessionMonitorEngine.parseNettopOutput(syntheticNettop)
    guard netRows.count == 2 && netRows[0].pid == 1234 && netRows[1].bytesIn == 5242880 else {
        fputs("FAIL: Nettop parser failed\n", stderr)
        return 1
    }

    let syntheticPs = """
      1234  12.5  262144 /Applications/Zalo.app/Contents/MacOS/Zalo
      5678   0.4   65536 /usr/bin/curl
    """
    let psRows = SessionMonitorEngine.parsePsOutput(syntheticPs)
    guard psRows.count == 2 && psRows[0].pid == 1234 && psRows[0].cpuPercent == 12.5 && psRows[0].ramBytes == 262144 * 1024 else {
        fputs("FAIL: ps parser failed\n", stderr)
        return 1
    }

    // 7. Verify IP/DNS-denying Seatbelt sandbox at the kernel level (EPERM on WAN TCP/UDP + loopback IPC allowed)
    let pyKernelVerify = """
    import errno, socket, sys
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.settimeout(2)
    try:
        s.connect(("1.1.1.1", 443))
        sys.exit("TCP_NOT_BLOCKED")
    except OSError as e:
        if e.errno != errno.EPERM:
            sys.exit(f"TCP_WRONG_ERRNO:{e.errno}")
    finally:
        s.close()

    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        u.sendto(b"ping", ("1.1.1.1", 53))
        sys.exit("UDP_NOT_BLOCKED")
    except OSError as e:
        if e.errno != errno.EPERM:
            sys.exit(f"UDP_WRONG_ERRNO:{e.errno}")
    finally:
        u.close()

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", 0))
    srv.listen(1)
    port = srv.getsockname()[1]
    cli = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    cli.connect(("127.0.0.1", port))
    conn, _ = srv.accept()
    cli.close(); conn.close(); srv.close()
    print("KERNEL_SEATBELT_OK")
    """
    let sbPy = Process()
    let sbErr = Pipe()
    sbPy.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
    sbPy.arguments = ["-p", AppNetworkBlocker.ipDenySandboxProfile, "/usr/bin/python3", "-c", pyKernelVerify]
    sbPy.standardError = sbErr
    do {
        try sbPy.run()
        sbPy.waitUntilExit()
        guard sbPy.terminationStatus == 0 else {
            let errMsg = String(data: sbErr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            fputs("FAIL: kernel Seatbelt TCP/UDP/loopback test failed (exit=\(sbPy.terminationStatus)): \(errMsg)\n", stderr)
            return 1
        }
    } catch {
        fputs("FAIL: sandbox-exec python3 test failed: \(error)\n", stderr)
        return 1
    }

    let sbNet = Process()
    sbNet.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
    sbNet.arguments = ["-p", AppNetworkBlocker.ipDenySandboxProfile, "/usr/bin/curl", "-m", "2", "-s", "http://1.1.1.1"]
    sbNet.standardOutput = FileHandle.nullDevice
    sbNet.standardError = FileHandle.nullDevice
    do {
        try sbNet.run()
        sbNet.waitUntilExit()
        guard sbNet.terminationStatus != 0 else {
            fputs("FAIL: sandbox-exec did NOT block outbound IP connection!\n", stderr)
            return 1
        }
        print("SELFTEST: sandbox-exec IP/DNS deny verified (curl exit=\(sbNet.terminationStatus))")
    } catch {
        fputs("FAIL: sandbox-exec curl test failed: \(error)\n", stderr)
        return 1
    }

    // 8. StatusBarRenderer combinations
    for showNet in [true, false] {
        for showCPU in [true, false] {
            for showRAM in [true, false] {
                let img = StatusBarRenderer.makeImage(
                    uploadBps: 21_250,
                    downloadBps: 37_500,
                    cpuPercent: 24.5,
                    ramPercent: 68.2,
                    showUpload: showNet,
                    showDownload: showNet,
                    hideArrows: false,
                    hideUnit: false,
                    unit: .mbps,
                    showCPU: showCPU,
                    showRAM: showRAM,
                    hideCpuRamIcons: false,
                    hideCpuRamPercent: false
                )
                guard img.size.width > 0 && img.size.height > 0 else {
                    fputs("FAIL: StatusBarRenderer zero size\n", stderr)
                    return 1
                }
            }
        }
    }

    // 9. v2.2.0 P0+P1 Engines & UI Self-Test
    guard AppUpdater.compareVersions("2.2.0", "2.1.0") == 1,
          PingMonitor.parsePingMs("64 bytes from 1.1.1.1: icmp_seq=0 ttl=57 time=14.823 ms") == 14.823,
          DailyDataUsageStore.shared.last7Days().count == 7,
          ThermalThrottleMonitor.parsePmsetTherm("CPU_Speed_Limit = 80\nCPU_Scheduler_Limit = 100").cpuSpeedLimit == 80,
          BluetoothBatteryMonitor.symbolForDevice("AirPods Pro") == "airpodspro",
          SmcHelperDaemon.handleDaemonCommand("PING") == "PONG",
          HotkeyBinding.defaultTogglePopup.displayString == "⇧⌘M" else {
        fputs("FAIL: v2.2.0 core engine self-test failed\n", stderr)
        return 1
    }
    let proBarImg = StatusBarRenderer.makeImage(
        uploadBps: 18_500_000, downloadBps: 62_400_000,
        cpuPercent: 34.0, ramPercent: 56.0,
        showUpload: true, showDownload: true, hideArrows: false, hideUnit: false, unit: .mbps,
        showCPU: true, showRAM: true, hideCpuRamIcons: false, hideCpuRamPercent: false,
        pingMs: 16.0, cpuTempC: 61.0, gpuPercent: 48.0, fanRpm: 2150, powerWatts: 42.0,
        showPing: true, showCpuTemp: true, showGpu: true, showFan: true, showPower: true,
        notchAwareCompact: true, thermalAlertTempC: 85,
        showSparkline: true, sparklinePoints: [10, 22, 18, 45, 38, 60, 52, 74]
    )
    let gaugeRow = RadialGaugeRowView(width: 460, cpuTempC: 62, cpuLoadPct: 36, gpuTempC: 58, gpuLoadPct: 44, fanRpm: 2100, fanPct: 48)
    let appleSi = AppleSiliconTelemetrySampler.shared.sample()
    let wifiSnap = MacWifiMonitor.shared.sample()
    let gpuSample = MacGpuMonitor.shared.sample()
    let diskSample = MacDiskMonitor.shared.sample()
    let ioRep = IOReportTelemetryEngine.shared.sample()
    let diskApps = DiskProcessMonitor.shared.sampleTopApps(limit: 4)
    let vpnWifi = VpnAndWifiProMonitor.shared.sample()
    guard proBarImg.size.width > 0 && gaugeRow.bounds.width == 460 else {
        fputs("FAIL: v2.2.0 StatusBarRenderer / RadialGaugeRowView check failed\n", stderr)
        return 1
    }
    print("SELFTEST: MacNetspeedFull 2.2.2 GPU=\(gpuSample.modelName) util=\(gpuSample.utilizationPercent)% Volumes=\(diskSample.volumes.count) DiskApps=\(diskApps.count) IOReport=\(ioRep.available) VPN=\(vpnWifi.isVpnActive) HybridCores=\(appleSi.hasHybridCores) LocalIP=\(wifiSnap.localIP)")
    print("SELFTEST_OK")
    return 0
}

// MARK: - Entry Point

if CommandLine.arguments.contains("--smc-daemon") {
    exit(SmcHelperDaemon.runDaemon())
}

if CommandLine.arguments.contains("--smc-set") {
    exit(FanControlEngine.runPrivilegedSmcCLI(arguments: CommandLine.arguments))
}

if CommandLine.arguments.contains("--smc-charge-limit") {
    exit(BatteryChargeLimiter.runPrivilegedChargeLimitCLI(arguments: CommandLine.arguments))
}

if CommandLine.arguments.contains("--set-lowpower") {
    exit(MacPowerAndRamActions.runPrivilegedLowPowerCLI(arguments: CommandLine.arguments))
}

if let capIdx = CommandLine.arguments.firstIndex(of: "--capture-screenshots") {
    let outDir = (capIdx + 1 < CommandLine.arguments.count) ? CommandLine.arguments[capIdx + 1] : "/tmp/macnetspeed-full-screenshots"
    exit(runScreenshotCapture(outputDir: outDir))
}

if CommandLine.arguments.contains("--selftest") {
    exit(runSelfTest())
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
