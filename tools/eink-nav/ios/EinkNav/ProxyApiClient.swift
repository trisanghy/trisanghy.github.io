import Foundation
import MapKit

enum ProxyApiError: LocalizedError {
    case badStatus(Int, String)
    case noRoute

    var errorDescription: String? {
        switch self {
        case .badStatus(let code, let body):
            return "Lỗi mạng HTTP \(code): \(body.prefix(120))"
        case .noRoute:
            return "Không tìm thấy tuyến đường phù hợp."
        }
    }
}

private struct SearchEnvelope: Decodable {
    let results: [PlaceResult]
}

private struct RouteEnvelope: Decodable {
    let provider: String?
    let distanceMeters: Int
    let durationSeconds: Int
    let encodedPolyline: String
    let travelMode: String
    let steps: [RouteStep]
}

/**
 * Zero-Config iOS Navigation Client:
 * - Works out of the box with FREE Photon + Nominatim VN search, Google Maps Share link resolver,
 *   and FREE OSRM turn-by-turn routing (Vietnamese maneuver labels + polyline).
 * - Automatically uses custom Cloudflare Google Maps Proxy if configured in Advanced Settings.
 */
final class ProxyApiClient {
    private func hasCustomProxy(_ settings: AppSettings) -> Bool {
        let base = settings.proxyBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return base.hasPrefix("http") && !base.contains("YOUR-SUBDOMAIN")
    }

    func searchPlaces(query: String, bias: LatLng?, settings: AppSettings) async throws -> [PlaceResult] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Direct coordinates or pasted Google Maps Share link
        if let resolved = await resolveGoogleMapsLinkOrCoords(cleaned) {
            return [resolved]
        }

