import AppKit
import Carbon
import Foundation
import ServiceManagement

// MARK: - A1: Global Hotkey Manager (⌘ + ⇧ + O — Carbon RegisterEventHotKey, Zero Accessibility Permission)

final class GlobalHotkeyManager {
    static let shared = GlobalHotkeyManager()

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?

    var onToggleOverlayClickThrough: (() -> Void)?
    var onTogglePopup: (() -> Void)?
    var onTrimRamNow: (() -> Void)?

    private init() {}

    func registerDefaultHotKey() {
        reloadHotKeys()
    }

    func reloadHotKeys() {
        unregisterHotKeysOnly()
        installHandlerIfNeeded()
        let s = Settings.shared
        registerSingle(id: 1, binding: s.hotkeyToggleOverlay)
        registerSingle(id: 2, binding: s.hotkeyTogglePopup)
        registerSingle(id: 3, binding: s.hotkeyTrimRam)
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData = userData, let eventRef = eventRef else { return noErr }
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard err == noErr else { return noErr }
                let mgr = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                let triggeredId = hkID.id
                DispatchQueue.main.async {
                    switch triggeredId {
                    case 1: mgr.onToggleOverlayClickThrough?()
                    case 2: mgr.onTogglePopup?()
                    case 3: mgr.onTrimRamNow?()
                    default: break
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func registerSingle(id: UInt32, binding: HotkeyBinding) {
        guard binding.enabled else { return }
        let hotKeyID = EventHotKeyID(signature: OSType(0x4D4E5346), id: id) // 'MNSF'
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(
            binding.keyCode,
            binding.carbonMods,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if st == noErr, let r = ref {
            hotKeyRefs[id] = r
        }
    }

    private func unregisterHotKeysOnly() {
        for (_, hk) in hotKeyRefs {
            UnregisterEventHotKey(hk)
        }
        hotKeyRefs.removeAll()
    }

    func unregister() {
        unregisterHotKeysOnly()
        if let eh = eventHandlerRef {
            RemoveEventHandler(eh)
            eventHandlerRef = nil
        }
    }
}

final class HotkeyRecorderRowView: NSView {
    private let recordBtn: PillActionButton
    private let resetBtn: PillActionButton
    private var localMonitor: Any?
    private var isRecording = false
    private let defaultBinding: HotkeyBinding
    private let onChanged: (HotkeyBinding) -> Void

    init(width: CGFloat, title: String, binding: HotkeyBinding, defaultBinding: HotkeyBinding, onChanged: @escaping (HotkeyBinding) -> Void) {
        self.defaultBinding = defaultBinding
        self.onChanged = onChanged
        self.recordBtn = PillActionButton(frame: NSRect(x: width - 166, y: 6, width: 120, height: 24), title: binding.displayString, accent: binding.enabled ? .controlAccentColor : .secondaryLabelColor)
        self.resetBtn = PillActionButton(frame: NSRect(x: width - 40, y: 6, width: 30, height: 24), title: "↺", accent: .secondaryLabelColor)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 36))

        let card = TintedCardView(frame: bounds, cornerRadius: 9, alpha: 0.05)
        addSubview(card)

        let lbl = NSTextField(labelWithString: title)
        lbl.font = NSFont.systemFont(ofSize: 11.8, weight: .medium)
        lbl.textColor = .labelColor
        lbl.frame = NSRect(x: 12, y: 10, width: width - 186, height: 16)
        card.addSubview(lbl)

        recordBtn.target = self
        recordBtn.action = #selector(startRecording)
        card.addSubview(recordBtn)

        resetBtn.target = self
        resetBtn.action = #selector(resetClicked)
        card.addSubview(resetBtn)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit { stopMonitor() }

    private func stopMonitor() {
        if let m = localMonitor {
            NSEvent.removeMonitor(m)
            localMonitor = nil
        }
        isRecording = false
    }

    @objc private func startRecording() {
        if isRecording {
            stopMonitor()
            return
        }
        isRecording = true
        let isVi = Settings.shared.language == .vi
        recordBtn.setPillTitle(isVi ? "Nhấn phím..." : "Press keys...", accent: .systemOrange)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self = self else { return ev }
            if ev.keyCode == 53 { // ESC cancels
                self.stopMonitor()
                self.onChanged(self.defaultBinding)
                return nil
            }
            if ev.keyCode == 51 && ev.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                // Backspace disables hotkey
                let off = HotkeyBinding(keyCode: 0, carbonMods: 0, enabled: false)
                self.stopMonitor()
                self.recordBtn.setPillTitle(off.displayString, accent: .secondaryLabelColor)
                self.onChanged(off)
                return nil
            }
            let mods = HotkeyBinding.carbonMods(from: ev.modifierFlags)
            let isFnKey = (ev.keyCode >= 96 && ev.keyCode <= 122)
            guard mods != 0 || isFnKey else { return nil }
            let next = HotkeyBinding(keyCode: UInt32(ev.keyCode), carbonMods: mods, enabled: true)
            self.stopMonitor()
            self.recordBtn.setPillTitle(next.displayString, accent: .controlAccentColor)
            self.onChanged(next)
            return nil
        }
    }

    @objc private func resetClicked() {
        stopMonitor()
        recordBtn.setPillTitle(defaultBinding.displayString, accent: .controlAccentColor)
        onChanged(defaultBinding)
    }
}

// MARK: - A1: Edge Snap Helper for Floating Overlays

enum EdgeSnapHelper {
    static func snapFrameIfEnabled(_ window: NSWindow) {
        guard Settings.shared.enableEdgeSnap else { return }
        guard let screen = window.screen ?? NSScreen.main else { return }
        let vis = screen.visibleFrame
        var f = window.frame
        let threshold: CGFloat = 22
        let margin: CGFloat = 10

        if abs(f.minX - vis.minX) <= threshold { f.origin.x = vis.minX + margin }
        else if abs(vis.maxX - f.maxX) <= threshold { f.origin.x = vis.maxX - f.width - margin }

        if abs(f.minY - vis.minY) <= threshold { f.origin.y = vis.minY + margin }
        else if abs(vis.maxY - f.maxY) <= threshold { f.origin.y = vis.maxY - f.height - margin }

        if f.origin != window.frame.origin {
            window.setFrameOrigin(f.origin)
        }
    }
}

// MARK: - A1: Floating Single-Line Overlay Bar (Edge Snap + Click-Through ⌘⇧O)

final class FloatingOverlayBarController: NSObject, NSWindowDelegate {
    private let panel: FloatingBorderlessPanel
    private let surfaceView: ThemedGlassSurfaceView
    private let contentStack = NSView()
    private var hasPositioned = false

    var onOpenMonitor: (() -> Void)?
    var isVisible: Bool { panel.isVisible }
    var captureSurfaceView: NSView { surfaceView }

    override init() {
        let rect = NSRect(x: 0, y: 0, width: 620, height: 34)
        panel = FloatingBorderlessPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        surfaceView = GlassSurface.makeSurfaceView(frame: rect, cornerRadius: 17)
        super.init()

        panel.delegate = self
        panel.contentView = surfaceView
        contentStack.frame = rect
        contentStack.autoresizingMask = [.width, .height]
        surfaceView.addSubview(contentStack)

        applyThemeAndOverlaySettings()
    }

    func applyThemeAndOverlaySettings() {
        let s = Settings.shared
        surfaceView.applyTheme(s.theme, to: panel)
        panel.alphaValue = CGFloat(s.overlayOpacity)
        panel.ignoresMouseEvents = s.overlayClickThrough
    }

    func show() {
        if !hasPositioned {
            let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let x = vis.midX - panel.frame.width / 2.0
            let y = vis.maxY - panel.frame.height - 10
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            hasPositioned = true
        }
        applyThemeAndOverlaySettings()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    func windowDidMove(_ notification: Notification) {
        EdgeSnapHelper.snapFrameIfEnabled(panel)
    }

    func update(snapshot: SessionMonitorSnapshot, force: Bool = false) {
        guard isVisible || force else { return }
        contentStack.subviews.forEach { $0.removeFromSuperview() }

        let s = Settings.shared
        let isVi = s.language == .vi
        let ramPct = snapshot.systemRAMTotalBytes > 0
            ? Double(snapshot.systemRAMUsedBytes) * 100.0 / Double(snapshot.systemRAMTotalBytes)
            : 0
        let cpuT = snapshot.fan.cpuTempC.map { String(format: " %.0f°C", $0) } ?? ""
        let gpuT = snapshot.fan.gpuTempC.map { String(format: " %.0f°C", $0) } ?? ""
        let netStr = "↓ \(SpeedFormatter.appRate(bytesPerSec: snapshot.systemDownBps, unit: s.unit))"
        let pingStr = snapshot.ping.currentMs.map { String(format: "%.0fms", $0) } ?? "--ms"
        let fanStr = snapshot.fan.fans.first.map { "\($0.currentRpm) RPM" } ?? nil
        let wattsStr = snapshot.battery.hasBattery ? String(format: "%.0fW", abs(snapshot.battery.primaryPowerWatts)) : nil

        var segments: [(symbol: String, text: String, color: NSColor)] = [
            ("cpu", String(format: "CPU %.0f%%%@", snapshot.systemCPUPercent, cpuT), (snapshot.fan.cpuTempC ?? 0) >= Double(s.thermalAlertTempC) ? .systemRed : .systemOrange),
            ("display", String(format: "GPU %.0f%%%@", snapshot.gpu.utilizationPercent, gpuT), .systemIndigo),
            ("memorychip", String(format: "RAM %.0f%%", ramPct), .systemPurple),
            ("arrow.up.arrow.down", netStr, .controlAccentColor),
            ("wifi", pingStr, (snapshot.ping.currentMs ?? 0) > 100 ? .systemOrange : .systemGreen)
        ]
        if let f = fanStr {
            segments.append(("fanblades.fill", f, .systemTeal))
        }
        if let w = wattsStr {
            segments.append(("bolt.fill", w, .systemGreen))
        }

        var cursorX: CGFloat = 12
        for (idx, seg) in segments.enumerated() {
            if idx > 0 {
                let div = NSView(frame: NSRect(x: cursorX, y: 9, width: 1, height: 16))
                div.wantsLayer = true
                div.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.32).cgColor
                contentStack.addSubview(div)
                cursorX += 9
            }

            if let sym = NSImage(systemSymbolName: seg.symbol, accessibilityDescription: nil) {
                let iv = NSImageView(frame: NSRect(x: cursorX, y: 10, width: 14, height: 14))
                let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
                iv.image = sym.withSymbolConfiguration(cfg) ?? sym
                iv.contentTintColor = seg.color
                contentStack.addSubview(iv)
                cursorX += 17
            }

            let lbl = NSTextField(labelWithString: seg.text)
            lbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11.2, weight: .semibold)
            lbl.textColor = .labelColor
            lbl.sizeToFit()
            lbl.frame = NSRect(x: cursorX, y: 9, width: ceil(lbl.frame.width), height: 16)
            contentStack.addSubview(lbl)
            cursorX += ceil(lbl.frame.width) + 9
        }

