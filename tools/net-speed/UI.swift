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

        // Helper to build attributed line with optional SF Symbol / text prefix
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

        // Build Network column lines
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

        // Build CPU / RAM column lines
        var resLines: [NSAttributedString] = []
        var resWidth: CGFloat = 0
        if hasRes {
            let twoLines = showCPU && showRAM
            let fs: CGFloat = twoLines ? 9.5 : 12.0
            let suffix = hideCpuRamPercent ? "" : "%"
            let cpuStr = String(format: "%.0f%@", max(0, min(100, cpuPercent)), suffix)
            let ramStr = String(format: "%.0f%@", max(0, min(100, ramPercent)), suffix)

            if showCPU {
                if hideCpuRamIcons {
                    resLines.append(makeTextLine(prefix: nil, text: cpuStr, fontSize: fs))
                } else {
                    resLines.append(makeSymbolLine(symbolName: "cpu", text: cpuStr, fontSize: fs))
                }
            }
            if showRAM {
                if hideCpuRamIcons {
                    resLines.append(makeTextLine(prefix: nil, text: ramStr, fontSize: fs))
                } else {
                    resLines.append(makeSymbolLine(symbolName: "memorychip", text: ramStr, fontSize: fs))
                }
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
        iconView.image = AppIconCache.shared.icon(key: target.key, bundlePath: target.bundlePath, size: 24)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        let btnSize: CGFloat = 22
        let closeX = width - btnSize - 8
        let blockX = closeX - btnSize - 4

        if target.canControl {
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

            let alreadyBlocked = AppNetworkBlocker.shared.isBlocked(key: target.key)
            let blockBtn = HoverIconButton(
                frame: NSRect(x: blockX, y: 14, width: btnSize, height: btnSize),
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
        } else {
            let shield = NSImageView(frame: NSRect(x: closeX + 2, y: 16, width: 17, height: 17))
            if let sym = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                shield.image = sym.withSymbolConfiguration(cfg) ?? sym
                shield.contentTintColor = .quaternaryLabelColor
            }
            shield.toolTip = L10n.s(.protectedAppTooltip)
            addSubview(shield)
        }

        let metricWidth: CGFloat = 98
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
        let textWidth = max(84, metricX - textX - 8)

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
        accent.withAlphaComponent(0.78).setFill()
        fill.fill()
    }
}

final class BlockedAppRowView: NSView {
    private var trackingArea: NSTrackingArea?
    private var isHovered = false { didSet { needsDisplay = true } }
    private let record: BlockedAppRecord
    private let onUnblock: (String) -> Void

    init(width: CGFloat, record: BlockedAppRecord, onUnblock: @escaping (String) -> Void) {
        self.record = record
        self.onUnblock = onUnblock
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 48))

        let iconView = NSImageView(frame: NSRect(x: 10, y: 12, width: 24, height: 24))
        iconView.image = AppIconCache.shared.icon(key: record.key, bundlePath: record.bundlePath, size: 24)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        let btnW: CGFloat = 86
        let unblockBtn = PillActionButton(
            frame: NSRect(x: width - btnW - 10, y: 12, width: btnW, height: 24),
            title: L10n.s(.unblockButton),
            accent: .systemGreen
        )
        unblockBtn.target = self
        unblockBtn.action = #selector(handleUnblock)
        addSubview(unblockBtn)

        let textX: CGFloat = 42
        let textW = max(90, width - btnW - textX - 18)

        let nameLabel = NSTextField(labelWithString: record.displayName)
        nameLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: textX, y: 24, width: textW, height: 16)
        addSubview(nameLabel)

        let badgeText = (record.mode == .sandboxIPDeny)
            ? L10n.s(.blockedSandboxBadge)
            : L10n.s(.blockedStrictBadge)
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

    @objc private func handleUnblock() { onUnblock(record.key) }
}

// MARK: - Main Borderless Floating HUD Popup (4 Tabs + Sparklines + Uniform Color)

final class MonitorPopupController: NSObject {
    private let panelWidth: CGFloat = 456
    private let panelHeight: CGFloat = 524

    private let panel: FloatingBorderlessPanel
    private let surfaceView: NSVisualEffectView

