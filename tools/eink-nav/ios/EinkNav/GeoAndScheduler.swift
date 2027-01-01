import Foundation

enum PolylineDecoder {
    static func decode(_ encoded: String) -> [LatLng] {
        let chars = Array(encoded.utf8)
        var poly: [LatLng] = []
        var index = 0
        let len = chars.count
        var lat = 0
        var lng = 0

        while index < len {
            var b = 0
            var shift = 0
            var result = 0
            repeat {
                b = Int(chars[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
            } while b >= 0x20 && index < len
            let dLat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lat += dLat

            shift = 0
            result = 0
            while index < len {
                b = Int(chars[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
                if b < 0x20 { break }
            }
            let dLng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lng += dLng

            poly.append(LatLng(lat: Double(lat) / 1e5, lng: Double(lng) / 1e5))
        }
        return poly
    }
}

enum GeoMath {
    private static let earthRadiusM = 6_371_000.0

    static func distanceMeters(_ a: LatLng, _ b: LatLng) -> Double {
        let dLat = (b.lat - a.lat) * .pi / 180.0
        let dLng = (b.lng - a.lng) * .pi / 180.0
        let lat1 = a.lat * .pi / 180.0
        let lat2 = b.lat * .pi / 180.0
        let sinLat = sin(dLat / 2.0)
        let sinLng = sin(dLng / 2.0)
        let h = sinLat * sinLat + cos(lat1) * cos(lat2) * sinLng * sinLng
        return 2.0 * earthRadiusM * asin(min(1.0, sqrt(h)))
    }

    static func bearingDegrees(from: LatLng, to: LatLng) -> Double {
        let lat1 = from.lat * .pi / 180.0
        let lat2 = to.lat * .pi / 180.0
        let dLng = (to.lng - from.lng) * .pi / 180.0
        let y = sin(dLng) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng)
        return (atan2(y, x) * 180.0 / .pi + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    static func minDistanceToPolylineMeters(_ p: LatLng, polyline: [LatLng]) -> Double {
        guard !polyline.isEmpty else { return 0 }
        if polyline.count == 1 { return distanceMeters(p, polyline[0]) }
        let cosLat = cos(p.lat * .pi / 180.0)
        let mPerDegLat = 111132.92
        let mPerDegLng = 111412.84 * cosLat

        var best = Double.greatestFiniteMagnitude
        for i in 0..<(polyline.count - 1) {
            let a = polyline[i]
            let b = polyline[i + 1]
            let ax = (a.lng - p.lng) * mPerDegLng
            let ay = (a.lat - p.lat) * mPerDegLat
            let bx = (b.lng - p.lng) * mPerDegLng
            let by = (b.lat - p.lat) * mPerDegLat

            let dx = bx - ax
            let dy = by - ay
            let lenSq = dx * dx + dy * dy
            let rawT = lenSq < 1e-6 ? 0.0 : (-ax * dx - ay * dy) / lenSq
            let t = min(max(rawT, 0.0), 1.0)
            let d = hypot(ax + t * dx, ay + t * dy)
            if d < best { best = d }
        }
        return best
    }

    static func formatDistanceCompact(_ meters: Int) -> String {
        if meters <= 15 { return "NGAY" }
        if meters < 100 { return "\(((meters + 2) / 5) * 5)m" }
        if meters < 1000 { return "\(((meters + 5) / 10) * 10)m" }
        let km = (Double(meters) / 100.0).rounded() / 10.0
        return String(format: "%.1fkm", km)
    }
}

final class OffRouteDetector {
    private let thresholdMeters: Double
    private let sustainedSec: TimeInterval
    private let cooldownSec: TimeInterval
    private var offRouteSince: TimeInterval?
    private var lastReroute: TimeInterval = -9999

    init(thresholdMeters: Double = 40.0, sustainedSec: TimeInterval = 5.0, cooldownSec: TimeInterval = 15.0) {
        self.thresholdMeters = thresholdMeters
        self.sustainedSec = sustainedSec
        self.cooldownSec = cooldownSec
    }

    func reset() {
        offRouteSince = nil
    }

    func update(distanceToRouteMeters: Double, now: TimeInterval) -> Bool {
        if distanceToRouteMeters > thresholdMeters {
            if offRouteSince == nil { offRouteSince = now }
            if let since = offRouteSince,
               now - since >= sustainedSec,
               now - lastReroute >= cooldownSec {
                lastReroute = now
                offRouteSince = nil
                return true
            }
        } else {
            offRouteSince = nil
        }
        return false
    }
}

struct RefreshDecision {
    let shouldSend: Bool
    let fullRefresh: Bool
    let updateMap: Bool
    let reason: String
}

final class NavRefreshScheduler {
    var preferPartial: Bool
    var fullRefreshEveryN: Int
    var minPartialIntervalSec: TimeInterval
    private var lastStepIndex: Int = -1
    private var lastBucket: String?
    private var lastSend: TimeInterval = -9999
    private var lastMapUpdate: TimeInterval = -9999
    private var lastMapBearing: Double?
    private var enteredCloseUpForStep = false
    private var partialStreak: Int = 0
    private var postTurnMapPending = false
    private var stepChangedAt: TimeInterval = -9999

    init(preferPartial: Bool = true, fullRefreshEveryN: Int = 6, minPartialIntervalSec: TimeInterval = 0.6) {
        self.preferPartial = preferPartial
        self.fullRefreshEveryN = fullRefreshEveryN
        self.minPartialIntervalSec = minPartialIntervalSec
    }

    func reset() {
        lastStepIndex = -1
        lastBucket = nil
        lastSend = -9999
        lastMapUpdate = -9999
        lastMapBearing = nil
        enteredCloseUpForStep = false
        partialStreak = 0
        postTurnMapPending = false
        stepChangedAt = -9999
    }

    private func distanceBucket(_ meters: Int) -> String {
        GeoMath.formatDistanceCompact(meters)
    }

    private func angleDelta(_ a: Double, _ b: Double?) -> Double {
        guard let b = b else { return 0 }
        let d = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        return d > 180.0 ? 360.0 - d : d
    }

    func evaluate(stepIndex: Int, distanceMeters: Int, speedKmh: Int, offRoute: Bool, now: TimeInterval, bearingDeg: Double = 0) -> RefreshDecision {
        let bucket = distanceBucket(distanceMeters)

        let allowFull = fullRefreshEveryN > 0
        if lastStepIndex == -1 {
            enteredCloseUpForStep = distanceMeters < 150
            return commit(full: !preferPartial || allowFull, updateMap: true, stepIndex: stepIndex, bucket: bucket, now: now, bearing: bearingDeg, reason: "Khởi tạo bản đồ & số mét")
        }
        if stepIndex != lastStepIndex {
            enteredCloseUpForStep = distanceMeters < 150
            postTurnMapPending = true
            stepChangedAt = now
            let useFull = !preferPartial || allowFull
            return commit(full: useFull, updateMap: true, stepIndex: stepIndex, bucket: bucket, now: now, bearing: bearingDeg, reason: useFull ? "Đổi bước rẽ → Full Refresh" : "Đổi bước rẽ → Cập nhật nhanh")
        }
        if offRoute && (now - lastSend >= 3.0) {
            return commit(full: !preferPartial || allowFull, updateMap: true, stepIndex: stepIndex, bucket: bucket, now: now, bearing: bearingDeg, reason: "Lệch tuyến → Cập nhật ngay")
        }

        let bucketChanged = (bucket != lastBucket)
        let justEnteredCloseUp = false
        let headingShifted = angleDelta(bearingDeg, lastMapBearing) > 32.0 && (now - lastMapUpdate >= 2.5)
        let postTurnMapReady = postTurnMapPending && (now - stepChangedAt >= 5.0)
        let shouldUpdateMap = headingShifted || postTurnMapReady

        if !bucketChanged && !shouldUpdateMap {
            return RefreshDecision(shouldSend: false, fullRefresh: false, updateMap: false, reason: "Giữ khung hình")
        }
        if now - lastSend < minPartialIntervalSec {
            return RefreshDecision(shouldSend: false, fullRefresh: false, updateMap: false, reason: "Chờ chống nghẽn BLE")
        }

        let needFull = !preferPartial || (allowFull && partialStreak >= max(fullRefreshEveryN, 2))
        let finalUpdateMap = shouldUpdateMap || needFull
        if justEnteredCloseUp { enteredCloseUpForStep = true }
        if postTurnMapReady { postTurnMapPending = false }

        let reason: String
        if !preferPartial {
            reason = "Full Refresh (cấu hình)"
        } else if needFull {
            reason = "Khử bóng mờ định kỳ (\(fullRefreshEveryN) lần)"
        } else if postTurnMapReady {
            reason = "Cập nhật bản đồ sau khúc rẽ (5s)"
        } else if finalUpdateMap {
            reason = "Cập nhật bản đồ gần lối rẽ (\(distanceMeters)m)"
        } else {
            reason = "Cập nhật 1 phần số mét (\(distanceMeters)m)"
        }
        return commit(full: needFull, updateMap: finalUpdateMap, stepIndex: stepIndex, bucket: bucket, now: now, bearing: bearingDeg, reason: reason)
    }

    private func commit(full: Bool, updateMap: Bool, stepIndex: Int, bucket: String, now: TimeInterval, bearing: Double, reason: String) -> RefreshDecision {
        lastStepIndex = stepIndex
        lastBucket = bucket
        lastSend = now
        if updateMap {
            lastMapUpdate = now
            lastMapBearing = bearing
        }
        partialStreak = full ? 0 : (partialStreak + 1)
        return RefreshDecision(shouldSend: true, fullRefresh: full, updateMap: updateMap, reason: reason)
    }
}
