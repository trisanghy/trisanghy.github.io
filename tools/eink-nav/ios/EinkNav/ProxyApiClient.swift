import Foundation

enum ProxyApiError: LocalizedError {
    case missingProxyURL
    case badStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingProxyURL:
            return "Chưa cấu hình URL Cloudflare Worker trong Cài đặt (bạn vẫn có thể dùng Giả lập GPS tại bàn ngay)."
        case .badStatus(let code, let body):
            return "Proxy trả về HTTP \(code): \(body)"
        }
    }
}

private struct SearchEnvelope: Decodable {
    let results: [PlaceResult]
}

private struct RouteEnvelope: Decodable {
    let distanceMeters: Int
    let durationSeconds: Int
    let encodedPolyline: String
    let travelMode: String
    let steps: [RouteStep]
}

final class ProxyApiClient {
    func searchPlaces(query: String, bias: LatLng?, settings: AppSettings) async throws -> [PlaceResult] {
        let base = settings.proxyBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !base.isEmpty, !base.contains("YOUR-SUBDOMAIN") else {
            throw ProxyApiError.missingProxyURL
        }
        var comps = URLComponents(string: "\(base)/search")!
        var items = [URLQueryItem(name: "q", value: query)]
        if let b = bias {
            items.append(URLQueryItem(name: "lat", value: String(b.lat)))
            items.append(URLQueryItem(name: "lng", value: String(b.lng)))
        }
        comps.queryItems = items

        var req = URLRequest(url: comps.url!, timeoutInterval: 12)
        req.httpMethod = "GET"
        req.setValue(settings.appToken, forHTTPHeaderField: "X-App-Token")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            throw ProxyApiError.badStatus(code, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(SearchEnvelope.self, from: data).results
    }

    func computeRoute(origin: LatLng, destination: LatLng, destinationName: String, settings: AppSettings) async throws -> NavRoute {
        let base = settings.proxyBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !base.isEmpty, !base.contains("YOUR-SUBDOMAIN") else {
            throw ProxyApiError.missingProxyURL
        }
        var req = URLRequest(url: URL(string: "\(base)/route")!, timeoutInterval: 15)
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
        guard (200...299).contains(code) else {
            throw ProxyApiError.badStatus(code, String(data: data, encoding: .utf8) ?? "")
        }
        let env = try JSONDecoder().decode(RouteEnvelope.self, from: data)
        let poly = env.encodedPolyline.isEmpty ? [] : PolylineDecoder.decode(env.encodedPolyline)
        return NavRoute(
            destinationName: destinationName,
            distanceMeters: env.distanceMeters,
            durationSeconds: env.durationSeconds,
            travelMode: env.travelMode,
            polyline: poly,
            steps: env.steps
        )
    }
}