        if s.overlayClickThrough {
            let badgeText = isVi ? "Xuyên chuột ⌘⇧O" : "Click-Through ⌘⇧O"
            let badgeLbl = NSTextField(labelWithString: badgeText)
            badgeLbl.font = NSFont.systemFont(ofSize: 9.8, weight: .bold)
            badgeLbl.textColor = .systemGreen
            badgeLbl.sizeToFit()
            let bw = ceil(badgeLbl.frame.width) + 14
            let pill = NSView(frame: NSRect(x: cursorX, y: 7, width: bw, height: 20))
            pill.wantsLayer = true
            pill.layer?.cornerRadius = 10
            pill.layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.16).cgColor
            pill.layer?.borderWidth = 0.8
            pill.layer?.borderColor = NSColor.systemGreen.withAlphaComponent(0.45).cgColor
            badgeLbl.frame = NSRect(x: 7, y: 3, width: bw - 14, height: 14)
            pill.addSubview(badgeLbl)
            contentStack.addSubview(pill)
            cursorX += bw + 10
        }

        let targetW = max(320, cursorX + 4)
        var frame = panel.frame
        if abs(frame.width - targetW) > 2 {
            let oldMidX = frame.midX
            frame.size.width = targetW
            frame.origin.x = oldMidX - targetW / 2.0
            panel.setFrame(frame, display: true)
            surfaceView.frame = NSRect(origin: .zero, size: frame.size)
            contentStack.frame = surfaceView.bounds
        }
    }
}

// MARK: - A1: Pop-Out Pinned Tab Mini-HUD Cards (`📌`)

final class PinnedTabCardController: NSObject, NSWindowDelegate {
    let tab: MonitorTab
    private let cardW: CGFloat = 248
    private let cardH: CGFloat = 128
    private let panel: FloatingBorderlessPanel
    private let surfaceView: ThemedGlassSurfaceView

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let clickBadge = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "--")
    private let subLabel = NSTextField(labelWithString: "")
    private let sparkline = SparklineView()
    private var closeBtn: HoverIconButton!

    var onClose: ((MonitorTab) -> Void)?
    var captureSurfaceView: NSView { surfaceView }

    init(tab: MonitorTab, offsetIndex: Int) {
        self.tab = tab
        let rect = NSRect(x: 0, y: 0, width: cardW, height: cardH)
        panel = FloatingBorderlessPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        surfaceView = GlassSurface.makeSurfaceView(frame: rect, cornerRadius: 15)
        super.init()

        panel.delegate = self
        panel.contentView = surfaceView
        buildLayout()

        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = vis.maxX - cardW - 22
        let y = vis.maxY - cardH - 52 - CGFloat(offsetIndex) * (cardH + 12)
        panel.setFrameOrigin(NSPoint(x: x, y: max(vis.minY + 14, y)))

        applyThemeAndOverlaySettings()
    }

    private func buildLayout() {
        iconView.frame = NSRect(x: 11, y: cardH - 25, width: 15, height: 15)
        surfaceView.addSubview(iconView)

        titleLabel.font = NSFont.systemFont(ofSize: 11.2, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.frame = NSRect(x: 30, y: cardH - 25, width: 120, height: 15)
        surfaceView.addSubview(titleLabel)

        clickBadge.font = NSFont.systemFont(ofSize: 8.8, weight: .bold)
        clickBadge.textColor = .systemGreen
        clickBadge.alignment = .right
        clickBadge.frame = NSRect(x: 132, y: cardH - 24, width: 84, height: 13)
        surfaceView.addSubview(clickBadge)

        closeBtn = HoverIconButton(
            frame: NSRect(x: cardW - 26, y: cardH - 26, width: 18, height: 18),
            symbolName: "xmark",
            pointSize: 9.5,
            normalTint: .tertiaryLabelColor,
            hoverTint: .systemRed,
            hoverFill: NSColor.systemRed.withAlphaComponent(0.14)
        )
        closeBtn.target = self
        closeBtn.action = #selector(closeClicked)
        surfaceView.addSubview(closeBtn)

        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold)
        valueLabel.textColor = .labelColor
        valueLabel.lineBreakMode = .byTruncatingTail
        valueLabel.frame = NSRect(x: 12, y: cardH - 52, width: cardW - 24, height: 22)
        surfaceView.addSubview(valueLabel)

        subLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .regular)
        subLabel.textColor = .secondaryLabelColor
        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.frame = NSRect(x: 12, y: cardH - 68, width: cardW - 24, height: 14)
        surfaceView.addSubview(subLabel)

        sparkline.frame = NSRect(x: 10, y: 8, width: cardW - 20, height: 48)
        sparkline.showGrid = true
        surfaceView.addSubview(sparkline)
    }

    func show() {
        applyThemeAndOverlaySettings()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    func applyThemeAndOverlaySettings() {
        let s = Settings.shared
        surfaceView.applyTheme(s.theme, to: panel)
        panel.alphaValue = CGFloat(s.overlayOpacity)
        panel.ignoresMouseEvents = s.overlayClickThrough
        clickBadge.stringValue = s.overlayClickThrough ? (s.language == .vi ? "Xuyên chuột" : "Pass-through") : ""
    }

    func windowDidMove(_ notification: Notification) {
        EdgeSnapHelper.snapFrameIfEnabled(panel)
    }

    func update(snapshot: SessionMonitorSnapshot) {
        let s = Settings.shared
        let accent: NSColor
        let symName: String

        switch tab {
        case .network:
            accent = .controlAccentColor; symName = "arrow.up.arrow.down"
            titleLabel.stringValue = L10n.s(.tabNetwork)
            valueLabel.stringValue = "↓ \(SpeedFormatter.appRate(bytesPerSec: snapshot.systemDownBps, unit: s.unit))"
            let pingTxt = snapshot.ping.currentMs.map { String(format: " · %.0fms", $0) } ?? ""
            subLabel.stringValue = "↑ \(SpeedFormatter.appRate(bytesPerSec: snapshot.systemUpBps, unit: s.unit))\(pingTxt)"
            sparkline.unitLabel = "B/s"
            sparkline.fixedMax = nil
            sparkline.values = snapshot.netSparkline
        case .cpu:
            accent = .systemOrange; symName = "cpu"
            titleLabel.stringValue = L10n.s(.tabCPU)
            let tStr = snapshot.fan.cpuTempC.map { String(format: " · %.0f°C", $0) } ?? ""
            valueLabel.stringValue = String(format: "%.1f%%%@", snapshot.systemCPUPercent, tStr)
            subLabel.stringValue = snapshot.appleSilicon.hasHybridCores
                ? String(format: "P %.0f%% · E %.0f%% · Peak %.0f%%", snapshot.appleSilicon.pCorePercent, snapshot.appleSilicon.eCorePercent, snapshot.peakSystemCPUPercent)
                : String(format: "Peak %.1f%% · %d cores", snapshot.peakSystemCPUPercent, ProcessInfo.processInfo.activeProcessorCount)
            sparkline.unitLabel = "%"
            sparkline.fixedMax = 100
            sparkline.values = snapshot.cpuSparkline
        case .gpu:
            accent = .systemIndigo; symName = "display"
            titleLabel.stringValue = L10n.s(.tabGpu)
            let gt = snapshot.fan.gpuTempC.map { String(format: " · %.0f°C", $0) } ?? ""
            valueLabel.stringValue = String(format: "%.0f%%%@", snapshot.gpu.utilizationPercent, gt)
            subLabel.stringValue = "VRAM \(SpeedFormatter.dataSize(bytes: snapshot.gpu.vramUsedBytes)) · \(snapshot.gpu.modelName)"
            sparkline.unitLabel = "%"
            sparkline.fixedMax = 100
            sparkline.values = snapshot.gpuSparkline
        case .ram:
            accent = .systemPurple; symName = "memorychip"
            titleLabel.stringValue = L10n.s(.tabRAM)
            let pct = snapshot.systemRAMTotalBytes > 0 ? Double(snapshot.systemRAMUsedBytes) * 100.0 / Double(snapshot.systemRAMTotalBytes) : 0
            valueLabel.stringValue = "\(SpeedFormatter.dataSize(bytes: snapshot.systemRAMUsedBytes)) · \(Int(round(pct)))%"
            subLabel.stringValue = "\(snapshot.appleSilicon.memoryPressure.label()) · Swap \(SpeedFormatter.dataSize(bytes: snapshot.appleSilicon.swapUsedBytes))"
            sparkline.unitLabel = "%"
            sparkline.fixedMax = 100
            sparkline.values = snapshot.ramSparkline
        case .disk:
            accent = .systemCyan; symName = "internaldrive"
            titleLabel.stringValue = L10n.s(.tabDisk)
            valueLabel.stringValue = String(format: "R %.0f · W %.0f MB/s", snapshot.disk.readMBps, snapshot.disk.writeMBps)
            let smart = snapshot.appleSilicon.ssdSmartHealthPercent.map { "SMART \($0)% · " } ?? ""
            subLabel.stringValue = "\(smart)\(snapshot.disk.volumes.first?.name ?? "Macintosh HD")"
            sparkline.unitLabel = "MB/s"
            sparkline.fixedMax = nil
            sparkline.values = snapshot.diskReadSparkline
            sparkline.secondaryColor = .systemGreen
            sparkline.secondaryValues = snapshot.diskWriteSparkline
        case .fan:
            accent = .systemTeal; symName = "fanblades.fill"
            titleLabel.stringValue = L10n.s(.tabFan)
            let cT = snapshot.fan.cpuTempC.map { String(format: "CPU %.0f°C", $0) } ?? "CPU --"
            let gT = snapshot.fan.gpuTempC.map { String(format: " · GPU %.0f°C", $0) } ?? ""
            valueLabel.stringValue = "\(cT)\(gT)"
            let rpm = snapshot.fan.fans.first.map { "\($0.currentRpm) RPM" } ?? "Apple SMC"
            subLabel.stringValue = "\(rpm) · \(snapshot.thermals.count) sensors"
            sparkline.unitLabel = "°C"
            sparkline.fixedMax = 105
            sparkline.values = snapshot.cpuTempHistory
        case .battery:
            accent = .systemGreen; symName = "bolt.batteryblock"
            titleLabel.stringValue = L10n.s(.tabBattery)
            let b = snapshot.battery
            valueLabel.stringValue = b.hasBattery ? "\(b.percent)% · \(String(format: "%.1fW", abs(b.primaryPowerWatts)))" : "AC 100%"
            let lim = Settings.shared.chargeLimitEnabled ? " · Limit \(Settings.shared.chargeLimitPercent)%" : ""
            subLabel.stringValue = "\(b.isPluggedIn ? "USB-C AC" : "Battery")\(lim)"
            sparkline.unitLabel = "W"
            sparkline.fixedMax = nil
            sparkline.values = snapshot.batteryWattsHistory.count >= 2 ? snapshot.batteryWattsHistory : [abs(b.primaryPowerWatts), abs(b.primaryPowerWatts)]
        case .connections, .blocked:
            accent = .systemBlue; symName = "network"
            titleLabel.stringValue = L10n.s(.tabConnections)
            valueLabel.stringValue = "\(snapshot.connections.count) sockets"
            subLabel.stringValue = "Blocked: \(AppNetworkBlocker.shared.blockedRecords().count)"
            sparkline.unitLabel = "B/s"
            sparkline.values = snapshot.netSparkline
        }

        if let sym = NSImage(systemSymbolName: symName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            iconView.image = sym.withSymbolConfiguration(cfg) ?? sym
            iconView.contentTintColor = accent
        }
        sparkline.strokeColor = accent
    }

    @objc private func closeClicked() {
        onClose?(tab)
    }
}