    private let badgeView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "MacNetspeed")
    private let liveDot = NSView()
    private let timerPill = NSTextField(labelWithString: "00:00")
    private var widgetButton: HoverIconButton!
    private var settingsButton: HoverIconButton!
    private var resetButton: HoverIconButton!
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
    var onResetSession: (() -> Void)?
    var onPopupVisibilityChanged: ((Bool) -> Void)?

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
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false

        surfaceView = GlassSurface.makeSurfaceView(frame: rect, cornerRadius: 18)

        super.init()
        panel.contentView = surfaceView
        buildLayout()
        applyLocalization()
    }

    private func accentForTab(_ tab: MonitorTab) -> NSColor {
        switch tab {
        case .network: return .controlAccentColor
        case .cpu: return .systemOrange
        case .ram: return .systemPurple
        case .blocked: return .systemRed
        }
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
        titleLabel.frame = NSRect(x: pad + 28, y: headerY + 6, width: 105, height: 18)
        surfaceView.addSubview(titleLabel)

        liveDot.frame = NSRect(x: pad + 132, y: headerY + 12, width: 6, height: 6)
        liveDot.wantsLayer = true
        liveDot.layer?.cornerRadius = 3
        liveDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
        surfaceView.addSubview(liveDot)

        timerPill.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        timerPill.textColor = .secondaryLabelColor
        timerPill.frame = NSRect(x: pad + 143, y: headerY + 7, width: 80, height: 15)
        surfaceView.addSubview(timerPill)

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

        settingsButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 54, y: headerY + 3, width: 24, height: 24),
            symbolName: "gearshape",
            pointSize: 12
        )
        settingsButton.target = self
        settingsButton.action = #selector(openSettingsClicked)
        surfaceView.addSubview(settingsButton)

        resetButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 84, y: headerY + 3, width: 24, height: 24),
            symbolName: "arrow.counterclockwise",
            pointSize: 11.5
        )
        resetButton.target = self
        resetButton.action = #selector(resetClicked)
        surfaceView.addSubview(resetButton)

        widgetButton = HoverIconButton(
            frame: NSRect(x: panelWidth - pad - 114, y: headerY + 3, width: 24, height: 24),
            symbolName: "macwindow.on.rectangle",
            pointSize: 11.5
        )
        widgetButton.target = self
        widgetButton.action = #selector(widgetClicked)
        surfaceView.addSubview(widgetButton)

        // 2. Segmented Pill Tabs (4 tabs: Mạng, CPU, RAM, Đã chặn)
        let tabY = headerY - 38
        let tabW = panelWidth - pad * 2
        let tabContainer = TintedCardView(frame: NSRect(x: pad, y: tabY, width: tabW, height: 32), cornerRadius: 10, alpha: 0.06)
        surfaceView.addSubview(tabContainer)

        let tabSpecs: [(MonitorTab, String, L10nKey, NSColor)] = [
            (.network, "arrow.up.arrow.down", .tabNetwork, .controlAccentColor),
            (.cpu, "cpu", .tabCPU, .systemOrange),
            (.ram, "memorychip", .tabRAM, .systemPurple),
            (.blocked, "nosign", .tabBlocked, .systemRed)
        ]
        let innerPad: CGFloat = 3
        let eachW = (tabW - innerPad * 2) / CGFloat(tabSpecs.count)
        for (idx, spec) in tabSpecs.enumerated() {
            let btn = TabPillButton(
                frame: NSRect(x: innerPad + CGFloat(idx) * eachW, y: innerPad, width: eachW, height: 26),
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

        // 3. Summary Cards Strip (with smooth live Sparkline!)
        let cardH: CGFloat = 78
        let cardY = tabY - cardH - 10
        summaryContainer.frame = NSRect(x: pad, y: cardY, width: tabW, height: cardH)
        surfaceView.addSubview(summaryContainer)

        let gap: CGFloat = 10
        let leftW = floor((tabW - gap) * 0.56)
        let rightW = tabW - gap - leftW

        let leftCard = TintedCardView(frame: NSRect(x: 0, y: 0, width: leftW, height: cardH), cornerRadius: 12, alpha: 0.055)
        summaryContainer.addSubview(leftCard)

        leftCardTitle.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        leftCardTitle.textColor = .secondaryLabelColor
        leftCardTitle.frame = NSRect(x: 11, y: 58, width: leftW - 22, height: 14)
        leftCard.addSubview(leftCardTitle)

        leftCardValue.font = NSFont.monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        leftCardValue.textColor = .labelColor
        leftCardValue.lineBreakMode = .byTruncatingTail
        leftCardValue.frame = NSRect(x: 11, y: 39, width: leftW - 22, height: 18)
        leftCard.addSubview(leftCardValue)

        leftCardSub.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        leftCardSub.textColor = .secondaryLabelColor
        leftCardSub.lineBreakMode = .byTruncatingTail
        leftCardSub.frame = NSRect(x: 11, y: 24, width: leftW - 22, height: 14)
        leftCard.addSubview(leftCardSub)

        sparkline.frame = NSRect(x: 10, y: 4, width: leftW - 20, height: 20)
        leftCard.addSubview(sparkline)

        let rightCard = TintedCardView(frame: NSRect(x: leftW + gap, y: 0, width: rightW, height: cardH), cornerRadius: 12, alpha: 0.055)
        summaryContainer.addSubview(rightCard)

        rightCardTitle.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        rightCardTitle.textColor = .secondaryLabelColor
        rightCardTitle.frame = NSRect(x: 11, y: 58, width: rightW - 22, height: 14)
        rightCard.addSubview(rightCardTitle)

        rightCardValue.font = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        rightCardValue.textColor = .labelColor
        rightCardValue.lineBreakMode = .byTruncatingTail
        rightCardValue.frame = NSRect(x: 11, y: 34, width: rightW - 22, height: 21)
        rightCard.addSubview(rightCardValue)

        rightCardSub.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        rightCardSub.textColor = .secondaryLabelColor
        rightCardSub.lineBreakMode = .byTruncatingTail
        rightCardSub.frame = NSRect(x: 11, y: 12, width: rightW - 22, height: 16)
        rightCard.addSubview(rightCardSub)

        // Subtle divider above app list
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
        statusLeftLabel.frame = NSRect(x: pad, y: 10, width: 250, height: 15)
        surfaceView.addSubview(statusLeftLabel)

        statusRightLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        statusRightLabel.textColor = .tertiaryLabelColor
        statusRightLabel.alignment = .right
        statusRightLabel.frame = NSRect(x: panelWidth - pad - 165, y: 10, width: 165, height: 15)
        surfaceView.addSubview(statusRightLabel)
    }

    private func updateBadgeIcon() {
        if let sym = NSImage(systemSymbolName: "arrow.up.arrow.down.circle.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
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
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        applyLocalization()
        onPopupVisibilityChanged?(true)
        renderSnapshot()
    }

    @objc func closePopup() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        onPopupVisibilityChanged?(false)
    }

    @objc private func resetClicked() { onResetSession?() }
    @objc private func openSettingsClicked() { onOpenSettings?() }
    @objc private func widgetClicked() { onToggleWidget?() }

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
        widgetButton.toolTip = L10n.s(.widgetTooltip)
        resetButton.toolTip = L10n.s(.resetTooltip)
        settingsButton.toolTip = L10n.s(.settingsTooltip)
        closeButton.toolTip = L10n.s(.closeWindowTooltip)
        statusRightLabel.stringValue = L10n.s(.quickActionHint)
        updateTabTitles()
        if isVisible { renderSnapshot() }
    }

    private func updateTabTitles() {
        let blockedNum = AppNetworkBlocker.shared.blockedRecords().count
        let blockedTitle = blockedNum > 0 ? "\(L10n.s(.tabBlocked)) (\(blockedNum))" : L10n.s(.tabBlocked)
        let titles = [L10n.s(.tabNetwork), L10n.s(.tabCPU), L10n.s(.tabRAM), blockedTitle]
        for (idx, btn) in tabButtons.enumerated() where idx < titles.count {
            btn.setTabTitle(titles[idx])
        }
    }

    func updateElapsedClock() {
        guard isVisible else { return }
        let snap = sessionEngine.snapshot()
        timerPill.stringValue = SpeedFormatter.duration(Date().timeIntervalSince(snap.startTime))
    }

    func renderSnapshot() {
        guard isVisible else { return }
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
        summaryContainer.isHidden = false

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
            rightCardSub.stringValue = "↓ \(SpeedFormatter.dataSize(bytes: snap.sessionTotalDownBytes))  ↑ \(SpeedFormatter.dataSize(bytes: snap.sessionTotalUpBytes))"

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
            sparkline.values = snap.cpuSparkline

            rightCardTitle.stringValue = "\(L10n.s(.peak)) · \(scopeText)"
            rightCardValue.stringValue = String(format: "%.1f%%", snap.peakSystemCPUPercent)
            rightCardSub.stringValue = "\(L10n.s(.monitoring)) · \(elapsed)"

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

        case .ram:
            let pct = snap.systemRAMTotalBytes > 0
                ? (Double(snap.systemRAMUsedBytes) / Double(snap.systemRAMTotalBytes)) * 100.0
                : 0
            leftCardTitle.stringValue = L10n.s(.systemRAM)
            leftCardValue.stringValue = SpeedFormatter.dataSize(bytes: snap.systemRAMUsedBytes)
            leftCardSub.stringValue = "/ \(SpeedFormatter.dataSize(bytes: snap.systemRAMTotalBytes)) (\(String(format: "%.0f%%", pct)))"
            sparkline.strokeColor = .systemPurple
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

        case .blocked:
            let blocked = AppNetworkBlocker.shared.blockedRecords()
            leftCardTitle.stringValue = L10n.s(.tabBlocked)
            leftCardValue.stringValue = L10n.blockedCount(blocked.count)
            leftCardSub.stringValue = L10n.s(.blockedSandboxBadge)
            sparkline.strokeColor = .systemRed
            sparkline.values = [0, 0]

            rightCardTitle.stringValue = L10n.s(.sessionTotal)
            rightCardValue.stringValue = SpeedFormatter.dataSize(bytes: snap.sessionTotalDownBytes &+ snap.sessionTotalUpBytes)
            rightCardSub.stringValue = scopeText

            for rec in blocked {
                rowViews.append(BlockedAppRowView(width: rowWidth, record: rec) { [weak self] key in
                    self?.handleUnblock(key)
                })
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

    private func handleUnblock(_ key: String) {
        AppNetworkBlocker.shared.unblock(key: key) { [weak self] in
            self?.renderSnapshot()
        }
    }
}

// MARK: - Native Borderless Desktop Widget (Live Network + Sparkline + CPU + RAM)

final class DesktopWidgetController: NSObject, NSWindowDelegate {
    private let widgetW: CGFloat = 256
    private let widgetH: CGFloat = 144

    private let panel: FloatingBorderlessPanel
    private let surfaceView: NSVisualEffectView

    private let titleLabel = NSTextField(labelWithString: "MacNetspeed")
    private let downLabel = NSTextField(labelWithString: "↓ 0.00 Mbps")
    private let upLabel = NSTextField(labelWithString: "↑ 0.00 Mbps")
    private let totalLabel = NSTextField(labelWithString: "0 B")
    private let sparkline = SparklineView()
    private let cpuLabel = NSTextField(labelWithString: "CPU 0%")
    private let ramLabel = NSTextField(labelWithString: "RAM 0%")

    private var openBtn: HoverIconButton!
    private var closeBtn: HoverIconButton!

    var onOpenMonitor: (() -> Void)?
    var onCloseWidget: (() -> Void)?

    var isVisible: Bool { panel.isVisible }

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
        applyWindowLevel()
        buildLayout()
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

        // Speed readout + total
        downLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 14.5, weight: .bold)
        downLabel.textColor = .labelColor
        downLabel.frame = NSRect(x: pad, y: widgetH - 55, width: 135, height: 20)
        surfaceView.addSubview(downLabel)

        upLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        upLabel.textColor = .secondaryLabelColor
        upLabel.frame = NSRect(x: pad, y: widgetH - 72, width: 135, height: 16)
        surfaceView.addSubview(upLabel)

        totalLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        totalLabel.textColor = .secondaryLabelColor
        totalLabel.alignment = .right
        totalLabel.frame = NSRect(x: widgetW - pad - 92, y: widgetH - 53, width: 92, height: 16)
        surfaceView.addSubview(totalLabel)

        sparkline.strokeColor = .controlAccentColor
        sparkline.frame = NSRect(x: pad, y: 40, width: widgetW - pad * 2, height: 26)
        surfaceView.addSubview(sparkline)

        // Bottom uniform pills for CPU & RAM
        let pillW = (widgetW - pad * 2 - 8) / 2.0
        let cpuCard = TintedCardView(frame: NSRect(x: pad, y: 12, width: pillW, height: 22), cornerRadius: 7, alpha: 0.065)
        surfaceView.addSubview(cpuCard)
        cpuLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        cpuLabel.textColor = .systemOrange
        cpuLabel.alignment = .center
        cpuLabel.frame = NSRect(x: 4, y: 3, width: pillW - 8, height: 15)
        cpuCard.addSubview(cpuLabel)

        let ramCard = TintedCardView(frame: NSRect(x: pad + pillW + 8, y: 12, width: pillW, height: 22), cornerRadius: 7, alpha: 0.065)
        surfaceView.addSubview(ramCard)
        ramLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        ramLabel.textColor = .systemPurple
        ramLabel.alignment = .center
        ramLabel.frame = NSRect(x: 4, y: 3, width: pillW - 8, height: 15)
        ramCard.addSubview(ramLabel)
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

    func hide() {
        panel.orderOut(nil)
    }

    func update(
        downBps: Double,
        upBps: Double,
        totalBytes: UInt64,
        cpuPercent: Double,
        ramUsedBytes: UInt64,
        ramTotalBytes: UInt64,
        sparklinePoints: [Double]
    ) {
        guard panel.isVisible else { return }
        let unit = Settings.shared.unit
        downLabel.stringValue = "↓ \(SpeedFormatter.appRate(bytesPerSec: downBps, unit: unit))"
        upLabel.stringValue = "↑ \(SpeedFormatter.appRate(bytesPerSec: upBps, unit: unit))"
        totalLabel.stringValue = "\(L10n.s(.totalPrefix)): \(SpeedFormatter.dataSize(bytes: totalBytes))"
        sparkline.values = sparklinePoints
        cpuLabel.stringValue = String(format: "CPU %.0f%%", cpuPercent)
        let ramPct = ramTotalBytes > 0 ? (Double(ramUsedBytes) / Double(ramTotalBytes)) * 100.0 : 0
        ramLabel.stringValue = String(format: "RAM %.0f%%", ramPct)
    }

    func windowDidMove(_ notification: Notification) {
        Settings.shared.widgetOrigin = panel.frame.origin
    }

    @objc private func openClicked() { onOpenMonitor?() }
    @objc private func closeClicked() { onCloseWidget?() }
}