        // 2. Gather from Apple MapKit (free), ArcGIS World Geocoder (free, no key, PointAddress),
        //    optional proxy worker, Photon & Nominatim VN.
        let normalized = normalizeVietnameseTypo(cleaned)
        let houseNum = extractLeadingHouseNumber(normalized)
        let mkRes = await searchViaMapKit(query: normalized, bias: bias)
        let arcRes = (try? await searchViaArcGis(query: normalized, bias: bias)) ?? []
        let workerRes = hasCustomProxy(settings) ? ((try? await searchViaWorker(query: cleaned, bias: bias, settings: settings)) ?? []) : []
        let baseRes = mkRes + arcRes + workerRes
        let needPhoton = baseRes.count < 6 || (houseNum != nil && !baseRes.contains(where: { hasRealHouseNumber($0, hnFold: foldVi(houseNum!)) }))
        let photonRes = needPhoton ? ((try? await searchViaPhoton(query: normalized, bias: bias)) ?? []) : []
        let combined = baseRes + photonRes
        let needNom = combined.count < 6 || (houseNum != nil && !combined.contains(where: { hasRealHouseNumber($0, hnFold: foldVi(houseNum!)) }))
        let nomRes = needNom ? ((try? await searchViaNominatim(query: normalized)) ?? []) : []
        return mergeAndRankSearchResults(query: normalized, houseNum: houseNum, raw: combined + nomRes, bias: bias)
    }

    func computeRoute(origin: LatLng, destination: LatLng, destinationName: String, settings: AppSettings, waypoints: [LatLng] = []) async throws -> NavRoute {
        if waypoints.isEmpty(),
           hasCustomProxy(settings),
           let workerRoute = try? await routeViaWorker(origin: origin, destination: destination, destinationName: destinationName, settings: settings) {
            return workerRoute
        }
        if let valhallaRoute = try? await routeViaValhalla(origin: origin, destination: destination, destinationName: destinationName, travelMode: settings.travelMode, settings: settings, waypoints: waypoints) {
            return valhallaRoute
        }
        return try await routeViaOsrm(origin: origin, destination: destination, destinationName: destinationName, travelMode: settings.travelMode)
    }

    private func normalizeVietnameseTypo(_ q: String) -> String {
        var out = q
        out = out.replacingOccurrences(of: #"\bthhpt\b"#, with: "THPT", options: [.regularExpression, .caseInsensitive])
        out = out.replacingOccurrences(of: #"\bthhcs\b"#, with: "THCS", options: [.regularExpression, .caseInsensitive])
        return out.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    private func extractLeadingHouseNumber(_ q: String) -> String? {
        let pattern = #"^(\d+[a-zA-Z]?(?:/\d+[a-zA-Z]?)?)\s+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = q.trimmingCharacters(in: .whitespaces) as NSString
        guard let m = regex.firstMatch(in: q.trimmingCharacters(in: .whitespaces), range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        let val = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
        return val.isEmpty ? nil : val
    }

    private func foldVi(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
            .lowercased()
    }

    private func hasRealHouseNumber(_ item: PlaceResult, hnFold: String) -> Bool {
        let hay = foldVi("\(item.name) \(item.address)")
        let escaped = NSRegularExpression.escapedPattern(for: hnFold)
        let pattern = "(^|[\\s,;:/-])\(escaped)([\\s,;:/-]|$)"
        return hay.range(of: pattern, options: .regularExpression) != nil
    }

    private func mergeAndRankSearchResults(query: String, houseNum: String?, raw: [PlaceResult], bias: LatLng?) -> [PlaceResult] {
        guard !raw.isEmpty else { return [] }
        var seen = Set<String>()
        var deduped: [PlaceResult] = []
        let hnFold = houseNum.map { foldVi($0) }
        for item in raw {
            let key = String(format: "%.4f,%.4f", item.lat, item.lng)
            guard seen.insert(key).inserted else { continue }
            var fixedAddr = item.address
            if let hnFold = hnFold, !hasRealHouseNumber(item, hnFold: hnFold) {
                fixedAddr = item.address.isEmpty ? "Tâm đường" : "Tâm đường · \(item.address)"
            }
            deduped.append(PlaceResult(name: item.name, address: fixedAddr, lat: item.lat, lng: item.lng, placeId: item.placeId))
        }
        let tokens = foldVi(query)
            .components(separatedBy: CharacterSet(charactersIn: " ,.;/"))
            .filter { $0.count >= 2 }
        return deduped.sorted { a, b in
            if let hnFold = hnFold {
                let aHit = hasRealHouseNumber(a, hnFold: hnFold)
                let bHit = hasRealHouseNumber(b, hnFold: hnFold)
                if aHit != bHit { return aHit }
            }
            let aNative = a.placeId.hasPrefix("mk:")
            let bNative = b.placeId.hasPrefix("mk:")
            if aNative != bNative { return aNative }
            let aHay = foldVi("\(a.name) \(a.address)")
            let bHay = foldVi("\(b.name) \(b.address)")
            let aScore = tokens.filter { aHay.contains($0) }.count
            let bScore = tokens.filter { bHay.contains($0) }.count
            if aScore != bScore { return aScore > bScore }
            if let bias = bias {
                let da = GeoMath.distanceMeters(bias, LatLng(lat: a.lat, lng: a.lng))
                let db = GeoMath.distanceMeters(bias, LatLng(lat: b.lat, lng: b.lng))
                return da < db
            }
            return false
        }.prefix(8).map { $0 }
    }

    private func searchViaArcGis(query: String, bias: LatLng?) async throws -> [PlaceResult] {
        var comps = URLComponents(string: "https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates")!
        var items = [
            URLQueryItem(name: "f", value: "json"),
            URLQueryItem(name: "singleLine", value: query),
            URLQueryItem(name: "countryCode", value: "VNM"),
            URLQueryItem(name: "maxLocations", value: "6"),
            URLQueryItem(name: "outFields", value: "Match_addr,Addr_type,StAddr,City,Region")
        ]
        if let b = bias {
            items.append(URLQueryItem(name: "location", value: "\(b.lng),\(b.lat)"))
        }
        comps.queryItems = items
        var req = URLRequest(url: comps.url!, timeoutInterval: 10)
        req.setValue("EinkNavApp/1.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cands = root["candidates"] as? [[String: Any]] else {
            return []
        }
        var results: [PlaceResult] = []
        for (idx, c) in cands.enumerated() {
            let score = (c["score"] as? Double) ?? 0
            guard score >= 60,
                  let loc = c["location"] as? [String: Any],
                  let lng = loc["x"] as? Double,
                  let lat = loc["y"] as? Double else { continue }
            let attrs = c["attributes"] as? [String: Any]
            let addrType = (attrs?["Addr_type"] as? String) ?? ""
            let fullAddr = ((c["address"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            let stAddr = ((attrs?["StAddr"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            let name = !stAddr.isEmpty ? stAddr : (fullAddr.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? query)
            let addr = fullAddr.hasPrefix(name) ? String(fullAddr.dropFirst(name.count)).trimmingCharacters(in: CharacterSet(charactersIn: ", ")) : fullAddr
            results.append(PlaceResult(name: name, address: addr.isEmpty ? fullAddr : addr, lat: lat, lng: lng, placeId: "arcgis:\(addrType):\(idx):\(lat),\(lng)"))
        }
        return results
    }

    private func searchViaMapKit(query: String, bias: LatLng?) async -> [PlaceResult] {
        await withCheckedContinuation { continuation in
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = query
            if let bias = bias {
                req.region = MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: bias.lat, longitude: bias.lng),
                    latitudinalMeters: 80000,
                    longitudinalMeters: 80000
                )
            }
            let search = MKLocalSearch(request: req)
            search.start { resp, _ in
                guard let items = resp?.mapItems, !items.isEmpty else {
                    continuation.resume(returning: [])
                    return
                }
                let mapped: [PlaceResult] = items.prefix(6).enumerated().map { idx, item in
                    let p = item.placemark
                    let num = p.subThoroughfare ?? ""
                    let street = p.thoroughfare ?? ""
                    let fallbackName = (!num.isEmpty && !street.isEmpty) ? "\(num) \(street)" : (p.name ?? query)
                    let name = (item.name?.isEmpty == false) ? item.name! : fallbackName
                    let addrParts = [
                        (!num.isEmpty && !street.isEmpty) ? "\(num) \(street)" : street,
                        p.subLocality ?? "",
                        p.locality ?? "",
                        p.administrativeArea ?? ""
                    ].filter { !$0.isEmpty && $0 != name }
                    let c = p.coordinate
                    return PlaceResult(
                        name: name,
                        address: addrParts.joined(separator: ", "),
                        lat: c.latitude,
                        lng: c.longitude,
                        placeId: "mk:\(idx):\(c.latitude),\(c.longitude)"
                    )
                }
                continuation.resume(returning: mapped)
            }
        }
    }

    private func extractGooglePlaceLabel(urlStr: String, input: String, urlMatch: String) -> String {
        if let m = try? NSRegularExpression(pattern: #"/maps/place/([^/@?#]+)"#),
           let hit = m.firstMatch(in: urlStr, range: NSRange(location: 0, length: (urlStr as NSString).length)),
           hit.numberOfRanges >= 2 {
            let raw = (urlStr as NSString).substring(with: hit.range(at: 1)).replacingOccurrences(of: "+", with: " ")
            let decoded = raw.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !decoded.isEmpty && decoded.range(of: #"^[-0-9.,\s]+$"#, options: .regularExpression) == nil {
                return decoded
            }
        }
        if let m = try? NSRegularExpression(pattern: #"[?&]q=([^&#]+)"#),
           let hit = m.firstMatch(in: urlStr, range: NSRange(location: 0, length: (urlStr as NSString).length)),
           hit.numberOfRanges >= 2 {
            let raw = (urlStr as NSString).substring(with: hit.range(at: 1)).replacingOccurrences(of: "+", with: " ")
            let decoded = raw.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let pr = decoded.range(of: #"\(([^)]+)\)$"#, options: .regularExpression) {
                let inner = String(decoded[pr]).trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                if !inner.isEmpty { return inner }
            }
            if !decoded.isEmpty && !decoded.hasPrefix("loc:") && decoded.range(of: #"^[-0-9.,\s]+$"#, options: .regularExpression) == nil {
                return decoded
            }
        }
        let cleaned = input.replacingOccurrences(of: urlMatch, with: "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("http") } ?? ""
        return cleaned.isEmpty ? "Điểm từ Google Maps" : String(cleaned.prefix(80))
    }

    private func resolveGoogleMapsLinkOrCoords(_ input: String) async -> PlaceResult? {
        if input.lowercased().hasPrefix("geo:"), let c = extractCoords(from: input) {
            let title = extractGooglePlaceLabel(urlStr: input, input: input, urlMatch: input)
            return PlaceResult(
                name: title == input ? "Vị trí Google Maps" : title,
                address: String(format: "%.5f, %.5f", c.lat, c.lng),
                lat: c.lat,
                lng: c.lng,
                placeId: "geo:\(c.lat),\(c.lng)"
            )
        }
        if let c = extractCoords(from: input) {
            return PlaceResult(
                name: "Vị trí Google Maps",
                address: String(format: "%.5f, %.5f", c.lat, c.lng),
                lat: c.lat,
                lng: c.lng,
                placeId: "coords:\(c.lat),\(c.lng)"
            )
        }
        guard let urlRange = input.range(of: #"https?://\S+"#, options: .regularExpression) else { return nil }
        let urlStr = String(input[urlRange])
        guard urlStr.contains("goo.gl") || urlStr.contains("google.com/maps") || urlStr.contains("maps.apple.com"),
              let url = URL(string: urlStr) else {
            return nil
        }

        // Let URLSession follow redirects to extract final Google Maps coordinate URL or HTML fallback
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "GET"
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return nil }
        let finalUrl = resp.url?.absoluteString ?? urlStr
        if let c = extractCoords(from: finalUrl) {
            let title = extractGooglePlaceLabel(urlStr: finalUrl, input: input, urlMatch: urlStr)
            return PlaceResult(name: title, address: String(format: "%.5f, %.5f", c.lat, c.lng), lat: c.lat, lng: c.lng, placeId: "gmaps:\(c.lat),\(c.lng)")
        }
        if let html = String(data: data, encoding: .utf8), let c = extractCoords(from: html) {
            var ogTitle: String? = nil
            if let rx = try? NSRegularExpression(pattern: #"property=["']og:title["'][^>]*content=["']([^"']+)["']"#, options: [.caseInsensitive]),
               let hit = rx.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
               hit.numberOfRanges >= 2 {
                let raw = (html as NSString).substring(with: hit.range(at: 1))
                    .replacingOccurrences(of: " - Google Maps", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !raw.isEmpty && raw.lowercased() != "google maps" { ogTitle = raw }
            }
            let title = ogTitle ?? extractGooglePlaceLabel(urlStr: finalUrl, input: input, urlMatch: urlStr)
            return PlaceResult(name: title, address: String(format: "%.5f, %.5f", c.lat, c.lng), lat: c.lat, lng: c.lng, placeId: "gmaps:\(c.lat),\(c.lng)")
        }
        return nil
    }

    private func extractCoords(from text: String) -> LatLng? {
        let patterns = [
            #"!3d(-?\d{1,2}\.\d{3,})!4d(-?\d{1,3}\.\d{3,})"#,
            #"@(-?\d{1,2}\.\d{3,}),(-?\d{1,3}\.\d{3,})"#,
            #"[?&](?:q|ll|destination)=(-?\d{1,2}\.\d{3,}),(-?\d{1,3}\.\d{3,})"#,
            #"(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{1,3}\.\d{3,})"#
        ]
        for pat in patterns {
            guard let regex = try? NSRegularExpression(pattern: pat) else { continue }
            let ns = text as NSString
            guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                  m.numberOfRanges >= 3,
                  let lat = Double(ns.substring(with: m.range(at: 1))),
                  let lng = Double(ns.substring(with: m.range(at: 2))),
                  (-90...90).contains(lat), (-180...180).contains(lng) else {
                continue
            }
            return LatLng(lat: lat, lng: lng)
        }
        return nil
    }

    private func searchViaPhoton(query: String, bias: LatLng?) async throws -> [PlaceResult] {
        var comps = URLComponents(string: "https://photon.komoot.io/api/")!
        let b = bias ?? LatLng(lat: 21.0285, lng: 105.8542)
        comps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "8"),
            URLQueryItem(name: "lat", value: String(b.lat)),
            URLQueryItem(name: "lon", value: String(b.lng))
        ]
        var req = URLRequest(url: comps.url!, timeoutInterval: 10)
        req.setValue("EinkNavApp/1.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else {
            return []
        }
        var results: [PlaceResult] = []
        for (idx, f) in features.enumerated() {
            guard let props = f["properties"] as? [String: Any],
                  let geom = f["geometry"] as? [String: Any],
                  let coords = geom["coordinates"] as? [Double], coords.count >= 2 else {
                continue
            }
            let lng = coords[0]
            let lat = coords[1]
            let house = ((props["housenumber"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            let street = ((props["street"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            let rawName = ((props["name"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            let name: String
            if !rawName.isEmpty && !house.isEmpty && !rawName.localizedCaseInsensitiveContains(house) {
                name = "\(house) \(rawName)"
            } else if !rawName.isEmpty {
                name = rawName
            } else if !house.isEmpty && !street.isEmpty {
                name = "\(house) \(street)"
            } else if !street.isEmpty {
                name = street
            } else {
                name = "Địa điểm"
            }
            let streetPart = (!house.isEmpty && !street.isEmpty && !rawName.isEmpty) ? "\(house) \(street)" : street
            let parts = ([streetPart] + ["district", "city", "state", "country"].compactMap { props[$0] as? String })
                .filter { !$0.isEmpty && $0 != name }
            results.append(PlaceResult(name: name, address: parts.joined(separator: ", "), lat: lat, lng: lng, placeId: "photon:\(idx):\(lat),\(lng)"))
        }
        return results
    }

    private func searchViaNominatim(query: String) async throws -> [PlaceResult] {
        var comps = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "countrycodes", value: "vn"),
            URLQueryItem(name: "accept-language", value: "vi"),
            URLQueryItem(name: "limit", value: "8")
        ]
        var req = URLRequest(url: comps.url!, timeoutInterval: 10)
        req.setValue("EinkNavApp/1.0 (github.com/trisanghy)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { o in
            guard let latStr = o["lat"] as? String, let lonStr = o["lon"] as? String,
                  let lat = Double(latStr), let lng = Double(lonStr) else { return nil }
            let full = (o["display_name"] as? String) ?? "Địa điểm"
            let parts = full.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let name = (o["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? parts.first ?? full
            let addr = parts.dropFirst().prefix(3).joined(separator: ", ")
            return PlaceResult(name: name, address: addr, lat: lat, lng: lng, placeId: "nom:\(o["place_id"] ?? lat)")
        }
    }

    private func decodePolyline6(_ encoded: String) -> [LatLng] {
        var pts: [LatLng] = []
        let bytes = Array(encoded.utf8)
        var idx = 0
        var lat = 0
        var lng = 0
        while idx < bytes.count {
            var b = 0, shift = 0, result = 0
            repeat {
                b = Int(bytes[idx]) - 63
                idx += 1
                result |= (b & 0x1f) << shift
                shift += 5
            } while b >= 0x20 && idx < bytes.count
            lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1)

            shift = 0; result = 0
            repeat {
                b = Int(bytes[idx]) - 63
                idx += 1
                result |= (b & 0x1f) << shift
                shift += 5
            } while b >= 0x20 && idx < bytes.count
            lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1)

            pts.append(LatLng(lat: Double(lat) / 1e6, lng: Double(lng) / 1e6))
        }
        return pts
    }

    private func mapValhallaManeuver(type: Int, roundaboutExit: Int) -> (String, String) {
        switch type {
        case 4, 5, 6: return ("ARRIVE", "Đến đích")
        case 9: return ("TURN_SLIGHT_RIGHT", "Chếch phải")
        case 10: return ("TURN_RIGHT", "Rẽ phải")
        case 11: return ("TURN_SHARP_RIGHT", "Rẽ gắt phải")
        case 12: return ("UTURN_RIGHT", "Quay đầu")
        case 13: return ("UTURN_LEFT", "Quay đầu")
        case 14: return ("TURN_SHARP_LEFT", "Rẽ gắt trái")
        case 15: return ("TURN_LEFT", "Rẽ trái")
        case 16: return ("TURN_SLIGHT_LEFT", "Chếch trái")
        case 18, 20, 23: return ("RAMP_RIGHT", "Đi nhánh phải")
        case 19, 21, 24: return ("RAMP_LEFT", "Đi nhánh trái")
        case 25: return ("MERGE", "Nhập làn")
        case 26, 27: return ("ROUNDABOUT_RIGHT", roundaboutExit > 0 ? "Vòng xuyến \(roundaboutExit)" : "Vòng xuyến")
        default: return ("STRAIGHT", "Đi thẳng")
        }
    }

    private func routeViaValhalla(origin: LatLng, destination: LatLng, destinationName: String, travelMode: String, settings: AppSettings, waypoints: [LatLng] = []) async throws -> NavRoute {
        let isDrive = travelMode.uppercased() == "DRIVE"
        let costing = isDrive ? "auto" : "motorcycle"
        let opt: [String: Double] = [
            "use_highways": (isDrive && !settings.avoidHighways) ? 1.0 : 0.0,
            "use_tolls": (isDrive && !settings.avoidTolls) ? 1.0 : 0.0,
            "use_ferry": settings.avoidFerries ? 0.0 : 0.5
        ]
        var locs: [[String: Double]] = [["lat": origin.lat, "lon": origin.lng]]
        for wp in waypoints {
            locs.append(["lat": wp.lat, "lon": wp.lng])
        }
        locs.append(["lat": destination.lat, "lon": destination.lng])
        var bodyObj: [String: Any] = [
            "locations": locs,
            "costing": costing,
            "costing_options": [costing: opt],
            "directions_options": ["units": "kilometers", "language": "vi-VN"]
        ]
        if waypoints.isEmpty() {
            bodyObj["alternates"] = 2
        }
        var req = URLRequest(url: URL(string: "https://valhalla1.openstreetmap.de/route")!, timeoutInterval: 12)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("EinkNavApp/1.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            throw ProxyApiError.badStatus(code, String(data: data, encoding: .utf8) ?? "")
        }
        func parseValhallaTrip(_ tripObj: [String: Any]) -> NavRoute? {
            guard let legs = tripObj["legs"] as? [[String: Any]], !legs.isEmpty else { return nil }

            func extractStreet(_ obj: [String: Any]?) -> String {
                guard let arr = obj?["street_names"] as? [String] else { return "" }
                var unique: [String] = []
                for raw in arr {
                    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !s.isEmpty && !unique.contains(s) { unique.append(s) }
                }
                return unique.prefix(2).joined(separator: " · ")
            }

            var fullPoly: [LatLng] = []
            var steps: [RouteStep] = []
            for (legIdx, leg) in legs.enumerated() {
                let shape = (leg["shape"] as? String) ?? ""
                let legPoly = shape.isEmpty ? [origin, destination] : decodePolyline6(shape)
                let offset = (!fullPoly.isEmpty && !legPoly.isEmpty) ? fullPoly.count - 1 : fullPoly.count
                if !fullPoly.isEmpty && !legPoly.isEmpty {
                    fullPoly.append(contentsOf: legPoly.dropFirst())
                } else {
                    fullPoly.append(contentsOf: legPoly)
                }
                let rawManeuvers = (leg["maneuvers"] as? [[String: Any]]) ?? []
                let isLastLeg = legIdx == legs.count - 1
                let maxIdx = max(0, fullPoly.count - 1)
                for i in 0..<rawManeuvers.count {
                    let m = rawManeuvers[i]
                    let rawBegin = (m["begin_shape_index"] as? Int) ?? 0
                    let rawEnd = (m["end_shape_index"] as? Int) ?? rawBegin
                    let bIdx = min(maxIdx, max(0, offset + rawBegin))
                    let eIdx = min(maxIdx, max(bIdx, offset + rawEnd))
                    let startPt = fullPoly.isEmpty ? origin : fullPoly[bIdx]
                    let endPt = fullPoly.isEmpty ? destination : fullPoly[eIdx]
                    let curStreet = extractStreet(m)
                    let distMeters = max(0, Int(((m["length"] as? Double) ?? 0.0) * 1000.0))

                    let nextM = (i + 1 < rawManeuvers.count) ? rawManeuvers[i + 1] : nil
                    let (maneuverCode, labelVi): (String, String)
                    if let nm = nextM {
                        (maneuverCode, labelVi) = mapValhallaManeuver(
                            type: (nm["type"] as? Int) ?? 8,
                            roundaboutExit: (nm["roundabout_exit_count"] as? Int) ?? 0
                        )
                    } else if isLastLeg {
                        (maneuverCode, labelVi) = ("ARRIVE", "Đến đích")
                    } else {
                        (maneuverCode, labelVi) = ("STRAIGHT", "Đi tiếp")
                    }
                    let nextStreet = extractStreet(nextM)
                    let targetStreet = nextStreet.isEmpty ? curStreet : nextStreet

                    steps.append(
                        RouteStep(
                            index: steps.count,
                            maneuver: maneuverCode,
                            instruction: targetStreet.isEmpty ? labelVi : "\(labelVi) · \(targetStreet)",
                            shortLabel: labelVi,
                            streetName: targetStreet,
                            currentRoadName: curStreet,
                            distanceMeters: distMeters,
                            startLat: startPt.lat,
                            startLng: startPt.lng,
                            endLat: endPt.lat,
                            endLng: endPt.lng,
                            encodedPolyline: ""
                        )
                    )
                }
            }
            let summary = tripObj["summary"] as? [String: Any]
            return NavRoute(
                destinationName: destinationName,
                distanceMeters: Int(((summary?["length"] as? Double) ?? 0.0) * 1000.0),
                durationSeconds: Int((summary?["time"] as? Double) ?? 0.0),
                travelMode: isDrive ? "DRIVE" : "TWO_WHEELER",
                polyline: fullPoly,
                steps: steps
            )
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let trip = root["trip"] as? [String: Any],
              var primary = parseValhallaTrip(trip) else {
            throw ProxyApiError.noRoute
        }
        var altRoutes: [NavRoute] = []
        if let altsRaw = root["alternates"] as? [[String: Any]] {
            for item in altsRaw.prefix(2) {
                if let altTrip = item["trip"] as? [String: Any],
                   let altRoute = parseValhallaTrip(altTrip) {
                    altRoutes.append(altRoute)
                }
            }
        }
        let sorted = ([primary] + altRoutes).sorted { a, b in
            if a.durationSeconds != b.durationSeconds { return a.durationSeconds < b.durationSeconds }
            return a.distanceMeters < b.distanceMeters
        }
        var best = sorted[0]
        best.alternatives = Array(sorted.dropFirst().prefix(2))
        return best
    }

    private func routeViaOsrm(origin: LatLng, destination: LatLng, destinationName: String, travelMode: String) async throws -> NavRoute {
        let urlStr = "https://router.project-osrm.org/route/v1/driving/\(origin.lng),\(origin.lat);\(destination.lng),\(destination.lat)?alternatives=true&steps=true&geometries=polyline&overview=full"
        var req = URLRequest(url: URL(string: urlStr)!, timeoutInterval: 15)
        req.setValue("EinkNavApp/1.0", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            throw ProxyApiError.badStatus(code, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let routes = json["routes"] as? [[String: Any]],
              let routeObj = routes.first else {
            throw ProxyApiError.noRoute
        }
        let geom = (routeObj["geometry"] as? String) ?? ""
        let poly = geom.isEmpty ? [origin, destination] : PolylineDecoder.decode(geom)
        let legs = (routeObj["legs"] as? [[String: Any]]) ?? []
        let rawSteps = (legs.first?["steps"] as? [[String: Any]]) ?? []

        var steps: [RouteStep] = []
        for i in 0..<rawSteps.count {
            let s = rawSteps[i]
            let m = (s["maneuver"] as? [String: Any]) ?? [:]
            let type = (m["type"] as? String) ?? "continue"
            let mod = (m["modifier"] as? String) ?? "straight"
            let exitNum = (m["exit"] as? Int) ?? 0
            let rawName = ((s["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawRef = ((s["ref"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let curStreet: String = {
                if !rawName.isEmpty && !rawRef.isEmpty && !rawName.localizedCaseInsensitiveContains(rawRef) { return "\(rawRef) · \(rawName)" }
                if !rawName.isEmpty { return rawName }
                return rawRef
            }()
            let dist = Int((s["distance"] as? Double) ?? 0)
            let loc = (m["location"] as? [Double]) ?? [origin.lng, origin.lat]
            let startPt = loc.count >= 2 ? LatLng(lat: loc[1], lng: loc[0]) : origin

            let nextStepObj = (i + 1 < rawSteps.count) ? rawSteps[i + 1] : nil
            let endPt: LatLng
            if let nextM = nextStepObj?["maneuver"] as? [String: Any],
               let nextLoc = nextM["location"] as? [Double], nextLoc.count >= 2 {
                endPt = LatLng(lat: nextLoc[1], lng: nextLoc[0])
            } else {
                endPt = destination
            }

            let upcomingM = (nextStepObj?["maneuver"] as? [String: Any])
            let (maneuverCode, labelVi): (String, String)
            if let um = upcomingM {
                let uType = (um["type"] as? String) ?? "continue"
                let uMod = (um["modifier"] as? String) ?? ""
                let uExit = (um["exit"] as? Int) ?? 0
                (maneuverCode, labelVi) = mapOsrmManeuver(type: uType, modifier: uMod, exit: uExit)
            } else {
                (maneuverCode, labelVi) = ("ARRIVE", "Đến đích")
            }

            let nextStreet: String = {
                guard let ns = nextStepObj else { return "" }
                let nn = ((ns["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let nr = ((ns["ref"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !nn.isEmpty && !nr.isEmpty && !nn.localizedCaseInsensitiveContains(nr) { return "\(nr) · \(nn)" }
                if !nn.isEmpty { return nn }
                return nr
            }()
            let targetStreet = nextStreet.isEmpty ? curStreet : nextStreet

            steps.append(
                RouteStep(
                    index: i,
                    maneuver: maneuverCode,
                    instruction: targetStreet.isEmpty ? labelVi : "\(labelVi) · \(targetStreet)",
                    shortLabel: labelVi,
                    streetName: targetStreet,
                    currentRoadName: curStreet,
                    distanceMeters: dist,
                    startLat: startPt.lat,
                    startLng: startPt.lng,
                    endLat: endPt.lat,
                    endLng: endPt.lng,
                    encodedPolyline: ""
                )
            )
        }

        return NavRoute(
            destinationName: destinationName,
            distanceMeters: Int((routeObj["distance"] as? Double) ?? 0),
            durationSeconds: Int((routeObj["duration"] as? Double) ?? 0),
            travelMode: travelMode,
            polyline: poly,
            steps: steps
        )
    }

    private func mapOsrmManeuver(type: String, modifier: String, exit: Int) -> (String, String) {
        let t = type.lowercased()
        let m = modifier.lowercased()
        if t == "arrive" { return ("ARRIVE", "Đến đích") }
        if t == "roundabout" || t == "rotary" || t == "roundabout turn" {
            return ("ROUNDABOUT_RIGHT", exit > 0 ? "Vòng xuyến \(exit)" : "Vòng xuyến")
        }
        switch m {
        case "uturn": return ("UTURN_LEFT", "Quay đầu")
        case "sharp left": return ("TURN_SHARP_LEFT", "Rẽ gấp trái")
        case "sharp right": return ("TURN_SHARP_RIGHT", "Rẽ gấp phải")
        case "left": return ("TURN_LEFT", "Rẽ trái")
        case "right": return ("TURN_RIGHT", "Rẽ phải")
        case "slight left": return ("TURN_SLIGHT_LEFT", "Chếch trái")
        case "slight right": return ("TURN_SLIGHT_RIGHT", "Chếch phải")
        default: return ("STRAIGHT", "Đi thẳng")
        }
    }

    private func searchViaWorker(query: String, bias: LatLng?, settings: AppSettings) async throws -> [PlaceResult] {
        let base = settings.proxyBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        var comps = URLComponents(string: "\(base)/search")!
        var items = [URLQueryItem(name: "q", value: query)]
        if let b = bias {
            items.append(URLQueryItem(name: "lat", value: String(b.lat)))
            items.append(URLQueryItem(name: "lng", value: String(b.lng)))
        }
        comps.queryItems = items
        var req = URLRequest(url: comps.url!, timeoutInterval: 10)
        req.setValue(settings.appToken, forHTTPHeaderField: "X-App-Token")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { throw ProxyApiError.badStatus(code, "") }
        return try JSONDecoder().decode(SearchEnvelope.self, from: data).results
    }

    private func routeViaWorker(origin: LatLng, destination: LatLng, destinationName: String, settings: AppSettings) async throws -> NavRoute {
        let base = settings.proxyBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        var req = URLRequest(url: URL(string: "\(base)/route")!, timeoutInterval: 18)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue(settings.appToken, forHTTPHeaderField: "X-App-Token")
        let body: [String: Any] = [
            "origin": ["lat": origin.lat, "lng": origin.lng],
            "destination": ["lat": destination.lat, "lng": destination.lng],
            "travelMode": settings.travelMode
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { throw ProxyApiError.badStatus(code, "") }
        let env = try JSONDecoder().decode(RouteEnvelope.self, from: data)
        if let prov = env.provider?.lowercased(), prov.contains("osrm") {
            throw ProxyApiError.noRoute
        }
        let poly = env.encodedPolyline.isEmpty ? [origin, destination] : PolylineDecoder.decode(env.encodedPolyline)
        func cleanStreet(_ raw: String) -> String {
            var c = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            c = c.replacingOccurrences(of: "^(?:vào|ra|theo|trên|tại|qua|về hướng|hướng|lối ra(?:\\s+thứ)?\\s+\\d+\\s+vào)\\s+", with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "\\s+(?:về hướng|đi qua|tiếp tục|tại|vào Đi|rồi).*$", with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let lo = c.lowercased()
            if c.count < 2 || lo == "đường phía trước" || lo == "vòng xuyến" || lo == "bùng binh" || lo.hasPrefix("vòng xuyến vào") || lo.hasPrefix("lối ra") || lo == "đi" || lo == "đi thẳng" {
                return ""
            }
            return c
        }
        func extractStreet(_ rawStreet: String, _ instruction: String) -> String {
            let direct = cleanStreet(rawStreet)
            if !direct.isEmpty { return direct }
            let clean = instruction.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty { return "" }
            let patterns = [
                "(?:lối ra(?:\\s+thứ)?\\s+\\d+\\s+(?:vào|sang|theo|về hướng)|vào|trên|theo|về hướng|qua)\\s+([^,.;/]+)",
                "(?:onto|on|toward|via)\\s+([^,.;/]+)"
            ]
            for pat in patterns {
                guard let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
                let ns = clean as NSString
                let matches = rx.matches(in: clean, range: NSRange(location: 0, length: ns.length))
                for m in matches where m.numberOfRanges >= 2 {
                    let cand = cleanStreet(ns.substring(with: m.range(at: 1)))
                    if !cand.isEmpty { return cand }
                }
            }
            return ""
        }
        let shiftedSteps: [RouteStep]
        if env.steps.count <= 1 {
            shiftedSteps = env.steps
        } else {
            var arr: [RouteStep] = []
            for idx in env.steps.indices {
                let cur = env.steps[idx]
                if idx + 1 < env.steps.count {
                    let nxt = env.steps[idx + 1]
                    let isArr = nxt.maneuver.uppercased() == "ARRIVE" || nxt.shortLabel.localizedCaseInsensitiveContains("Đến đích")
                    let cleanCur = extractStreet(cur.streetName, cur.instruction)
                    let cleanNxt = extractStreet(nxt.streetName, nxt.instruction)
                    arr.append(RouteStep(
                        index: arr.count,
                        maneuver: isArr ? "ARRIVE" : nxt.maneuver,
                        instruction: nxt.instruction.isEmpty ? cur.instruction : nxt.instruction,
                        shortLabel: isArr ? "Đến đích" : nxt.shortLabel,
                        streetName: cleanNxt.isEmpty ? cleanCur : cleanNxt,
                        currentRoadName: cleanCur,
                        distanceMeters: cur.distanceMeters,
                        startLat: cur.startLat,
                        startLng: cur.startLng,
                        endLat: cur.endLat,
                        endLng: cur.endLng,
                        encodedPolyline: cur.encodedPolyline
                    ))
                    if isArr && idx + 1 == env.steps.count - 1 && nxt.distanceMeters <= 15 { break }
                } else {
                    let cleanCur = cleanStreet(cur.streetName)
                    arr.append(RouteStep(
                        index: arr.count,
                        maneuver: "ARRIVE",
                        instruction: cur.instruction,
                        shortLabel: "Đến đích",
                        streetName: cleanCur,
                        currentRoadName: cleanCur,
                        distanceMeters: cur.distanceMeters,
                        startLat: cur.startLat,
                        startLng: cur.startLng,
                        endLat: cur.endLat,
                        endLng: cur.endLng,
                        encodedPolyline: cur.encodedPolyline
                    ))
                }
            }
            shiftedSteps = arr
        }
        return NavRoute(
            destinationName: destinationName,
            distanceMeters: env.distanceMeters,
            durationSeconds: env.durationSeconds,
            travelMode: env.travelMode,
            polyline: poly,
            steps: shiftedSteps
        )
    }

    private static func parseVietnamMaxSpeed(_ raw: String?) -> Int? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let low = raw.lowercased()
        if low.contains("vn:urban") || low == "urban" { return 50 }
        if low.contains("vn:rural") || low == "rural" { return 80 }
        let digits = low.components(separatedBy: CharacterSet.decimalDigits.inverted).first(where: { !$0.isEmpty })
        if let d = digits, let v = Int(d), v >= 10 && v <= 140 { return v }
        return nil
    }

    private static func isResidentialFromTags(_ tags: [String: Any], highway: String) -> Bool {
        let zt = (tags["zone:traffic"] as? String ?? "").lowercased()
        let src = (tags["source:maxspeed"] as? String ?? "").lowercased()
        let sign = (tags["traffic_sign"] as? String ?? "").lowercased()
        let zmax = (tags["zone:maxspeed"] as? String ?? "").lowercased()
        if zt.contains("urban") || src.contains("urban") || zmax.contains("urban") || sign.contains("420") || sign.contains("r.420") {
            return true
        }
        if highway == "residential" || highway == "living_street" { return true }
        return false
    }

    func fetchNearbyRoadsWithMeta(around center: LatLng, radiusMeters: Int) async -> [RoadSegmentMeta] {
        let clampedRad = min(max(radiusMeters, 150), 5500)
        let scale = clampedRad <= 1000 ? 1.20 : 1.45
        let coverMeters = min(max(Double(clampedRad) * scale, 420.0), 6800.0)
        let degHalfLat = coverMeters / 111132.0
        let cosLat = max(cos(center.lat * .pi / 180.0), 0.25)
        let degHalfLng = degHalfLat / cosLat
        let s = center.lat - degHalfLat
        let n = center.lat + degHalfLat
        let w = center.lng - degHalfLng
        let e = center.lng + degHalfLng

        let query: String
        if clampedRad <= 450 {
            let mainFilter = "^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|pedestrian|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)$"
            query = "[out:json][timeout:6];(way[\"highway\"~\"\(mainFilter)\"](\(s),\(w),\(n),\(e));way[\"highway\"~\"^(footway|path|track)$\"][\"footway\"!~\"^(sidewalk|crossing)$\"][\"access\"!=\"private\"](\(s),\(w),\(n),\(e)););out tags geom qt;"
        } else if clampedRad <= 1600 {
            let f = "^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)$"
            query = "[out:json][timeout:6];way[\"highway\"~\"\(f)\"](\(s),\(w),\(n),\(e));out tags geom qt;"
        } else if clampedRad <= 2600 {
            let f = "^(motorway|trunk|primary|secondary|tertiary|unclassified|motorway_link|trunk_link|primary_link|secondary_link)$"
            query = "[out:json][timeout:6];way[\"highway\"~\"\(f)\"](\(s),\(w),\(n),\(e));out tags geom qt;"
        } else {
            let f = "^(motorway|trunk|primary|secondary|tertiary)$"
            query = "[out:json][timeout:6];way[\"highway\"~\"\(f)\"](\(s),\(w),\(n),\(e));out tags geom qt;"
        }

        let endpoints = [
            "https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
        ]
        let encodedBody = "data=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")".data(using: .utf8)
        // Race all 3 Overpass mirrors in parallel — first non-empty response wins immediately
        return await withTaskGroup(of: [RoadSegmentMeta].self) { group in
            for ep in endpoints {
                group.addTask {
                    guard let url = URL(string: ep) else { return [] }
                    var req = URLRequest(url: url, timeoutInterval: 5.5)
                    req.httpMethod = "POST"
                    req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                    req.setValue("EinkNav/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
                    req.httpBody = encodedBody
                    do {
                        let (data, resp) = try await URLSession.shared.data(for: req)
                        guard (resp as? HTTPURLResponse)?.statusCode == 200,
                              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let elems = obj["elements"] as? [[String: Any]] else { return [] }
                        var out: [RoadSegmentMeta] = []
                        out.reserveCapacity(min(elems.count, 4500))
                        for el in elems {
                            if out.count >= 4500 { break }
                            guard let geom = el["geometry"] as? [[String: Any]], geom.count >= 2 else { continue }
                            let pts: [LatLng] = geom.compactMap { g in
                                guard let la = g["lat"] as? Double, let lo = g["lon"] as? Double else { return nil }
                                return LatLng(lat: la, lng: lo)
                            }
                            guard pts.count >= 2 else { continue }
                            let tags = el["tags"] as? [String: Any] ?? [:]
                            let highway = (tags["highway"] as? String ?? "").lowercased()
                            let isRes = Self.isResidentialFromTags(tags, highway: highway)
                            var spd = Self.parseVietnamMaxSpeed(tags["maxspeed"] as? String)
                                ?? Self.parseVietnamMaxSpeed(tags["maxspeed:forward"] as? String)
                            if spd == nil && isRes {
                                let oneway = (tags["oneway"] as? String ?? "").lowercased() == "yes"
                                let lanes = Int(tags["lanes"] as? String ?? "") ?? 0
                                if (oneway && lanes >= 2) || lanes >= 4 || highway == "trunk" || highway == "primary" {
                                    spd = 60
                                } else {
                                    spd = 50
                                }
                            }
                            let owTag = (tags["oneway"] as? String ?? "").lowercased()
                            let juncTag = (tags["junction"] as? String ?? "").lowercased()
                            let isOneWay = (owTag == "yes" || owTag == "1" || owTag == "-1" || juncTag == "roundabout" || highway == "motorway" || highway == "motorway_link" || highway == "trunk_link")
                            out.append(RoadSegmentMeta(points: pts, maxSpeedKmh: spd, inResidentialZone: isRes, roadClass: highway, isOneWay: isOneWay))
                        }
                        return out
                    } catch {
                        return []
                    }
                }
            }
            for await res in group {
                if !res.isEmpty {
                    group.cancelAll()
                    return res
                }
            }
            return []
        }
    }

    func fetchNearbyBranchRoads(around center: LatLng, radiusMeters: Int) async -> [[LatLng]] {
        await fetchNearbyRoadsWithMeta(around: center, radiusMeters: radiusMeters).map { $0.points }
    }

    func fetchTrafficCameras(around center: LatLng, radiusMeters: Int = 2500) async -> [TrafficCamera] {
        let rad = Double(min(max(radiusMeters, 1000), 4500))
        let degHalfLat = rad / 111132.0
        let cosLat = max(cos(center.lat * .pi / 180.0), 0.25)
        let degHalfLng = degHalfLat / cosLat
        let s = center.lat - degHalfLat
        let n = center.lat + degHalfLat
        let w = center.lng - degHalfLng
        let e = center.lng + degHalfLng
        let query = "[out:json][timeout:12];(node[\"highway\"=\"speed_camera\"](\(s),\(w),\(n),\(e));node[\"enforcement\"~\"^(maxspeed|traffic_signals|red_light)$\"](\(s),\(w),\(n),\(e)););out tags;"
        let endpoints = [
            "https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
        ]
        for ep in endpoints {
            guard let url = URL(string: ep) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = "data=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")".data(using: .utf8)
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200,
                      let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let elems = obj["elements"] as? [[String: Any]] else { continue }
                var out: [TrafficCamera] = []
                out.reserveCapacity(min(elems.count, 100))
                for el in elems {
                    guard let lat = el["lat"] as? Double, let lon = el["lon"] as? Double else { continue }
                    let tags = el["tags"] as? [String: Any] ?? [:]
                    let enf = (tags["enforcement"] as? String ?? "").lowercased()
                    let camType = (enf == "traffic_signals" || enf == "red_light") ? "red_light" : "speed"
                    let spd = Self.parseVietnamMaxSpeed(tags["maxspeed"] as? String)
                    out.append(TrafficCamera(pos: LatLng(lat: lat, lng: lon), type: camType, maxSpeedKmh: spd))
                }
                return out
            } catch {
                continue
            }
        }
        return []
    }

    func searchNearbyPoi(categoryKey: String, near center: LatLng, settings: AppSettings) async -> [PlaceResult] {
        let radius = 3500
        let filter: String
        let fallbackKeyword: String
        switch categoryKey {
        case "ev_charge":
            filter = "nwr[\"amenity\"=\"charging_station\"](around:\(radius),\(center.lat),\(center.lng));"
            fallbackKeyword = "trạm sạc"
        case "fuel":
            filter = "nwr[\"amenity\"=\"fuel\"](around:\(radius),\(center.lat),\(center.lng));"
            fallbackKeyword = "trạm xăng"
        case "food":
            filter = "nwr[\"amenity\"~\"^(restaurant|cafe|fast_food|food_court)$\"](around:\(radius),\(center.lat),\(center.lng));"
            fallbackKeyword = "quán ăn"
        case "market":
            filter = "(nwr[\"amenity\"=\"marketplace\"](around:\(radius),\(center.lat),\(center.lng));nwr[\"shop\"~\"^(supermarket|convenience)$\"](around:\(radius),\(center.lat),\(center.lng)););"
            fallbackKeyword = "chợ"
        case "school":
            filter = "nwr[\"amenity\"~\"^(school|college|university|kindergarten)$\"](around:\(radius),\(center.lat),\(center.lng));"
            fallbackKeyword = "trường học"
        default:
            filter = "nwr[\"amenity\"=\"fuel\"](around:\(radius),\(center.lat),\(center.lng));"
            fallbackKeyword = categoryKey
        }

        let query = "[out:json][timeout:14];\(filter)out center 25;"
        let endpoints = [
            "https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
        ]
        for ep in endpoints {
            guard let url = URL(string: ep) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 14)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = "data=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")".data(using: .utf8)
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200,
                      let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let elems = obj["elements"] as? [[String: Any]] else { continue }
                var found: [(Double, PlaceResult)] = []
                for el in elems {
                    let la: Double?
                    let lo: Double?
                    if let lat = el["lat"] as? Double, let lon = el["lon"] as? Double {
                        la = lat; lo = lon
                    } else if let c = el["center"] as? [String: Any],
                              let lat = c["lat"] as? Double, let lon = c["lon"] as? Double {
                        la = lat; lo = lon
                    } else {
                        la = nil; lo = nil
                    }
                    guard let lat = la, let lng = lo else { continue }
                    let tags = el["tags"] as? [String: Any] ?? [:]
                    let name = (tags["name"] as? String ?? tags["brand"] as? String ?? tags["operator"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let displayName = name.isEmpty ? fallbackKeyword.capitalized : name
                    let street = tags["addr:street"] as? String ?? ""
                    let dist = GeoMath.distanceMeters(center, LatLng(lat: lat, lng: lng))
                    let distLabel = GeoMath.formatDistanceCompact(Int(dist.rounded()))
                    let addr = street.isEmpty ? "Cách \(distLabel)" : "\(street) · \(distLabel)"
                    let pid = "osm_\(el["id"] ?? "\(lat),\(lng)")"
                    found.append((dist, PlaceResult(name: displayName, address: addr, lat: lat, lng: lng, placeId: pid)))
                }
                found.sort { $0.0 < $1.0 }
                let top = found.prefix(10).map { $0.1 }
                if !top.isEmpty { return Array(top) }
            } catch {
                continue
            }
        }
        return (try? await searchPlaces(query: fallbackKeyword, bias: center, settings: settings)) ?? []
    }
}