final class PinnedTabOverlayManager {
    private var cards: [MonitorTab: PinnedTabCardController] = [:]
    var onPinnedTabsChanged: (() -> Void)?

    func syncWithSettings(snapshot: SessionMonitorSnapshot) {
        let desired = Set(Settings.shared.pinnedTabs)
        for (tab, card) in cards where !desired.contains(tab) {
            card.hide()
            cards.removeValue(forKey: tab)
        }
        for (idx, tab) in Settings.shared.pinnedTabs.enumerated() {
            if cards[tab] == nil {
                let c = PinnedTabCardController(tab: tab, offsetIndex: idx)
                c.onClose = { [weak self] closedTab in
                    var list = Settings.shared.pinnedTabs
                    list.removeAll { $0 == closedTab }
                    Settings.shared.pinnedTabs = list
                    self?.cards[closedTab]?.hide()
                    self?.cards.removeValue(forKey: closedTab)
                    self?.onPinnedTabsChanged?()
                }
                c.update(snapshot: snapshot)
                c.show()
                cards[tab] = c
            }
        }
    }

    func updateAll(snapshot: SessionMonitorSnapshot) {
        for card in cards.values {
            card.update(snapshot: snapshot)
        }
    }

    func applyThemeAndOverlaySettings() {
        for card in cards.values {
            card.applyThemeAndOverlaySettings()
        }
    }

    func hideAll() {
        for card in cards.values { card.hide() }
        cards.removeAll()
    }
}

// MARK: - B1 / B2 / B4 Inline Pro Cards for MonitorPopupController

final class PingWifiStripView: NSView {
    init(width: CGFloat, ping: PingSnapshot, wifi: MacWifiSnapshot, vpnWifi: VpnAndWifiExtras = .empty) {
        let showHotspot = wifi.isPersonalHotspot && Settings.shared.hotspotAlertEnabled
        let hasProSubline = !showHotspot && (vpnWifi.isVpnActive || !vpnWifi.wifiPhyLabel.isEmpty || vpnWifi.publicIP != nil)
        let totalH: CGFloat = (showHotspot || hasProSubline) ? 50 : 32
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: totalH))

        let isVi = Settings.shared.language == .vi
        let isGood = (ping.currentMs ?? 999) < 80 && ping.lossPercent < 5
        let tint: NSColor = showHotspot ? .systemOrange : (isGood ? .systemGreen : .systemOrange)

        let bg = NSView(frame: bounds)
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 9
        bg.layer?.backgroundColor = tint.withAlphaComponent(0.11).cgColor
        bg.layer?.borderWidth = 0.8
        bg.layer?.borderColor = tint.withAlphaComponent(0.28).cgColor
        addSubview(bg)

        let topY: CGFloat = (showHotspot || hasProSubline) ? 28 : 8
        if let sym = NSImage(systemSymbolName: showHotspot ? "personalhotspot" : "wifi", accessibilityDescription: nil) {
            let iv = NSImageView(frame: NSRect(x: 9, y: topY, width: 15, height: 15))
            iv.image = sym.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)) ?? sym
            iv.contentTintColor = tint
            bg.addSubview(iv)
        }

        let pingMsStr = ping.currentMs.map { String(format: "%.0f ms", $0) } ?? "-- ms"
        let lossStr = String(format: "%.0f%% loss", ping.lossPercent)
        let leftLbl = NSTextField(labelWithString: "Ping \(pingMsStr) · \(lossStr)")
        leftLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        leftLbl.textColor = tint
        leftLbl.frame = NSRect(x: 28, y: topY, width: 175, height: 15)
        bg.addSubview(leftLbl)

        var rightParts: [String] = []
        if let rssi = wifi.rssiDbm { rightParts.append("\(rssi) dBm") }
        if !wifi.bandLabel.isEmpty { rightParts.append(wifi.bandLabel) }
        if let tx = wifi.transmitRateMbps, tx > 0 { rightParts.append(String(format: "%.0f Mbps", tx)) }
        if rightParts.isEmpty { rightParts.append("IP \(wifi.localIP)") }
        let rightLbl = NSTextField(labelWithString: rightParts.joined(separator: " · "))
        rightLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .medium)
        rightLbl.textColor = .secondaryLabelColor
        rightLbl.alignment = .right
        rightLbl.lineBreakMode = .byTruncatingTail
        rightLbl.frame = NSRect(x: 205, y: topY, width: width - 215, height: 15)
        bg.addSubview(rightLbl)

        if showHotspot {
            let warnTxt = isVi
                ? "Đang dùng iPhone Hotspot (\(wifi.localIP)) — Cảnh báo app ngốn data nền"
                : "Personal Hotspot Active (\(wifi.localIP)) — Background Data Guard ON"
            let warnLbl = NSTextField(labelWithString: warnTxt)
            warnLbl.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
            warnLbl.textColor = .systemOrange
            warnLbl.frame = NSRect(x: 10, y: 7, width: width - 20, height: 14)
            bg.addSubview(warnLbl)
        } else if hasProSubline {
            var subParts: [String] = []
            if vpnWifi.isVpnActive { subParts.append("🔒 VPN ON") }
            if !vpnWifi.wifiPhyLabel.isEmpty { subParts.append(vpnWifi.wifiPhyLabel) }
            if !vpnWifi.channelWidthMHz.isEmpty { subParts.append(vpnWifi.channelWidthMHz) }
            if !vpnWifi.securityLabel.isEmpty { subParts.append(vpnWifi.securityLabel) }
            let leftSub = NSTextField(labelWithString: subParts.joined(separator: " · "))
            leftSub.font = NSFont.systemFont(ofSize: 9.8, weight: .semibold)
            leftSub.textColor = vpnWifi.isVpnActive ? .systemCyan : .secondaryLabelColor
            leftSub.frame = NSRect(x: 10, y: 7, width: width * 0.56, height: 14)
            bg.addSubview(leftSub)

            if let pub = vpnWifi.publicIP, !pub.isEmpty {
                let pubLbl = NSTextField(labelWithString: "WAN \(pub)")
                pubLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 9.8, weight: .medium)
                pubLbl.textColor = .tertiaryLabelColor
                pubLbl.alignment = .right
                pubLbl.frame = NSRect(x: width * 0.56 + 6, y: 7, width: width * 0.44 - 16, height: 14)
                bg.addSubview(pubLbl)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

final class CpuCoreSplitCardView: NSView {
    init(width: CGFloat, telemetry: AppleSiliconTelemetry) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 52))
        let card = TintedCardView(frame: bounds, cornerRadius: 10, alpha: 0.055)
        addSubview(card)

        let isVi = Settings.shared.language == .vi
        let halfW = (width - 28) / 2.0

        func addCluster(x: CGFloat, title: String, pct: Double, accent: NSColor) {
            let lbl = NSTextField(labelWithString: title)
            lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textColor = .labelColor
            lbl.frame = NSRect(x: x, y: 27, width: halfW - 44, height: 15)
            card.addSubview(lbl)

            let val = NSTextField(labelWithString: String(format: "%.0f%%", pct))
            val.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold)
            val.textColor = accent
            val.alignment = .right
            val.frame = NSRect(x: x + halfW - 44, y: 27, width: 44, height: 15)
            card.addSubview(val)

            let bar = ProgressHairlineView(frame: NSRect(x: x, y: 12, width: halfW, height: 5), fraction: pct / 100.0, accent: accent)
            card.addSubview(bar)
        }

        addCluster(
            x: 10,
            title: isVi ? "P-Core Hiệu năng (\(telemetry.pCoreCount))" : "P-Cores (\(telemetry.pCoreCount))",
            pct: telemetry.pCorePercent,
            accent: .systemOrange
        )
        addCluster(
            x: 18 + halfW,
            title: isVi ? "E-Core Tiết kiệm (\(telemetry.eCoreCount))" : "E-Cores (\(telemetry.eCoreCount))",
            pct: telemetry.eCorePercent,
            accent: .systemTeal
        )
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