// MARK: - Borderless Unified Settings Window (All Options Consolidated)

final class SettingsWindowController: NSObject {
    private let winW: CGFloat = 432
    private let winH: CGFloat = 576

    private let panel: FloatingBorderlessPanel
    private let surfaceView: NSVisualEffectView
    private let titleLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let contentDoc = FlippedView()

    var onSettingsChanged: (() -> Void)?
    var onSamplingIntervalChanged: (() -> Void)?
    var onTrackingModeChanged: (() -> Void)?
    var onClearLogNow: (() -> Void)?
    var onWidgetSettingChanged: (() -> Void)?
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
        buildChrome()
        rebuildControls()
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
        titleLabel.frame = NSRect(x: pad + 24, y: headerY + 5, width: 260, height: 18)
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
        rebuildControls()
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrameOrigin(NSPoint(x: screen.midX - winW / 2, y: screen.midY - winH / 2))
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    @objc func closeSettings() {
        panel.orderOut(nil)
    }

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
        intervalSeg.frame = NSRect(x: 0, y: 0, width: 168, height: 22)

        let scopeSeg = NSSegmentedControl(
            labels: [L10n.s(.trackingSincePopup), L10n.s(.trackingSinceApp)],
            trackingMode: .selectOne,
            target: self,
            action: #selector(trackingModeChanged(_:))
        )
        scopeSeg.selectedSegment = (s.trackingMode == .sincePopupOpen) ? 0 : 1
        scopeSeg.controlSize = .small
        scopeSeg.frame = NSRect(x: 0, y: 0, width: 196, height: 22)

