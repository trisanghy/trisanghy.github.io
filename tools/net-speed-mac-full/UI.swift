import AppKit
import Foundation
import ServiceManagement

// MARK: - Menu Bar Status Item Renderer (Network + Optional CPU/RAM)

struct StatusBarRenderer {
    static func makeImage(
        uploadBps: Double,
        downloadBps: Double,
        cpuPercent: Double,
        ramPercent: Double,
        showUpload: Bool,
        showDownload: Bool,
        hideArrows: Bool,
        hideUnit: Bool,
        unit: SpeedUnit,
        showCPU: Bool,
        showRAM: Bool,
        hideCpuRamIcons: Bool,
        hideCpuRamPercent: Bool
    ) -> NSImage {
        let barHeight: CGFloat = 22.0
        let hasNet = showUpload || showDownload
        let hasRes = showCPU || showRAM

        if !hasNet && !hasRes {
            if let symbol = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: "MacNetspeed") {
                symbol.isTemplate = true
                return symbol
            }
        }

        func makeTextLine(prefix: String?, text: String, fontSize: CGFloat, boldPrefix: Bool = true) -> NSAttributedString {
            let result = NSMutableAttributedString()
            if let prefix = prefix, !prefix.isEmpty {
                result.append(NSAttributedString(
                    string: prefix,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: fontSize, weight: boldPrefix ? .bold : .semibold),
                        .foregroundColor: NSColor.black
                    ]
                ))
            }
            result.append(NSAttributedString(
                string: text,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium),
                    .foregroundColor: NSColor.black
                ]
            ))
            return result
        }

        func makeSymbolLine(symbolName: String, text: String, fontSize: CGFloat) -> NSAttributedString {
            let result = NSMutableAttributedString()
            if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: fontSize - 0.5, weight: .semibold)
                let configured = sym.withSymbolConfiguration(cfg) ?? sym
                let attach = NSTextAttachment()
                attach.image = configured
                let symSize = configured.size
                let yOffset = (fontSize - symSize.height) / 2.0 - 1.0
                attach.bounds = NSRect(x: 0, y: yOffset, width: symSize.width, height: symSize.height)
                result.append(NSAttributedString(attachment: attach))
                result.append(NSAttributedString(
                    string: " ",
                    attributes: [.font: NSFont.systemFont(ofSize: fontSize * 0.6)]
                ))
            }
            result.append(NSAttributedString(
                string: text,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium),
                    .foregroundColor: NSColor.black
                ]
            ))
            return result
        }

        var netLines: [NSAttributedString] = []
        var netWidth: CGFloat = 0
        if hasNet {
            let twoLines = showUpload && showDownload
            let fs: CGFloat = twoLines ? 9.5 : 12.0
            let upVal = SpeedFormatter.menuBarValue(bytesPerSec: uploadBps, unit: unit, hideUnit: hideUnit)
            let downVal = SpeedFormatter.menuBarValue(bytesPerSec: downloadBps, unit: unit, hideUnit: hideUnit)
            if showUpload {
                netLines.append(makeTextLine(prefix: hideArrows ? nil : "↑ ", text: upVal, fontSize: fs))
            }
            if showDownload {
                netLines.append(makeTextLine(prefix: hideArrows ? nil : "↓ ", text: downVal, fontSize: fs))
            }
            let minSample = makeTextLine(
                prefix: hideArrows ? nil : "↑ ",
                text: hideUnit ? "00.00" : "00.00 \(unit.rawValue)",
                fontSize: fs
            )
            netWidth = ceil(max(netLines.map { $0.size().width }.max() ?? 16, minSample.size().width))
        }

        var resLines: [NSAttributedString] = []
        var resWidth: CGFloat = 0
        if hasRes {
            let twoLines = showCPU && showRAM
            let fs: CGFloat = twoLines ? 9.5 : 12.0
            let suffix = hideCpuRamPercent ? "" : "%"
            let cpuStr = String(format: "%.0f%@", max(0, min(100, cpuPercent)), suffix)
            let ramStr = String(format: "%.0f%@", max(0, min(100, ramPercent)), suffix)

            if showCPU {
                resLines.append(hideCpuRamIcons
                    ? makeTextLine(prefix: nil, text: cpuStr, fontSize: fs)
                    : makeSymbolLine(symbolName: "cpu", text: cpuStr, fontSize: fs))
            }
            if showRAM {
                resLines.append(hideCpuRamIcons
                    ? makeTextLine(prefix: nil, text: ramStr, fontSize: fs)
                    : makeSymbolLine(symbolName: "memorychip", text: ramStr, fontSize: fs))
            }

            let minSample: NSAttributedString = hideCpuRamIcons
                ? makeTextLine(prefix: nil, text: "99\(suffix)", fontSize: fs)
                : makeSymbolLine(symbolName: "cpu", text: "99\(suffix)", fontSize: fs)
            resWidth = ceil(max(resLines.map { $0.size().width }.max() ?? 16, minSample.size().width))
        }

        let gap: CGFloat = (hasNet && hasRes) ? 7.0 : 0.0
        let totalWidth = max(18.0, 2.0 + netWidth + gap + resWidth + 2.0)

        let image = NSImage(size: NSSize(width: totalWidth, height: barHeight), flipped: false) { _ in
            func drawColumn(_ lines: [NSAttributedString], x: CGFloat) {
                if lines.count == 2 {
                    let topH = lines[0].size().height
                    lines[0].draw(at: NSPoint(x: x, y: barHeight - topH - 0.5))
                    lines[1].draw(at: NSPoint(x: x, y: 0.5))
                } else if let single = lines.first {
                    let sz = single.size()
                    single.draw(at: NSPoint(x: x, y: (barHeight - sz.height) / 2.0))
                }
            }

            var cursorX: CGFloat = 2.0
            if hasNet {
                drawColumn(netLines, x: cursorX)
                cursorX += netWidth + gap
            }
            if hasRes {
                drawColumn(resLines, x: cursorX)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Borderless Floating Panel Subclass

final class FloatingBorderlessPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Monitor App Row (with Block ⊘ & Kill ✕ Buttons)

final class MonitorAppRowView: NSView {
    private var trackingArea: NSTrackingArea?
    private var isHovered = false { didSet { needsDisplay = true } }
    private let targetApp: AppTarget
    private let onQuickClose: (AppTarget) -> Void
    private let onBlockNetwork: (AppTarget) -> Void

    init(
        width: CGFloat,
        target: AppTarget,
        subtitle: String,
        primaryTop: String,
        primaryBottom: String?,
        progressFraction: Double,
        accentColor: NSColor,
        onQuickClose: @escaping (AppTarget) -> Void,
        onBlockNetwork: @escaping (AppTarget) -> Void
    ) {
        self.targetApp = target
        self.onQuickClose = onQuickClose
        self.onBlockNetwork = onBlockNetwork
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 50))

        let iconView = NSImageView(frame: NSRect(x: 10, y: 13, width: 24, height: 24))
        iconView.image = AppIconCache.shared.icon(key: target.key, bundlePath: target.bundlePath, size: 24, displayName: target.displayName)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        let btnSize: CGFloat = 22
        let closeX = width - btnSize - 8
        let blockX = closeX - btnSize - 4

        if target.isProtectedSystem {
            let shield = NSImageView(frame: NSRect(x: closeX + 2, y: 16, width: 17, height: 17))
            if let sym = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                shield.image = sym.withSymbolConfiguration(cfg) ?? sym
                shield.contentTintColor = .quaternaryLabelColor
            }
            shield.toolTip = L10n.s(.protectedAppTooltip)
            addSubview(shield)
        } else {
            if target.canClose {
                let closeBtn = HoverIconButton(
                    frame: NSRect(x: closeX, y: 14, width: btnSize, height: btnSize),
                    symbolName: "xmark.circle.fill",
                    pointSize: 13.5,
                    normalTint: .tertiaryLabelColor,
                    hoverTint: .systemRed,
                    hoverFill: NSColor.systemRed.withAlphaComponent(0.14)
                )
                closeBtn.toolTip = L10n.s(.closeAppTooltip)
                closeBtn.target = self
                closeBtn.action = #selector(handleClose)
                addSubview(closeBtn)
            }

            if target.canBlock {
                let alreadyBlocked = AppNetworkBlocker.shared.isBlocked(key: target.key)
                let bx = target.canClose ? blockX : closeX
                let blockBtn = HoverIconButton(
                    frame: NSRect(x: bx, y: 14, width: btnSize, height: btnSize),
                    symbolName: "nosign",
                    pointSize: 12.5,
                    normalTint: alreadyBlocked ? .systemOrange : .tertiaryLabelColor,
                    hoverTint: .systemOrange,
                    hoverFill: NSColor.systemOrange.withAlphaComponent(0.15)
                )
                blockBtn.toolTip = L10n.s(.blockAppTooltip)
                blockBtn.target = self
                blockBtn.action = #selector(handleBlock)
                addSubview(blockBtn)
            }
        }

        let metricWidth: CGFloat = 102
        let metricX = blockX - metricWidth - 6

        if let bottomText = primaryBottom {
            let topLabel = NSTextField(labelWithString: primaryTop)
            topLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            topLabel.textColor = .labelColor
            topLabel.alignment = .right
            topLabel.frame = NSRect(x: metricX, y: 25, width: metricWidth, height: 15)
            addSubview(topLabel)

            let bottomLabel = NSTextField(labelWithString: bottomText)
            bottomLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            bottomLabel.textColor = .secondaryLabelColor
            bottomLabel.alignment = .right
            bottomLabel.frame = NSRect(x: metricX, y: 10, width: metricWidth, height: 14)
            addSubview(bottomLabel)
        } else {
            let singleLabel = NSTextField(labelWithString: primaryTop)
            singleLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
            singleLabel.textColor = .labelColor
            singleLabel.alignment = .right
            singleLabel.frame = NSRect(x: metricX, y: 17, width: metricWidth, height: 17)
            addSubview(singleLabel)
        }

        let textX: CGFloat = 42
        let textWidth = max(90, metricX - textX - 8)

        let nameLabel = NSTextField(labelWithString: target.displayName)
        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: textX, y: 26, width: textWidth, height: 16)
        addSubview(nameLabel)

        let subLabel = NSTextField(labelWithString: subtitle)
        subLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        subLabel.textColor = .secondaryLabelColor
        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.frame = NSRect(x: textX, y: 11, width: textWidth, height: 14)
        addSubview(subLabel)

        let barView = ProgressHairlineView(
            frame: NSRect(x: textX, y: 3, width: width - textX - 12, height: 2.5),
            fraction: progressFraction,
            accent: accentColor
        )
        addSubview(barView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            let path = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
            NSColor.labelColor.withAlphaComponent(0.055).setFill()
            path.fill()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }

    @objc private func handleClose() { onQuickClose(targetApp) }
    @objc private func handleBlock() { onBlockNetwork(targetApp) }
}

final class ProgressHairlineView: NSView {
    private let fraction: Double
    private let accent: NSColor

    init(frame: NSRect, fraction: Double, accent: NSColor) {
        self.fraction = max(0.02, min(1.0, fraction))
        self.accent = accent
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        track.fill()

        let fillRect = NSRect(x: 0, y: 0, width: bounds.width * CGFloat(fraction), height: bounds.height)
        let fill = NSBezierPath(roundedRect: fillRect, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        accent.withAlphaComponent(0.80).setFill()
        fill.fill()
    }
}

final class BlockedAppRowView: NSView {
    private var trackingArea: NSTrackingArea?
    private var isHovered = false { didSet { needsDisplay = true } }
    private let record: BlockedAppRecord
    private let onOpenOffline: ((String) -> Void)?
    private let onUnblock: (String) -> Void

    init(width: CGFloat, record: BlockedAppRecord, onOpenOffline: ((String) -> Void)? = nil, onUnblock: @escaping (String) -> Void) {
        self.record = record
        self.onOpenOffline = onOpenOffline
        self.onUnblock = onUnblock
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 48))

        let iconView = NSImageView(frame: NSRect(x: 10, y: 12, width: 24, height: 24))
        iconView.image = AppIconCache.shared.icon(key: record.key, bundlePath: record.bundlePath, size: 24, displayName: record.displayName)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        let btnW: CGFloat = 86
        let unblockX = width - btnW - 10
        let unblockBtn = PillActionButton(
            frame: NSRect(x: unblockX, y: 12, width: btnW, height: 24),
            title: L10n.s(.unblockButton),
            accent: .systemGreen
        )
        unblockBtn.target = self
        unblockBtn.action = #selector(handleUnblock)
        addSubview(unblockBtn)

        var rightEdge = unblockX - 8
        if record.bundlePath != nil, record.mode == .sandboxIPDeny, onOpenOffline != nil {
            let openBtnSize: CGFloat = 24
            let openBtn = HoverIconButton(
                frame: NSRect(x: unblockX - openBtnSize - 6, y: 12, width: openBtnSize, height: openBtnSize),
                symbolName: "arrow.up.forward.app",
                pointSize: 12.5,
                normalTint: .secondaryLabelColor,
                hoverTint: .controlAccentColor,
                hoverFill: NSColor.controlAccentColor.withAlphaComponent(0.14)
            )
            openBtn.toolTip = L10n.s(.openOfflineTooltip)
            openBtn.target = self
            openBtn.action = #selector(handleOpenOffline)
            addSubview(openBtn)
            rightEdge = openBtn.frame.minX - 6
        }

        let textX: CGFloat = 42
        let textW = max(90, rightEdge - textX)