final class RamControlCardView: NSView {
    private let onTrim: () -> Void

    init(width: CGFloat, telemetry: AppleSiliconTelemetry, statusMessage: String?, onTrim: @escaping () -> Void) {
        self.onTrim = onTrim
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 42))

        let card = TintedCardView(frame: bounds, cornerRadius: 10, alpha: 0.055)
        addSubview(card)

        let isVi = Settings.shared.language == .vi
        let pCol = telemetry.memoryPressure.color

        let dot = NSView(frame: NSRect(x: 10, y: 16, width: 9, height: 9))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4.5
        dot.layer?.backgroundColor = pCol.cgColor
        card.addSubview(dot)

        let swapStr = SpeedFormatter.dataSize(bytes: telemetry.swapUsedBytes)
        let infoText = statusMessage ?? (isVi
            ? "Áp lực RAM: \(telemetry.memoryPressure.label()) · Swap \(swapStr)"
            : "Memory Pressure: \(telemetry.memoryPressure.label()) · Swap \(swapStr)")
        let infoLbl = NSTextField(labelWithString: infoText)
        infoLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.8, weight: .semibold)
        infoLbl.textColor = statusMessage != nil ? .systemPurple : .labelColor
        infoLbl.lineBreakMode = .byTruncatingTail
        infoLbl.frame = NSRect(x: 24, y: 13, width: width - 122, height: 16)
        card.addSubview(infoLbl)

        let btn = PillActionButton(
            frame: NSRect(x: width - 92, y: 9, width: 82, height: 24),
            title: isVi ? "⚡ Dọn RAM" : "⚡ Trim RAM",
            accent: .systemPurple
        )
        btn.target = self
        btn.action = #selector(trimClicked)
        card.addSubview(btn)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc private func trimClicked() { onTrim() }
}

final class BatteryChargeLimitCardView: NSView {
    private let onRefresh: () -> Void

    init(width: CGFloat, telemetry: AppleSiliconTelemetry, onRefresh: @escaping () -> Void) {
        self.onRefresh = onRefresh
        let st = BatteryChargeLimiter.shared.status()
        let h: CGFloat = st.needsAdminForWrite ? 104 : 82
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: h))

        let card = TintedCardView(frame: bounds, cornerRadius: 11, alpha: 0.055)
        addSubview(card)

        let isVi = Settings.shared.language == .vi
        let topY = h - 27

        if let sym = NSImage(systemSymbolName: "battery.75", accessibilityDescription: nil) {
            let iv = NSImageView(frame: NSRect(x: 10, y: topY, width: 16, height: 16))
            iv.image = sym.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)) ?? sym
            iv.contentTintColor = st.enabled ? .systemGreen : .secondaryLabelColor
            card.addSubview(iv)
        }

        let stateStr: String
        if st.topUpActive {
            stateStr = isVi ? "Đang sạc đầy 100% (1 lần)" : "Top-Up to 100% Active"
        } else if st.enabled {
            stateStr = isVi ? "Giới hạn \(st.limitPercent)%\(st.isInhibitingCharge ? " · Đang giữ mức" : "")" : "Limit \(st.limitPercent)%\(st.isInhibitingCharge ? " · Holding" : "")"
        } else {
            stateStr = isVi ? "Giới hạn sạc Pin (Apple SMC)" : "Battery Charge Limiter (SMC)"
        }

        let lbl = NSTextField(labelWithString: stateStr)
        lbl.font = NSFont.systemFont(ofSize: 11.2, weight: .semibold)
        lbl.textColor = .labelColor
        lbl.frame = NSRect(x: 30, y: topY + 1, width: width - 102, height: 15)
        card.addSubview(lbl)

        let sw = NSSwitch(frame: NSRect(x: width - 48, y: topY - 2, width: 38, height: 22))
        sw.controlSize = .small
        sw.state = st.enabled ? .on : .off
        sw.target = self
        sw.action = #selector(limitSwitchChanged(_:))
        card.addSubview(sw)

        // Row 2: Limit presets (75% | 80% | 85% | 90%) + Top-Up 100% + Low Power Mode pill
        let row2Y = topY - 32
        var cx: CGFloat = 10
        for pct in [75, 80, 85, 90] {
            let selected = st.enabled && !st.topUpActive && st.limitPercent == pct
            let b = PillActionButton(
                frame: NSRect(x: cx, y: row2Y, width: 42, height: 22),
                title: "\(pct)%",
                accent: selected ? .systemGreen : .secondaryLabelColor
            )
            b.tag = pct
            b.target = self
            b.action = #selector(presetClicked(_:))
            card.addSubview(b)
            cx += 46
        }

        let topUpBtn = PillActionButton(
            frame: NSRect(x: cx + 4, y: row2Y, width: 92, height: 22),
            title: isVi ? "Sạc 100% 1 lần" : "Top-Up 100%",
            accent: st.topUpActive ? .systemOrange : .controlAccentColor
        )
        topUpBtn.target = self
        topUpBtn.action = #selector(topUpClicked)
        card.addSubview(topUpBtn)

        let lpmActive = telemetry.isLowPowerMode
        let lpmBtn = PillActionButton(
            frame: NSRect(x: width - 122, y: row2Y, width: 112, height: 22),
            title: lpmActive ? (isVi ? "⚡ Nguồn thấp: Bật" : "⚡ Low Power: ON") : (isVi ? "Nguồn điện thấp" : "Low Power Mode"),
            accent: lpmActive ? .systemYellow : .secondaryLabelColor
        )
        lpmBtn.target = self
        lpmBtn.action = #selector(lowPowerClicked)
        card.addSubview(lpmBtn)

        if st.needsAdminForWrite {
            let admBtn = PillActionButton(
                frame: NSRect(x: 10, y: 8, width: width - 20, height: 20),
                title: isVi ? "Cấp quyền Apple SMC (Touch ID / Mật khẩu) để áp dụng giới hạn sạc" : "Authorize Apple SMC (Admin) to apply charge limit",
                accent: .systemOrange
            )
            admBtn.target = self
            admBtn.action = #selector(adminUnlockClicked)
            card.addSubview(admBtn)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc private func limitSwitchChanged(_ sender: NSSwitch) {
        BatteryChargeLimiter.shared.setEnabled(sender.state == .on)
        onRefresh()
    }

    @objc private func presetClicked(_ sender: NSButton) {
        BatteryChargeLimiter.shared.setLimitPercent(sender.tag)
        onRefresh()
    }

    @objc private func topUpClicked() {
        BatteryChargeLimiter.shared.toggleTopUp100Once()
        onRefresh()
    }

    @objc private func lowPowerClicked() {
        let next = !ProcessInfo.processInfo.isLowPowerModeEnabled
        MacPowerAndRamActions.toggleLowPowerMode(enable: next) { [weak self] _ in
            self?.onRefresh()
        }
    }

    @objc private func adminUnlockClicked() {
        BatteryChargeLimiter.shared.applyWithAdminPrivileges { [weak self] in
            self?.onRefresh()
        }
    }
}

// MARK: - A2: 5-Section macOS System Settings Sidebar Window Controller

final class SettingsWindowController: NSObject {
    private let winW: CGFloat = 684
    private let winH: CGFloat = 532
    private let sidebarW: CGFloat = 188

    private let panel: FloatingBorderlessPanel
    private let surfaceView: ThemedGlassSurfaceView
    private let sidebarEffect = NSVisualEffectView()
    private let sidebarTitle = NSTextField(labelWithString: "MacNetspeed Full")
    private let sidebarVersion = NSTextField(labelWithString: "v\(AppUpdater.currentVersion) · Universal")
    private var sidebarButtons: [NSButton] = []

    private let sectionHeaderTitle = NSTextField(labelWithString: "")
    private let sectionHeaderSub = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let contentDoc = FlippedView()

    private var selectedSection: Int = 0
    private var hasPositioned = false

    var onSettingsChanged: (() -> Void)?
    var onSamplingIntervalChanged: (() -> Void)?
    var onTrackingModeChanged: (() -> Void)?
    var onMonitorPinChanged: (() -> Void)?
    var onClearLogNow: (() -> Void)?
    var onWidgetSettingChanged: (() -> Void)?
    var onOverlaySettingsChanged: (() -> Void)?
    var onThemeChanged: (() -> Void)?
    var onLanguageChanged: (() -> Void)?

