import Foundation
import CoreGraphics
import CoreText

/**
 * 100% Pure CPU 250x128 1-bit B&W Navigation Renderer using CGContext + CoreText.
 * ZERO GPU / Metal / MapView / UIKit rendering -> completely immune to iOS background GPU kills.
 *
 * Layout (250x128):
 * - Left half (128x128): Heading-up vector map, thin 1px secondary streets,
 *   thick 5.5px solid black route, black vehicle heading triangle at bottom-center.
 * - Vertical black divider at x = 128.
 * - Right half (122x128): Top-right HH:MM + pixel battery icon, large turn arrow,
 *   giant bold distance ("150m"), and concise Vietnamese label ("Rẽ phải").
 */
enum CpuMapRenderer {
    static let width = 250
    static let height = 128
    private static let splitX = 128

    struct RenderOutput {
        let gray8: [UInt8]
        let previewImage: CGImage?
    }

    static func render(state: NavFrameState) -> RenderOutput {
        var buffer = [UInt8](repeating: 255, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()

        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return RenderOutput(gray8: buffer, previewImage: nil)
        }

        // Flip to top-left origin for crisp geometry coordinates
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setAllowsAntialiasing(false)
        ctx.setShouldAntialias(false)
        ctx.setAllowsFontSmoothing(false)
        ctx.setShouldSmoothFonts(false)

        // Fill clean white background
        ctx.setFillColor(gray: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        drawLeftHeadingUpMap(ctx: ctx, state: state)
        drawDivider(ctx: ctx)
        drawRightTurnHud(ctx: ctx, state: state)

        // Strict hard 1-bit threshold pass (pure 0 or 255, zero gray pixels)
        for i in 0..<buffer.count {
            buffer[i] = buffer[i] >= 145 ? 255 : 0
        }

        let preview = makePreviewCGImage(from: buffer)
        return RenderOutput(gray8: buffer, previewImage: preview)
    }

    private static func makePreviewCGImage(from gray: [UInt8]) -> CGImage? {
        let data = Data(gray) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private static func drawDivider(ctx: CGContext) {
        ctx.setStrokeColor(gray: 0.0, alpha: 1.0)
        ctx.setLineWidth(2.0)
        ctx.move(to: CGPoint(x: CGFloat(splitX), y: 0))
        ctx.addLine(to: CGPoint(x: CGFloat(splitX), y: CGFloat(height)))
        ctx.strokePath()
    }

    private static func drawLeftHeadingUpMap(ctx: CGContext, state: NavFrameState) {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 6, width: splitX - 1, height: height - 12))

        let anchorPos = state.mapAnchorPos ?? state.currentPos
        let anchorBearing = state.mapAnchorBearing ?? state.bearingDeg
        let anchorDist = state.mapAnchorDistanceMeters ?? state.distanceToTurnMeters

        let originX = CGFloat(splitX) / 2.0 // 64
        let originY: CGFloat = 98.0
        // Zoom wide enough so the upcoming turn corner is ALWAYS clearly visible ahead!
        let lookaheadMeters = min(1400.0, max(260.0, Double(anchorDist) * 1.35))
        let scale: Double = 82.0 / lookaheadMeters

        let bearingRad = anchorBearing * .pi / 180.0
        let cosB = cos(bearingRad)
        let sinB = sin(bearingRad)
        let cosLat = cos(anchorPos.lat * .pi / 180.0)
        let mPerDegLat = 111132.92
        let mPerDegLng = 111412.84 * cosLat

        func worldToScreen(eastM: Double, northM: Double) -> CGPoint {
            let rx = eastM * cosB - northM * sinB
            let ry = eastM * sinB + northM * cosB
            return CGPoint(
                x: originX + CGFloat(rx * scale),
                y: originY - CGFloat(ry * scale)
            )
        }

        // Clean airy secondary street outlines scaled with zoom
        ctx.setStrokeColor(gray: 0.0, alpha: 1.0)
        ctx.setLineWidth(1.0)
        let gridSpacing = max(120.0, lookaheadMeters * 0.44)
        let roadWidth = gridSpacing * 0.11
        let offX = (anchorPos.lng * mPerDegLng).truncatingRemainder(dividingBy: gridSpacing)
        let offY = (anchorPos.lat * mPerDegLat).truncatingRemainder(dividingBy: gridSpacing)
        let spanM = lookaheadMeters * 1.6

        for gx in -3...3 {
            let east = Double(gx) * gridSpacing - offX
            let a = worldToScreen(eastM: east, northM: -spanM)
            let b = worldToScreen(eastM: east, northM: spanM)
            ctx.move(to: a); ctx.addLine(to: b)
            let a2 = worldToScreen(eastM: east + roadWidth, northM: -spanM)
            let b2 = worldToScreen(eastM: east + roadWidth, northM: spanM)
            ctx.move(to: a2); ctx.addLine(to: b2)
        }
        for gy in -2...4 {
            let north = Double(gy) * gridSpacing - offY
            let a = worldToScreen(eastM: -spanM, northM: north)
            let b = worldToScreen(eastM: spanM, northM: north)
            ctx.move(to: a); ctx.addLine(to: b)
            let a2 = worldToScreen(eastM: -spanM, northM: north + roadWidth)
            let b2 = worldToScreen(eastM: spanM, northM: north + roadWidth)
            ctx.move(to: a2); ctx.addLine(to: b2)
        }
        ctx.strokePath()

        // Primary route path anchored to frozen map pose
        let path = CGMutablePath()
        if state.routePolyline.count >= 2 {
            for (idx, pt) in state.routePolyline.enumerated() {
                let eastM = (pt.lng - anchorPos.lng) * mPerDegLng
                let northM = (pt.lat - anchorPos.lat) * mPerDegLat
                let sp = worldToScreen(eastM: eastM, northM: northM)
                if idx == 0 { path.move(to: sp) } else { path.addLine(to: sp) }
            }
        } else {
            path.move(to: CGPoint(x: originX, y: CGFloat(height)))
            path.addLine(to: CGPoint(x: originX, y: 46))
            if state.maneuver.contains("LEFT") {
                path.addLine(to: CGPoint(x: 8, y: 46))
            } else if state.maneuver.contains("RIGHT") {
                path.addLine(to: CGPoint(x: CGFloat(splitX), y: 46))
            } else {
                path.addLine(to: CGPoint(x: originX, y: 0))
            }
        }

        // White casing + thick black primary route line (5.5px)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(gray: 1.0, alpha: 1.0)
        ctx.setLineWidth(9.0)
        ctx.addPath(path)
        ctx.strokePath()

        ctx.setStrokeColor(gray: 0.0, alpha: 1.0)
        ctx.setLineWidth(5.5)
        ctx.addPath(path)
        ctx.strokePath()

        // Vehicle heading triangle with crisp white halo
        ctx.setFillColor(gray: 1.0, alpha: 1.0)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: originX, y: originY - 14))
        ctx.addLine(to: CGPoint(x: originX - 10, y: originY + 10))
        ctx.addLine(to: CGPoint(x: originX, y: originY + 5))
        ctx.addLine(to: CGPoint(x: originX + 10, y: originY + 10))
        ctx.closePath()
        ctx.fillPath()

        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: originX, y: originY - 11))
        ctx.addLine(to: CGPoint(x: originX - 7.5, y: originY + 7.5))
        ctx.addLine(to: CGPoint(x: originX, y: originY + 3.5))
        ctx.addLine(to: CGPoint(x: originX + 7.5, y: originY + 7.5))
        ctx.closePath()
        ctx.fillPath()

        ctx.restoreGState()
    }

    private static func drawRightTurnHud(ctx: CGContext, state: NavFrameState) {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: splitX + 2, y: 0, width: width - splitX - 2, height: height))
        let rightCenterX = CGFloat(splitX) + CGFloat(width - splitX) / 2.0 // 189

        // Safe 6px top/bottom bezel margins for physical 250x122 glass inside 250x128 RAM
        // 1. Top-right status bar: HH:MM + pixel battery icon
        drawText(ctx: ctx, text: state.timeText, x: CGFloat(width) - 24, y: 17, fontSize: 10.5, bold: true, align: .right)

        let bx = CGFloat(width) - 20
        let by: CGFloat = 9
        ctx.setStrokeColor(gray: 0.0, alpha: 1.0)
        ctx.setLineWidth(1.2)
        ctx.stroke(CGRect(x: bx, y: by, width: 14, height: 8))
        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.fill(CGRect(x: bx + 14, y: by + 2, width: 2.5, height: 4))
        let fillW = max(1.0, 11.0 * CGFloat(min(max(state.batteryPercent, 0), 100)) / 100.0)
        ctx.fill(CGRect(x: bx + 1.5, y: by + 1.5, width: fillW, height: 5))

        // 2. Large crisp vector turn arrow
        drawManeuverIcon(ctx: ctx, cx: rightCenterX, cy: 45, maneuver: state.maneuver, shortLabel: state.shortLabel)

        // 3. Giant bold distance
        let distText = state.offRoute ? "LỆCH" : GeoMath.formatDistanceCompact(state.distanceToTurnMeters)
        drawText(
            ctx: ctx,
            text: distText,
            x: rightCenterX,
            y: 95,
            fontSize: distText.count >= 6 ? 22.5 : 26.5,
            bold: true,
            align: .center
        )

        // 4. Short Vietnamese instruction label
        let rawLabel = state.offRoute ? "Tìm lại đường" : state.shortLabel
        let label = rawLabel.count > 16 ? String(rawLabel.prefix(15)) + "…" : rawLabel
        drawText(ctx: ctx, text: label, x: rightCenterX, y: 115, fontSize: 13.0, bold: true, align: .center)
        ctx.restoreGState()
    }

    private enum TextAlign { case left, center, right }

    private static func drawText(
        ctx: CGContext,
        text: String,
        x: CGFloat,
        y: CGFloat,
        fontSize: CGFloat,
        bold: Bool,
        align: TextAlign
    ) {
        let fontName = (bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString
        let font = CTFontCreateWithName(fontName, fontSize, nil)
        let color = CGColor(gray: 0.0, alpha: 1.0)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, [])

        var drawX = x
        if align == .center {
            drawX -= bounds.width / 2.0
        } else if align == .right {
            drawX -= bounds.width
        }

        ctx.saveGState()
        // Flip text matrix back because our CTM is top-down
        ctx.textMatrix = CGAffineTransform(scaleX: 1.0, y: -1.0)
        ctx.textPosition = CGPoint(x: drawX, y: y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func drawManeuverIcon(
        ctx: CGContext,
        cx: CGFloat,
        cy: CGFloat,
        maneuver: String,
        shortLabel: String
    ) {
        let m = maneuver.uppercased()
        ctx.saveGState()
        ctx.setStrokeColor(gray: 0.0, alpha: 1.0)
        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.setLineWidth(6.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        func drawHead(tipX: CGFloat, tipY: CGFloat, angleDeg: CGFloat) {
            ctx.saveGState()
            ctx.translateBy(x: tipX, y: tipY)
            ctx.rotate(by: angleDeg * .pi / 180.0)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 0, y: 0))
            ctx.addLine(to: CGPoint(x: -13, y: -9))
            ctx.addLine(to: CGPoint(x: -13, y: 9))
            ctx.closePath()
            ctx.fillPath()
            ctx.restoreGState()
        }

        if m == "ARRIVE" {
            ctx.fillEllipse(in: CGRect(x: cx - 12, y: cy - 18, width: 24, height: 24))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx - 11, y: cy - 2))
            ctx.addLine(to: CGPoint(x: cx, y: cy + 18))
            ctx.addLine(to: CGPoint(x: cx + 11, y: cy - 2))
            ctx.closePath()
            ctx.fillPath()
            ctx.setFillColor(gray: 1.0, alpha: 1.0)
            ctx.fillEllipse(in: CGRect(x: cx - 4.5, y: cy - 10.5, width: 9, height: 9))
        } else if m.hasPrefix("ROUNDABOUT") {
            ctx.setLineWidth(5.0)
            ctx.strokeEllipse(in: CGRect(x: cx - 11, y: cy - 13, width: 22, height: 22))
            ctx.move(to: CGPoint(x: cx, y: cy + 19))
            ctx.addLine(to: CGPoint(x: cx, y: cy + 9))
            ctx.move(to: CGPoint(x: cx - 8, y: cy - 10))
            ctx.addLine(to: CGPoint(x: cx - 16, y: cy - 18))
            ctx.strokePath()
            drawHead(tipX: cx - 20, tipY: cy - 22, angleDeg: -135)
            let digits = shortLabel.filter { $0.isNumber }
            drawText(ctx: ctx, text: digits.isEmpty ? "2" : digits, x: cx, y: cy + 2, fontSize: 12, bold: true, align: .center)
        } else if m.hasPrefix("UTURN") {
            let sign: CGFloat = m.contains("RIGHT") ? -1.0 : 1.0
            ctx.move(to: CGPoint(x: cx + 10 * sign, y: cy + 18))
            ctx.addLine(to: CGPoint(x: cx + 10 * sign, y: cy - 5))
            ctx.addQuadCurve(to: CGPoint(x: cx, y: cy - 18), control: CGPoint(x: cx + 10 * sign, y: cy - 18))
            ctx.addQuadCurve(to: CGPoint(x: cx - 10 * sign, y: cy - 5), control: CGPoint(x: cx - 10 * sign, y: cy - 18))
            ctx.addLine(to: CGPoint(x: cx - 10 * sign, y: cy + 8))
            ctx.strokePath()
            drawHead(tipX: cx - 10 * sign, tipY: cy + 17, angleDeg: 90)
        } else if m.contains("SHARP_LEFT") {
            ctx.move(to: CGPoint(x: cx + 11, y: cy + 18))
            ctx.addLine(to: CGPoint(x: cx + 11, y: cy - 11))
            ctx.addLine(to: CGPoint(x: cx - 10, y: cy + 6))
            ctx.strokePath()
            drawHead(tipX: cx - 17, tipY: cy + 12, angleDeg: 140)
        } else if m.contains("SHARP_RIGHT") {
            ctx.move(to: CGPoint(x: cx - 11, y: cy + 18))
            ctx.addLine(to: CGPoint(x: cx - 11, y: cy - 11))
            ctx.addLine(to: CGPoint(x: cx + 10, y: cy + 6))
            ctx.strokePath()
            drawHead(tipX: cx + 17, tipY: cy + 12, angleDeg: 40)
        } else if m.contains("LEFT") {
            ctx.move(to: CGPoint(x: cx + 9, y: cy + 18))
            ctx.addLine(to: CGPoint(x: cx + 9, y: cy - 2))
            ctx.addQuadCurve(to: CGPoint(x: cx, y: cy - 11), control: CGPoint(x: cx + 9, y: cy - 11))
            ctx.addLine(to: CGPoint(x: cx - 12, y: cy - 11))
            ctx.strokePath()
            drawHead(tipX: cx - 21, tipY: cy - 11, angleDeg: 180)
        } else if m.contains("RIGHT") {
            ctx.move(to: CGPoint(x: cx - 9, y: cy + 18))
            ctx.addLine(to: CGPoint(x: cx - 9, y: cy - 2))
            ctx.addQuadCurve(to: CGPoint(x: cx, y: cy - 11), control: CGPoint(x: cx - 9, y: cy - 11))
            ctx.addLine(to: CGPoint(x: cx + 12, y: cy - 11))
            ctx.strokePath()
            drawHead(tipX: cx + 21, tipY: cy - 11, angleDeg: 0)
        } else {
            ctx.move(to: CGPoint(x: cx, y: cy + 18))
            ctx.addLine(to: CGPoint(x: cx, y: cy - 10))
            ctx.strokePath()
            drawHead(tipX: cx, tipY: cy - 20, angleDeg: -90)
        }

        ctx.restoreGState()
    }
}
