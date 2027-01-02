import Foundation

/// Persistent grid-cell cache for nearby minimap roads (100% free, offline-friendly).
/// Smart weekly purge:
/// - Infrequent cells (hits < 3) are deleted after 7 days without access.
/// - Frequent cells (hits >= 3, e.g. home/work) stay cached up to 30 days.
final class NearbyRoadCache {
    static let shared = NearbyRoadCache()

    private struct CacheEntry {
        let key: String
        let createdMs: Int64
        var lastAccessMs: Int64
        var hits: Int
        let roads: [RoadSegmentMeta]
    }

    private let cellDeg: Double = 0.005 // ~550m grid
    private let sevenDaysMs: Int64 = 7 * 24 * 60 * 60 * 1000
    private let thirtyDaysMs: Int64 = 30 * 24 * 60 * 60 * 1000
    private let pruneIntervalMs: Int64 = 6 * 60 * 60 * 1000
    private let frequentHitThreshold: Int = 3
    private let maxDiskCells: Int = 120
    private let maxRamCells: Int = 24

    private let dirURL: URL
    private let metaURL: URL
    private let queue = DispatchQueue(label: "io.github.trisanghy.einknav.roadcache")
    private var ramCache: [String: CacheEntry] = [:]
    private var ramOrder: [String] = []
    private var lastPruneMs: Int64 = 0

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        dirURL = caches.appendingPathComponent("road_cache_v1", isDirectory: true)
        metaURL = dirURL.appendingPathComponent("_index.json")
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
    }

    private func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private func tierFor(_ radiusMeters: Int) -> Int {
        if radiusMeters <= 1000 { return 0 }
        if radiusMeters <= 2600 { return 1 }
        return 2
    }

    private func cellKey(at pos: LatLng, radiusMeters: Int) -> String {
        let latCell = Int(floor(pos.lat / cellDeg))
        let lngCell = Int(floor(pos.lng / cellDeg))
        return "\(latCell)_\(lngCell)_t\(tierFor(radiusMeters))"
    }

    func get(at pos: LatLng, radiusMeters: Int) -> [RoadSegmentMeta]? {
        let now = nowMs()
        let key = cellKey(at: pos, radiusMeters: radiusMeters)
        return queue.sync {
            maybePruneLocked(now: now)
            if var entry = ramCache[key] {
                let ttl = entry.hits >= frequentHitThreshold ? thirtyDaysMs : sevenDaysMs
                if now - entry.lastAccessMs <= ttl && !entry.roads.isEmpty {
                    entry.hits += 1
                    entry.lastAccessMs = now
                    ramCache[key] = entry
                    touchOrderLocked(key)
                    saveMetaQuietlyLocked(entry)
                    return entry.roads
                }
            }
            let fileURL = dirURL.appendingPathComponent("\(key).json")
            guard let data = try? Data(contentsOf: fileURL),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            let created = (root["c"] as? NSNumber)?.int64Value ?? now
            let lastAccess = (root["a"] as? NSNumber)?.int64Value ?? created
            let hits = (root["h"] as? NSNumber)?.intValue ?? 1
            let ttl = hits >= frequentHitThreshold ? thirtyDaysMs : sevenDaysMs
            if now - lastAccess > ttl {
                try? FileManager.default.removeItem(at: fileURL)
                return nil
            }
            guard let arr = root["r"] as? [[Any]] else { return nil }
            var roads: [RoadSegmentMeta] = []
            roads.reserveCapacity(arr.count)
            for item in arr {
                guard item.count >= 5 else { continue }
                let maxSpd: Int? = (item[0] as? NSNumber)?.intValue
                let inRes = ((item[1] as? NSNumber)?.intValue ?? 0) == 1
                let rc = (item[2] as? String) ?? ""
                let oneWay = ((item[3] as? NSNumber)?.intValue ?? 0) == 1
                guard let coords = item[4] as? [Double], coords.count >= 4 else { continue }
                var pts: [LatLng] = []
                pts.reserveCapacity(coords.count / 2)
                var j = 0
                while j + 1 < coords.count {
                    pts.append(LatLng(lat: coords[j], lng: coords[j + 1]))
                    j += 2
                }
                if pts.count >= 2 {
                    roads.append(RoadSegmentMeta(points: pts, maxSpeedKmh: maxSpd, inResidentialZone: inRes, roadClass: rc, isOneWay: oneWay))
                }
            }
            guard !roads.isEmpty else { return nil }
            let entry = CacheEntry(key: key, createdMs: created, lastAccessMs: now, hits: hits + 1, roads: roads)
            ramCache[key] = entry
            touchOrderLocked(key)
            saveMetaQuietlyLocked(entry)
            return roads
        }
    }

    func put(at pos: LatLng, radiusMeters: Int, roads: [RoadSegmentMeta]) {
        guard !roads.isEmpty else { return }
        let now = nowMs()
        let key = cellKey(at: pos, radiusMeters: radiusMeters)
        queue.async {
            let prev = self.ramCache[key]
            let entry = CacheEntry(
                key: key,
                createdMs: prev?.createdMs ?? now,
                lastAccessMs: now,
                hits: (prev?.hits ?? 0) + 1,
                roads: roads
            )
            self.ramCache[key] = entry
            self.touchOrderLocked(key)
            var arr: [[Any]] = []
            arr.reserveCapacity(roads.count)
            for r in roads {
                var coords: [Double] = []
                coords.reserveCapacity(r.points.count * 2)
                for p in r.points {
                    coords.append(p.lat)
                    coords.append(p.lng)
                }
                let spdVal: Any = r.maxSpeedKmh ?? NSNull()
                arr.append([spdVal, r.inResidentialZone ? 1 : 0, r.roadClass, r.isOneWay ? 1 : 0, coords])
            }
            let root: [String: Any] = ["c": entry.createdMs, "a": entry.lastAccessMs, "h": entry.hits, "r": arr]
            if let data = try? JSONSerialization.data(withJSONObject: root) {
                let dst = self.dirURL.appendingPathComponent("\(key).json")
                try? data.write(to: dst, options: .atomic)
            }
            self.saveMetaQuietlyLocked(entry)
            self.maybePruneLocked(now: now)
        }
    }

    private func touchOrderLocked(_ key: String) {
        ramOrder.removeAll { $0 == key }
        ramOrder.append(key)
        while ramOrder.count > maxRamCells {
            let old = ramOrder.removeFirst()
            ramCache.removeValue(forKey: old)
        }
    }

    private func loadIndexLocked() -> [String: [String: Any]] {
        guard let data = try? Data(contentsOf: metaURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
            return [:]
        }
        return obj
    }

    private func saveMetaQuietlyLocked(_ entry: CacheEntry) {
        var idx = loadIndexLocked()
        idx[entry.key] = ["a": entry.lastAccessMs, "h": entry.hits]
        if let data = try? JSONSerialization.data(withJSONObject: idx) {
            try? data.write(to: metaURL, options: .atomic)
        }
    }

    private func maybePruneLocked(now: Int64) {
        guard now - lastPruneMs >= pruneIntervalMs else { return }
        lastPruneMs = now
        var idx = loadIndexLocked()
        var alive: [(key: String, lastAccess: Int64, hits: Int)] = []
        for (k, row) in idx {
            let fileURL = dirURL.appendingPathComponent("\(k).json")
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                idx.removeValue(forKey: k)
                continue
            }
            let a = (row["a"] as? NSNumber)?.int64Value ?? 0
            let h = (row["h"] as? NSNumber)?.intValue ?? 0
            let ttl = h >= frequentHitThreshold ? thirtyDaysMs : sevenDaysMs
            if now - a > ttl {
                try? FileManager.default.removeItem(at: fileURL)
                idx.removeValue(forKey: k)
                ramCache.removeValue(forKey: k)
                ramOrder.removeAll { $0 == k }
            } else {
                alive.append((k, a, h))
            }
        }
        if alive.count > maxDiskCells {
            alive.sort { lhs, rhs in
                let lf = lhs.hits >= frequentHitThreshold
                let rf = rhs.hits >= frequentHitThreshold
                if lf != rf { return !lf }
                return lhs.lastAccess < rhs.lastAccess
            }
            let dropCount = alive.count - maxDiskCells
            for i in 0..<dropCount {
                let k = alive[i].key
                try? FileManager.default.removeItem(at: dirURL.appendingPathComponent("\(k).json"))
                idx.removeValue(forKey: k)
                ramCache.removeValue(forKey: k)
                ramOrder.removeAll { $0 == k }
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: idx) {
            try? data.write(to: metaURL, options: .atomic)
        }
    }
}