        let retentionContainer = NSView(frame: NSRect(x: 0, y: 0, width: 196, height: 24))
        let retentionPopup = NSPopUpButton(frame: NSRect(x: 0, y: 1, width: 118, height: 22), pullsDown: false)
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
            frame: NSRect(x: 122, y: 1, width: 74, height: 22),
            title: L10n.s(.clearLogNow),
            accent: .systemRed
        )
        clearBtn.target = self
        clearBtn.action = #selector(clearLogClicked)
        retentionContainer.addSubview(clearBtn)

        addCard(rows: [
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

        // Section 4: System
        addSectionHeader(L10n.s(.sectionSystem))
        let langPopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 156, height: 22), pullsDown: false)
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
            (L10n.s(.language), langPopup),
            (L10n.s(.launchAtLogin), loginSwitch)
        ])

        contentDoc.frame = NSRect(x: 0, y: 0, width: winW, height: max(scrollView.bounds.height, y + 8))
    }

    // MARK: - Setting Actions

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

    @objc private func clearLogClicked() {
        onClearLogNow?()
    }

    @objc private func toggleDesktopWidget(_ sender: NSSwitch) {
        Settings.shared.showDesktopWidget = (sender.state == .on)
        onWidgetSettingChanged?()
    }

    @objc private func togglePinWidget(_ sender: NSSwitch) {
        Settings.shared.pinDesktopWidgetOnTop = (sender.state == .on)
        onWidgetSettingChanged?()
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