    var captureSurfaceView: NSView { surfaceView }

    override init() {
        let rect = NSRect(x: 0, y: 0, width: winW, height: winH)
        panel = FloatingBorderlessPanel(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating

        surfaceView = GlassSurface.makeSurfaceView(frame: rect, cornerRadius: 18)
        super.init()
        panel.contentView = surfaceView
        buildChrome()
        applyTheme()
        rebuildControls()
    }

    private func buildChrome() {
        // Left Sidebar Vibrancy Pane
        sidebarEffect.frame = NSRect(x: 0, y: 0, width: sidebarW, height: winH)
        sidebarEffect.material = .sidebar
        sidebarEffect.blendingMode = .withinWindow
        sidebarEffect.state = .active
        surfaceView.addSubview(sidebarEffect)

        let vSep = HairlineDivider(frame: NSRect(x: sidebarW, y: 0, width: 0.7, height: winH))
        surfaceView.addSubview(vSep)

        sidebarTitle.font = NSFont.systemFont(ofSize: 13.5, weight: .bold)
        sidebarTitle.textColor = .labelColor
        sidebarTitle.frame = NSRect(x: 16, y: winH - 38, width: sidebarW - 24, height: 18)
        sidebarEffect.addSubview(sidebarTitle)

        sidebarVersion.font = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .medium)
        sidebarVersion.textColor = .tertiaryLabelColor
        sidebarVersion.frame = NSRect(x: 16, y: 14, width: sidebarW - 24, height: 14)
        sidebarEffect.addSubview(sidebarVersion)

        // Right Content Header + Close X
        let rightX = sidebarW + 18
        let rightW = winW - sidebarW - 36

        sectionHeaderTitle.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        sectionHeaderTitle.textColor = .labelColor
        sectionHeaderTitle.frame = NSRect(x: rightX, y: winH - 40, width: rightW - 32, height: 22)
        surfaceView.addSubview(sectionHeaderTitle)

        sectionHeaderSub.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        sectionHeaderSub.textColor = .secondaryLabelColor
        sectionHeaderSub.frame = NSRect(x: rightX, y: winH - 57, width: rightW - 32, height: 15)
        surfaceView.addSubview(sectionHeaderSub)

        let closeBtn = HoverIconButton(
            frame: NSRect(x: winW - 38, y: winH - 38, width: 24, height: 24),
            symbolName: "xmark",
            pointSize: 11.5,
            normalTint: .secondaryLabelColor,
            hoverTint: .systemRed,
            hoverFill: NSColor.systemRed.withAlphaComponent(0.15)
        )
        closeBtn.target = self
        closeBtn.action = #selector(closeSettings)
        surfaceView.addSubview(closeBtn)

        let hSep = HairlineDivider(frame: NSRect(x: rightX, y: winH - 66, width: rightW, height: 0.5))
        surfaceView.addSubview(hSep)

        scrollView.frame = NSRect(x: rightX - 2, y: 14, width: rightW + 4, height: winH - 86)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        contentDoc.frame = NSRect(x: 0, y: 0, width: rightW + 4, height: winH - 86)
        scrollView.documentView = contentDoc
        surfaceView.addSubview(scrollView)
    }

    func applyTheme() {
        surfaceView.applyTheme(Settings.shared.theme, to: panel)
        if let name = Settings.shared.theme.appearanceName {
            sidebarEffect.appearance = NSAppearance(named: name)
        } else {
            sidebarEffect.appearance = nil
        }
        rebuildSidebarItems()
    }