        let nameLabel = NSTextField(labelWithString: record.displayName)
        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: textX, y: 24, width: textW, height: 16)
        addSubview(nameLabel)

        let badgeText: String
        switch record.mode {
        case .sandboxIPDeny: badgeText = L10n.s(.blockedSandboxBadge)
        case .proxyFirewallFallback: badgeText = L10n.s(.blockedRestrictedBadge)
        case .strictProcessBlock: badgeText = L10n.s(.blockedStrictBadge)
        }
        let subLabel = NSTextField(labelWithString: badgeText)
        subLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        subLabel.textColor = .systemOrange
        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.frame = NSRect(x: textX, y: 9, width: textW, height: 14)
        addSubview(subLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            let path = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
            NSColor.labelColor.withAlphaComponent(0.055).setFill()
            path.fill()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }

    @objc private func handleOpenOffline() { onOpenOffline?(record.key) }
    @objc private func handleUnblock() { onUnblock(record.key) }
}

// MARK: - Keep Screen Awake Card (Embedded inside CPU Tab)

final class KeepAwakeCardView: NSView {
    private let onRefresh: () -> Void
    private var presetButtons: [NSButton] = []

    init(width: CGFloat, onRefresh: @escaping () -> Void) {
        self.onRefresh = onRefresh
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 76))

        let mgr = KeepAwakeManager.shared
        let isOn = mgr.isActive
        let activePreset = mgr.preset
        let lang = Settings.shared.language

        let card = TintedCardView(frame: bounds, cornerRadius: 11, alpha: 0.065)
        card.wantsLayer = true
        if isOn {
            card.layer?.borderWidth = 1.0
            card.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.35).cgColor
        }
        addSubview(card)

        // Top row (y = 44..68)
        let iconBg = NSView(frame: NSRect(x: 10, y: 44, width: 22, height: 22))
        iconBg.wantsLayer = true
        iconBg.layer?.cornerRadius = 6
        iconBg.layer?.backgroundColor = (isOn ? NSColor.systemOrange : NSColor.secondaryLabelColor).withAlphaComponent(isOn ? 0.18 : 0.10).cgColor
        card.addSubview(iconBg)

        let sunView = NSImageView(frame: NSRect(x: 3, y: 3, width: 16, height: 16))
        if let sym = NSImage(systemSymbolName: isOn ? "sun.max.fill" : "sun.max", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
            sunView.image = sym.withSymbolConfiguration(cfg) ?? sym
            sunView.contentTintColor = isOn ? .systemOrange : .secondaryLabelColor
        }
        iconBg.addSubview(sunView)

        let titleLbl = NSTextField(labelWithString: L10n.s(.keepScreenAwake))
        titleLbl.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLbl.textColor = .labelColor
        titleLbl.sizeToFit()
        titleLbl.frame = NSRect(x: 39, y: 47, width: min(170, titleLbl.frame.width + 4), height: 16)
        card.addSubview(titleLbl)

        let badgeStr = mgr.statusBadge(lang: lang)
        let badgeLbl = NSTextField(labelWithString: badgeStr)
        badgeLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        badgeLbl.textColor = isOn ? .systemOrange : .tertiaryLabelColor
        badgeLbl.sizeToFit()
        let badgeW = min(140, badgeLbl.frame.width + 12)
        let badgePill = NSView(frame: NSRect(x: titleLbl.frame.maxX + 6, y: 46, width: badgeW, height: 18))
        badgePill.wantsLayer = true
        badgePill.layer?.cornerRadius = 6
        badgePill.layer?.backgroundColor = (isOn ? NSColor.systemOrange.withAlphaComponent(0.16) : NSColor.labelColor.withAlphaComponent(0.06)).cgColor
        badgeLbl.frame = NSRect(x: 6, y: 2, width: badgeW - 12, height: 14)
        badgePill.addSubview(badgeLbl)
        card.addSubview(badgePill)

        let sw = NSSwitch(frame: NSRect(x: width - 50, y: 43, width: 40, height: 24))
        sw.controlSize = .small
        sw.state = isOn ? .on : .off
        sw.target = self
        sw.action = #selector(toggleChanged(_:))
        card.addSubview(sw)

        // Bottom row: 6 quick duration presets (15p, 30p, 1g, 2g, 4g, ∞)
        let presets = KeepAwakePreset.allCases
        let padX: CGFloat = 10
        let gap: CGFloat = 5
        let chipW = (width - padX * 2 - gap * CGFloat(presets.count - 1)) / CGFloat(presets.count)
        for (idx, p) in presets.enumerated() {
            let sel = (p == activePreset)
            let btn = NSButton(frame: NSRect(x: padX + CGFloat(idx) * (chipW + gap), y: 10, width: chipW, height: 24))
            btn.isBordered = false
            btn.bezelStyle = .regularSquare
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 7
            let accent: NSColor = isOn ? .systemOrange : .controlAccentColor
            btn.layer?.backgroundColor = sel ? accent.withAlphaComponent(0.20).cgColor : NSColor.labelColor.withAlphaComponent(0.055).cgColor
            if sel && isOn {
                btn.layer?.borderWidth = 1
                btn.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.45).cgColor
            }
            let titleAttr = NSAttributedString(
                string: p.shortLabel(lang: lang),
                attributes: [
                    .font: NSFont.systemFont(ofSize: p == .indefinite ? 13 : 10.8, weight: sel ? .semibold : .medium),
                    .foregroundColor: sel ? accent : NSColor.secondaryLabelColor
                ]
            )
            btn.attributedTitle = titleAttr
            btn.tag = p.rawValue
            btn.target = self
            btn.action = #selector(presetClicked(_:))
            card.addSubview(btn)
            presetButtons.append(btn)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc private func toggleChanged(_ sender: NSSwitch) {
        KeepAwakeManager.shared.setEnabled(sender.state == .on)
        onRefresh()
    }

    @objc private func presetClicked(_ sender: NSButton) {
        guard let p = KeepAwakePreset(rawValue: sender.tag) else { return }
        KeepAwakeManager.shared.selectPresetAndActivate(p)
        onRefresh()
    }
}

// MARK: - Fan Control Tab Cards (5 Presets, Manual Slider, Auto-Temp Curve & SMC Sensors)

final class FanPresetsCardView: NSView {
    private let onRefresh: () -> Void

    init(width: CGFloat, onRefresh: @escaping () -> Void) {
        self.onRefresh = onRefresh
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 58))

        let hdr = NSTextField(labelWithString: L10n.s(.fanPresetsTitle))
        hdr.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        hdr.textColor = .tertiaryLabelColor
        hdr.frame = NSRect(x: 4, y: 42, width: width - 8, height: 14)
        addSubview(hdr)

        let card = TintedCardView(frame: NSRect(x: 0, y: 0, width: width, height: 38), cornerRadius: 11, alpha: 0.06)
        addSubview(card)

        let presets = FanPresetSpec.builtIn
        let activePreset = Settings.shared.fanPreset
        let pad: CGFloat = 5
        let gap: CGFloat = 4
        let chipW = (width - pad * 2 - gap * CGFloat(presets.count - 1)) / CGFloat(presets.count)
        for (idx, spec) in presets.enumerated() {
            let sel = (spec.preset == activePreset)
            let btn = NSButton(frame: NSRect(x: pad + CGFloat(idx) * (chipW + gap), y: 5, width: chipW, height: 28))
            btn.isBordered = false
            btn.bezelStyle = .regularSquare
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 8
            btn.layer?.backgroundColor = sel ? NSColor.controlAccentColor.withAlphaComponent(0.20).cgColor : NSColor.labelColor.withAlphaComponent(0.055).cgColor
            if sel {
                btn.layer?.borderWidth = 1
                btn.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.45).cgColor
            }
            btn.attributedTitle = NSAttributedString(
                string: L10n.s(spec.nameKey),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: sel ? .semibold : .medium),
                    .foregroundColor: sel ? NSColor.controlAccentColor : NSColor.secondaryLabelColor
                ]
            )
            btn.tag = spec.preset.rawValue
            btn.target = self
            btn.action = #selector(presetClicked(_:))
            card.addSubview(btn)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc private func presetClicked(_ sender: NSButton) {
        guard let p = FanPreset(rawValue: sender.tag) else { return }
        FanControlEngine.shared.applyPreset(p)
        onRefresh()
    }
}

final class FanModeControlCardView: NSView {
    private let onRefresh: () -> Void
    private var manualValueLabel: NSTextField?

    init(width: CGFloat, fan: FanTelemetrySnapshot, onRefresh: @escaping () -> Void) {
        self.onRefresh = onRefresh
        let s = Settings.shared
        let extraAdminH: CGFloat = fan.needsAdminForWrite ? 32 : 0
        let bodyH: CGFloat
        switch s.fanMode {
        case .manual: bodyH = 104 + extraAdminH
        case .autoTemp: bodyH = 114 + extraAdminH
        case .systemAuto: bodyH = 74
        }
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: bodyH + 18))

        let hdr = NSTextField(labelWithString: L10n.s(.fanControlModeTitle))
        hdr.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        hdr.textColor = .tertiaryLabelColor
        hdr.frame = NSRect(x: 4, y: bodyH + 2, width: width - 8, height: 14)
        addSubview(hdr)

        let card = TintedCardView(frame: NSRect(x: 0, y: 0, width: width, height: bodyH), cornerRadius: 11, alpha: 0.06)
        addSubview(card)

        // 3-way segmented mode selector
        let seg = NSSegmentedControl(
            labels: [L10n.s(.fanModeSystem), L10n.s(.fanModeManual), L10n.s(.fanModeAutoTemp)],
            trackingMode: .selectOne,
            target: self,
            action: #selector(modeChanged(_:))
        )
        seg.segmentStyle = .rounded
        seg.selectedSegment = s.fanMode.rawValue
        seg.frame = NSRect(x: 10, y: bodyH - 34, width: width - 20, height: 24)
        card.addSubview(seg)

        let contentTop = bodyH - 42

        switch s.fanMode {
        case .manual:
            let pct = max(0, min(100, s.fanManualPercent))
            let lbl = NSTextField(labelWithString: L10n.s(.fanManualSpeedLabel))
            lbl.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
            lbl.textColor = .secondaryLabelColor
            lbl.frame = NSRect(x: 12, y: contentTop - 18, width: 200, height: 16)
            card.addSubview(lbl)

            let valLbl = NSTextField(labelWithString: "\(pct)%")
            valLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .bold)
            valLbl.textColor = .systemTeal
            valLbl.alignment = .right
            valLbl.frame = NSRect(x: width - 82, y: contentTop - 18, width: 70, height: 16)
            card.addSubview(valLbl)
            manualValueLabel = valLbl

            let slider = NSSlider(value: Double(pct), minValue: 0, maxValue: 100, target: self, action: #selector(sliderChanged(_:)))
            slider.isContinuous = true
            slider.frame = NSRect(x: 12, y: contentTop - 48, width: width - 24, height: 22)
            card.addSubview(slider)

        case .autoTemp:
            addCurveRow(
                to: card,
                y: contentTop - 26,
                width: width,
                title: L10n.s(.fanCurveStartLabel),
                value: "\(s.fanCurveMinTempC)°C (\(s.fanCurveMinPercent)%)",
                minusTag: 1,
                plusTag: 2
            )
            let div = HairlineDivider(frame: NSRect(x: 12, y: contentTop - 32, width: width - 24, height: 0.5))
            card.addSubview(div)
            addCurveRow(
                to: card,
                y: contentTop - 60,
                width: width,
                title: L10n.s(.fanCurveMaxLabel),
                value: "\(s.fanCurveMaxTempC)°C (\(s.fanCurveMaxPercent)%)",
                minusTag: 3,
                plusTag: 4
            )

        case .systemAuto:
            let note = NSTextField(labelWithString: Settings.shared.language == .vi
                ? "macOS tự động quản lý tốc độ quạt theo đường cong nhiệt mặc định."
                : "macOS firmware automatically manages fan speed.")
            note.font = NSFont.systemFont(ofSize: 10.8, weight: .regular)
            note.textColor = .secondaryLabelColor
            note.lineBreakMode = .byWordWrapping
            note.frame = NSRect(x: 12, y: 10, width: width - 24, height: 24)
            card.addSubview(note)
        }

        if fan.needsAdminForWrite {
            let adminBtn = PillActionButton(
                frame: NSRect(x: 12, y: 8, width: width - 24, height: 24),
                title: L10n.s(.fanAdminApplyBtn),
                accent: .systemOrange
            )
            adminBtn.target = self
            adminBtn.action = #selector(applyAdminClicked)
            card.addSubview(adminBtn)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func addCurveRow(to parent: NSView, y: CGFloat, width: CGFloat, title: String, value: String, minusTag: Int, plusTag: Int) {
        let lbl = NSTextField(labelWithString: title)
        lbl.font = NSFont.systemFont(ofSize: 11.2, weight: .regular)
        lbl.textColor = .secondaryLabelColor
        lbl.frame = NSRect(x: 12, y: y + 3, width: width - 160, height: 16)
        parent.addSubview(lbl)

        let plusBtn = makeStepBtn(frame: NSRect(x: width - 36, y: y, width: 24, height: 22), title: "+", tag: plusTag)
        let minusBtn = makeStepBtn(frame: NSRect(x: width - 146, y: y, width: 24, height: 22), title: "−", tag: minusTag)
        let valLbl = NSTextField(labelWithString: value)
        valLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11.2, weight: .semibold)
        valLbl.textColor = .labelColor
        valLbl.alignment = .center
        valLbl.frame = NSRect(x: width - 120, y: y + 3, width: 82, height: 16)

        parent.addSubview(minusBtn)
        parent.addSubview(valLbl)
        parent.addSubview(plusBtn)
    }

    private func makeStepBtn(frame: NSRect, title: String, tag: Int) -> NSButton {
        let btn = NSButton(frame: frame)
        btn.isBordered = false
        btn.bezelStyle = .regularSquare
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 6
        btn.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        btn.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .bold), .foregroundColor: NSColor.labelColor]
        )
        btn.tag = tag
        btn.target = self
        btn.action = #selector(stepClicked(_:))
        return btn
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        guard let m = FanControlMode(rawValue: sender.selectedSegment) else { return }
        FanControlEngine.shared.setMode(m)
        onRefresh()
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        let pct = Int(round(sender.doubleValue / 5.0)) * 5
        manualValueLabel?.stringValue = "\(pct)%"
        if NSApp.currentEvent?.type == .leftMouseUp || abs(pct - Settings.shared.fanManualPercent) >= 5 {
            FanControlEngine.shared.setManualPercent(pct)
        }
    }

    @objc private func stepClicked(_ sender: NSButton) {
        let s = Settings.shared
        switch sender.tag {
        case 1: FanControlEngine.shared.setCurveRange(minTempC: s.fanCurveMinTempC - 2, maxTempC: s.fanCurveMaxTempC, minPct: s.fanCurveMinPercent, maxPct: s.fanCurveMaxPercent)
        case 2: FanControlEngine.shared.setCurveRange(minTempC: s.fanCurveMinTempC + 2, maxTempC: s.fanCurveMaxTempC, minPct: s.fanCurveMinPercent, maxPct: s.fanCurveMaxPercent)
        case 3: FanControlEngine.shared.setCurveRange(minTempC: s.fanCurveMinTempC, maxTempC: s.fanCurveMaxTempC - 2, minPct: s.fanCurveMinPercent, maxPct: s.fanCurveMaxPercent)
        case 4: FanControlEngine.shared.setCurveRange(minTempC: s.fanCurveMinTempC, maxTempC: s.fanCurveMaxTempC + 2, minPct: s.fanCurveMinPercent, maxPct: s.fanCurveMaxPercent)
        default: break
        }
        onRefresh()
    }

    @objc private func applyAdminClicked() {
        FanControlEngine.shared.applyWithAdminPrivileges { [weak self] in
            self?.onRefresh()
        }
    }
}

