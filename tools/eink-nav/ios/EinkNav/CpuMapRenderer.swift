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
            // Official QCVN 41 R.420 (E-Ink polarity: solid black plate, thin white border, solid white 6-building skyline)
            let w: CGFloat = 24.0
            let h: CGFloat = 18.0
            let left = leftCx - w / 2.0
            let top: CGFloat = (lim != nil) ? 35.0 : 10.0
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: left - 1.0, y: top - 1.0, width: w + 2.0, height: h + 2.0))
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(x: left, y: top, width: w, height: h))
            ctx.setStrokeColor(UIColor.white.cgColor)
            ctx.setLineWidth(1.0)
            ctx.stroke(CGRect(x: left + 1.4, y: top + 1.4, width: w - 2.8, height: h - 2.8))

            let baseY = top + h * 0.79
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: left + w * 0.12, y: baseY))
            ctx.addLine(to: CGPoint(x: left + w * 0.12, y: top + h * 0.57))
            ctx.addLine(to: CGPoint(x: left + w * 0.20, y: top + h * 0.45))
            ctx.addLine(to: CGPoint(x: left + w * 0.28, y: top + h * 0.57))
            ctx.addLine(to: CGPoint(x: left + w * 0.28, y: top + h * 0.47))
            ctx.addLine(to: CGPoint(x: left + w * 0.31, y: top + h * 0.47))
            ctx.addLine(to: CGPoint(x: left + w * 0.31, y: top + h * 0.32))
            ctx.addLine(to: CGPoint(x: left + w * 0.35, y: top + h * 0.21))
            ctx.addLine(to: CGPoint(x: left + w * 0.39, y: top + h * 0.32))
            ctx.addLine(to: CGPoint(x: left + w * 0.39, y: top + h * 0.56))
            ctx.addLine(to: CGPoint(x: left + w * 0.46, y: top + h * 0.48))
            ctx.addLine(to: CGPoint(x: left + w * 0.54, y: top + h * 0.56))
            ctx.addLine(to: CGPoint(x: left + w * 0.54, y: top + h * 0.30))
            ctx.addLine(to: CGPoint(x: left + w * 0.56, y: top + h * 0.30))
            ctx.addLine(to: CGPoint(x: left + w * 0.56, y: top + h * 0.23))
            ctx.addLine(to: CGPoint(x: left + w * 0.65, y: top + h * 0.23))
            ctx.addLine(to: CGPoint(x: left + w * 0.65, y: top + h * 0.34))
            ctx.addLine(to: CGPoint(x: left + w * 0.67, y: top + h * 0.34))
            ctx.addLine(to: CGPoint(x: left + w * 0.67, y: top + h * 0.58))
            ctx.addLine(to: CGPoint(x: left + w * 0.71, y: top + h * 0.58))
            ctx.addLine(to: CGPoint(x: left + w * 0.71, y: top + h * 0.49))
            ctx.addLine(to: CGPoint(x: left + w * 0.79, y: top + h * 0.38))
            ctx.addLine(to: CGPoint(x: left + w * 0.87, y: top + h * 0.49))
            ctx.addLine(to: CGPoint(x: left + w * 0.87, y: top + h * 0.60))
            ctx.addLine(to: CGPoint(x: left + w * 0.88, y: top + h * 0.60))
            ctx.addLine(to: CGPoint(x: left + w * 0.88, y: baseY))
            ctx.closePath()
            ctx.fillPath()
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

    private static func jdFromDate(_ dd: Int, _ mm: Int, _ yy: Int) -> Int {
        let a = (14 - mm) / 12
        let y = yy + 4800 - a
        let m = mm + 12 * a - 3
        return dd + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
    }

    private static func newMoonDay(_ k: Int, tz: Double = 7.0) -> Int {
        let t = Double(k) / 1236.85
        let t2 = t * t
        let t3 = t2 * t
        let dr = Double.pi / 180.0
        var jd1 = 2415020.75933 + 29.53058868 * Double(k) + 0.0001178 * t2 - 0.000000155 * t3
        jd1 += 0.00033 * sin((166.56 + 132.87 * t - 0.009173 * t2) * dr)
        let m = 359.2242 + 29.10535608 * Double(k) - 0.0000333 * t2 - 0.00000347 * t3
        let mpr = 306.0253 + 385.81691806 * Double(k) + 0.0107306 * t2 + 0.00001236 * t3
        let f = 21.2964 + 390.67050646 * Double(k) - 0.0016528 * t2 - 0.00000239 * t3
        var c1 = (0.1734 - 0.000393 * t) * sin(m * dr) + 0.0021 * sin(2 * dr * m)
        c1 -= 0.4068 * sin(mpr * dr) + 0.0161 * sin(dr * 2 * mpr)
        c1 -= 0.0004 * sin(dr * 3 * mpr)
        c1 += 0.0104 * sin(dr * 2 * f) - 0.0051 * sin(dr * (m + mpr))
        c1 -= 0.0074 * sin(dr * (m - mpr)) + 0.0004 * sin(dr * (2 * f + m))
        c1 -= 0.0004 * sin(dr * (2 * f - m)) - 0.0006 * sin(dr * (2 * f + mpr))
        c1 += 0.0010 * sin(dr * (2 * f - mpr)) + 0.0005 * sin(dr * (2 * mpr + m))
        let deltaT = -0.000278 + 0.000265 * t + 0.000262 * t2
        return Int(floor(jd1 + c1 - deltaT + 0.5 + tz / 24.0))
    }

    private static func sunLongitudeSector(_ jdn: Int, tz: Double = 7.0) -> Int {
        let t = (Double(jdn) - 0.5 - tz / 24.0 - 2451545.0) / 36525.0
        let t2 = t * t
        let dr = Double.pi / 180.0
        let m = 357.52910 + 35999.05030 * t - 0.0001559 * t2 - 0.00000048 * t * t2
        let l0 = 280.46645 + 36000.76983 * t + 0.0003032 * t2
        var dl = (1.914600 - 0.004817 * t - 0.000014 * t2) * sin(dr * m)
        dl += (0.019993 - 0.000101 * t) * sin(dr * 2 * m) + 0.000290 * sin(dr * 3 * m)
        var l = (l0 + dl) * dr
        l -= Double.pi * 2 * floor(l / (Double.pi * 2))
        return Int(floor(l / Double.pi * 6))
    }

    private static func lunarMonth11(_ yy: Int, tz: Double = 7.0) -> Int {
        let off = jdFromDate(31, 12, yy) - 2415021
        let k = Int(floor(Double(off) / 29.530588853))
        var nm = newMoonDay(k, tz: tz)
        if sunLongitudeSector(nm, tz: tz) >= 9 { nm = newMoonDay(k - 1, tz: tz) }
        return nm
    }

    static func toVietnameseLunarDayMonth(day: Int, month: Int, year: Int) -> String {
        let dayNum = jdFromDate(day, month, year)
        let k = Int(floor((Double(dayNum) - 2415021.076998695) / 29.530588853))
        var monthStart = newMoonDay(k + 1)
        if monthStart > dayNum { monthStart = newMoonDay(k) }
        var a11 = lunarMonth11(year)
        var b11 = a11
        if a11 >= monthStart {
            a11 = lunarMonth11(year - 1)
        } else {
            b11 = lunarMonth11(year + 1)
        }
        let lunarDay = dayNum - monthStart + 1
        let diff = Int(Double(monthStart - a11) / 29.0)
        var lunarMonth = diff + 11
        if b11 - a11 > 365 {
            let kA = Int(floor((Double(a11) - 2415021.076998695) / 29.530588853))
            var i = 1
            var arc = sunLongitudeSector(newMoonDay(kA + i))
            while i < 14 {
                let last = arc
                i += 1
                arc = sunLongitudeSector(newMoonDay(kA + i))
                if arc == last { break }
            }
            if diff >= i - 1 { lunarMonth = diff + 10 }
        }
        if lunarMonth > 12 { lunarMonth -= 12 }
        return String(format: "%02d/%02d", lunarDay, lunarMonth)
    }

    private static func drawTextColor(ctx: CGContext, text: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: UIFont.Weight, align: NSTextAlignment, color: UIColor) {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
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

    private static func drawDropOutline(ctx: CGContext, cx: CGFloat, topY: CGFloat) {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: topY))
        ctx.addLine(to: CGPoint(x: cx - 3.6, y: topY + 5.6))
        ctx.addLine(to: CGPoint(x: cx - 2.6, y: topY + 8.6))
        ctx.addLine(to: CGPoint(x: cx, y: topY + 9.6))
        ctx.addLine(to: CGPoint(x: cx + 2.6, y: topY + 8.6))
        ctx.addLine(to: CGPoint(x: cx + 3.6, y: topY + 5.6))
        ctx.closePath()
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fillPath()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx, y: topY))
        ctx.addLine(to: CGPoint(x: cx - 3.6, y: topY + 5.6))
        ctx.addLine(to: CGPoint(x: cx - 2.6, y: topY + 8.6))
        ctx.addLine(to: CGPoint(x: cx, y: topY + 9.6))
        ctx.addLine(to: CGPoint(x: cx + 2.6, y: topY + 8.6))
        ctx.addLine(to: CGPoint(x: cx + 3.6, y: topY + 5.6))
        ctx.closePath()
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(1.1)
        ctx.strokePath()
    }

    private static func drawWindOutline(ctx: CGContext, x: CGFloat, y: CGFloat) {
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(1.1)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: x, y: y + 2.0)); ctx.addLine(to: CGPoint(x: x + 8.5, y: y + 2.0))
        ctx.move(to: CGPoint(x: x, y: y + 5.0)); ctx.addLine(to: CGPoint(x: x + 11.5, y: y + 5.0))
        ctx.move(to: CGPoint(x: x + 1.0, y: y + 8.0)); ctx.addLine(to: CGPoint(x: x + 7.5, y: y + 8.0))
        ctx.strokePath()
    }

    private static func drawWeatherIconMini(ctx: CGContext, code: Int, cx: CGFloat, cy: CGFloat, scale s: CGFloat, red: UIColor) {
        if code == 0 {
            let r = 4.6 * s
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2.0, height: r * 2.0))
            ctx.setStrokeColor(red.cgColor)
            ctx.setLineWidth(1.25 * s)
            ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2.0, height: r * 2.0))
            for deg in stride(from: 0, to: 360, by: 45) {
                let rad = Double(deg) * Double.pi / 180.0
                ctx.move(to: CGPoint(x: cx + CGFloat(cos(rad)) * (r + 1.8 * s), y: cy + CGFloat(sin(rad)) * (r + 1.8 * s)))
                ctx.addLine(to: CGPoint(x: cx + CGFloat(cos(rad)) * (r + 4.2 * s), y: cy + CGFloat(sin(rad)) * (r + 4.2 * s)))
            }
            ctx.strokePath()
            return
        }
        if code == 1 || code == 2 {
            let sx = cx + 4.2 * s
            let sy = cy - 4.0 * s
            let sr = 3.2 * s
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: sx - sr, y: sy - sr, width: sr * 2.0, height: sr * 2.0))
            ctx.setStrokeColor(red.cgColor)
            ctx.setLineWidth(1.15 * s)
            ctx.strokeEllipse(in: CGRect(x: sx - sr, y: sy - sr, width: sr * 2.0, height: sr * 2.0))
            ctx.move(to: CGPoint(x: sx, y: sy - sr - 1.2 * s)); ctx.addLine(to: CGPoint(x: sx, y: sy - sr - 2.6 * s))
            ctx.move(to: CGPoint(x: sx + sr + 1.2 * s, y: sy)); ctx.addLine(to: CGPoint(x: sx + sr + 2.6 * s, y: sy))
            ctx.strokePath()
        }
        let cloudY = cy + 1.0 * s
        let rL = 3.6 * s
        let rM = 4.6 * s
        let rR = 3.7 * s
        let baseBot = cloudY + 4.4 * s
        let inset = 1.25 * s
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 4.6 * s - rL, y: cloudY + 0.8 * s - rL, width: rL * 2.0, height: rL * 2.0))
        ctx.fillEllipse(in: CGRect(x: cx - 0.6 * s - rM, y: cloudY - 2.0 * s - rM, width: rM * 2.0, height: rM * 2.0))
        ctx.fillEllipse(in: CGRect(x: cx + 4.3 * s - rR, y: cloudY + 0.7 * s - rR, width: rR * 2.0, height: rR * 2.0))
        ctx.fill(CGRect(x: cx - 4.6 * s, y: cloudY + 0.6 * s, width: 8.9 * s, height: baseBot - (cloudY + 0.6 * s)))
        ctx.setFillColor(UIColor.white.cgColor)
        let iL = max(1.0, rL - inset), iM = max(1.0, rM - inset), iR = max(1.0, rR - inset)
        ctx.fillEllipse(in: CGRect(x: cx - 4.6 * s - iL, y: cloudY + 0.8 * s - iL, width: iL * 2.0, height: iL * 2.0))
        ctx.fillEllipse(in: CGRect(x: cx - 0.6 * s - iM, y: cloudY - 2.0 * s - iM, width: iM * 2.0, height: iM * 2.0))
        ctx.fillEllipse(in: CGRect(x: cx + 4.3 * s - iR, y: cloudY + 0.7 * s - iR, width: iR * 2.0, height: iR * 2.0))
        ctx.fill(CGRect(x: cx - 4.6 * s, y: cloudY + 0.4 * s, width: 8.9 * s, height: (baseBot - inset) - (cloudY + 0.4 * s)))
        let isRain = (51...67).contains(code) || (80...82).contains(code)
        let isStorm = (95...99).contains(code)
        if isRain || isStorm {
            ctx.setStrokeColor((isStorm ? red : UIColor.black).cgColor)
            ctx.setLineWidth(1.2 * s)
            for dx in [-3.8, 0.2, 4.2] {
                ctx.move(to: CGPoint(x: cx + CGFloat(dx) * s, y: baseBot + 1.4 * s))
                ctx.addLine(to: CGPoint(x: cx + CGFloat(dx - 1.2) * s, y: baseBot + 4.8 * s))
            }
            ctx.strokePath()
        }
    }

    private static func drawBatteryRight(ctx: CGContext, percent: Int, rightX: CGFloat, topY: CGFloat, size: CGFloat, red: UIColor) {
        let pctText = "\(percent)%"
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        let tw = (pctText as NSString).size(withAttributes: [.font: font]).width
        drawTextColor(ctx: ctx, text: pctText, x: rightX, y: topY, size: size, weight: .bold, align: .right, color: .black)
        let bw: CGFloat = 15.0
        let bh: CGFloat = 8.0
        let bx = rightX - tw - bw - 5.0
        let by = topY + (size - bh) / 2.0 + 1.0
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(1.1)
        ctx.stroke(CGRect(x: bx, y: by, width: bw, height: bh))
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: bx + bw, y: by + 2.0, width: 2.0, height: bh - 4.0))
        let fillW = max(1.0, (bw - 3.0) * CGFloat(min(100, max(0, percent))) / 100.0)
        ctx.setFillColor((percent <= 20 ? red : UIColor.black).cgColor)
        ctx.fill(CGRect(x: bx + 1.5, y: by + 1.5, width: fillW, height: bh - 3.0))
    }

    private static func drawPinIcon(ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat, red: UIColor) {
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r * 1.35, width: r * 2.0, height: r * 2.0))
        ctx.setStrokeColor(red.cgColor)
        ctx.setLineWidth(1.15)
        ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r * 1.35, width: r * 2.0, height: r * 2.0))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - r * 0.72, y: cy - r * 0.05))
        ctx.addLine(to: CGPoint(x: cx, y: cy + r * 1.25))
        ctx.addLine(to: CGPoint(x: cx + r * 0.72, y: cy - r * 0.05))
        ctx.strokePath()
        ctx.setFillColor(red.cgColor)
        let dotR = max(1.0, r * 0.34)
        ctx.fillEllipse(in: CGRect(x: cx - dotR, y: cy - r * 0.35 - dotR, width: dotR * 2.0, height: dotR * 2.0))
    }

    private static func drawBatteryNumOnly(ctx: CGContext, x: CGFloat, y: CGFloat, percent: Int, red: UIColor, bw: CGFloat = 20.0, bh: CGFloat = 13.0) {
        let pct = min(100, max(0, percent))
        let fg: UIColor = (pct <= 20) ? red : .black
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: x, y: y, width: bw - 1.0, height: bh - 1.0))
        ctx.setStrokeColor(fg.cgColor)
        ctx.setLineWidth(1.2)
        ctx.stroke(CGRect(x: x + 0.5, y: y + 0.5, width: bw - 1.5, height: bh - 1.5))
        ctx.setFillColor(fg.cgColor)
        ctx.fill(CGRect(x: x + bw, y: y + 4.0, width: 2.0, height: bh - 8.0))
        let txt = "\(pct)"
        let fontSize: CGFloat = pct >= 100 ? 8.0 : 9.6
        let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let sz = (txt as NSString).size(withAttributes: [.font: font])
        drawTextColor(ctx: ctx, text: txt, x: x + bw / 2.0, y: y + (bh - sz.height) / 2.0, size: fontSize, weight: .bold, align: .center, color: fg)
    }

    private static func drawUniform2pxLine(ctx: CGContext, x0: Int, y0: Int, x1: Int, y1: Int, color: UIColor) {
        ctx.setFillColor(color.cgColor)
        var cx = x0
        var cy = y0
        let dx = abs(x1 - x0)
        let dy = abs(y1 - y0)
        let sx = x0 < x1 ? 1 : -1
        let sy = y0 < y1 ? 1 : -1
        var err = dx - dy
        while true {
            ctx.fill(CGRect(x: cx, y: cy, width: 1, height: 2))
            if cx == x1 && cy == y1 { break }
            let e2 = 2 * err
            if e2 > -dy {
                err -= dy
                cx += sx
            }
            if e2 < dx {
                err += dx
                cy += sy
            }
        }
    }

    private static func drawV12ClockHeader(ctx: CGContext, timeText: String, wdLabel: String, dateText: String, lunarStr: String, batteryPercent: Int, locShort: String, red: UIColor) {
        let parts = timeText.split(separator: ":").map(String.init)
        let hh = parts.first ?? timeText
        let mm = parts.count > 1 ? parts[1] : ""
        let cFont = UIFont.systemFont(ofSize: 27.5, weight: .heavy)
        let hhW = (hh as NSString).size(withAttributes: [.font: cFont]).width
        let mmW = (mm as NSString).size(withAttributes: [.font: cFont]).width
        let colW: CGFloat = 3.0
        let colGap: CGFloat = 3.0
        let totalW = hhW + colGap + colW + colGap + mmW
        let startX = 2.0 + (92.0 - totalW) / 2.0
        let ch = (hh as NSString).size(withAttributes: [.font: cFont]).height
        let topY = (39.0 - ch) / 2.0
        drawTextColor(ctx: ctx, text: hh, x: startX, y: topY, size: 27.5, weight: .heavy, align: .left, color: .black)
        let colX = startX + hhW + colGap
        ctx.setFillColor(red.cgColor)
        ctx.fill(CGRect(x: colX, y: 11.0, width: colW, height: 4.0))
        ctx.fill(CGRect(x: colX, y: 23.0, width: colW, height: 4.0))
        drawTextColor(ctx: ctx, text: mm, x: colX + colW + colGap, y: topY, size: 27.5, weight: .heavy, align: .left, color: .black)

        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: 95.0, y: 3.0, width: 1.2, height: 35.0))

        let batX: CGFloat = 226.0
        drawBatteryNumOnly(ctx: ctx, x: batX, y: 3.0, percent: batteryPercent, red: red, bw: 20.0, bh: 13.0)

        let sText = "\(wdLabel) \(dateText) · "
        let lText = "ÂL \(lunarStr)"
        let row1MaxW = (batX - 3.0) - 100.0
        var dateSz: CGFloat = 13.5
        while dateSz > 9.0 {
            let f = UIFont.systemFont(ofSize: dateSz, weight: .bold)
            let w1 = (sText as NSString).size(withAttributes: [.font: f]).width
            let w2 = (lText as NSString).size(withAttributes: [.font: f]).width
            if w1 + w2 <= row1MaxW { break }
            dateSz -= 0.5
        }
        let dFont = UIFont.systemFont(ofSize: dateSz, weight: .bold)
        let sW = (sText as NSString).size(withAttributes: [.font: dFont]).width
        let dH = (sText as NSString).size(withAttributes: [.font: dFont]).height
        let row1Y = 10.5 - dH / 2.0
        drawTextColor(ctx: ctx, text: sText, x: 100.0, y: row1Y, size: dateSz, weight: .bold, align: .left, color: .black)
        drawTextColor(ctx: ctx, text: lText, x: 100.0 + sW, y: row1Y, size: dateSz, weight: .bold, align: .left, color: red)

        if !locShort.isEmpty {
            let locSz = fitFontSize(locShort, maxW: 148.0, maxSize: 14.5, minSize: 9.0)
            let locFont = UIFont.systemFont(ofSize: locSz, weight: .bold)
            let locH = (locShort as NSString).size(withAttributes: [.font: locFont]).height
            let row2Y = 29.5 - locH / 2.0
            drawTextColor(ctx: ctx, text: trimToWidth(locShort, size: locSz, maxW: 148.0), x: 100.0, y: row2Y, size: locSz, weight: .bold, align: .left, color: .black)
        }

        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: 2.0, y: 41.0, width: CGFloat(width - 4), height: 1.2))
    }

    private static func drawSymmetricClock(ctx: CGContext, timeText: String, cx: CGFloat, topY: CGFloat, size: CGFloat, red: UIColor) {
        let parts = timeText.split(separator: ":").map(String.init)
        let hh = parts.first ?? timeText
        let mm = parts.count > 1 ? parts[1] : ""
        let gap: CGFloat = size >= 36.0 ? 6.0 : 3.0
        drawTextColor(ctx: ctx, text: hh, x: cx - gap, y: topY, size: size, weight: .heavy, align: .right, color: .black)
        drawTextColor(ctx: ctx, text: ":", x: cx, y: topY - size*0.06, size: size*0.92, weight: .heavy, align: .center, color: red)
        drawTextColor(ctx: ctx, text: mm, x: cx + gap, y: topY, size: size, weight: .heavy, align: .left, color: .black)
    }

    static func renderSmartClock(
        timeText: String,
        dateText: String,
        batteryPercent: Int,
        weatherTempText: String,
        weatherLabel: String,
        style: Int = 1,
        locationName: String = "",
        weather: WeatherSnapshot? = nil
    ) -> (cgImage: CGImage, rgbaBytes: [UInt8]) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = width * 4
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        let red = UIColor(red: 210.0/255.0, green: 30.0/255.0, blue: 30.0/255.0, alpha: 1.0)
        let cal = Calendar.current
        let nowDate = Date()
        let wdNum = cal.component(.weekday, from: nowDate) // 1=Sun .. 7=Sat
        let wdLabel: String = {
            switch wdNum {
            case 2: return "T2"
            case 3: return "T3"
            case 4: return "T4"
            case 5: return "T5"
            case 6: return "T6"
            case 7: return "T7"
            default: return "CN"
            }
        }()
        let isWeekend = (wdNum == 1 || wdNum == 7)
        let lunarStr = toVietnameseLunarDayMonth(
            day: cal.component(.day, from: nowDate),
            month: cal.component(.month, from: nowDate),
            year: cal.component(.year, from: nowDate)
        )
        let locShort = String(locationName.trimmingCharacters(in: .whitespaces).prefix(26))
        let tempDisplay = weatherTempText.isEmpty ? (weather.map { "\(Int($0.tempC.rounded()))°C" } ?? "Chờ GPS") : weatherTempText
        let labelDisplay = weatherLabel.isEmpty ? (weather?.label ?? "E-Ink Nav") : weatherLabel
        let clampedStyle = min(3, max(0, style))
        let padX: CGFloat = 6.0
        let rightX = CGFloat(width) - padX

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

            switch clampedStyle {
            case 0:
                ctx.setStrokeColor(UIColor.black.cgColor)
                ctx.setLineWidth(1.5)
                ctx.stroke(CGRect(x: 3, y: 3, width: width - 6, height: height - 6))
                drawTextColor(ctx: ctx, text: "\(wdLabel) \(dateText) · ÂL:\(lunarStr)", x: 9, y: 8, size: 11.5, weight: .bold, align: .left, color: .black)
                drawTextColor(ctx: ctx, text: "\(batteryPercent)%", x: CGFloat(width - 9), y: 8, size: 11.5, weight: .bold, align: .right, color: .black)
                drawTextColor(ctx: ctx, text: timeText, x: CGFloat(width) / 2.0, y: 32, size: 44.0, weight: .heavy, align: .center, color: .black)
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fill(CGRect(x: 9.0, y: 91.0, width: CGFloat(width - 18), height: 1.5))
                drawTextColor(ctx: ctx, text: tempDisplay, x: 11, y: 99, size: 14.0, weight: .bold, align: .left, color: .black)
                drawTextColor(ctx: ctx, text: labelDisplay, x: CGFloat(width - 11), y: 100, size: 12.5, weight: .bold, align: .right, color: .black)

            case 1:
                let wdFont = UIFont.systemFont(ofSize: 12.0, weight: .bold)
                let wdW = (wdLabel as NSString).size(withAttributes: [.font: wdFont]).width
                let dtW = (dateText as NSString).size(withAttributes: [.font: wdFont]).width
                drawTextColor(ctx: ctx, text: wdLabel, x: padX, y: 4, size: 12.0, weight: .bold, align: .left, color: isWeekend ? red : .black)
                drawTextColor(ctx: ctx, text: dateText, x: padX + wdW + 4, y: 4, size: 12.0, weight: .bold, align: .left, color: .black)
                drawTextColor(ctx: ctx, text: "ÂL:\(lunarStr)", x: padX + wdW + dtW + 9, y: 5, size: 10.5, weight: .bold, align: .left, color: .black)
                drawBatteryRight(ctx: ctx, percent: batteryPercent, rightX: rightX, topY: 5, size: 10.5, red: red)
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fill(CGRect(x: padX, y: 22.0, width: rightX - padX, height: 1.0))
                drawSymmetricClock(ctx: ctx, timeText: timeText, cx: CGFloat(width)/2.0, topY: 22, size: 46.0, red: red)
                if !locShort.isEmpty {
                    let locFont = UIFont.systemFont(ofSize: 11.5, weight: .bold)
                    let lw = (locShort as NSString).size(withAttributes: [.font: locFont]).width
                    let sx = CGFloat(width)/2.0 - (lw + 13.0)/2.0
                    drawPinIcon(ctx: ctx, cx: sx + 4.0, cy: 79.0, r: 3.6, red: .black)
                    drawTextColor(ctx: ctx, text: locShort, x: sx + 13.0, y: 73, size: 11.5, weight: .bold, align: .left, color: .black)
                }
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fill(CGRect(x: padX, y: 91.0, width: rightX - padX, height: 1.2))
                drawWeatherIconMini(ctx: ctx, code: weather?.weatherCode ?? 3, cx: padX + 15.0, cy: 109.0, scale: 1.25, red: red)
                let tFont = UIFont.systemFont(ofSize: 18.5, weight: .bold)
                let tw = (tempDisplay as NSString).size(withAttributes: [.font: tFont]).width
                drawTextColor(ctx: ctx, text: tempDisplay, x: padX + 34.0, y: 98, size: 18.5, weight: .bold, align: .left, color: red)
                drawTextColor(ctx: ctx, text: String(labelDisplay.prefix(10)), x: padX + 41.0 + tw, y: 102.5, size: 11.0, weight: .bold, align: .left, color: .black)
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fill(CGRect(x: 171.0, y: 95.0, width: 1.0, height: 29.0))
                if let w = weather {
                    drawDropOutline(ctx: ctx, cx: 181.0, topY: 96.0)
                    drawTextColor(ctx: ctx, text: "\(w.humidityPercent)%", x: 190.0, y: 95, size: 11.0, weight: .bold, align: .left, color: .black)
                    drawWindOutline(ctx: ctx, x: 176.0, y: 111.0)
                    drawTextColor(ctx: ctx, text: "\(w.windKmh)km/h", x: 191.0, y: 110, size: 11.0, weight: .bold, align: .left, color: .black)
                }

            case 2:
                drawV12ClockHeader(ctx: ctx, timeText: timeText, wdLabel: wdLabel, dateText: dateText, lunarStr: lunarStr, batteryPercent: batteryPercent, locShort: locShort, red: red)
                let hourly = Array((weather?.hourly ?? []).prefix(6))
                if !hourly.isEmpty {
                    let cellW = (rightX - padX) / CGFloat(hourly.count)
                    let tMin = CGFloat(hourly.map { $0.tempC }.min() ?? 0)
                    let tMax = CGFloat(hourly.map { $0.tempC }.max() ?? 1)
                    let tSpan = max(1.0, tMax - tMin)
                    var pts: [CGPoint] = []
                    for (i, h) in hourly.enumerated() {
                        let cx = padX + cellW * CGFloat(i) + cellW / 2.0
                        drawWeatherIconMini(ctx: ctx, code: h.weatherCode, cx: cx, cy: 55.0, scale: 1.05, red: red)
                        let py = 94.0 - ((CGFloat(h.tempC) - tMin) / tSpan) * 9.0
                        pts.append(CGPoint(x: cx, y: py))
                    }
                    for i in 0..<(pts.count - 1) {
                        let bothPeak = CGFloat(hourly[i].tempC) == tMax && CGFloat(hourly[i + 1].tempC) == tMax
                        drawUniform2pxLine(
                            ctx: ctx,
                            x0: Int(pts[i].x.rounded()),
                            y0: Int(pts[i].y.rounded()),
                            x1: Int(pts[i + 1].x.rounded()),
                            y1: Int(pts[i + 1].y.rounded()),
                            color: bothPeak ? red : .black
                        )
                    }
                    for (i, h) in hourly.enumerated() {
                        let isPeak = CGFloat(h.tempC) == tMax
                        ctx.setFillColor(UIColor.white.cgColor)
                        ctx.fillEllipse(in: CGRect(x: pts[i].x - 2.8, y: pts[i].y - 2.8, width: 5.6, height: 5.6))
                        ctx.setStrokeColor((isPeak ? red : UIColor.black).cgColor)
                        ctx.setLineWidth(1.4)
                        ctx.strokeEllipse(in: CGRect(x: pts[i].x - 2.8, y: pts[i].y - 2.8, width: 5.6, height: 5.6))
                        drawTextColor(ctx: ctx, text: "\(h.tempC)°", x: pts[i].x, y: 63.0, size: 13.0, weight: .bold, align: .center, color: isPeak ? red : .black)
                        let bx = 26.0 + CGFloat(i) * 37.5
                        drawTextColor(ctx: ctx, text: h.hourLabel, x: bx, y: 100.0, size: 10.5, weight: .bold, align: .center, color: .black)
                        drawTextColor(ctx: ctx, text: "\(h.precipProb)%", x: bx, y: 112.5, size: 10.5, weight: .bold, align: .center, color: h.precipProb >= 50 ? red : .black)
                    }
                    ctx.setFillColor(UIColor.black.cgColor)
                    ctx.fill(CGRect(x: padX, y: 99.0, width: rightX - padX, height: 1.0))
                    drawDropOutline(ctx: ctx, cx: 10.0, topY: 114.0)
                } else {
                    drawTextColor(ctx: ctx, text: "Đang tải dự báo theo giờ...", x: CGFloat(width)/2.0, y: 78.0, size: 12.0, weight: .bold, align: .center, color: .black)
                }

            default:
                drawV12ClockHeader(ctx: ctx, timeText: timeText, wdLabel: wdLabel, dateText: dateText, lunarStr: lunarStr, batteryPercent: batteryPercent, locShort: locShort, red: red)
                let daily = Array((weather?.daily ?? []).prefix(7))
                if !daily.isEmpty {
                    let cellW = (rightX - padX) / CGFloat(daily.count)
                    let maxAll = daily.map { $0.highC }.max() ?? 99
                    for (i, d) in daily.enumerated() {
                        let cx = padX + cellW * CGFloat(i) + cellW / 2.0
                        let col = d.isWeekend ? red : UIColor.black
                        drawTextColor(ctx: ctx, text: d.dayLabel, x: cx, y: 44.0, size: 11.0, weight: .bold, align: .center, color: col)
                        let dayOnly = String(d.dateLabel.split(separator: "/").first ?? Substring(d.dateLabel))
                        drawTextColor(ctx: ctx, text: dayOnly, x: cx, y: 56.0, size: 11.5, weight: .bold, align: .center, color: col)
                        drawWeatherIconMini(ctx: ctx, code: d.weatherCode, cx: cx, cy: 81.0, scale: 1.0, red: red)
                        drawTextColor(ctx: ctx, text: "\(d.highC)°", x: cx, y: 92.0, size: 13.5, weight: .bold, align: .center, color: d.highC == maxAll ? red : .black)
                        drawTextColor(ctx: ctx, text: "\(d.lowC)°", x: cx, y: 108.0, size: 11.5, weight: .bold, align: .center, color: .black)
                        if i < daily.count - 1 {
                            let sepX = padX + cellW * CGFloat(i + 1)
                            ctx.setFillColor(UIColor.black.cgColor)
                            var dy: CGFloat = 45.0
                            while dy < 123.0 {
                                ctx.fill(CGRect(x: sepX, y: dy, width: 1.0, height: 2.0))
                                dy += 5.0
                            }
                        }
                    }
                } else {
                    drawTextColor(ctx: ctx, text: "Đang tải dự báo 7 ngày...", x: CGFloat(width)/2.0, y: 78.0, size: 12.0, weight: .bold, align: .center, color: .black)
                }
            }
        }

        for i in stride(from: 0, to: rgba.count, by: 4) {
            let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
            if clampedStyle != 0 && r > 130 && g < 90 && b < 90 {
                rgba[i] = 210; rgba[i + 1] = 30; rgba[i + 2] = 30; rgba[i + 3] = 255
            } else {
                let lum = r * 299 + g * 587 + b * 114
                let v: UInt8 = lum < 195000 ? 0 : 255
                rgba[i] = v; rgba[i + 1] = v; rgba[i + 2] = v; rgba[i + 3] = 255
            }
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