    func open() {
        rebuildControls()
        applyTheme()
        if !hasPositioned {
            let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            panel.setFrameOrigin(NSPoint(x: vis.midX - winW / 2.0, y: vis.midY - winH / 2.0))
            hasPositioned = true
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func closeSettings() {
        panel.orderOut(nil)
    }

    func selectSectionForCapture(_ index: Int) {
        selectedSection = max(0, min(4, index))
        rebuildControls()
    }

    func scrollToOffsetForCapture(_ y: CGFloat) {
        contentDoc.layoutSubtreeIfNeeded()
        let maxY = max(0, contentDoc.frame.height - scrollView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(max(0, y), maxY)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func sectionSpecs() -> [(symbol: String, title: String, sub: String)] {
        let isVi = Settings.shared.language == .vi
        return [
            ("pin.fill",
             isVi ? "Ghim & Thanh nổi" : "Pins & Overlay Bar",
             isVi ? "Thanh ngang 1 dòng, Ghim từng tab, Edge Snap & Xuyên chuột ⌘⇧O" : "Floating 1-line bar, pinned tab cards, Edge Snap & ⌘⇧O pass-through"),
            ("menubar.rectangle",
             isVi ? "Menu Bar & Tai thỏ" : "Menu Bar & Notch",
             isVi ? "Tự co gọn chống chạm Notch, Ping, CPU °C, GPU, Quạt & Công suất W" : "Notch-aware auto-compact, Ping, CPU °C, GPU, Fan RPM & Watts"),
            ("wifi",
             isVi ? "Mạng, Ping & Data" : "Network, Ping & Data",
             isVi ? "Chu kỳ lấy mẫu, đo Ping, gói Data tháng, cảnh báo iPhone Hotspot & Log" : "Sampling rate, live Ping host, monthly quota, Hotspot guard & log retention"),
            ("bolt.batteryblock",
             isVi ? "Pin, Ngữ cảnh & SMC" : "Battery, Context & SMC",
             isVi ? "Giới hạn sạc 80% (Apple SMC), Auto-Pin, Auto-Fullscreen & Khởi động" : "Apple SMC 80% Charge Limiter, Auto-Battery, Auto-Fullscreen & Login"),
            ("paintbrush.fill",
             isVi ? "Giao diện & Cập nhật" : "Themes & Updates",
             isVi ? "9 giao diện, 11 ngôn ngữ, kiểm tra bản mới SHA-256 & 5 app trisanghy" : "9 themes, 11 languages, SHA-256 updater & 5 trisanghy apps")
        ]
    }

    private func rebuildSidebarItems() {
        sidebarButtons.forEach { $0.removeFromSuperview() }
        sidebarButtons.removeAll()

        let specs = sectionSpecs()
        var y = winH - 82
        for (idx, sp) in specs.enumerated() {
            let active = (idx == selectedSection)
            let btn = NSButton(frame: NSRect(x: 10, y: y, width: sidebarW - 20, height: 34))
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 9
            btn.layer?.backgroundColor = active
                ? NSColor.controlAccentColor.withAlphaComponent(0.20).cgColor
                : NSColor.clear.cgColor
            btn.tag = idx
            btn.target = self
            btn.action = #selector(sidebarSectionClicked(_:))
            btn.title = ""

            if active {
                let bar = NSView(frame: NSRect(x: 3, y: 8, width: 3, height: 18))
                bar.wantsLayer = true
                bar.layer?.cornerRadius = 1.5
                bar.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                btn.addSubview(bar)
            }

            if let sym = NSImage(systemSymbolName: sp.symbol, accessibilityDescription: nil) {
                let iv = NSImageView(frame: NSRect(x: 12, y: 9, width: 16, height: 16))
                iv.image = sym.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)) ?? sym
                iv.contentTintColor = active ? .controlAccentColor : .secondaryLabelColor
                btn.addSubview(iv)
            }

            let lbl = NSTextField(labelWithString: sp.title)
            lbl.font = NSFont.systemFont(ofSize: 11.8, weight: active ? .semibold : .medium)
            lbl.textColor = active ? .labelColor : .secondaryLabelColor
            lbl.frame = NSRect(x: 34, y: 9, width: sidebarW - 58, height: 16)
            btn.addSubview(lbl)

            sidebarEffect.addSubview(btn)
            sidebarButtons.append(btn)
            y -= 40
        }
    }

    @objc private func sidebarSectionClicked(_ sender: NSButton) {
        selectedSection = sender.tag
        rebuildControls()
    }

    func rebuildControls() {
        rebuildSidebarItems()
        let specs = sectionSpecs()
        let sp = specs[max(0, min(specs.count - 1, selectedSection))]
        sectionHeaderTitle.stringValue = sp.title
        sectionHeaderSub.stringValue = sp.sub

        contentDoc.subviews.forEach { $0.removeFromSuperview() }
        let w = scrollView.bounds.width - 6
        var y: CGFloat = 6
        let s = Settings.shared
        let isVi = s.language == .vi

        func addGroupTitle(_ text: String) {
            let lbl = NSTextField(labelWithString: text.uppercased())
            lbl.font = NSFont.systemFont(ofSize: 10, weight: .bold)
            lbl.textColor = .secondaryLabelColor
            lbl.frame = NSRect(x: 4, y: y, width: w - 8, height: 14)
            contentDoc.addSubview(lbl)
            y += 18
        }

        func addToggleRow(_ title: String, subtitle: String? = nil, badge: String? = nil, on: Bool, action: Selector, tag: Int = 0) {
            let rowH: CGFloat = subtitle != nil ? 44 : 34
            let card = TintedCardView(frame: NSRect(x: 2, y: y, width: w - 4, height: rowH), cornerRadius: 9, alpha: 0.05)
            contentDoc.addSubview(card)

            let tLbl = NSTextField(labelWithString: title)
            tLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            tLbl.textColor = .labelColor
            tLbl.frame = NSRect(x: 12, y: subtitle != nil ? 21 : 9, width: w - 90, height: 16)
            card.addSubview(tLbl)

            if let badge = badge {
                tLbl.sizeToFit()
                let bLbl = NSTextField(labelWithString: badge)
                bLbl.font = NSFont.systemFont(ofSize: 9.2, weight: .bold)
                bLbl.textColor = .systemGreen
                bLbl.sizeToFit()
                let bw = ceil(bLbl.frame.width) + 12
                let bx = min(w - 58 - bw, 12 + ceil(tLbl.frame.width) + 8)
                let bPill = NSView(frame: NSRect(x: bx, y: subtitle != nil ? 21 : 9, width: bw, height: 16))
                bPill.wantsLayer = true
                bPill.layer?.cornerRadius = 8
                bPill.layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.16).cgColor
                bLbl.frame = NSRect(x: 6, y: 2, width: bw - 12, height: 12)
                bPill.addSubview(bLbl)
                card.addSubview(bPill)
            }

            if let sub = subtitle {
                let sLbl = NSTextField(labelWithString: sub)
                sLbl.font = NSFont.systemFont(ofSize: 10.2, weight: .regular)
                sLbl.textColor = .secondaryLabelColor
                sLbl.frame = NSRect(x: 12, y: 6, width: w - 70, height: 13)
                card.addSubview(sLbl)
            }

            let sw = NSSwitch(frame: NSRect(x: w - 52, y: (rowH - 22) / 2.0, width: 38, height: 22))
            sw.controlSize = .small
            sw.state = on ? .on : .off
            sw.tag = tag
            sw.target = self
            sw.action = action
            card.addSubview(sw)
            y += rowH + 6
        }

        func addPopupRow(_ title: String, items: [String], selectedIndex: Int, action: Selector) {
            let card = TintedCardView(frame: NSRect(x: 2, y: y, width: w - 4, height: 36), cornerRadius: 9, alpha: 0.05)
            contentDoc.addSubview(card)

            let tLbl = NSTextField(labelWithString: title)
            tLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            tLbl.textColor = .labelColor
            tLbl.frame = NSRect(x: 12, y: 10, width: w - 184, height: 16)
            card.addSubview(tLbl)

            let pop = NSPopUpButton(frame: NSRect(x: w - 166, y: 6, width: 152, height: 24), pullsDown: false)
            pop.controlSize = .small
            pop.addItems(withTitles: items)
            if selectedIndex >= 0 && selectedIndex < items.count { pop.selectItem(at: selectedIndex) }
            pop.target = self
            pop.action = action
            card.addSubview(pop)
            y += 42
        }

        switch selectedSection {
        case 0:
            // Section 1: Pins & Floating Bar
            addGroupTitle(isVi ? "Kiểu hiển thị Overlay nổi" : "Floating Overlay Style")
            let segCard = TintedCardView(frame: NSRect(x: 2, y: y, width: w - 4, height: 42), cornerRadius: 10, alpha: 0.05)
            contentDoc.addSubview(segCard)
            let half = (w - 20) / 2.0
            let bCards = PillActionButton(
                frame: NSRect(x: 8, y: 8, width: half - 4, height: 26),
                title: isVi ? "Thẻ vuông riêng" : "Separate Tab Cards",
                accent: s.overlayStyle == .separateCards ? .controlAccentColor : .secondaryLabelColor
            )
            bCards.tag = 0; bCards.target = self; bCards.action = #selector(overlayStyleClicked(_:))
            segCard.addSubview(bCards)
            let bBar = PillActionButton(
                frame: NSRect(x: 12 + half, y: 8, width: half - 4, height: 26),
                title: isVi ? "Thanh ngang 1 dòng" : "Single-Line Floating Bar",
                accent: s.overlayStyle == .singleLineBar ? .controlAccentColor : .secondaryLabelColor
            )
            bBar.tag = 1; bBar.target = self; bBar.action = #selector(overlayStyleClicked(_:))
            segCard.addSubview(bBar)
            y += 48

            addToggleRow(isVi ? "Bật Thanh Overlay 1 dòng" : "Show Single-Line Floating Bar", subtitle: isVi ? "Hiển thị CPU, GPU, RAM, Mạng, Ping, Quạt & W trên 1 dòng gọn" : "Compact single-row HUD across all Spaces & Fullscreen", on: s.showFloatingBar, action: #selector(toggleFloatingBar(_:)))
            addToggleRow(isVi ? "Tự hít cạnh màn hình (Edge Snap)" : "Snap to Screen Edges (Edge Snap)", on: s.enableEdgeSnap, action: #selector(toggleEdgeSnap(_:)))
            addToggleRow(isVi ? "Xuyên chuột (Click-Through)" : "Click-Through Overlay Mode", subtitle: isVi ? "Phím tắt toàn cục bật/tắt nhanh: ⌘ + ⇧ + O" : "Global hotkey: ⌘ + ⇧ + O", on: s.overlayClickThrough, action: #selector(toggleClickThrough(_:)))
            let opOpts = ["60%", "75%", "85%", "94%", "100%"]
            let opVals = [0.60, 0.75, 0.85, 0.94, 1.0]
            let opIdx = opVals.enumerated().min(by: { abs($0.element - s.overlayOpacity) < abs($1.element - s.overlayOpacity) })?.offset ?? 3
            addPopupRow(isVi ? "Độ rõ HUD nổi" : "Overlay Opacity", items: opOpts, selectedIndex: opIdx, action: #selector(opacityChanged(_:)))
            addToggleRow(L10n.s(.pinMonitorOnTop), on: s.pinMonitorOnTop, action: #selector(togglePinMonitor(_:)))
            addToggleRow(L10n.s(.desktopWidget), on: s.showDesktopWidget, action: #selector(toggleDesktopWidget(_:)))

            y += 4
            addGroupTitle(isVi ? "Chọn từng Tab ghim nổi độc lập" : "Independent Pinned Tab Cards")
            let pinnable: [(MonitorTab, String)] = [
                (.network, L10n.s(.tabNetwork)), (.cpu, L10n.s(.tabCPU)), (.gpu, L10n.s(.tabGpu)),
                (.ram, L10n.s(.tabRAM)), (.disk, L10n.s(.tabDisk)), (.fan, L10n.s(.tabFan)), (.battery, L10n.s(.tabBattery))
            ]
            for (tab, title) in pinnable {
                addToggleRow(title, on: s.pinnedTabs.contains(tab), action: #selector(togglePinnedTab(_:)), tag: tab.rawValue)
            }

        case 1:
            // Section 2: Menu Bar & Notch
            addGroupTitle(isVi ? "Tối ưu Tai thỏ (MacBook Pro Notch)" : "MacBook Notch Optimization")
            addToggleRow(isVi ? "Tự co gọn chống chạm Tai thỏ" : "Notch-Aware Auto-Compact", subtitle: isVi ? "Tự ẩn chỉ số phụ khi không gian bên phải Notch bị chật" : "Automatically compacts secondary metrics near MacBook Notch", badge: "Notch Safe", on: s.notchAwareCompact, action: #selector(toggleNotchCompact(_:)))

            addGroupTitle(isVi ? "Hiển thị tốc độ Mạng & Ping" : "Network Speed & Ping")
            addToggleRow(L10n.s(.showUpload), on: s.showUpload, action: #selector(toggleShowUpload(_:)))
            addToggleRow(L10n.s(.showDownload), on: s.showDownload, action: #selector(toggleShowDownload(_:)))
            addToggleRow(L10n.s(.hideArrows), on: s.hideArrows, action: #selector(toggleHideArrows(_:)))
            addToggleRow(L10n.s(.hideUnit), on: s.hideUnit, action: #selector(toggleHideUnit(_:)))
            addPopupRow(L10n.s(.unitLabel), items: ["Mbps", "MB/s"], selectedIndex: s.unit == .mbps ? 0 : 1, action: #selector(unitChanged(_:)))
            addToggleRow(isVi ? "Hiện Ping (ms) trên Menu Bar" : "Show Ping (ms) in Menu Bar", on: s.showMenuPing, action: #selector(toggleMenuPing(_:)))
            addToggleRow(isVi ? "Hiện biểu đồ Mini Sparkline trên Menu Bar" : "Show Mini Sparkline Chart in Menu Bar", subtitle: isVi ? "Vẽ đường sóng lưu lượng mạng siêu gọn ngay cạnh tốc độ" : "Draws a compact live network waveform directly on the Menu Bar", badge: "NEW", on: s.showMenuSparkline, action: #selector(toggleMenuSparkline(_:)))

            addGroupTitle(isVi ? "Chỉ số Phần cứng Pro trên Menu Bar" : "Pro Hardware Metrics in Menu Bar")
            addToggleRow(L10n.s(.showMenuCPU), on: s.showMenuCPU, action: #selector(toggleMenuCPU(_:)))
            addToggleRow(isVi ? "Hiện Nhiệt độ CPU (°C)" : "Show CPU Temperature (°C)", on: s.showMenuCpuTemp, action: #selector(toggleMenuCpuTemp(_:)))
            addToggleRow(isVi ? "Hiện tải GPU (%)" : "Show GPU Utilization (%)", on: s.showMenuGpu, action: #selector(toggleMenuGpu(_:)))
            addToggleRow(L10n.s(.showMenuRAM), on: s.showMenuRAM, action: #selector(toggleMenuRAM(_:)))
            addToggleRow(isVi ? "Hiện tốc độ Quạt (RPM)" : "Show Fan Speed (RPM)", on: s.showMenuFan, action: #selector(toggleMenuFan(_:)))
            addToggleRow(isVi ? "Hiện Công suất Pin/Sạc (W)" : "Show Power Draw / Charge (W)", on: s.showMenuPower, action: #selector(toggleMenuPower(_:)))

        case 2:
            // Section 3: Network, Ping & Data
            addGroupTitle(isVi ? "Theo dõi & Lưu log" : "Sampling & Session Log")
            let intTitles = ["0.5s", "1s", "2s", "5s"]
            let intIdx = Settings.supportedIntervals.firstIndex(of: s.samplingInterval) ?? 1
            addPopupRow(L10n.s(.samplingInterval), items: intTitles, selectedIndex: intIdx, action: #selector(intervalChanged(_:)))
            addPopupRow(L10n.s(.trackingScope), items: [L10n.s(.trackingSincePopup), L10n.s(.trackingSinceApp)], selectedIndex: s.trackingMode == .sincePopupOpen ? 0 : 1, action: #selector(trackingChanged(_:)))
            let retItems = LogRetention.allCases.map { $0.displayName() }
            let retIdx = LogRetention.allCases.firstIndex(of: s.logRetention) ?? 3
            addPopupRow(L10n.s(.logAutoClear), items: retItems, selectedIndex: retIdx, action: #selector(retentionChanged(_:)))

            addGroupTitle(isVi ? "Ping, Định mức tháng & Hotspot" : "Ping, Monthly Quota & Hotspot")
            let hosts = ["1.1.1.1", "8.8.8.8", "9.9.9.9"]
            let hIdx = hosts.firstIndex(of: s.pingHost) ?? 0
            addPopupRow(isVi ? "Máy chủ đo Ping" : "Ping Target Host", items: hosts, selectedIndex: hIdx, action: #selector(pingHostChanged(_:)))
            let quotas = [0, 50, 100, 200, 500, 1000]
            let qLabels = quotas.map { $0 == 0 ? (isVi ? "Không giới hạn" : "Unlimited") : "\($0) GB / tháng" }
            let qIdx = quotas.firstIndex(of: s.monthlyDataQuotaGB) ?? 2
            addPopupRow(isVi ? "Hạn mức Data hàng tháng" : "Monthly Data Quota", items: qLabels, selectedIndex: qIdx, action: #selector(quotaChanged(_:)))
            addToggleRow(isVi ? "Cảnh báo khi phát Hotspot từ iPhone" : "iPhone Personal Hotspot Data Guard", subtitle: isVi ? "Tự phát hiện mạng 172.20.10.x / iPhone để cảnh báo app ngốn data" : "Detects iPhone tethering subnet and highlights background usage", on: s.hotspotAlertEnabled, action: #selector(toggleHotspotAlert(_:)))

            let clearBtn = PillActionButton(frame: NSRect(x: 2, y: y + 4, width: 170, height: 28), title: L10n.s(.clearLogNow), accent: .systemRed)
            clearBtn.target = self; clearBtn.action = #selector(clearLogClicked)
            contentDoc.addSubview(clearBtn)
            y += 40

        case 3:
            // Section 4: Battery, Context & SMC
            addGroupTitle(isVi ? "Bảo vệ Pin MacBook (Apple SMC)" : "MacBook Battery Health (Apple SMC)")
            addToggleRow(isVi ? "Giới hạn sạc Pin thông minh" : "Smart Battery Charge Limiter", subtitle: isVi ? "Dừng sạc tại ngưỡng đã chọn khi cắm điện làm việc cả ngày" : "Stops charging at threshold via Apple SMC CH0B/BCLM", badge: "Apple SMC", on: s.chargeLimitEnabled, action: #selector(toggleChargeLimit(_:)))
            let pcts = [75, 80, 85, 90]
            let pIdx = pcts.firstIndex(of: s.chargeLimitPercent) ?? 1
            addPopupRow(isVi ? "Ngưỡng dừng sạc tối đa" : "Charge Ceiling Percent", items: pcts.map { "\($0)%" }, selectedIndex: pIdx, action: #selector(chargeLimitPctChanged(_:)))

            addGroupTitle(isVi ? "Tự động theo Ngữ cảnh & Cảnh báo" : "Smart Auto-Context & Alerts")
            addToggleRow(isVi ? "Tự tiết kiệm pin khi rút sạc (Auto-Battery)" : "Auto-Battery Power Saver", subtitle: isVi ? "Giãn chu kỳ lấy mẫu lên 2s & chuyển quạt sang Yên tĩnh" : "Stretches sampling to 2s and switches fan to Silent on battery", on: s.autoBatteryProfile, action: #selector(toggleAutoBattery(_:)))
            addToggleRow(isVi ? "Tự bật Thanh nổi khi Fullscreen / Game" : "Auto-Fullscreen Floating Bar", subtitle: isVi ? "Tự hiển thị thanh ngang 1 dòng xuyên chuột khi vào toàn màn hình" : "Shows click-through single-line HUD in fullscreen apps/games", on: s.autoFullscreenProfile, action: #selector(toggleAutoFullscreen(_:)))
            addToggleRow(isVi ? "Thông báo cảnh báo macOS (Nhiệt · Pin · Quota)" : "macOS Alert Notifications (Temp · Battery · Quota)", subtitle: isVi ? "Bắn thông báo nhẹ tối đa 1 lần / 5 phút khi quá nhiệt, pin <20% hoặc vượt data" : "Rate-limited macOS alerts for overheat, low battery, and quota", badge: "NEW", on: s.enableNotifications, action: #selector(toggleNotifications(_:)))
            let temps = [75, 80, 85, 90, 95]
            let tIdx = temps.firstIndex(of: s.thermalAlertTempC) ?? 2
            addPopupRow(isVi ? "Ngưỡng cảnh báo quá nhiệt (°C)" : "Thermal Warning Threshold (°C)", items: temps.map { "\($0)°C" }, selectedIndex: tIdx, action: #selector(thermalThresholdChanged(_:)))

            addGroupTitle(isVi ? "Phím tắt toàn cục (Ghi đè hệ thống · Nhấn Backspace để tắt)" : "Global Hotkeys (System Override · Backspace to disable)")
            let hkPopup = HotkeyRecorderRowView(
                width: w - 4,
                title: isVi ? "Mở / Ẩn Popup giám sát" : "Toggle Monitor Popup",
                binding: s.hotkeyTogglePopup,
                defaultBinding: .defaultTogglePopup
            ) { next in
                Settings.shared.hotkeyTogglePopup = next
                GlobalHotkeyManager.shared.reloadHotKeys()
            }
            hkPopup.frame.origin = NSPoint(x: 2, y: y); contentDoc.addSubview(hkPopup); y += 42

            let hkRam = HotkeyRecorderRowView(
                width: w - 4,
                title: isVi ? "Dọn RAM nhanh (⚡ Trim / Purge)" : "Quick Trim / Purge RAM",
                binding: s.hotkeyTrimRam,
                defaultBinding: .defaultTrimRam
            ) { next in
                Settings.shared.hotkeyTrimRam = next
                GlobalHotkeyManager.shared.reloadHotKeys()
            }
            hkRam.frame.origin = NSPoint(x: 2, y: y); contentDoc.addSubview(hkRam); y += 42

            let hkOverlay = HotkeyRecorderRowView(
                width: w - 4,
                title: isVi ? "Bật / Tắt Xuyên chuột Thanh nổi" : "Toggle Click-Through Overlay",
                binding: s.hotkeyToggleOverlay,
                defaultBinding: .defaultToggleOverlay
            ) { next in
                Settings.shared.hotkeyToggleOverlay = next
                GlobalHotkeyManager.shared.reloadHotKeys()
            }
            hkOverlay.frame.origin = NSPoint(x: 2, y: y); contentDoc.addSubview(hkOverlay); y += 42

            addGroupTitle(isVi ? "Hệ thống macOS" : "macOS System")
            let loginOn = (SMAppService.mainApp.status == .enabled)
            addToggleRow(L10n.s(.launchAtLogin), subtitle: isVi ? "Đăng ký nền chuẩn macOS SMAppService" : "Native macOS SMAppService Login Item", badge: "SMAppService", on: loginOn, action: #selector(toggleLoginItem(_:)))

        default:
            // Section 5: Themes, Language, Updater & 5 trisanghy Apps
            addGroupTitle(isVi ? "Giao diện & Ngôn ngữ" : "Appearance & Language")
            let thNames = AppTheme.allCases.map { $0.displayName() }
            let thIdx = AppTheme.allCases.firstIndex(of: s.theme) ?? 0
            addPopupRow(L10n.s(.themeLabel), items: thNames, selectedIndex: thIdx, action: #selector(themeChanged(_:)))
            let lNames = AppLanguage.allCases.map { $0.nativeName }
            let lIdx = AppLanguage.allCases.firstIndex(of: s.language) ?? 0
            addPopupRow(L10n.s(.language), items: lNames, selectedIndex: lIdx, action: #selector(languageChanged(_:)))

            addGroupTitle(L10n.s(.sectionUpdateAbout))
            let updCard = TintedCardView(frame: NSRect(x: 2, y: y, width: w - 4, height: 64), cornerRadius: 10, alpha: 0.055)
            contentDoc.addSubview(updCard)
            let vLbl = NSTextField(labelWithString: "MacNetspeed Full v\(AppUpdater.currentVersion) (Universal arm64 + x86_64)")
            vLbl.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
            vLbl.textColor = .labelColor
            vLbl.frame = NSRect(x: 12, y: 38, width: w - 140, height: 16)
            updCard.addSubview(vLbl)

            let stText: String
            switch AppUpdater.shared.state {
            case .idle: stText = "\(L10n.s(.developedBy)) · SHA-256 verified DMG"
            case .checking: stText = L10n.s(.checkingUpdate)
            case .upToDate(let cur): stText = "\(L10n.s(.upToDate)) (v\(cur))"
            case .available(let info): stText = "\(L10n.s(.updateAvailable)): v\(info.version)"
            case .downloading: stText = L10n.s(.downloadingUpdate)
            case .installing: stText = L10n.s(.installingUpdate)
            case .failed(let msg): stText = msg
            }
            let stLbl = NSTextField(labelWithString: stText)
            stLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
            stLbl.textColor = .secondaryLabelColor
            stLbl.frame = NSRect(x: 12, y: 14, width: w - 145, height: 15)
            updCard.addSubview(stLbl)

            let updBtn = PillActionButton(frame: NSRect(x: w - 122, y: 18, width: 108, height: 28), title: L10n.s(.checkUpdateBtn), accent: .controlAccentColor)
            updBtn.target = self; updBtn.action = #selector(checkUpdateClicked)
            updCard.addSubview(updBtn)
            y += 72

            addGroupTitle(L10n.s(.sectionMoreApps))
            for app in ShowcaseApp.catalog {
                let row = TintedCardView(frame: NSRect(x: 2, y: y, width: w - 4, height: 42), cornerRadius: 9, alpha: 0.045)
                contentDoc.addSubview(row)
                if let sym = NSImage(systemSymbolName: app.symbol, accessibilityDescription: nil) {
                    let iv = NSImageView(frame: NSRect(x: 10, y: 12, width: 18, height: 18))
                    iv.image = sym.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)) ?? sym
                    iv.contentTintColor = app.accent
                    row.addSubview(iv)
                }
                let nLbl = NSTextField(labelWithString: app.name)
                nLbl.font = NSFont.systemFont(ofSize: 11.8, weight: .semibold)
                nLbl.textColor = .labelColor
                nLbl.frame = NSRect(x: 34, y: 21, width: w - 115, height: 15)
                row.addSubview(nLbl)
                let dLbl = NSTextField(labelWithString: app.subtitle(lang: s.language))
                dLbl.font = NSFont.systemFont(ofSize: 10, weight: .regular)
                dLbl.textColor = .secondaryLabelColor
                dLbl.lineBreakMode = .byTruncatingTail
                dLbl.frame = NSRect(x: 34, y: 6, width: w - 115, height: 13)
                row.addSubview(dLbl)
                let openBtn = PillActionButton(frame: NSRect(x: w - 70, y: 10, width: 58, height: 22), title: L10n.s(.openLinkBtn), accent: app.accent)
                openBtn.identifier = NSUserInterfaceItemIdentifier(app.url)
                openBtn.target = self; openBtn.action = #selector(openShowcaseLink(_:))
                row.addSubview(openBtn)
                y += 47
            }
        }

        contentDoc.frame = NSRect(x: 0, y: 0, width: scrollView.bounds.width, height: max(scrollView.bounds.height, y + 10))
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: - Actions

    @objc private func overlayStyleClicked(_ sender: NSButton) {
        Settings.shared.overlayStyle = (sender.tag == 1) ? .singleLineBar : .separateCards
        if Settings.shared.overlayStyle == .singleLineBar { Settings.shared.showFloatingBar = true }
        rebuildControls()
        onOverlaySettingsChanged?()
    }

    @objc private func toggleFloatingBar(_ sender: NSSwitch) { Settings.shared.showFloatingBar = (sender.state == .on); onOverlaySettingsChanged?() }
    @objc private func toggleEdgeSnap(_ sender: NSSwitch) { Settings.shared.enableEdgeSnap = (sender.state == .on); onOverlaySettingsChanged?() }
    @objc private func toggleClickThrough(_ sender: NSSwitch) { Settings.shared.overlayClickThrough = (sender.state == .on); onOverlaySettingsChanged?() }
    @objc private func opacityChanged(_ sender: NSPopUpButton) {
        let vals = [0.60, 0.75, 0.85, 0.94, 1.0]
        Settings.shared.overlayOpacity = vals[max(0, min(vals.count - 1, sender.indexOfSelectedItem))]
        onOverlaySettingsChanged?()
    }
    @objc private func togglePinMonitor(_ sender: NSSwitch) { Settings.shared.pinMonitorOnTop = (sender.state == .on); onMonitorPinChanged?() }
    @objc private func toggleDesktopWidget(_ sender: NSSwitch) { Settings.shared.showDesktopWidget = (sender.state == .on); onWidgetSettingChanged?() }
    @objc private func togglePinnedTab(_ sender: NSSwitch) {
        guard let tab = MonitorTab(rawValue: sender.tag) else { return }
        var list = Settings.shared.pinnedTabs
        if sender.state == .on { if !list.contains(tab) { list.append(tab) } }
        else { list.removeAll { $0 == tab } }
        Settings.shared.pinnedTabs = list
        onOverlaySettingsChanged?()
    }

    @objc private func toggleNotchCompact(_ sender: NSSwitch) { Settings.shared.notchAwareCompact = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleShowUpload(_ sender: NSSwitch) { Settings.shared.showUpload = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleShowDownload(_ sender: NSSwitch) { Settings.shared.showDownload = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleHideArrows(_ sender: NSSwitch) { Settings.shared.hideArrows = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleHideUnit(_ sender: NSSwitch) { Settings.shared.hideUnit = (sender.state == .on); onSettingsChanged?() }
    @objc private func unitChanged(_ sender: NSPopUpButton) { Settings.shared.unit = (sender.indexOfSelectedItem == 0) ? .mbps : .mbs; onSettingsChanged?() }
    @objc private func toggleMenuPing(_ sender: NSSwitch) { Settings.shared.showMenuPing = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuSparkline(_ sender: NSSwitch) { Settings.shared.showMenuSparkline = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuCPU(_ sender: NSSwitch) { Settings.shared.showMenuCPU = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuCpuTemp(_ sender: NSSwitch) { Settings.shared.showMenuCpuTemp = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuGpu(_ sender: NSSwitch) { Settings.shared.showMenuGpu = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuRAM(_ sender: NSSwitch) { Settings.shared.showMenuRAM = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuFan(_ sender: NSSwitch) { Settings.shared.showMenuFan = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuPower(_ sender: NSSwitch) { Settings.shared.showMenuPower = (sender.state == .on); onSettingsChanged?() }

    @objc private func intervalChanged(_ sender: NSPopUpButton) {
        let idx = max(0, min(Settings.supportedIntervals.count - 1, sender.indexOfSelectedItem))
        Settings.shared.samplingInterval = Settings.supportedIntervals[idx]
        onSamplingIntervalChanged?()
    }
    @objc private func trackingChanged(_ sender: NSPopUpButton) {
        Settings.shared.trackingMode = (sender.indexOfSelectedItem == 0) ? .sincePopupOpen : .sinceAppLaunch
        onTrackingModeChanged?()
    }
    @objc private func retentionChanged(_ sender: NSPopUpButton) {
        let all = LogRetention.allCases
        Settings.shared.logRetention = all[max(0, min(all.count - 1, sender.indexOfSelectedItem))]
    }
    @objc private func pingHostChanged(_ sender: NSPopUpButton) {
        let hosts = ["1.1.1.1", "8.8.8.8", "9.9.9.9"]
        Settings.shared.pingHost = hosts[max(0, min(hosts.count - 1, sender.indexOfSelectedItem))]
        PingMonitor.shared.probeIfNeeded(force: true)
    }
    @objc private func quotaChanged(_ sender: NSPopUpButton) {
        let quotas = [0, 50, 100, 200, 500, 1000]
        Settings.shared.monthlyDataQuotaGB = quotas[max(0, min(quotas.count - 1, sender.indexOfSelectedItem))]
        onSettingsChanged?()
    }
    @objc private func toggleHotspotAlert(_ sender: NSSwitch) { Settings.shared.hotspotAlertEnabled = (sender.state == .on); onSettingsChanged?() }
    @objc private func clearLogClicked() { onClearLogNow?() }

    @objc private func toggleChargeLimit(_ sender: NSSwitch) {
        BatteryChargeLimiter.shared.setEnabled(sender.state == .on)
        onSettingsChanged?()
    }
    @objc private func chargeLimitPctChanged(_ sender: NSPopUpButton) {
        let pcts = [75, 80, 85, 90]
        BatteryChargeLimiter.shared.setLimitPercent(pcts[max(0, min(pcts.count - 1, sender.indexOfSelectedItem))])
        onSettingsChanged?()
    }
    @objc private func toggleAutoBattery(_ sender: NSSwitch) { Settings.shared.autoBatteryProfile = (sender.state == .on) }
    @objc private func toggleAutoFullscreen(_ sender: NSSwitch) { Settings.shared.autoFullscreenProfile = (sender.state == .on) }
    @objc private func toggleNotifications(_ sender: NSSwitch) { Settings.shared.enableNotifications = (sender.state == .on) }
    @objc private func thermalThresholdChanged(_ sender: NSPopUpButton) {
        let temps = [75, 80, 85, 90, 95]
        Settings.shared.thermalAlertTempC = temps[max(0, min(temps.count - 1, sender.indexOfSelectedItem))]
        onSettingsChanged?()
    }
    @objc private func toggleLoginItem(_ sender: NSSwitch) {
        do {
            if sender.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("MacNetspeedFull: SMAppService error: \(error.localizedDescription)")
        }
        sender.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
    }

    @objc private func themeChanged(_ sender: NSPopUpButton) {
        let all = AppTheme.allCases
        Settings.shared.theme = all[max(0, min(all.count - 1, sender.indexOfSelectedItem))]
        onThemeChanged?()
    }
    @objc private func languageChanged(_ sender: NSPopUpButton) {
        let all = AppLanguage.allCases
        Settings.shared.language = all[max(0, min(all.count - 1, sender.indexOfSelectedItem))]
        rebuildControls()
        onLanguageChanged?()
    }
    @objc private func checkUpdateClicked() {
        if case .available(let info) = AppUpdater.shared.state {
            AppUpdater.shared.downloadAndInstall(info)
        } else {
            AppUpdater.shared.checkForUpdates()
        }
    }
    @objc private func openShowcaseLink(_ sender: NSButton) {
        if let raw = sender.identifier?.rawValue, let url = URL(string: raw) {
            NSWorkspace.shared.open(url)
        }
    }
}