final class FanSensorsCardView: NSView {
    init(width: CGFloat, fan: FanTelemetrySnapshot) {
        let rowH: CGFloat = 34
        let cardH: CGFloat = fan.fans.isEmpty ? 46 : (CGFloat(fan.fans.count) * rowH + 14)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: cardH + 18))

        let hdr = NSTextField(labelWithString: L10n.s(.fanSensorsTitle))
        hdr.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        hdr.textColor = .tertiaryLabelColor
        hdr.frame = NSRect(x: 4, y: cardH + 2, width: width - 8, height: 14)
        addSubview(hdr)

        let card = TintedCardView(frame: NSRect(x: 0, y: 0, width: width, height: cardH), cornerRadius: 11, alpha: 0.06)
        addSubview(card)

        if fan.fans.isEmpty {
            let note = NSTextField(labelWithString: L10n.s(.fanPassiveNote))
            note.font = NSFont.systemFont(ofSize: 10.8, weight: .regular)
            note.textColor = .secondaryLabelColor
            note.lineBreakMode = .byWordWrapping
            note.frame = NSRect(x: 12, y: 8, width: width - 24, height: 30)
            card.addSubview(note)
        } else {
            for (idx, f) in fan.fans.enumerated() {
                let y = cardH - 10 - CGFloat(idx + 1) * rowH + 4
                let nameLbl = NSTextField(labelWithString: f.name)
                nameLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
                nameLbl.textColor = .labelColor
                nameLbl.frame = NSRect(x: 12, y: y + 12, width: width * 0.52, height: 15)
                card.addSubview(nameLbl)

                let rpmLbl = NSTextField(labelWithString: "\(f.currentRpm) RPM · \(Int(round(f.percent)))%")
                rpmLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                rpmLbl.textColor = .systemTeal
                rpmLbl.alignment = .right
                rpmLbl.frame = NSRect(x: width * 0.50, y: y + 12, width: width * 0.50 - 12, height: 15)
                card.addSubview(rpmLbl)

                let bar = ProgressHairlineView(frame: NSRect(x: 12, y: y + 4, width: width - 24, height: 3), fraction: f.percent / 100.0, accent: .systemTeal)
                card.addSubview(bar)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

// MARK: - Main Borderless Floating HUD Popup (6 Tabs: Network / CPU / RAM / Battery / Fan / Blocked)

final class MonitorPopupController: NSObject {
    private let panelWidth: CGFloat = 516
    private let panelHeight: CGFloat = 592

    private let panel: FloatingBorderlessPanel
    private let surfaceView: ThemedGlassSurfaceView

    private let badgeView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "MacNetspeed Full")
    private let liveDot = NSView()
    private let timerPill = NSTextField(labelWithString: "00:00")
    private var pinButton: HoverIconButton!
    private var widgetButton: HoverIconButton!
    private var settingsButton: HoverIconButton!
    private var resetButton: HoverIconButton!
    private var hideButton: HoverIconButton!
    private var closeButton: HoverIconButton!

    private var tabButtons: [TabPillButton] = []

    private let summaryContainer = NSView()
    private let leftCardTitle = NSTextField(labelWithString: "")
    private let leftCardValue = NSTextField(labelWithString: "")
    private let leftCardSub = NSTextField(labelWithString: "")
    private let sparkline = SparklineView()

    private let rightCardTitle = NSTextField(labelWithString: "")
    private let rightCardValue = NSTextField(labelWithString: "")
    private let rightCardSub = NSTextField(labelWithString: "")

    private let scrollView = NSScrollView()
    private let listDocument = FlippedView()
    private let emptyLabel = NSTextField(labelWithString: "")

    private let statusLeftLabel = NSTextField(labelWithString: "")
    private let statusRightLabel = NSTextField(labelWithString: "")

    private let sessionEngine: SessionMonitorEngine
    private var activeTab: MonitorTab = .network
    private var hasPositionedOnce = false

    var onOpenSettings: (() -> Void)?
    var onToggleWidget: (() -> Void)?
    var onTogglePinMonitor: (() -> Void)?
    var onResetSession: (() -> Void)?
    /// (isVisible, isHardClose) — `−` hide keeps session alive (`isHardClose == false`); `✕` close stops popup-mode session (`isHardClose == true`).
    var onPopupVisibilityChanged: ((Bool, Bool) -> Void)?

    var isVisible: Bool { panel.isVisible }

    init(sessionEngine: SessionMonitorEngine) {
        self.sessionEngine = sessionEngine

        let rect = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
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

        surfaceView = GlassSurface.makeSurfaceView(frame: rect, cornerRadius: 18)

        super.init()
        panel.contentView = surfaceView
        applyTheme()
        buildLayout()
        applyWindowLevel()
        applyLocalization()
    }

    private func accentForTab(_ tab: MonitorTab) -> NSColor {
        switch tab {
        case .network: return .controlAccentColor
        case .cpu: return .systemOrange
        case .gpu: return .systemIndigo
        case .ram: return .systemPurple
        case .disk: return .systemCyan
        case .fan: return .systemTeal
        case .battery: return .systemGreen
        case .connections: return .systemBlue
        case .blocked: return .systemRed
        }
    }

    private func badgeSymbolForTab(_ tab: MonitorTab) -> String {
        switch tab {
        case .network: return "arrow.up.arrow.down.circle.fill"
        case .cpu: return "cpu.fill"
        case .gpu: return "display"
        case .ram: return "memorychip.fill"
        case .disk: return "internaldrive.fill"
        case .fan: return "fanblades.fill"
        case .battery: return "battery.75"
        case .connections: return "network"
        case .blocked: return "nosign"
        }
    }

    func applyTheme() {
        surfaceView.applyTheme(Settings.shared.theme, to: panel)
    }

    func applyWindowLevel() {
        let pinned = Settings.shared.pinMonitorOnTop
        if pinned {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        } else {
            panel.level = .normal
            panel.collectionBehavior = [.managed, .participatesInCycle]
        }
        pinButton?.updateAppearance(
            symbolName: pinned ? "pin.fill" : "pin",
            pointSize: 11.5,
            normalTint: pinned ? .controlAccentColor : .secondaryLabelColor
        )
    }

    private func buildLayout() {
        let pad: CGFloat = 15

        // 1. Unified borderless header bar
        let headerY = panelHeight - 44

        badgeView.frame = NSRect(x: pad, y: headerY + 4, width: 22, height: 22)
        updateBadgeIcon()
        surfaceView.addSubview(badgeView)

        titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.frame = NSRect(x: pad + 28, y: headerY + 6, width: 132, height: 18)
        surfaceView.addSubview(titleLabel)

        liveDot.frame = NSRect(x: pad + 160, y: headerY + 12, width: 6, height: 6)
        liveDot.wantsLayer = true
        liveDot.layer?.cornerRadius = 3
        liveDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
        surfaceView.addSubview(liveDot)

        timerPill.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        timerPill.textColor = .secondaryLabelColor
        timerPill.frame = NSRect(x: pad + 170, y: headerY + 7, width: 68, height: 15)
        surfaceView.addSubview(timerPill)

        // 6 sleek circular header buttons: Pin | Widget | Settings | Reset | Hide (−) | Close (✕)
        closeButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 24, y: headerY + 3, width: 24, height: 24),
            symbolName: "xmark",
            pointSize: 11.5,
            normalTint: .secondaryLabelColor,
            hoverTint: .systemRed,
            hoverFill: NSColor.systemRed.withAlphaComponent(0.15)
        )
        closeButton.target = self
        closeButton.action = #selector(closePopup)
        surfaceView.addSubview(closeButton)

        hideButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 52, y: headerY + 3, width: 24, height: 24),
            symbolName: "minus",
            pointSize: 11.5,
            normalTint: .secondaryLabelColor,
            hoverTint: .systemYellow,
            hoverFill: NSColor.systemYellow.withAlphaComponent(0.16)
        )
        hideButton.target = self
        hideButton.action = #selector(hidePopupOnly)
        surfaceView.addSubview(hideButton)

        resetButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 80, y: headerY + 3, width: 24, height: 24),
            symbolName: "arrow.counterclockwise",
            pointSize: 11.5
        )
        resetButton.target = self
        resetButton.action = #selector(resetClicked)
        surfaceView.addSubview(resetButton)

        settingsButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 108, y: headerY + 3, width: 24, height: 24),
            symbolName: "gearshape",
            pointSize: 12
        )
        settingsButton.target = self
        settingsButton.action = #selector(openSettingsClicked)
        surfaceView.addSubview(settingsButton)

        widgetButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 136, y: headerY + 3, width: 24, height: 24),
            symbolName: "macwindow.on.rectangle",
            pointSize: 11.5
        )
        widgetButton.target = self
        widgetButton.action = #selector(widgetClicked)
        surfaceView.addSubview(widgetButton)

        pinButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 164, y: headerY + 3, width: 24, height: 24),
            symbolName: Settings.shared.pinMonitorOnTop ? "pin.fill" : "pin",
            pointSize: 11.5,
            normalTint: Settings.shared.pinMonitorOnTop ? .controlAccentColor : .secondaryLabelColor,
            hoverTint: .controlAccentColor,
            hoverFill: NSColor.controlAccentColor.withAlphaComponent(0.14)
        )
        pinButton.target = self
        pinButton.action = #selector(pinClicked)
        surfaceView.addSubview(pinButton)

        // Export CSV button in header (left of Pin button)
        let csvButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 192, y: headerY + 3, width: 24, height: 24),
            symbolName: "square.and.arrow.down",
            pointSize: 11.5,
            normalTint: .secondaryLabelColor,
            hoverTint: .controlAccentColor,
            hoverFill: NSColor.controlAccentColor.withAlphaComponent(0.15)
        )
        csvButton.toolTip = L10n.s(.exportCsvTooltip)
        csvButton.target = self
        csvButton.action = #selector(exportCsvClicked)
        surfaceView.addSubview(csvButton)

        // 2. 2-Row Segmented Pill Tabs (9 Pro Tabs mirroring Win11Netspeed Full)
        let tabContainerH: CGFloat = 60
        let tabY = headerY - tabContainerH - 6
        let tabW = panelWidth - pad * 2
        let tabContainer = TintedCardView(frame: NSRect(x: pad, y: tabY, width: tabW, height: tabContainerH), cornerRadius: 11, alpha: 0.06)
        surfaceView.addSubview(tabContainer)

        let row1Specs: [(MonitorTab, String, L10nKey, NSColor)] = [
            (.network, "arrow.up.arrow.down", .tabNetwork, .controlAccentColor),
            (.cpu, "cpu", .tabCPU, .systemOrange),
            (.gpu, "display", .tabGpu, .systemIndigo),
            (.ram, "memorychip", .tabRAM, .systemPurple),
            (.disk, "internaldrive", .tabDisk, .systemCyan)
        ]
        let row2Specs: [(MonitorTab, String, L10nKey, NSColor)] = [
            (.fan, "fanblades.fill", .tabFan, .systemTeal),
            (.battery, "bolt.batteryblock", .tabBattery, .systemGreen),
            (.connections, "network", .tabConnections, .systemBlue),
            (.blocked, "nosign", .tabBlocked, .systemRed)
        ]
        let innerPad: CGFloat = 3
        let r1W = (tabW - innerPad * 2) / CGFloat(row1Specs.count)
        for (idx, spec) in row1Specs.enumerated() {
            let btn = TabPillButton(
                frame: NSRect(x: innerPad + CGFloat(idx) * r1W, y: 31, width: r1W, height: 26),
                title: L10n.s(spec.2),
                symbolName: spec.1,
                tag: spec.0.rawValue,
                accent: spec.3
            )
            btn.isSelectedTab = (spec.0 == activeTab)
            btn.target = self
            btn.action = #selector(selectTab(_:))
            tabContainer.addSubview(btn)
            tabButtons.append(btn)
        }
        let r2W = (tabW - innerPad * 2) / CGFloat(row2Specs.count)
        for (idx, spec) in row2Specs.enumerated() {
            let btn = TabPillButton(
                frame: NSRect(x: innerPad + CGFloat(idx) * r2W, y: 3, width: r2W, height: 26),
                title: L10n.s(spec.2),
                symbolName: spec.1,
                tag: spec.0.rawValue,
                accent: spec.3
            )
            btn.isSelectedTab = (spec.0 == activeTab)
            btn.target = self
            btn.action = #selector(selectTab(_:))
            tabContainer.addSubview(btn)
            tabButtons.append(btn)
        }

        // 3. Summary Cards Strip (tall enough for crisp Battery & Charging charts!)
        let cardH: CGFloat = 94
        let cardY = tabY - cardH - 10
        summaryContainer.frame = NSRect(x: pad, y: cardY, width: tabW, height: cardH)
        surfaceView.addSubview(summaryContainer)

        let gap: CGFloat = 10
        let leftW = floor((tabW - gap) * 0.58)
        let rightW = tabW - gap - leftW

        let leftCard = TintedCardView(frame: NSRect(x: 0, y: 0, width: leftW, height: cardH), cornerRadius: 12, alpha: 0.055)
        summaryContainer.addSubview(leftCard)

        leftCardTitle.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        leftCardTitle.textColor = .secondaryLabelColor
        leftCardTitle.frame = NSRect(x: 11, y: 74, width: leftW - 22, height: 14)
        leftCard.addSubview(leftCardTitle)

        leftCardValue.font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold)
        leftCardValue.textColor = .labelColor
        leftCardValue.lineBreakMode = .byTruncatingTail
        leftCardValue.frame = NSRect(x: 11, y: 54, width: leftW - 22, height: 19)
        leftCard.addSubview(leftCardValue)

        leftCardSub.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        leftCardSub.textColor = .secondaryLabelColor
        leftCardSub.lineBreakMode = .byTruncatingTail
        leftCardSub.frame = NSRect(x: 11, y: 39, width: leftW - 22, height: 14)
        leftCard.addSubview(leftCardSub)

        sparkline.frame = NSRect(x: 10, y: 5, width: leftW - 20, height: 31)
        leftCard.addSubview(sparkline)

        let rightCard = TintedCardView(frame: NSRect(x: leftW + gap, y: 0, width: rightW, height: cardH), cornerRadius: 12, alpha: 0.055)
        summaryContainer.addSubview(rightCard)

        rightCardTitle.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        rightCardTitle.textColor = .secondaryLabelColor
        rightCardTitle.frame = NSRect(x: 11, y: 74, width: rightW - 22, height: 14)
        rightCard.addSubview(rightCardTitle)

        rightCardValue.font = NSFont.monospacedDigitSystemFont(ofSize: 16.5, weight: .bold)
        rightCardValue.textColor = .labelColor
        rightCardValue.lineBreakMode = .byTruncatingTail
        rightCardValue.frame = NSRect(x: 11, y: 45, width: rightW - 22, height: 23)
        rightCard.addSubview(rightCardValue)

        rightCardSub.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        rightCardSub.textColor = .secondaryLabelColor
        rightCardSub.lineBreakMode = .byWordWrapping
        rightCardSub.maximumNumberOfLines = 2
        rightCardSub.frame = NSRect(x: 11, y: 10, width: rightW - 22, height: 30)
        rightCard.addSubview(rightCardSub)

        let topDiv = HairlineDivider(frame: NSRect(x: pad, y: cardY - 9, width: tabW, height: 0.5))
        surfaceView.addSubview(topDiv)

        // 4. Scrollable App List
        let footerH: CGFloat = 34
        let listBottom = footerH + 4
        let listTop = cardY - 12
        let listHeight = max(140, listTop - listBottom)

        scrollView.frame = NSRect(x: pad - 4, y: listBottom, width: tabW + 8, height: listHeight)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        listDocument.frame = NSRect(x: 0, y: 0, width: tabW + 8, height: listHeight)
        scrollView.documentView = listDocument
        surfaceView.addSubview(scrollView)

        emptyLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.frame = NSRect(x: pad, y: listBottom + listHeight / 2.0 - 10, width: tabW, height: 20)
        surfaceView.addSubview(emptyLabel)

        // 5. Uniform-color Bottom Status Bar
        let botDiv = HairlineDivider(frame: NSRect(x: pad, y: footerH, width: tabW, height: 0.5))
        surfaceView.addSubview(botDiv)

        statusLeftLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        statusLeftLabel.textColor = .secondaryLabelColor
        statusLeftLabel.frame = NSRect(x: pad, y: 10, width: 270, height: 15)
        surfaceView.addSubview(statusLeftLabel)

        statusRightLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        statusRightLabel.textColor = .tertiaryLabelColor
        statusRightLabel.alignment = .right
        statusRightLabel.frame = NSRect(x: panelWidth - pad - 175, y: 10, width: 175, height: 15)
        surfaceView.addSubview(statusRightLabel)
    }

    private func updateBadgeIcon() {
        let symName = badgeSymbolForTab(activeTab)
        if let sym = NSImage(systemSymbolName: symName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            badgeView.image = sym.withSymbolConfiguration(cfg) ?? sym
            badgeView.contentTintColor = accentForTab(activeTab)
        }
    }

    func open(anchorWindowFrame: NSRect?) {
        if panel.isVisible {
            panel.orderFrontRegardless()
            return
        }
        if !hasPositionedOnce {
            positionPanel(anchorWindowFrame: anchorWindowFrame)
            hasPositionedOnce = true
        }
        applyTheme()
        applyWindowLevel()
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        applyLocalization()
        onPopupVisibilityChanged?(true, false)
        renderSnapshot()
    }

    /// `−` Hide popup quietly to menu bar while keeping active tracking alive!
    @objc func hidePopupOnly() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        onPopupVisibilityChanged?(false, false)
    }

    /// `✕` Hard close popup (stops popup-only tracking session).
    @objc func closePopup() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        onPopupVisibilityChanged?(false, true)
    }

    @objc private func resetClicked() { onResetSession?() }
    @objc private func openSettingsClicked() { onOpenSettings?() }
    @objc private func widgetClicked() { onToggleWidget?() }
    @objc private func pinClicked() { onTogglePinMonitor?() }

    @objc private func selectTab(_ sender: TabPillButton) {
        guard let tab = MonitorTab(rawValue: sender.tag) else { return }
        activeTab = tab
        for btn in tabButtons { btn.isSelectedTab = (btn.tag == tab.rawValue) }
        updateBadgeIcon()
        renderSnapshot()
    }

    private func positionPanel(anchorWindowFrame: NSRect?) {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = screenFrame.maxX - panelWidth - 16
        var y = screenFrame.maxY - panelHeight - 10
        if let anchor = anchorWindowFrame {
            x = anchor.midX - panelWidth / 2.0
            y = anchor.minY - panelHeight - 8
        }
        x = max(screenFrame.minX + 10, min(x, screenFrame.maxX - panelWidth - 10))
        y = max(screenFrame.minY + 10, min(y, screenFrame.maxY - panelHeight - 10))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func applyLocalization() {
        pinButton.toolTip = L10n.s(.pinMonitorTooltip)
        widgetButton.toolTip = L10n.s(.widgetTooltip)
        settingsButton.toolTip = L10n.s(.settingsTooltip)
        resetButton.toolTip = L10n.s(.resetTooltip)
        hideButton.toolTip = L10n.s(.hidePopupTooltip)
        closeButton.toolTip = L10n.s(.closeWindowTooltip)
        statusRightLabel.stringValue = L10n.s(.quickActionHint)
        updateTabTitles()
        if isVisible { renderSnapshot() }
    }

    private func updateTabTitles() {
        let blockedNum = AppNetworkBlocker.shared.blockedRecords().count
        let blockedTitle = blockedNum > 0 ? "\(L10n.s(.tabBlocked)) (\(blockedNum))" : L10n.s(.tabBlocked)
        let titles = [L10n.s(.tabNetwork), L10n.s(.tabCPU), L10n.s(.tabGpu), L10n.s(.tabRAM), L10n.s(.tabDisk), L10n.s(.tabFan), L10n.s(.tabBattery), L10n.s(.tabConnections), blockedTitle]
        for (idx, btn) in tabButtons.enumerated() where idx < titles.count {
            btn.setTabTitle(titles[idx])
        }
    }

    func updateElapsedClock() {
        guard isVisible else { return }
        let snap = sessionEngine.snapshot()
        timerPill.stringValue = SpeedFormatter.duration(Date().timeIntervalSince(snap.startTime))
    }

    var captureSurfaceView: NSView { surfaceView }

    func selectTabForCapture(_ tab: MonitorTab) {
        activeTab = tab
        for btn in tabButtons { btn.isSelectedTab = (btn.tag == tab.rawValue) }
        updateBadgeIcon()
        renderSnapshot(force: true)
    }

    func renderSnapshot(force: Bool = false) {
        guard isVisible || force else { return }
        updateTabTitles()
        let snap = sessionEngine.snapshot()
        let unit = Settings.shared.unit
        let elapsed = SpeedFormatter.duration(Date().timeIntervalSince(snap.startTime))
        timerPill.stringValue = elapsed

        let scopeText = (Settings.shared.trackingMode == .sinceAppLaunch)
            ? L10n.s(.sinceAppShort)
            : L10n.s(.sincePopupShort)

        let rowWidth = scrollView.bounds.width - 6
        var rowViews: [NSView] = []
        sparkline.secondaryValues = []
        sparkline.fixedMax = nil
        sparkline.showGrid = false
        statusRightLabel.stringValue = L10n.s(.quickActionHint)

        switch activeTab {
        case .network:
            leftCardTitle.stringValue = L10n.s(.liveSpeed)
            leftCardValue.stringValue = "↓ \(SpeedFormatter.appRate(bytesPerSec: snap.systemDownBps, unit: unit))"
            leftCardSub.stringValue = "↑ \(SpeedFormatter.appRate(bytesPerSec: snap.systemUpBps, unit: unit))"
            sparkline.strokeColor = .controlAccentColor
            sparkline.values = snap.netSparkline

            let totalBytes = snap.sessionTotalDownBytes &+ snap.sessionTotalUpBytes
            rightCardTitle.stringValue = "\(L10n.s(.sessionTotal)) · \(scopeText)"
            rightCardValue.stringValue = SpeedFormatter.dataSize(bytes: totalBytes)
            rightCardSub.stringValue = "↓ \(SpeedFormatter.dataSize(bytes: snap.sessionTotalDownBytes))\n↑ \(SpeedFormatter.dataSize(bytes: snap.sessionTotalUpBytes))"

            let maxBytes = max(1, snap.networkApps.first?.sessionTotalBytes ?? 1)
            for app in snap.networkApps {
                let sub = "\(L10n.s(.totalPrefix)): \(SpeedFormatter.dataSize(bytes: app.sessionTotalBytes)) (↓\(SpeedFormatter.dataSize(bytes: app.sessionDownBytes)) ↑\(SpeedFormatter.dataSize(bytes: app.sessionUpBytes)))"
                rowViews.append(MonitorAppRowView(
                    width: rowWidth,
                    target: app.target,
                    subtitle: sub,
                    primaryTop: "↓ \(SpeedFormatter.appRate(bytesPerSec: app.liveDownBps, unit: unit))",
                    primaryBottom: "↑ \(SpeedFormatter.appRate(bytesPerSec: app.liveUpBps, unit: unit))",
                    progressFraction: Double(app.sessionTotalBytes) / Double(maxBytes),
                    accentColor: .controlAccentColor,
                    onQuickClose: { [weak self] t in self?.handleKill(t) },
                    onBlockNetwork: { [weak self] t in self?.handleBlock(t) }
                ))
            }
            emptyLabel.stringValue = snap.hasInitialized ? L10n.s(.noNetworkApps) : L10n.s(.measuring)
            statusLeftLabel.stringValue = "\(L10n.s(.monitoring)) · \(L10n.appsCount(snap.networkApps.count))"

        case .cpu:
            leftCardTitle.stringValue = L10n.s(.systemCPU)
            leftCardValue.stringValue = String(format: "%.1f%%", snap.systemCPUPercent)
            leftCardSub.stringValue = "\(ProcessInfo.processInfo.activeProcessorCount) cores"
            sparkline.strokeColor = .systemOrange
            sparkline.fixedMax = 100.0
            sparkline.showGrid = true
            sparkline.values = snap.cpuSparkline

            rightCardTitle.stringValue = "\(L10n.s(.peak)) · \(scopeText)"
            rightCardValue.stringValue = String(format: "%.1f%%", snap.peakSystemCPUPercent)
            rightCardSub.stringValue = "\(L10n.s(.monitoring)) · \(elapsed)"

            rowViews.append(KeepAwakeCardView(width: rowWidth) { [weak self] in
                self?.renderSnapshot()
            })

            let maxCpu = max(1.0, snap.cpuApps.first?.currentPercent ?? 1.0)
            for app in snap.cpuApps {
                let sub = "\(L10n.s(.peak)): \(String(format: "%.1f%%", app.peakPercent))"
                rowViews.append(MonitorAppRowView(
                    width: rowWidth,
                    target: app.target,
                    subtitle: sub,
                    primaryTop: String(format: "%.1f%%", app.currentPercent),
                    primaryBottom: nil,
                    progressFraction: app.currentPercent / maxCpu,
                    accentColor: .systemOrange,
                    onQuickClose: { [weak self] t in self?.handleKill(t) },
                    onBlockNetwork: { [weak self] t in self?.handleBlock(t) }
                ))
            }
            emptyLabel.stringValue = L10n.s(.measuring)
            statusLeftLabel.stringValue = "\(L10n.s(.monitoring)) · \(L10n.appsCount(snap.cpuApps.count))"

        case .gpu:
            let gpu = snap.gpu
            sparkline.showGrid = true
            sparkline.fixedMax = 100.0
            sparkline.strokeColor = .systemIndigo
            sparkline.values = snap.gpuSparkline

            leftCardTitle.stringValue = L10n.s(.gpuLoadTitle)
            leftCardValue.stringValue = String(format: "%.1f%%", gpu.utilizationPercent)
            if let r = gpu.rendererPercent, let t = gpu.tilerPercent {
                leftCardSub.stringValue = String(format: "Renderer %.0f%% · Tiler %.0f%%", r, t)
            } else {
                leftCardSub.stringValue = gpu.modelName
            }

            rightCardTitle.stringValue = L10n.s(.vramUsedTitle)
            rightCardValue.stringValue = SpeedFormatter.dataSize(bytes: gpu.vramUsedBytes)
            rightCardSub.stringValue = "/ \(SpeedFormatter.dataSize(bytes: gpu.vramTotalBytes))\n\(gpu.modelName)"

            rowViews.append(ProMetricBarRowView(width: rowWidth, title: gpu.modelName, subtitle: "IOAccelerator GPU Utilization", valueText: String(format: "%.1f%%", gpu.utilizationPercent), fraction: gpu.utilizationPercent / 100.0, accent: .systemIndigo))
            if let r = gpu.rendererPercent {
                rowViews.append(ProMetricBarRowView(width: rowWidth, title: "Renderer Pipeline", subtitle: "3D / Metal Shader Load", valueText: String(format: "%.1f%%", r), fraction: r / 100.0, accent: .systemPurple))
            }
            if let t = gpu.tilerPercent {
                rowViews.append(ProMetricBarRowView(width: rowWidth, title: "Tiler Pipeline", subtitle: "Tile Geometry Engine", valueText: String(format: "%.1f%%", t), fraction: t / 100.0, accent: .systemTeal))
            }
            let vramFrac = gpu.vramTotalBytes > 0 ? Double(gpu.vramUsedBytes) / Double(gpu.vramTotalBytes) : 0
            rowViews.append(ProMetricBarRowView(width: rowWidth, title: "VRAM / Unified GPU Pool", subtitle: "\(SpeedFormatter.dataSize(bytes: gpu.vramUsedBytes)) / \(SpeedFormatter.dataSize(bytes: gpu.vramTotalBytes))", valueText: String(format: "%.0f%%", vramFrac * 100.0), fraction: vramFrac, accent: .controlAccentColor))
            if let gt = snap.fan.gpuTempC {
                rowViews.append(ProMetricBarRowView(width: rowWidth, title: "GPU Core Temperature", subtitle: "Apple SMC Thermal Sensor", valueText: String(format: "%.1f °C", gt), fraction: min(1.0, gt / 100.0), accent: gt >= 80 ? .systemRed : .systemOrange))
            }
            emptyLabel.stringValue = ""
            statusLeftLabel.stringValue = gpu.modelName
            statusRightLabel.stringValue = "IOKit IOAccelerator"

        case .disk:
            let disk = snap.disk
            sparkline.showGrid = true
            sparkline.strokeColor = .systemGreen
            sparkline.values = snap.diskReadSparkline
            sparkline.secondaryColor = .systemCyan
            sparkline.secondaryValues = snap.diskWriteSparkline

            leftCardTitle.stringValue = L10n.s(.diskReadWriteTitle)
            leftCardValue.stringValue = String(format: "R %.1f MB/s", disk.readMBps)
            leftCardSub.stringValue = String(format: "W %.1f MB/s · IOBlockStorageDriver", disk.writeMBps)

            rightCardTitle.stringValue = L10n.s(.volumesTitle)
            if let rootVol = disk.volumes.first {
                rightCardValue.stringValue = String(format: "%.0f%%", rootVol.usedPercent)
                rightCardSub.stringValue = "\(SpeedFormatter.dataSize(bytes: rootVol.usedBytes)) / \(SpeedFormatter.dataSize(bytes: rootVol.totalBytes))\n\(rootVol.name)"
            } else {
                rightCardValue.stringValue = "\(disk.volumes.count)"
                rightCardSub.stringValue = "APFS / macOS"
            }

            for vol in disk.volumes {
                let sub = "\(vol.path) · \(SpeedFormatter.dataSize(bytes: vol.usedBytes)) / \(SpeedFormatter.dataSize(bytes: vol.totalBytes))"
                rowViews.append(ProMetricBarRowView(
                    width: rowWidth,
                    title: vol.name,
                    subtitle: sub,
                    valueText: String(format: "%.0f%%", vol.usedPercent),
                    fraction: vol.usedPercent / 100.0,
                    accent: vol.usedPercent > 88 ? .systemRed : .systemCyan
                ))
            }
            emptyLabel.stringValue = ""
            statusLeftLabel.stringValue = "\(disk.volumes.count) volumes"
            statusRightLabel.stringValue = "IOBlockStorageDriver"

        case .connections:
            let conns = snap.connections
            let estCount = conns.filter { $0.state == "ESTABLISHED" }.count
            let lisCount = conns.filter { $0.state == "LISTEN" }.count
            leftCardTitle.stringValue = L10n.s(.connectionsTitle)
            leftCardValue.stringValue = "\(conns.count)"
            leftCardSub.stringValue = "ESTABLISHED: \(estCount) · LISTEN: \(lisCount)"
            sparkline.strokeColor = .systemBlue
            sparkline.values = snap.netSparkline

            rightCardTitle.stringValue = "Socket Inspector"
            rightCardValue.stringValue = "TCP / UDP"
            rightCardSub.stringValue = "Live lsof -i -n -P\nClick Copy IP"

            for c in conns {
                rowViews.append(ConnectionRowView(width: rowWidth, entry: c))
            }
            emptyLabel.stringValue = L10n.s(.noConnections)
            statusLeftLabel.stringValue = "\(conns.count) sockets"
            statusRightLabel.stringValue = ""

        case .ram:
            let pct = snap.systemRAMTotalBytes > 0
                ? (Double(snap.systemRAMUsedBytes) / Double(snap.systemRAMTotalBytes)) * 100.0
                : 0
            leftCardTitle.stringValue = L10n.s(.systemRAM)
            leftCardValue.stringValue = SpeedFormatter.dataSize(bytes: snap.systemRAMUsedBytes)
            leftCardSub.stringValue = "/ \(SpeedFormatter.dataSize(bytes: snap.systemRAMTotalBytes)) (\(String(format: "%.0f%%", pct)))"
            sparkline.strokeColor = .systemPurple
            sparkline.fixedMax = 100.0
            sparkline.showGrid = true
            sparkline.values = snap.ramSparkline

            rightCardTitle.stringValue = "\(L10n.s(.peak)) · \(scopeText)"
            rightCardValue.stringValue = SpeedFormatter.dataSize(bytes: snap.peakSystemRAMBytes)
            rightCardSub.stringValue = "\(L10n.s(.monitoring)) · \(elapsed)"

            let maxRam = max(1, snap.ramApps.first?.currentBytes ?? 1)
            for app in snap.ramApps {
                let sub = "\(L10n.s(.peak)): \(SpeedFormatter.dataSize(bytes: app.peakBytes))"
                rowViews.append(MonitorAppRowView(
                    width: rowWidth,
                    target: app.target,
                    subtitle: sub,
                    primaryTop: SpeedFormatter.dataSize(bytes: app.currentBytes),
                    primaryBottom: nil,
                    progressFraction: Double(app.currentBytes) / Double(maxRam),
                    accentColor: .systemPurple,
                    onQuickClose: { [weak self] t in self?.handleKill(t) },
                    onBlockNetwork: { [weak self] t in self?.handleBlock(t) }
                ))
            }
            emptyLabel.stringValue = L10n.s(.measuring)
            statusLeftLabel.stringValue = "\(L10n.s(.monitoring)) · \(L10n.appsCount(snap.ramApps.count))"

        case .battery:
            let bat = snap.battery
            sparkline.showGrid = true

            if !bat.hasBattery {
                leftCardTitle.stringValue = L10n.s(.tabBattery)
                leftCardValue.stringValue = "AC"
                leftCardSub.stringValue = L10n.s(.acPowerDesktop)
                sparkline.strokeColor = .systemGreen
                sparkline.values = [100, 100]

                rightCardTitle.stringValue = L10n.s(.energyImpact)
                rightCardValue.stringValue = String(format: "%.1f%% CPU", snap.systemCPUPercent)
                rightCardSub.stringValue = "\(L10n.s(.monitoring)) · \(elapsed)"
            } else if bat.isPluggedIn {
                // Charging / Plugged-in: show real total USB-C input power (W + V · A), plus Into-Battery & System Load breakdown
                let totalInW = bat.primaryPowerWatts
                let wattStr = (bat.adapterInputWatts != nil && (bat.adapterInputWatts ?? 0) > 0.1)
                    ? String(format: "%.1f W", totalInW)
                    : String(format: "%+.1f W", bat.powerWatts)

                if let aw = bat.adapterWatts {
                    leftCardTitle.stringValue = "\(L10n.s(.chargingPowerChart)) · \(L10n.s(.adapterWatts)) \(aw)W"
                } else {
                    leftCardTitle.stringValue = L10n.s(.chargingPowerChart)
                }
                leftCardValue.stringValue = "⚡ \(bat.percent)% · \(wattStr)"

                var vaParts: [String] = []
                if let inV = bat.adapterInputVoltageV, let inA = bat.adapterInputAmps, inV > 0.5 {
                    vaParts.append(String(format: "%.1fV · %.2fA", inV, inA))
                } else if bat.batteryVoltageV > 0.5 {
                    vaParts.append(String(format: "%.2fV · %+.2fA", bat.batteryVoltageV, bat.batteryAmps))
                }
                if let loadW = bat.systemLoadWatts, loadW > 0.1 {
                    vaParts.append("\(L10n.s(.systemDraw)) \(String(format: "%.1fW", loadW))")
                }
                leftCardSub.stringValue = vaParts.isEmpty
                    ? (bat.isFullyCharged ? L10n.s(.fullyCharged) : L10n.s(.chargingPowerChart))
                    : vaParts.joined(separator: " · ")

                sparkline.strokeColor = .systemGreen
                sparkline.values = snap.batteryWattsHistory.count >= 2
                    ? snap.batteryWattsHistory
                    : [abs(totalInW), abs(totalInW)]
                sparkline.secondaryColor = .systemTeal
                sparkline.secondaryValues = snap.batteryPercentHistory

                rightCardTitle.stringValue = L10n.s(.estChargeTime)
                var line2Parts: [String] = []
                if bat.isFullyCharged {
                    rightCardValue.stringValue = L10n.s(.fullyCharged)
                } else if let mins = bat.minutesToFull {
                    rightCardValue.stringValue = SpeedFormatter.etaMinutes(mins)
                    line2Parts.append("\(L10n.s(.fullAtTime)) \(SpeedFormatter.clockAfterMinutes(mins))")
                } else {
                    rightCardValue.stringValue = L10n.s(.calculating)
                }

                var line1 = "\(L10n.s(.intoBattery)) \(String(format: "%+.1fW", bat.powerWatts))"
                if bat.batteryVoltageV > 0.5 {
                    line1 += String(format: " (%.1fV·%.1fA)", bat.batteryVoltageV, abs(bat.batteryAmps))
                }
                if let h = bat.healthPercent { line2Parts.append("\(L10n.s(.batteryHealth)) \(h)%") }
                if let t = bat.temperatureC { line2Parts.append(String(format: "%.1f°C", t)) }
                rightCardSub.stringValue = line2Parts.isEmpty ? line1 : "\(line1)\n\(line2Parts.joined(separator: " · "))"
            } else {
                // On Battery: show battery % + discharge W + battery V · A + health/cycles + usage ETA
                let wattStr = String(format: "%.1f W", bat.powerWatts)
                leftCardTitle.stringValue = L10n.s(.batteryChart)
                leftCardValue.stringValue = "\(bat.percent)% · \(wattStr)"
                var leftMeta: [String] = []
                if bat.batteryVoltageV > 0.5 {
                    leftMeta.append(String(format: "%.2fV · %.2fA", bat.batteryVoltageV, bat.batteryAmps))
                }
                if let h = bat.healthPercent { leftMeta.append("\(L10n.s(.batteryHealth)) \(h)%") }
                if let c = bat.cycleCount { leftMeta.append("\(c) \(L10n.s(.batteryCycles))") }
                leftCardSub.stringValue = leftMeta.joined(separator: " · ")

                sparkline.strokeColor = .systemGreen
                sparkline.fixedMax = 100.0
                sparkline.values = snap.batteryPercentHistory.count >= 2 ? snap.batteryPercentHistory : [Double(bat.percent), Double(bat.percent)]

                rightCardTitle.stringValue = L10n.s(.estUsageTime)
                if let mins = bat.minutesRemaining {
                    rightCardValue.stringValue = SpeedFormatter.etaMinutes(mins)
                } else {
                    rightCardValue.stringValue = L10n.s(.calculating)
                }
                var line1Parts: [String] = []
                let drawW = bat.systemLoadWatts ?? abs(bat.powerWatts)
                line1Parts.append("\(L10n.s(.systemDraw)) \(String(format: "%.1fW", drawW))")
                if let t = bat.temperatureC { line1Parts.append(String(format: "%.1f°C", t)) }
                rightCardSub.stringValue = line1Parts.joined(separator: " · ")
            }

            let maxEnergy = max(1.0, snap.energyApps.first?.energyImpact ?? 1.0)
            for app in snap.energyApps {
                let sub = "CPU \(String(format: "%.1f%%", app.cpuPercent)) · \(L10n.s(.peak)): \(String(format: "%.1f", app.peakImpact))"
                rowViews.append(MonitorAppRowView(
                    width: rowWidth,
                    target: app.target,
                    subtitle: sub,
                    primaryTop: String(format: "%.1f", app.energyImpact),
                    primaryBottom: nil,
                    progressFraction: app.energyImpact / maxEnergy,
                    accentColor: .systemGreen,
                    onQuickClose: { [weak self] t in self?.handleKill(t) },
                    onBlockNetwork: { [weak self] t in self?.handleBlock(t) }
                ))
            }
            emptyLabel.stringValue = L10n.s(.measuring)
            statusLeftLabel.stringValue = "\(L10n.s(.energyImpact)) · \(L10n.appsCount(snap.energyApps.count))"

        case .fan:
            let fan = snap.fan
            let s = Settings.shared
            sparkline.showGrid = true
            sparkline.strokeColor = .systemTeal

            leftCardTitle.stringValue = L10n.s(.fanSpeedTitle)
            if let primary = fan.fans.first {
                leftCardValue.stringValue = "\(primary.currentRpm) RPM"
                leftCardSub.stringValue = s.fanMode == .systemAuto
                    ? "\(fan.fans.count) fan · \(Int(round(primary.percent)))%"
                    : "\(Int(round(primary.percent)))% · Target \(Int(round(fan.targetPercent)))%"
            } else {
                leftCardValue.stringValue = s.fanMode == .systemAuto ? "Auto" : "\(Int(round(fan.targetPercent)))%"
                leftCardSub.stringValue = s.fanMode == .manual
                    ? L10n.s(.fanModeManual)
                    : (s.fanMode == .autoTemp ? L10n.s(.fanModeAutoTemp) : L10n.s(.fanModeSystem))
            }
            sparkline.values = snap.fanRpmHistory.count >= 2 ? snap.fanRpmHistory : [0, 0]

            rightCardTitle.stringValue = L10n.s(.cpuTempTitle)
            if let ct = fan.cpuTempC {
                rightCardValue.stringValue = String(format: "%.1f °C", ct)
            } else {
                rightCardValue.stringValue = "-- °C"
            }
            if s.fanMode == .autoTemp {
                rightCardSub.stringValue = "\(s.fanCurveMinTempC)°C → \(s.fanCurveMaxTempC)°C\n\(s.fanCurveMinPercent)% – \(s.fanCurveMaxPercent)%"
            } else if let gt = fan.gpuTempC {
                rightCardSub.stringValue = String(format: "GPU %.1f °C", gt)
            } else {
                rightCardSub.stringValue = fan.sensorSource
            }

            rowViews.append(FanPresetsCardView(width: rowWidth) { [weak self] in
                self?.renderSnapshot()
            })
            rowViews.append(FanModeControlCardView(width: rowWidth, fan: fan) { [weak self] in
                self?.renderSnapshot()
            })
            rowViews.append(FanSensorsCardView(width: rowWidth, fan: fan))
            for tz in snap.thermals {
                let col: NSColor = tz.tempC >= 82 ? .systemRed : (tz.tempC >= 68 ? .systemOrange : .systemGreen)
                rowViews.append(ProMetricBarRowView(
                    width: rowWidth,
                    title: "\(tz.zone) · \(tz.name)",
                    subtitle: String(format: "Peak: %.1f °C", tz.peakTempC),
                    valueText: String(format: "%.1f °C", tz.tempC),
                    fraction: min(1.0, tz.tempC / 100.0),
                    accent: col
                ))
            }

            emptyLabel.stringValue = ""
            statusLeftLabel.stringValue = fan.sensorSource
            statusRightLabel.stringValue = Settings.shared.language == .vi ? "Tự động lưu cài đặt" : "Settings auto-saved"

        case .blocked:
            let blocked = AppNetworkBlocker.shared.blockedRecords()
            statusRightLabel.stringValue = ""
            leftCardTitle.stringValue = L10n.s(.tabBlocked)
            leftCardValue.stringValue = L10n.blockedCount(blocked.count)
            leftCardSub.stringValue = L10n.s(.blockedSandboxBadge)
            sparkline.strokeColor = .systemRed
            sparkline.values = [0, 0]

            rightCardTitle.stringValue = L10n.s(.sessionTotal)
            rightCardValue.stringValue = SpeedFormatter.dataSize(bytes: snap.sessionTotalDownBytes &+ snap.sessionTotalUpBytes)
            rightCardSub.stringValue = scopeText

            for rec in blocked {
                rowViews.append(BlockedAppRowView(
                    width: rowWidth,
                    record: rec,
                    onOpenOffline: { key in
                        AppNetworkBlocker.shared.openOffline(key: key)
                    },
                    onUnblock: { [weak self] key in
                        self?.handleUnblock(key)
                    }
                ))
            }
            emptyLabel.stringValue = L10n.s(.noBlockedApps)
            statusLeftLabel.stringValue = L10n.blockedCount(blocked.count)
        }

        let currentScrollY = scrollView.contentView.bounds.origin.y
        listDocument.subviews.forEach { $0.removeFromSuperview() }
        emptyLabel.isHidden = !rowViews.isEmpty

        var y: CGFloat = 2
        for row in rowViews {
            row.frame.origin = NSPoint(x: 3, y: y)
            listDocument.addSubview(row)
            y += row.frame.height + 3
        }
        let docHeight = max(scrollView.bounds.height, y + 4)
        listDocument.frame = NSRect(x: 0, y: 0, width: scrollView.bounds.width, height: docHeight)

        let maxScrollY = max(0, docHeight - scrollView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(currentScrollY, maxScrollY)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func handleKill(_ target: AppTarget) {
        sessionEngine.removeClosedApp(key: target.key)
        renderSnapshot()
        AppTerminator.terminateAll(
            bundlePath: target.bundlePath,
            execPath: target.execPath,
            displayName: target.displayName,
            seedPids: target.pids
        ) { [weak self] in
            self?.sessionEngine.pollIfActive { [weak self] in
                self?.renderSnapshot()
            }
        }
    }

    private func handleBlock(_ target: AppTarget) {
        AppNetworkBlocker.shared.block(target: target) { [weak self] in
            self?.renderSnapshot()
        }
    }

    @objc private func exportCsvClicked() {
        _ = SessionCsvExporter.export(snapshot: sessionEngine.snapshot())
    }

    private func handleUnblock(_ key: String) {
        AppNetworkBlocker.shared.unblock(key: key) { [weak self] in
            self?.renderSnapshot()
        }
    }
}

// MARK: - Native Borderless Desktop Widget (Live Network + Sparkline + CPU + RAM + Battery)

final class DesktopWidgetController: NSObject, NSWindowDelegate {
    private let widgetW: CGFloat = 274
    private let widgetH: CGFloat = 148

    private let panel: FloatingBorderlessPanel
    private let surfaceView: ThemedGlassSurfaceView

    private let titleLabel = NSTextField(labelWithString: "MacNetspeed Full")
    private let downLabel = NSTextField(labelWithString: "↓ 0.00 Mbps")
    private let upLabel = NSTextField(labelWithString: "↑ 0.00 Mbps")
    private let totalLabel = NSTextField(labelWithString: "0 B")
    private let sparkline = SparklineView()
    private let cpuLabel = NSTextField(labelWithString: "CPU 0%")
    private let ramLabel = NSTextField(labelWithString: "RAM 0%")
    private let batLabel = NSTextField(labelWithString: "AC")

    private var openBtn: HoverIconButton!
    private var closeBtn: HoverIconButton!

    var onOpenMonitor: (() -> Void)?
    var onCloseWidget: (() -> Void)?

    var isVisible: Bool { panel.isVisible }
    var captureSurfaceView: NSView { surfaceView }

    override init() {
        let rect = NSRect(x: 0, y: 0, width: widgetW, height: widgetH)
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
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        surfaceView = GlassSurface.makeSurfaceView(frame: rect, cornerRadius: 18)

        super.init()
        panel.delegate = self
        panel.contentView = surfaceView
        applyTheme()
        applyWindowLevel()
        buildLayout()
    }

    func applyTheme() {
        surfaceView.applyTheme(Settings.shared.theme, to: panel)
    }

    private func buildLayout() {
        let pad: CGFloat = 14

        let badge = NSImageView(frame: NSRect(x: pad, y: widgetH - 28, width: 16, height: 16))
        if let sym = NSImage(systemSymbolName: "arrow.up.arrow.down.circle.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            badge.image = sym.withSymbolConfiguration(cfg) ?? sym
            badge.contentTintColor = .controlAccentColor
        }
        surfaceView.addSubview(badge)

        titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.frame = NSRect(x: pad + 21, y: widgetH - 28, width: 110, height: 16)
        surfaceView.addSubview(titleLabel)

        closeBtn = HoverIconButton(
            frame: NSRect(x: widgetW - pad - 20, y: widgetH - 30, width: 20, height: 20),
            symbolName: "xmark",
            pointSize: 10,
            normalTint: .tertiaryLabelColor,
            hoverTint: .systemRed,
            hoverFill: NSColor.systemRed.withAlphaComponent(0.14)
        )
        closeBtn.target = self
        closeBtn.action = #selector(closeClicked)
        surfaceView.addSubview(closeBtn)

        openBtn = HoverIconButton(
            frame: NSRect(x: widgetW - pad - 44, y: widgetH - 30, width: 20, height: 20),
            symbolName: "arrow.up.left.and.arrow.down.right",
            pointSize: 9.5,
            normalTint: .tertiaryLabelColor,
            hoverTint: .controlAccentColor
        )
        openBtn.target = self
        openBtn.action = #selector(openClicked)
        surfaceView.addSubview(openBtn)

        downLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 14.5, weight: .bold)
        downLabel.textColor = .labelColor
        downLabel.frame = NSRect(x: pad, y: widgetH - 55, width: 145, height: 20)
        surfaceView.addSubview(downLabel)

        upLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        upLabel.textColor = .secondaryLabelColor
        upLabel.frame = NSRect(x: pad, y: widgetH - 72, width: 145, height: 16)
        surfaceView.addSubview(upLabel)

        totalLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        totalLabel.textColor = .secondaryLabelColor
        totalLabel.alignment = .right
        totalLabel.frame = NSRect(x: widgetW - pad - 100, y: widgetH - 53, width: 100, height: 16)
        surfaceView.addSubview(totalLabel)

        sparkline.strokeColor = .controlAccentColor
        sparkline.frame = NSRect(x: pad, y: 42, width: widgetW - pad * 2, height: 26)
        surfaceView.addSubview(sparkline)

        // 3 compact bottom pills: CPU | RAM | Battery/Watts
        let gap: CGFloat = 6
        let pillW = floor((widgetW - pad * 2 - gap * 2) / 3.0)
        let lastW = widgetW - pad * 2 - pillW * 2 - gap * 2

        let cpuCard = TintedCardView(frame: NSRect(x: pad, y: 12, width: pillW, height: 22), cornerRadius: 7, alpha: 0.065)
        surfaceView.addSubview(cpuCard)
        cpuLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        cpuLabel.textColor = .systemOrange
        cpuLabel.alignment = .center
        cpuLabel.frame = NSRect(x: 2, y: 3, width: pillW - 4, height: 15)
        cpuCard.addSubview(cpuLabel)

        let ramCard = TintedCardView(frame: NSRect(x: pad + pillW + gap, y: 12, width: pillW, height: 22), cornerRadius: 7, alpha: 0.065)
        surfaceView.addSubview(ramCard)
        ramLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        ramLabel.textColor = .systemPurple
        ramLabel.alignment = .center
        ramLabel.frame = NSRect(x: 2, y: 3, width: pillW - 4, height: 15)
        ramCard.addSubview(ramLabel)

        let batCard = TintedCardView(frame: NSRect(x: pad + (pillW + gap) * 2, y: 12, width: lastW, height: 22), cornerRadius: 7, alpha: 0.065)
        surfaceView.addSubview(batCard)
        batLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        batLabel.textColor = .systemGreen
        batLabel.alignment = .center
        batLabel.frame = NSRect(x: 2, y: 3, width: lastW - 4, height: 15)
        batCard.addSubview(batLabel)
    }

    func applyWindowLevel() {
        if Settings.shared.pinDesktopWidgetOnTop {
            panel.level = .floating
        } else {
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            panel.level = NSWindow.Level(rawValue: desktopLevel)
        }
    }

    func show() {
        applyTheme()
        applyWindowLevel()
        if let saved = Settings.shared.widgetOrigin {
            panel.setFrameOrigin(saved)
        } else {
            let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            panel.setFrameOrigin(NSPoint(x: screen.maxX - widgetW - 24, y: screen.maxY - widgetH - 24))
        }
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    func hide() { panel.orderOut(nil) }

    func update(
        downBps: Double,
        upBps: Double,
        totalBytes: UInt64,
        cpuPercent: Double,
        ramUsedBytes: UInt64,
        ramTotalBytes: UInt64,
        battery: BatteryStatus,
        sparklinePoints: [Double],
        force: Bool = false
    ) {
        guard panel.isVisible || force else { return }
        let unit = Settings.shared.unit
        downLabel.stringValue = "↓ \(SpeedFormatter.appRate(bytesPerSec: downBps, unit: unit))"
        upLabel.stringValue = "↑ \(SpeedFormatter.appRate(bytesPerSec: upBps, unit: unit))"
        totalLabel.stringValue = "\(L10n.s(.totalPrefix)): \(SpeedFormatter.dataSize(bytes: totalBytes))"
        sparkline.values = sparklinePoints
        cpuLabel.stringValue = String(format: "CPU %.0f%%", cpuPercent)
        let ramPct = ramTotalBytes > 0 ? (Double(ramUsedBytes) / Double(ramTotalBytes)) * 100.0 : 0
        ramLabel.stringValue = String(format: "RAM %.0f%%", ramPct)

        if !battery.hasBattery {
            batLabel.stringValue = "AC"
        } else if battery.isPluggedIn {
            let w = abs(battery.primaryPowerWatts)
            batLabel.stringValue = w >= 1.0 ? String(format: "⚡%d%% %.0fW", battery.percent, w) : "⚡\(battery.percent)%"
        } else {
            batLabel.stringValue = String(format: "%d%% %.0fW", battery.percent, abs(battery.powerWatts))
        }
    }

    func windowDidMove(_ notification: Notification) {
        Settings.shared.widgetOrigin = panel.frame.origin
    }

    @objc private func openClicked() { onOpenMonitor?() }
    @objc private func closeClicked() { onCloseWidget?() }
}

// MARK: - Borderless Unified Settings Window (All Options + 9 Themes!)

final class SettingsWindowController: NSObject {
    private let winW: CGFloat = 440
    private let winH: CGFloat = 600

    private let panel: FloatingBorderlessPanel
    private let surfaceView: ThemedGlassSurfaceView
    private let titleLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let contentDoc = FlippedView()

    var onSettingsChanged: (() -> Void)?
    var onSamplingIntervalChanged: (() -> Void)?
    var onTrackingModeChanged: (() -> Void)?
    var onMonitorPinChanged: (() -> Void)?
    var onClearLogNow: (() -> Void)?
    var onWidgetSettingChanged: (() -> Void)?
    var onThemeChanged: (() -> Void)?
    var onLanguageChanged: (() -> Void)?

    override init() {
        let rect = NSRect(x: 0, y: 0, width: winW, height: winH)
        panel = FloatingBorderlessPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false

        surfaceView = GlassSurface.makeSurfaceView(frame: rect, cornerRadius: 18)

        super.init()
        panel.contentView = surfaceView
        applyTheme()
        buildChrome()
        rebuildControls()
    }

    var captureSurfaceView: NSView { surfaceView }

    func scrollToOffsetForCapture(_ y: CGFloat) {
        let maxY = max(0, contentDoc.frame.height - scrollView.contentView.bounds.height)
        let clamped = max(0, min(y, maxY))
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: clamped))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func applyTheme() {
        surfaceView.applyTheme(Settings.shared.theme, to: panel)
    }

    private func buildChrome() {
        let pad: CGFloat = 16
        let headerY = winH - 44

        let gear = NSImageView(frame: NSRect(x: pad, y: headerY + 5, width: 18, height: 18))
        if let sym = NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            gear.image = sym.withSymbolConfiguration(cfg) ?? sym
            gear.contentTintColor = .controlAccentColor
        }
        surfaceView.addSubview(gear)

        titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.frame = NSRect(x: pad + 24, y: headerY + 5, width: 280, height: 18)
        surfaceView.addSubview(titleLabel)

        let closeBtn = HoverIconButton(
            frame: NSRect(x: winW - pad - 24, y: headerY + 2, width: 24, height: 24),
            symbolName: "xmark",
            pointSize: 11.5,
            normalTint: .secondaryLabelColor,
            hoverTint: .systemRed,
            hoverFill: NSColor.systemRed.withAlphaComponent(0.14)
        )
        closeBtn.target = self
        closeBtn.action = #selector(closeSettings)
        surfaceView.addSubview(closeBtn)

        let div = HairlineDivider(frame: NSRect(x: pad, y: headerY - 4, width: winW - pad * 2, height: 0.5))
        surfaceView.addSubview(div)

        scrollView.frame = NSRect(x: 0, y: 12, width: winW, height: headerY - 18)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = contentDoc
        surfaceView.addSubview(scrollView)
    }

    func open() {
        applyTheme()
        rebuildControls()
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrameOrigin(NSPoint(x: screen.midX - winW / 2, y: screen.midY - winH / 2))
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    @objc func closeSettings() { panel.orderOut(nil) }

    func rebuildControls() {
        titleLabel.stringValue = "MacNetspeed — \(L10n.s(.settings).replacingOccurrences(of: "...", with: ""))"
        contentDoc.subviews.forEach { $0.removeFromSuperview() }

        let s = Settings.shared
        let pad: CGFloat = 16
        let cardW = winW - pad * 2
        var y: CGFloat = 8

        func addSectionHeader(_ text: String) {
            let lbl = NSTextField(labelWithString: text.uppercased())
            lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textColor = .secondaryLabelColor
            lbl.frame = NSRect(x: pad + 6, y: y, width: cardW - 12, height: 15)
            contentDoc.addSubview(lbl)
            y += 19
        }

        func addCard(rows: [(String, NSView)]) {
            let rowH: CGFloat = 36
            let cardH = CGFloat(rows.count) * rowH
            let card = TintedCardView(frame: NSRect(x: pad, y: y, width: cardW, height: cardH), cornerRadius: 12, alpha: 0.055)
            contentDoc.addSubview(card)

            for (idx, item) in rows.enumerated() {
                let rowY = CGFloat(idx) * rowH
                let lbl = NSTextField(labelWithString: item.0)
                lbl.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
                lbl.textColor = .labelColor
                lbl.lineBreakMode = .byTruncatingTail
                let ctrlW = item.1.frame.width
                lbl.frame = NSRect(x: 12, y: cardH - rowY - rowH + 9, width: cardW - ctrlW - 28, height: 17)
                card.addSubview(lbl)

                let ctrl = item.1
                ctrl.frame.origin = NSPoint(
                    x: cardW - ctrlW - 12,
                    y: cardH - rowY - rowH + (rowH - ctrl.frame.height) / 2.0
                )
                card.addSubview(ctrl)

                if idx < rows.count - 1 {
                    let sep = HairlineDivider(frame: NSRect(x: 12, y: cardH - rowY - rowH, width: cardW - 24, height: 0.5))
                    card.addSubview(sep)
                }
            }
            y += cardH + 14
        }

        func makeSwitch(isOn: Bool, action: Selector) -> NSSwitch {
            let sw = NSSwitch()
            sw.controlSize = .small
            sw.state = isOn ? .on : .off
            sw.target = self
            sw.action = action
            sw.sizeToFit()
            return sw
        }

        // Section 1: Menu Bar
        addSectionHeader(L10n.s(.sectionMenuBar))
        let unitSeg = NSSegmentedControl(labels: ["Mbps", "MB/s"], trackingMode: .selectOne, target: self, action: #selector(unitChanged(_:)))
        unitSeg.selectedSegment = (s.unit == .mbps) ? 0 : 1
        unitSeg.controlSize = .small
        unitSeg.frame = NSRect(x: 0, y: 0, width: 124, height: 22)

        addCard(rows: [
            (L10n.s(.showUpload), makeSwitch(isOn: s.showUpload, action: #selector(toggleUpload(_:)))),
            (L10n.s(.showDownload), makeSwitch(isOn: s.showDownload, action: #selector(toggleDownload(_:)))),
            (L10n.s(.hideArrows), makeSwitch(isOn: s.hideArrows, action: #selector(toggleHideArrows(_:)))),
            (L10n.s(.hideUnit), makeSwitch(isOn: s.hideUnit, action: #selector(toggleHideUnit(_:)))),
            (L10n.s(.unitLabel), unitSeg),
            (L10n.s(.showMenuCPU), makeSwitch(isOn: s.showMenuCPU, action: #selector(toggleMenuCPU(_:)))),
            (L10n.s(.showMenuRAM), makeSwitch(isOn: s.showMenuRAM, action: #selector(toggleMenuRAM(_:)))),
            (L10n.s(.hideCpuRamIcons), makeSwitch(isOn: s.hideCpuRamIcons, action: #selector(toggleHideCpuRamIcons(_:)))),
            (L10n.s(.hideCpuRamPercent), makeSwitch(isOn: s.hideCpuRamPercent, action: #selector(toggleHideCpuRamPercent(_:))))
        ])

        // Section 2: Monitoring, Sampling & Log Retention
        addSectionHeader(L10n.s(.sectionMonitoring))

        let intervalLabels = Settings.supportedIntervals.map { SpeedFormatter.intervalLabel($0) }
        let intervalSeg = NSSegmentedControl(labels: intervalLabels, trackingMode: .selectOne, target: self, action: #selector(intervalChanged(_:)))
        intervalSeg.selectedSegment = Settings.supportedIntervals.firstIndex(of: s.samplingInterval) ?? 1
        intervalSeg.controlSize = .small
        intervalSeg.frame = NSRect(x: 0, y: 0, width: 172, height: 22)

        let scopeSeg = NSSegmentedControl(
            labels: [L10n.s(.trackingSincePopup), L10n.s(.trackingSinceApp)],
            trackingMode: .selectOne,
            target: self,
            action: #selector(trackingModeChanged(_:))
        )
        scopeSeg.selectedSegment = (s.trackingMode == .sincePopupOpen) ? 0 : 1
        scopeSeg.controlSize = .small
        scopeSeg.frame = NSRect(x: 0, y: 0, width: 202, height: 22)

        let retentionContainer = NSView(frame: NSRect(x: 0, y: 0, width: 202, height: 24))
        let retentionPopup = NSPopUpButton(frame: NSRect(x: 0, y: 1, width: 122, height: 22), pullsDown: false)
        retentionPopup.controlSize = .small
        for opt in LogRetention.allCases {
            retentionPopup.addItem(withTitle: opt.displayName())
            retentionPopup.lastItem?.representedObject = opt.rawValue
        }
        if let idx = LogRetention.allCases.firstIndex(of: s.logRetention) {
            retentionPopup.selectItem(at: idx)
        }
        retentionPopup.target = self
        retentionPopup.action = #selector(retentionChanged(_:))
        retentionContainer.addSubview(retentionPopup)

        let clearBtn = PillActionButton(
            frame: NSRect(x: 126, y: 1, width: 76, height: 22),
            title: L10n.s(.clearLogNow),
            accent: .systemRed
        )
        clearBtn.target = self
        clearBtn.action = #selector(clearLogClicked)
        retentionContainer.addSubview(clearBtn)

        addCard(rows: [
            (L10n.s(.pinMonitorOnTop), makeSwitch(isOn: s.pinMonitorOnTop, action: #selector(togglePinMonitor(_:)))),
            (L10n.s(.samplingInterval), intervalSeg),
            (L10n.s(.trackingScope), scopeSeg),
            (L10n.s(.logAutoClear), retentionContainer)
        ])

        // Section 3: Desktop Widget
        addSectionHeader(L10n.s(.sectionWidget))
        addCard(rows: [
            (L10n.s(.showWidgetOption), makeSwitch(isOn: s.showDesktopWidget, action: #selector(toggleDesktopWidget(_:)))),
            (L10n.s(.pinWidgetOnTop), makeSwitch(isOn: s.pinDesktopWidgetOnTop, action: #selector(togglePinWidget(_:))))
        ])

        // Section 4: System & Theme
        addSectionHeader(L10n.s(.sectionSystem))

        let themePopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 172, height: 22), pullsDown: false)
        themePopup.controlSize = .small
        for th in AppTheme.allCases {
            themePopup.addItem(withTitle: th.displayName())
            themePopup.lastItem?.representedObject = th.rawValue
        }
        if let idx = AppTheme.allCases.firstIndex(of: s.theme) {
            themePopup.selectItem(at: idx)
        }
        themePopup.target = self
        themePopup.action = #selector(themeChanged(_:))

        let langPopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 172, height: 22), pullsDown: false)
        langPopup.controlSize = .small
        for lang in AppLanguage.allCases {
            langPopup.addItem(withTitle: lang.nativeName)
            langPopup.lastItem?.representedObject = lang.rawValue
        }
        if let idx = AppLanguage.allCases.firstIndex(of: s.language) {
            langPopup.selectItem(at: idx)
        }
        langPopup.target = self
        langPopup.action = #selector(languageChanged(_:))

        let loginSwitch = makeSwitch(isOn: SMAppService.mainApp.status == .enabled, action: #selector(toggleLaunchAtLogin(_:)))

        addCard(rows: [
            (L10n.s(.themeLabel), themePopup),
            (L10n.s(.language), langPopup),
            (L10n.s(.launchAtLogin), loginSwitch)
        ])

        // Section 5: Updates & About (Credits)
        addSectionHeader(L10n.s(.sectionUpdateAbout))
        let updateCardH: CGFloat = 92
        let updateCard = TintedCardView(frame: NSRect(x: pad, y: y, width: cardW, height: updateCardH), cornerRadius: 12, alpha: 0.055)
        contentDoc.addSubview(updateCard)

        // Row 1 (top half): Version + live update status + Check / Update Now button
        let verLabel = NSTextField(labelWithString: "MacNetspeed v\(AppUpdater.currentVersion)")
        verLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        verLabel.textColor = .labelColor
        verLabel.frame = NSRect(x: 12, y: updateCardH - 25, width: 220, height: 17)
        updateCard.addSubview(verLabel)

        let statusText: String
        let statusColor: NSColor
        let btnTitle: String
        let btnAccent: NSColor
        var btnEnabled = true

        switch AppUpdater.shared.state {
        case .idle:
            statusText = "Universal macOS (Apple Silicon + Intel)"
            statusColor = .secondaryLabelColor
            btnTitle = L10n.s(.checkUpdateBtn)
            btnAccent = .controlAccentColor
        case .checking:
            statusText = L10n.s(.checkingUpdate)
            statusColor = .secondaryLabelColor
            btnTitle = L10n.s(.checkingUpdate)
            btnAccent = .secondaryLabelColor
            btnEnabled = false
        case .upToDate(let ver):
            statusText = "✓ \(L10n.s(.upToDate)) (v\(ver))"
            statusColor = .systemGreen
            btnTitle = L10n.s(.checkUpdateBtn)
            btnAccent = .controlAccentColor
        case .available(let info):
            statusText = "● \(L10n.s(.updateAvailable)): v\(info.version)"
            statusColor = .systemGreen
            btnTitle = L10n.s(.updateNowBtn)
            btnAccent = .systemGreen
        case .downloading:
            statusText = L10n.s(.downloadingUpdate)
            statusColor = .controlAccentColor
            btnTitle = "..."
            btnAccent = .secondaryLabelColor
            btnEnabled = false
        case .installing:
            statusText = L10n.s(.installingUpdate)
            statusColor = .systemGreen
            btnTitle = "..."
            btnAccent = .secondaryLabelColor
            btnEnabled = false
        case .failed(let msg):
            statusText = "\(L10n.s(.updateError)): \(msg)"
            statusColor = .systemOrange
            btnTitle = L10n.s(.checkUpdateBtn)
            btnAccent = .controlAccentColor
        }

        let updStatusLbl = NSTextField(labelWithString: statusText)
        updStatusLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        updStatusLbl.textColor = statusColor
        updStatusLbl.lineBreakMode = .byTruncatingTail
        updStatusLbl.frame = NSRect(x: 12, y: updateCardH - 42, width: cardW - 118, height: 14)
        updateCard.addSubview(updStatusLbl)

        let updBtn = PillActionButton(
            frame: NSRect(x: cardW - 96, y: updateCardH - 36, width: 84, height: 24),
            title: btnTitle,
            accent: btnAccent
        )
        updBtn.isEnabled = btnEnabled
        updBtn.target = self
        updBtn.action = #selector(updateActionClicked)
        updateCard.addSubview(updBtn)

        let updSep = HairlineDivider(frame: NSRect(x: 12, y: 40, width: cardW - 24, height: 0.5))
        updateCard.addSubview(updSep)

        // Row 2 (bottom half): Credits + Website / GitHub links
        let creditLbl = NSTextField(labelWithString: L10n.s(.developedBy))
        creditLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        creditLbl.textColor = .secondaryLabelColor
        creditLbl.frame = NSRect(x: 12, y: 12, width: cardW - 166, height: 16)
        updateCard.addSubview(creditLbl)

        let siteBtn = PillActionButton(frame: NSRect(x: cardW - 148, y: 9, width: 66, height: 22), title: "Website", accent: .controlAccentColor)
        siteBtn.target = self
        siteBtn.action = #selector(openWebsiteClicked)
        updateCard.addSubview(siteBtn)

        let ghBtn = PillActionButton(frame: NSRect(x: cardW - 76, y: 9, width: 64, height: 22), title: "GitHub", accent: .secondaryLabelColor)
        ghBtn.target = self
        ghBtn.action = #selector(openGitHubClicked)
        updateCard.addSubview(ghBtn)

        y += updateCardH + 14

        // Section 6: More Apps by trisanghy (Showcase / PR)
        addSectionHeader(L10n.s(.sectionMoreApps))
        let appRowH: CGFloat = 46
        let apps = ShowcaseApp.catalog
        let appsCardH = CGFloat(apps.count) * appRowH
        let appsCard = TintedCardView(frame: NSRect(x: pad, y: y, width: cardW, height: appsCardH), cornerRadius: 12, alpha: 0.055)
        contentDoc.addSubview(appsCard)

        for (idx, item) in apps.enumerated() {
            let rowTop = appsCardH - CGFloat(idx) * appRowH
            let rowBottom = rowTop - appRowH

            let iconBg = NSView(frame: NSRect(x: 10, y: rowBottom + 10, width: 26, height: 26))
            iconBg.wantsLayer = true
            iconBg.layer?.cornerRadius = 7
            iconBg.layer?.backgroundColor = item.accent.withAlphaComponent(0.15).cgColor
            iconBg.layer?.borderWidth = 1.0
            iconBg.layer?.borderColor = item.accent.withAlphaComponent(0.28).cgColor
            appsCard.addSubview(iconBg)

            let iconView = NSImageView(frame: NSRect(x: 4, y: 4, width: 18, height: 18))
            if let sym = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
                iconView.image = sym.withSymbolConfiguration(cfg) ?? sym
                iconView.contentTintColor = item.accent
            }
            iconBg.addSubview(iconView)

            let openBtn = PillActionButton(
                frame: NSRect(x: cardW - 74, y: rowBottom + 12, width: 62, height: 22),
                title: L10n.s(.openLinkBtn),
                accent: item.accent
            )
            openBtn.tag = idx
            openBtn.target = self
            openBtn.action = #selector(openShowcaseAppClicked(_:))
            appsCard.addSubview(openBtn)

            let nameLbl = NSTextField(labelWithString: item.name)
            nameLbl.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
            nameLbl.textColor = .labelColor
            nameLbl.lineBreakMode = .byTruncatingTail
            nameLbl.frame = NSRect(x: 44, y: rowBottom + 23, width: cardW - 126, height: 16)
            appsCard.addSubview(nameLbl)

            let subLbl = NSTextField(labelWithString: item.subtitle())
            subLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
            subLbl.textColor = .secondaryLabelColor
            subLbl.lineBreakMode = .byTruncatingTail
            subLbl.frame = NSRect(x: 44, y: rowBottom + 7, width: cardW - 126, height: 14)
            appsCard.addSubview(subLbl)

            if idx < apps.count - 1 {
                let sep = HairlineDivider(frame: NSRect(x: 44, y: rowBottom, width: cardW - 56, height: 0.5))
                appsCard.addSubview(sep)
            }
        }
        y += appsCardH + 14

        let savedY = scrollView.contentView.bounds.origin.y
        contentDoc.frame = NSRect(x: 0, y: 0, width: winW, height: max(scrollView.bounds.height, y + 8))
        let maxY = max(0, contentDoc.frame.height - scrollView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(savedY, maxY)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: - Actions

    @objc private func updateActionClicked() {
        switch AppUpdater.shared.state {
        case .available(let info):
            AppUpdater.shared.downloadAndInstall(info)
        case .checking, .downloading, .installing:
            break
        default:
            AppUpdater.shared.checkForUpdates()
        }
    }

    @objc private func openWebsiteClicked() {
        if let url = URL(string: "https://trisanghy.github.io") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openGitHubClicked() {
        if let url = URL(string: "https://github.com/trisanghy") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openShowcaseAppClicked(_ sender: NSButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < ShowcaseApp.catalog.count,
              let url = URL(string: ShowcaseApp.catalog[idx].url) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleUpload(_ sender: NSSwitch) { Settings.shared.showUpload = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleDownload(_ sender: NSSwitch) { Settings.shared.showDownload = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleHideArrows(_ sender: NSSwitch) { Settings.shared.hideArrows = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleHideUnit(_ sender: NSSwitch) { Settings.shared.hideUnit = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuCPU(_ sender: NSSwitch) { Settings.shared.showMenuCPU = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleMenuRAM(_ sender: NSSwitch) { Settings.shared.showMenuRAM = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleHideCpuRamIcons(_ sender: NSSwitch) { Settings.shared.hideCpuRamIcons = (sender.state == .on); onSettingsChanged?() }
    @objc private func toggleHideCpuRamPercent(_ sender: NSSwitch) { Settings.shared.hideCpuRamPercent = (sender.state == .on); onSettingsChanged?() }

    @objc private func unitChanged(_ sender: NSSegmentedControl) {
        Settings.shared.unit = (sender.selectedSegment == 0) ? .mbps : .mbs
        onSettingsChanged?()
    }

    @objc private func intervalChanged(_ sender: NSSegmentedControl) {
        let idx = sender.selectedSegment
        guard idx >= 0 && idx < Settings.supportedIntervals.count else { return }
        Settings.shared.samplingInterval = Settings.supportedIntervals[idx]
        onSamplingIntervalChanged?()
    }

    @objc private func trackingModeChanged(_ sender: NSSegmentedControl) {
        Settings.shared.trackingMode = (sender.selectedSegment == 0) ? .sincePopupOpen : .sinceAppLaunch
        onTrackingModeChanged?()
    }

    @objc private func retentionChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let ret = LogRetention(rawValue: raw) else { return }
        Settings.shared.logRetention = ret
        onSettingsChanged?()
    }

    @objc private func clearLogClicked() { onClearLogNow?() }

    @objc private func toggleDesktopWidget(_ sender: NSSwitch) {
        Settings.shared.showDesktopWidget = (sender.state == .on)
        onWidgetSettingChanged?()
    }

    @objc private func togglePinMonitor(_ sender: NSSwitch) {
        Settings.shared.pinMonitorOnTop = (sender.state == .on)
        onMonitorPinChanged?()
    }

    @objc private func togglePinWidget(_ sender: NSSwitch) {
        Settings.shared.pinDesktopWidgetOnTop = (sender.state == .on)
        onWidgetSettingChanged?()
    }

    @objc private func themeChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let th = AppTheme(rawValue: raw) else { return }
        Settings.shared.theme = th
        applyTheme()
        onThemeChanged?()
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let lang = AppLanguage(rawValue: raw) else { return }
        Settings.shared.language = lang
        rebuildControls()
        onLanguageChanged?()
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSSwitch) {
        do {
            if sender.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("MacNetspeed: Launch at login failed: \(error.localizedDescription)")
        }
        sender.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
    }
}

// MARK: - Pro Hardware Metric Bar Row & Live Socket Row (MacNetspeed Full)

final class ProMetricBarRowView: NSView {
    init(width: CGFloat, title: String, subtitle: String, valueText: String, fraction: Double, accent: NSColor) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 46))

        let card = TintedCardView(frame: bounds, cornerRadius: 10, alpha: 0.05)
        addSubview(card)

        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = NSFont.systemFont(ofSize: 11.8, weight: .semibold)
        titleLbl.textColor = .labelColor
        titleLbl.lineBreakMode = .byTruncatingTail
        titleLbl.frame = NSRect(x: 10, y: 24, width: width - 98, height: 15)
        card.addSubview(titleLbl)

        let valLbl = NSTextField(labelWithString: valueText)
        valLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .bold)
        valLbl.textColor = accent
        valLbl.alignment = .right
        valLbl.frame = NSRect(x: width - 86, y: 24, width: 76, height: 15)
        card.addSubview(valLbl)

        let subLbl = NSTextField(labelWithString: subtitle)
        subLbl.font = NSFont.systemFont(ofSize: 10.2, weight: .regular)
        subLbl.textColor = .secondaryLabelColor
        subLbl.lineBreakMode = .byTruncatingTail
        subLbl.frame = NSRect(x: 10, y: 11, width: width - 20, height: 13)
        card.addSubview(subLbl)

        let bar = ProgressHairlineView(frame: NSRect(x: 10, y: 5, width: width - 20, height: 3), fraction: fraction, accent: accent)
        card.addSubview(bar)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

final class ConnectionRowView: NSView {
    private let remoteIp: String

    init(width: CGFloat, entry: MacConnectionEntry) {
        self.remoteIp = entry.remoteIp
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 42))

        let card = TintedCardView(frame: bounds, cornerRadius: 9, alpha: 0.045)
        addSubview(card)

        let copyBtn = PillActionButton(
            frame: NSRect(x: width - 70, y: 10, width: 60, height: 22),
            title: L10n.s(.copyIpBtn),
            accent: .controlAccentColor
        )
        copyBtn.target = self
        copyBtn.action = #selector(copyIpClicked)
        card.addSubview(copyBtn)

        let titleLbl = NSTextField(labelWithString: "\(entry.appName) (\(entry.proto) · \(entry.state))")
        titleLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        titleLbl.textColor = .labelColor
        titleLbl.lineBreakMode = .byTruncatingTail
        titleLbl.frame = NSRect(x: 10, y: 22, width: width - 86, height: 15)
        card.addSubview(titleLbl)

        let subLbl = NSTextField(labelWithString: entry.endpoint)
        subLbl.font = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .regular)
        subLbl.textColor = .secondaryLabelColor
        subLbl.lineBreakMode = .byTruncatingTail
        subLbl.frame = NSRect(x: 10, y: 7, width: width - 86, height: 13)
        card.addSubview(subLbl)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc private func copyIpClicked() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(remoteIp, forType: .string)
    }
}
