import Foundation
import CoreGraphics
import UIKit

enum CpuMapRenderer {
    static let width = 250
    static let height = 128
    private static let splitX = 100

    static func render(state: NavFrameState) -> (cgImage: CGImage, rgbaBytes: [UInt8]) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 255, count: width * height * 4)

        rgba.withUnsafeMutableBytes { rawBuf in
            guard let ctx = CGContext(
                data: rawBuf.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }

            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)
            ctx.setAllowsAntialiasing(false)
            ctx.setShouldAntialias(false)

            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

            drawLeftHeadingUpMap(ctx: ctx, state: state)
            drawDivider(ctx: ctx)
            drawRightTurnHud(ctx: ctx, state: state)
        }

        for i in stride(from: 0, to: rgba.count, by: 4) {
            let r = Int(rgba[i])
            let g = Int(rgba[i + 1])
            let b = Int(rgba[i + 2])
            let lum = (r * 77 + g * 150 + b * 29) >> 8
            let v: UInt8 = lum >= 145 ? 255 : 0
            rgba[i] = v
            rgba[i + 1] = v
            rgba[i + 2] = v
            rgba[i + 3] = 255
        }

        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
        return (cgImage, rgba)
    }

    private static func drawDivider(ctx: CGContext) {
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: splitX, y: 0))
        ctx.addLine(to: CGPoint(x: splitX, y: height))
        ctx.strokePath()
    }

    private static func drawLeftHeadingUpMap(ctx: CGContext, state: NavFrameState) {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 4, width: splitX - 1, height: height - 8))

        let anchorPos = state.mapAnchorPos ?? state.currentPos
        let anchorBearing = state.mapAnchorBearing ?? state.bearingDeg

        let originX: CGFloat = CGFloat(splitX) / 2.0
        let originY: CGFloat = 98.0
        let lookahead = Double(min(max(state.minimapRadiusMeters, 100), 5000))
        let scale = 88.0 / lookahead

        let bRad = anchorBearing * .pi / 180.0
        let cosB = cos(bRad)
        let sinB = sin(bRad)
        let cosLat = cos(anchorPos.lat * .pi / 180.0)
        let mPerDegLat = 111132.92
        let mPerDegLng = 111412.84 * cosLat

        func worldToScreen(eastM: Double, northM: Double) -> CGPoint {
            let rx = eastM * cosB - northM * sinB
            let ry = eastM * sinB + northM * cosB
            return CGPoint(x: originX + CGFloat(rx * scale), y: originY - CGFloat(ry * scale))
        }

        if !state.nearbyRoads.isEmpty {
            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(0.85)
            ctx.setLineCap(.butt)
            ctx.setLineJoin(.bevel)
            for road in state.nearbyRoads where road.count >= 2 {
                let path = CGMutablePath()
                var minX = CGFloat.greatestFiniteMagnitude
                var maxX = -CGFloat.greatestFiniteMagnitude
                var minY = CGFloat.greatestFiniteMagnitude
                var maxY = -CGFloat.greatestFiniteMagnitude
                for (i, pt) in road.enumerated() {
                    let s = worldToScreen(
                        eastM: (pt.lng - anchorPos.lng) * mPerDegLng,
                        northM: (pt.lat - anchorPos.lat) * mPerDegLat
                    )
                    if s.x < minX { minX = s.x }
                    if s.x > maxX { maxX = s.x }
                    if s.y < minY { minY = s.y }
                    if s.y > maxY { maxY = s.y }
                    if i == 0 { path.move(to: s) } else { path.addLine(to: s) }
                }
                if maxX >= -8 && minX <= CGFloat(splitX) + 8 && maxY >= -8 && minY <= CGFloat(height) + 8 {
                    ctx.addPath(path)
                    ctx.strokePath()
                }
            }
        }

        if state.routePolyline.count >= 2 {
            let routePath = CGMutablePath()
            for (i, pt) in state.routePolyline.enumerated() {
                let s = worldToScreen(
                    eastM: (pt.lng - anchorPos.lng) * mPerDegLng,
                    northM: (pt.lat - anchorPos.lat) * mPerDegLat
                )
                if i == 0 { routePath.move(to: s) } else { routePath.addLine(to: s) }
            }
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor(UIColor.white.cgColor)
            ctx.setLineWidth(9)
            ctx.addPath(routePath)
            ctx.strokePath()

            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(5.5)
            ctx.addPath(routePath)
            ctx.strokePath()
        }

        let rawCar = worldToScreen(
            eastM: (state.currentPos.lng - anchorPos.lng) * mPerDegLng,
            northM: (state.currentPos.lat - anchorPos.lat) * mPerDegLat
        )
        let carX = min(max(rawCar.x, 14), CGFloat(splitX - 14))
        let carY = min(max(rawCar.y, 16), CGFloat(height - 14))
        let relDeg = ((state.bearingDeg - anchorBearing + 540.0).truncatingRemainder(dividingBy: 360.0)) - 180.0

        ctx.saveGState()
        ctx.translateBy(x: carX, y: carY)
        ctx.rotate(by: CGFloat(relDeg * .pi / 180.0))
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: -13))
        ctx.addLine(to: CGPoint(x: -9.5, y: 9.5))
        ctx.addLine(to: CGPoint(x: 0, y: 4.5))
        ctx.addLine(to: CGPoint(x: 9.5, y: 9.5))
        ctx.closePath()
        ctx.fillPath()

        ctx.setFillColor(UIColor.black.cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: -10))
        ctx.addLine(to: CGPoint(x: -7, y: 7))
        ctx.addLine(to: CGPoint(x: 0, y: 3.2))
        ctx.addLine(to: CGPoint(x: 7, y: 7))
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()

        let boxCx = CGFloat(splitX) / 2.0
        let boxCy: CGFloat = 70.0
        let halfW = CGFloat(splitX) / 2.0 - 10.0
        let halfH: CGFloat = 44.0
        for (lbl, worldDeg) in [("B", 0.0), ("Đ", 90.0), ("N", 180.0), ("T", 270.0)] {
            let relRad = (worldDeg - anchorBearing) * .pi / 180.0
            let dx = sin(relRad)
            let dy = -cos(relRad)
            let sc = min(abs(dx) > 1e-4 ? Double(halfW) / abs(dx) : 1e6, abs(dy) > 1e-4 ? Double(halfH) / abs(dy) : 1e6)
            let lx = boxCx + CGFloat(dx * sc)
            let ly = boxCy + CGFloat(dy * sc)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: lx - 6, y: ly - 6, width: 12, height: 12))
            drawText(ctx: ctx, text: lbl, x: lx, y: ly - 5.5, size: 9.5, weight: .bold, align: .center)
        }

        // Seamless clock & battery directly over minimap (no divider bar)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 2, y: 5, width: 38, height: 13))
        drawText(ctx: ctx, text: state.timeText, x: 4, y: 6, size: 10, weight: .bold, align: .left, mono: true)

        let bat = min(max(state.batteryPercent, 0), 100)
        let batText = "\(bat)%"
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: CGFloat(splitX - 48), y: 5, width: 46, height: 13))
        drawText(ctx: ctx, text: batText, x: CGFloat(splitX - 4), y: 6, size: 9.5, weight: .bold, align: .right)

        let bx = CGFloat(splitX - 45)
        let by: CGFloat = 8
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(1.2)
        ctx.stroke(CGRect(x: bx, y: by, width: 13, height: 7.5))
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: bx + 13, y: by + 2, width: 2, height: 3.5))
        let fillW = CGFloat(bat) / 100.0 * 9.5
        if fillW > 0.5 {
            ctx.fill(CGRect(x: bx + 1.8, y: by + 1.8, width: fillW, height: 4.0))
        }

        ctx.restoreGState()
    }


    // Open-aperture 8x14 pixel digits for 2-digit speed limits (unmistakable 5 vs 8 on 1-bit E-Ink)
    private static let speedDigits8x14: [Character: [UInt8]] = [
        "0": [0x3C,0x7E,0xE7,0xC3,0xC3,0xC3,0xC3,0xC3,0xC3,0xC3,0xC3,0xE7,0x7E,0x3C],
        "1": [0x18,0x38,0x78,0xF8,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x18,0x7E,0x7E],
        "2": [0x7E,0xFF,0xC3,0x03,0x03,0x06,0x1C,0x38,0x70,0xE0,0xC0,0xC0,0xFF,0xFF],
        "3": [0x7E,0xFF,0x03,0x03,0x03,0x06,0x3C,0x3C,0x06,0x03,0x03,0x03,0xFF,0x7E],
        "4": [0x0E,0x1E,0x36,0x66,0xC6,0xC6,0xC6,0xFF,0xFF,0x06,0x06,0x06,0x06,0x06],
        "5": [0xFF,0xFF,0xC0,0xC0,0xC0,0xFE,0xFF,0x03,0x03,0x03,0x03,0x03,0xFF,0xFE],
        "6": [0x3E,0x7E,0xC0,0xC0,0xC0,0xFE,0xFF,0xC3,0xC3,0xC3,0xC3,0xC3,0xFF,0x7E],
        "7": [0xFF,0xFF,0x03,0x06,0x06,0x0C,0x0C,0x18,0x18,0x30,0x30,0x30,0x30,0x30],
        "8": [0x7E,0xFF,0xC3,0xC3,0xC3,0xE7,0x7E,0x7E,0xE7,0xC3,0xC3,0xC3,0xFF,0x7E],
        "9": [0x7E,0xFF,0xC3,0xC3,0xC3,0xC3,0xFF,0x7F,0x03,0x03,0x03,0x03,0xFE,0x7C],
    ]

    // Crisp 5x11 pixel digits for 3-digit speed limits (100..120)
    private static let speedDigits5x11: [Character: [UInt8]] = [
        "0": [0x0E,0x1F,0x11,0x11,0x11,0x11,0x11,0x11,0x11,0x1F,0x0E],
        "1": [0x04,0x0C,0x1C,0x04,0x04,0x04,0x04,0x04,0x04,0x1F,0x1F],
        "2": [0x1E,0x1F,0x01,0x01,0x02,0x0E,0x18,0x10,0x10,0x1F,0x1F],
        "3": [0x1E,0x1F,0x01,0x01,0x0E,0x0E,0x01,0x01,0x01,0x1F,0x1E],
        "4": [0x03,0x07,0x0B,0x13,0x13,0x1F,0x1F,0x03,0x03,0x03,0x03],
        "5": [0x1F,0x1F,0x10,0x10,0x1E,0x1F,0x01,0x01,0x01,0x1F,0x1E],
        "6": [0x0F,0x1F,0x10,0x10,0x1E,0x1F,0x11,0x11,0x11,0x1F,0x0E],
        "7": [0x1F,0x1F,0x01,0x02,0x02,0x04,0x04,0x08,0x08,0x08,0x08],
        "8": [0x0E,0x1F,0x11,0x11,0x0E,0x0E,0x11,0x11,0x11,0x1F,0x0E],
        "9": [0x0E,0x1F,0x11,0x11,0x1F,0x0F,0x01,0x01,0x01,0x1E,0x1C],
    ]

    private static func drawSpeedLimitDigits(ctx: CGContext, text: String, cx: CGFloat, cy: CGFloat, white: Bool) {
        let chars = Array(text)
        let isThree = chars.count >= 3
        let w = isThree ? 5 : 8
        let h = isThree ? 11 : 14
        let gap = isThree ? 1 : 2
        let totalW = chars.count * w + max(0, chars.count - 1) * gap
        let startX = Int((cx - CGFloat(totalW) / 2.0).rounded())
        let startY = Int((cy - CGFloat(h) / 2.0).rounded())
        ctx.setFillColor(white ? UIColor.white.cgColor : UIColor.black.cgColor)
        for (idx, ch) in chars.enumerated() {
            let rows = isThree ? (speedDigits5x11[ch] ?? []) : (speedDigits8x14[ch] ?? [])
            let ox = startX + idx * (w + gap)
            let topBit = w - 1
            for (ry, bits) in rows.enumerated() {
                for col in 0..<w {
                    if (bits & (1 << (topBit - col))) != 0 {
                        ctx.fill(CGRect(x: ox + col, y: startY + ry, width: 1, height: 1))
                    }
                }
            }
        }
    }

    private static func drawRoadSignBadgesBw(ctx: CGContext, state: NavFrameState) {
        let lim = state.speedLimitKmh
        let nextLim = state.nextSpeedLimitKmh
        let nextDist = state.nextSpeedLimitDistanceMeters
        let inRes = state.inResidentialZone
        let camDist = state.nextCameraDistanceMeters
        if lim == nil && nextLim == nil && !inRes && (camDist ?? 0) <= 0 { return }

        // Left column of right HUD: Current speed limit (thin 1px ring + crisp open-aperture pixel digits) + R.420 (below)
        let leftCx = CGFloat(splitX) + 18.0 // 118.0
        if let lim = lim {
            let cy: CGFloat = 18.0
            let overspeed = state.speedKmh > lim
            ctx.saveGState()
            ctx.setShouldAntialias(false)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: leftCx - 14.5, y: cy - 14.5, width: 29.0, height: 29.0))
            if overspeed {
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fillEllipse(in: CGRect(x: leftCx - 13.5, y: cy - 13.5, width: 27.0, height: 27.0))
            } else {
                ctx.setStrokeColor(UIColor.black.cgColor)
                ctx.setLineWidth(0.9)
                ctx.strokeEllipse(in: CGRect(x: leftCx - 13.5, y: cy - 13.5, width: 27.0, height: 27.0))
            }
            drawSpeedLimitDigits(ctx: ctx, text: "\(lim)", cx: leftCx, cy: cy, white: overspeed)
            ctx.restoreGState()
        }

        if inRes {
            let w: CGFloat = 22.0
            let h: CGFloat = 18.0
            let left = leftCx - w / 2.0
            let top: CGFloat = (lim != nil) ? 35.0 : 10.0
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: left - 1.5, y: top - 1.5, width: w + 3.0, height: h + 3.0))
            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(1.3)
            ctx.stroke(CGRect(x: left, y: top, width: w, height: h))

            ctx.setFillColor(UIColor.black.cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: left + 2.2, y: top + 10.5))
            ctx.addLine(to: CGPoint(x: left + 5.6, y: top + 6.8))
            ctx.addLine(to: CGPoint(x: left + 9.0, y: top + 10.5))
            ctx.closePath()
            ctx.fillPath()
            ctx.fill(CGRect(x: left + 3.2, y: top + 10.5, width: 4.8, height: 5.3))
            ctx.fill(CGRect(x: left + 9.0, y: top + 4.5, width: 5.2, height: 11.3))
            ctx.fill(CGRect(x: left + 15.0, y: top + 8.0, width: 4.4, height: 7.8))
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: left + 10.6, y: top + 6.5, width: 2.0, height: 1.8))
            ctx.fill(CGRect(x: left + 10.6, y: top + 10.0, width: 2.0, height: 1.8))
            ctx.fill(CGRect(x: left + 16.4, y: top + 10.0, width: 1.6, height: 1.6))
        }

        // Right column of right HUD: Next speed limit (thin 1px ring + crisp pixel digits) + distance below
        let rightCx = CGFloat(width) - 18.0 // 232.0
        let hasNextLim = (nextLim != nil && (nextDist ?? 0) > 0)
        if let nextLim = nextLim, let nextDist = nextDist, nextDist > 0 {
            let cy: CGFloat = 18.0
            ctx.saveGState()
            ctx.setShouldAntialias(false)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: rightCx - 14.5, y: cy - 14.5, width: 29.0, height: 29.0))
            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(0.9)
            ctx.strokeEllipse(in: CGRect(x: rightCx - 13.5, y: cy - 13.5, width: 27.0, height: 27.0))
            drawSpeedLimitDigits(ctx: ctx, text: "\(nextLim)", cx: rightCx, cy: cy, white: false)
            ctx.restoreGState()

            let distStr = GeoMath.formatDistanceCompact(nextDist)
            drawText(ctx: ctx, text: distStr, x: rightCx, y: 34.0, size: 11.0, weight: .bold, align: .center)
        }

        // Borderless camera icon + distance below (right column)
        if let camDist = camDist, camDist > 0 {
            let camTop: CGFloat = hasNextLim ? 50.0 : 8.0
            let bodyRect = CGRect(x: rightCx - 8.5, y: camTop, width: 13.0, height: 10.5)
            ctx.saveGState()
            ctx.setShouldAntialias(false)
            ctx.setFillColor(UIColor.black.cgColor)
            let bodyPath = UIBezierPath(roundedRect: bodyRect, cornerRadius: 1.8)
            ctx.addPath(bodyPath.cgPath)
            ctx.fillPath()
            ctx.beginPath()
            ctx.move(to: CGPoint(x: bodyRect.maxX, y: camTop + 3.2))
            ctx.addLine(to: CGPoint(x: rightCx + 8.8, y: camTop + 1.0))
            ctx.addLine(to: CGPoint(x: rightCx + 8.8, y: bodyRect.maxY - 1.0))
            ctx.addLine(to: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY - 3.2))
            ctx.closePath()
            ctx.fillPath()
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: bodyRect.minX + 3.9, y: camTop + 3.1, width: 4.2, height: 4.2))
            ctx.restoreGState()

            let camStr = GeoMath.formatDistanceCompact(camDist)
            drawText(ctx: ctx, text: camStr, x: rightCx, y: bodyRect.maxY + 1.0, size: 10.5, weight: .bold, align: .center)
        }
    }

    private static func drawRightTurnHud(ctx: CGContext, state: NavFrameState) {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: splitX + 2, y: 0, width: width - splitX - 2, height: height))
        let rightCenterX = CGFloat(splitX) + CGFloat(width - splitX) / 2.0
        let maxW = CGFloat(width - splitX - 8)

        let isArrived = !state.offRoute &&
            state.maneuver.uppercased() == "ARRIVE" &&
            state.distanceToTurnMeters <= 35 &&
            state.remainingTotalMeters <= 35

        if isArrived {
            drawArrivalSummary(ctx: ctx, state: state, rightCenterX: rightCenterX)
            ctx.restoreGState()
            return
        }

        let hasStreet = !state.offRoute && !state.streetName.trimmingCharacters(in: .whitespaces).isEmpty
        let hasFooter = !state.offRoute && (state.remainingTotalMeters > 0 || !state.etaText.isEmpty)

        drawManeuverIcon(ctx: ctx, cx: rightCenterX, cy: (hasStreet && hasFooter) ? 21 : 26, maneuver: state.maneuver, shortLabel: state.shortLabel)
        drawRoadSignBadgesBw(ctx: ctx, state: state)

        let distText = state.offRoute ? "LỆCH" : GeoMath.formatDistanceCompact(state.distanceToTurnMeters)
        let distSize = fitFontSize(distText, maxW: maxW, maxSize: 33.0, minSize: 21.0)
        let baseDistY: CGFloat = (hasStreet && hasFooter) ? 35 : ((hasStreet || hasFooter) ? 44 : 54)
        let distY = baseDistY + (33.0 - distSize) * 0.45
        drawText(ctx: ctx, text: distText, x: rightCenterX, y: distY, size: distSize, weight: .bold, align: .center)

        // Direction label kept compact since arrow already shows turn direction
        let label = state.offRoute ? "Tìm lại đường" : state.shortLabel
        let labelSize = fitFontSize(label, maxW: maxW, maxSize: 13.5, minSize: 10.5)
        let labelY: CGFloat = (hasStreet && hasFooter) ? 68 : ((hasStreet || hasFooter) ? 79 : 92)
        drawText(ctx: ctx, text: trimToWidth(label, size: labelSize, maxW: maxW), x: rightCenterX, y: labelY, size: labelSize, weight: .bold, align: .center)

        if hasStreet {
            let streetText = state.streetName.trimmingCharacters(in: .whitespacesAndNewlines)
            let streetSize = fitFontSize(streetText, maxW: maxW, maxSize: 18.5, minSize: 11.5)
            let baseStreetY: CGFloat = hasFooter ? 83 : 98
            let streetY = baseStreetY + (18.5 - streetSize) * 0.4
            drawText(ctx: ctx, text: trimToWidth(streetText, size: streetSize, maxW: maxW), x: rightCenterX, y: streetY, size: streetSize, weight: .bold, align: .center)
        }

        if hasFooter {
            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(1)
            ctx.move(to: CGPoint(x: splitX + 6, y: 104))
            ctx.addLine(to: CGPoint(x: width - 6, y: 104))
            ctx.strokePath()
            let remStr = state.remainingTotalMeters > 0 ? GeoMath.formatDistanceCompact(state.remainingTotalMeters) : ""
            let footer = (!remStr.isEmpty && !state.etaText.isEmpty) ? "\(remStr) · \(state.etaText)" : (remStr.isEmpty ? state.etaText : remStr)
            let footSize = fitFontSize(footer, maxW: maxW, maxSize: 14.5, minSize: 10.5, mono: true)
            let footY: CGFloat = 107.0 + (14.5 - footSize) * 0.4
            drawText(ctx: ctx, text: trimToWidth(footer, size: footSize, maxW: maxW, mono: true), x: rightCenterX, y: footY, size: footSize, weight: .bold, align: .center, mono: true)
        }

        ctx.restoreGState()
    }

    private static func drawManeuverIcon(ctx: CGContext, cx: CGFloat, cy: CGFloat, maneuver: String, shortLabel: String) {
        let m = maneuver.uppercased()
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.setLineWidth(6)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch m {
        case "TURN_RIGHT", "TURN_SHARP_RIGHT":
            ctx.move(to: CGPoint(x: cx - 7, y: cy + 16))
            ctx.addLine(to: CGPoint(x: cx - 7, y: cy - 3))
            ctx.addQuadCurve(to: CGPoint(x: cx + 2, y: cy - 11), control: CGPoint(x: cx - 7, y: cy - 11))
            ctx.addLine(to: CGPoint(x: cx + 11, y: cy - 11))
            ctx.strokePath()
            drawArrowHead(ctx: ctx, tipX: cx + 18, tipY: cy - 11, dirX: 1, dirY: 0)
        case "TURN_LEFT", "TURN_SHARP_LEFT":
            ctx.move(to: CGPoint(x: cx + 7, y: cy + 16))
            ctx.addLine(to: CGPoint(x: cx + 7, y: cy - 3))
            ctx.addQuadCurve(to: CGPoint(x: cx - 2, y: cy - 11), control: CGPoint(x: cx + 7, y: cy - 11))
            ctx.addLine(to: CGPoint(x: cx - 11, y: cy - 11))
            ctx.strokePath()
            drawArrowHead(ctx: ctx, tipX: cx - 18, tipY: cy - 11, dirX: -1, dirY: 0)
        case "TURN_SLIGHT_RIGHT", "FORK_RIGHT", "RAMP_RIGHT":
            ctx.move(to: CGPoint(x: cx - 7, y: cy + 16))
            ctx.addLine(to: CGPoint(x: cx - 7, y: cy + 2))
            ctx.addLine(to: CGPoint(x: cx + 9, y: cy - 12))
            ctx.strokePath()
            drawArrowHead(ctx: ctx, tipX: cx + 15, tipY: cy - 17, dirX: 0.72, dirY: -0.69)
        case "TURN_SLIGHT_LEFT", "FORK_LEFT", "RAMP_LEFT":
            ctx.move(to: CGPoint(x: cx + 7, y: cy + 16))
            ctx.addLine(to: CGPoint(x: cx + 7, y: cy + 2))
            ctx.addLine(to: CGPoint(x: cx - 9, y: cy - 12))
            ctx.strokePath()
            drawArrowHead(ctx: ctx, tipX: cx - 15, tipY: cy - 17, dirX: -0.72, dirY: -0.69)
        case "UTURN_LEFT", "UTURN_RIGHT":
            let s: CGFloat = (m == "UTURN_RIGHT") ? 1 : -1
            ctx.move(to: CGPoint(x: cx - 8 * s, y: cy + 16))
            ctx.addLine(to: CGPoint(x: cx - 8 * s, y: cy - 4))
            ctx.addQuadCurve(to: CGPoint(x: cx + 8 * s, y: cy - 4), control: CGPoint(x: cx, y: cy - 18))
            ctx.addLine(to: CGPoint(x: cx + 8 * s, y: cy + 8))
            ctx.strokePath()
            drawArrowHead(ctx: ctx, tipX: cx + 8 * s, tipY: cy + 15, dirX: 0, dirY: 1)
        case "ROUNDABOUT_LEFT", "ROUNDABOUT_RIGHT":
            ctx.setLineWidth(4.5)
            ctx.strokeEllipse(in: CGRect(x: cx - 13, y: cy - 13, width: 26, height: 26))
            let digits = shortLabel.filter { $0.isNumber }
            drawText(ctx: ctx, text: digits.isEmpty ? "↻" : digits, x: cx, y: cy - 7, size: 12, weight: .bold, align: .center)
        case "ARRIVE":
            ctx.fillEllipse(in: CGRect(x: cx - 11, y: cy - 17, width: 22, height: 22))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx - 10, y: cy - 3))
            ctx.addLine(to: CGPoint(x: cx + 10, y: cy - 3))
            ctx.addLine(to: CGPoint(x: cx, y: cy + 16))
            ctx.closePath()
            ctx.fillPath()
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - 4.5, y: cy - 10.5, width: 9, height: 9))
        default:
            ctx.move(to: CGPoint(x: cx, y: cy + 17))
            ctx.addLine(to: CGPoint(x: cx, y: cy - 9))
            ctx.strokePath()
            drawArrowHead(ctx: ctx, tipX: cx, tipY: cy - 17, dirX: 0, dirY: -1)
        }
    }

    private static func drawArrowHead(ctx: CGContext, tipX: CGFloat, tipY: CGFloat, dirX: CGFloat, dirY: CGFloat) {
        let len: CGFloat = 11.5
        let halfW: CGFloat = 8.5
        let baseX = tipX - dirX * len
        let baseY = tipY - dirY * len
        let perpX = -dirY
        let perpY = dirX
        ctx.beginPath()
        ctx.move(to: CGPoint(x: tipX, y: tipY))
        ctx.addLine(to: CGPoint(x: baseX + perpX * halfW, y: baseY + perpY * halfW))
        ctx.addLine(to: CGPoint(x: baseX - perpX * halfW, y: baseY - perpY * halfW))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func fitFontSize(_ text: String, maxW: CGFloat, maxSize: CGFloat, minSize: CGFloat, mono: Bool = false) -> CGFloat {
        var sz = maxSize
        while sz > minSize {
            let font = mono ? UIFont.monospacedSystemFont(ofSize: sz, weight: .bold) : UIFont.systemFont(ofSize: sz, weight: .bold)
            if (text as NSString).size(withAttributes: [.font: font]).width <= maxW { return sz }
            sz = max(minSize, sz - 0.5)
        }
        return minSize
    }

    private static func trimToWidth(_ text: String, size: CGFloat, maxW: CGFloat, mono: Bool = false) -> String {
        let font = mono ? UIFont.monospacedSystemFont(ofSize: size, weight: .bold) : UIFont.systemFont(ofSize: size, weight: .bold)
        if (text as NSString).size(withAttributes: [.font: font]).width <= maxW { return text }
        var cur = text
        while cur.count > 2 {
            cur.removeLast()
            if ((cur + "…") as NSString).size(withAttributes: [.font: font]).width <= maxW {
                return cur + "…"
            }
        }
        return cur
    }


    private static func formatTripDuration(_ secs: Int) -> String {
        let s = max(1, secs)
        if s < 60 { return "\(s) giây" }
        let mins = Int((Double(s) / 60.0).rounded())
        if mins < 60 { return "\(mins) phút" }
        let h = mins / 60
        let m = mins % 60
        return m > 0 ? "\(h)h \(m)p" : "\(h) giờ"
    }

    private static func formatTripDistance(_ meters: Int) -> String {
        let m = max(0, meters)
        if m >= 1000 {
            let km = Double(m) / 1000.0
            return km >= 100.0 ? String(format: "%.0f km", km) : String(format: "%.1f km", km)
        }
        return "\(m) m"
    }

    private static func drawArrivalSummary(ctx: CGContext, state: NavFrameState, rightCenterX: CGFloat) {
        // 1. Checkered flag icon at top-left of right panel
        let fx: CGFloat = CGFloat(splitX) + 5.0
        let fy: CGFloat = 7.0
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: fx, y: fy, width: 2.0, height: 17.0))
        let cell: CGFloat = 3.0
        for r in 0..<3 {
            for c in 0..<4 {
                if (r + c) % 2 == 0 {
                    ctx.fill(CGRect(x: fx + 2.0 + CGFloat(c) * cell, y: fy + CGFloat(r) * cell, width: cell, height: cell))
                }
            }
        }
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(1.0)
        ctx.stroke(CGRect(x: fx + 2.0, y: fy, width: 12.0, height: 9.0))

        // Header title (auto-fit large bold)
        let titleText = "Bạn đã đến nơi"
        let titleMaxW = CGFloat(width) - (fx + 18.0) - 3.0
        let titleSize = fitFontSize(titleText, maxW: titleMaxW, maxSize: 15.0, minSize: 12.0)
        drawText(ctx: ctx, text: titleText, x: fx + 17.0, y: 5.5 + (15.0 - titleSize) * 0.4, size: titleSize, weight: .bold, align: .left)

        // Top divider
        ctx.fill(CGRect(x: CGFloat(splitX) + 4.0, y: 25.0, width: CGFloat(width - splitX) - 8.0, height: 1.2))

        // Crisp 4-row key-value layout (auto-fit large bold labels & values filling wide 150px panel)
        let leftX: CGFloat = CGFloat(splitX) + 5.0
        let rightX: CGFloat = CGFloat(width) - 4.0
        let fullRowW = rightX - leftX
        let distText = formatTripDistance(state.tripDistanceMeters)
        let durText = formatTripDuration(state.tripDurationSeconds)
        let avgText = "\(max(0, state.tripAvgSpeedKmh)) km/h"
        let maxText = "\(max(0, state.tripMaxSpeedKmh)) km/h"
        let lblFont = UIFont.systemFont(ofSize: 12.5, weight: .bold)

        let rows: [(String, String, CGFloat)] = [
            ("Quãng đường", distText, 29.0),
            ("Thời gian", durText, 48.0),
            ("Tốc độ TB", avgText, 67.0),
            ("Tối đa", maxText, 86.0)
        ]
        for (lbl, val, ry) in rows {
            let lblW = (lbl as NSString).size(withAttributes: [.font: lblFont]).width
            let availValW = max(48.0, fullRowW - lblW - 5.0)
            let valSize = fitFontSize(val, maxW: availValW, maxSize: 15.0, minSize: 11.5)
            drawText(ctx: ctx, text: lbl, x: leftX, y: ry + 2.0, size: 12.5, weight: .bold, align: .left)
            drawText(ctx: ctx, text: trimToWidth(val, size: valSize, maxW: availValW), x: rightX, y: ry + (15.0 - valSize) * 0.4, size: valSize, weight: .bold, align: .right)
        }

        // Bottom divider + start -> end time (auto-fit large bold)
        ctx.fill(CGRect(x: CGFloat(splitX) + 4.0, y: 105.0, width: CGFloat(width - splitX) - 8.0, height: 1.2))
        let startT = state.tripStartTimeText.isEmpty ? state.timeText : state.tripStartTimeText
        let endT = state.tripEndTimeText.isEmpty ? state.timeText : state.tripEndTimeText
        let footText = "\(startT) → \(endT)"
        let footSize = fitFontSize(footText, maxW: CGFloat(width - splitX - 10), maxSize: 15.5, minSize: 11.5)
        drawText(ctx: ctx, text: footText, x: rightCenterX, y: 107.0 + (15.5 - footSize) * 0.4, size: footSize, weight: .bold, align: .center)
    }

    private static func drawText(ctx: CGContext, text: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: UIFont.Weight, align: NSTextAlignment, mono: Bool = false) {
        let font = mono ? UIFont.monospacedSystemFont(ofSize: size, weight: weight) : UIFont.systemFont(ofSize: size, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
        let ns = text as NSString
        let sz = ns.size(withAttributes: attrs)
        let drawX: CGFloat
        switch align {
        case .center: drawX = x - sz.width / 2.0
        case .right: drawX = x - sz.width
        default: drawX = x
        }
        UIGraphicsPushContext(ctx)
        ns.draw(at: CGPoint(x: drawX, y: y), withAttributes: attrs)
        UIGraphicsPopContext()
    }

    static func renderSmartClock(
        timeText: String,
        dateText: String,
        batteryPercent: Int,
        weatherTempText: String,
        weatherLabel: String
    ) -> (cgImage: CGImage, rgbaBytes: [UInt8]) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        rgba.withUnsafeMutableBytes { rawBuf in
            guard let ctx = CGContext(
                data: rawBuf.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)
            ctx.setAllowsAntialiasing(false)
            ctx.setShouldAntialias(false)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(CGRect(x: 3, y: 3, width: width - 6, height: height - 6))

            drawText(ctx: ctx, text: dateText, x: 10, y: 9, size: 12.0, weight: .bold, align: .left)
            let batText = "\(batteryPercent)%"
            drawText(ctx: ctx, text: batText, x: CGFloat(width - 10), y: 9, size: 12.0, weight: .bold, align: .right)

            drawText(ctx: ctx, text: timeText, x: CGFloat(width) / 2.0, y: 34, size: 46.0, weight: .heavy, align: .center)

            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(x: 10.0, y: 90.0, width: CGFloat(width - 20), height: 1.5))

            let leftInfo = weatherTempText.isEmpty ? "Chế độ chờ" : weatherTempText
            let rightInfo = weatherLabel.isEmpty ? "E-Ink Nav" : weatherLabel
            drawText(ctx: ctx, text: leftInfo, x: 12, y: 98, size: 15.0, weight: .bold, align: .left)
            let fitLbl = fitFontSize(rightInfo, maxW: 145, maxSize: 13.0, minSize: 9.5)
            drawText(ctx: ctx, text: rightInfo, x: CGFloat(width - 12), y: 100, size: fitLbl, weight: .bold, align: .right)
        }

        for i in stride(from: 0, to: rgba.count, by: 4) {
            let lum = Int(rgba[i]) * 299 + Int(rgba[i + 1]) * 587 + Int(rgba[i + 2]) * 114
            let v: UInt8 = lum < 160000 ? 0 : 255
            rgba[i] = v; rgba[i + 1] = v; rgba[i + 2] = v; rgba[i + 3] = 255
        }
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let cg = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: bytesPerRow, space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        return (cg, rgba)
    }

}
