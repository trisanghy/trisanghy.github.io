import Foundation
import UIKit

@MainActor
final class SelfUpdater: ObservableObject {
    @Published var autoUpdateEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoUpdateEnabled, forKey: Self.autoUpdateKey)
            syncAutoListener()
        }
    }
    @Published var statusText: String? = nil
    @Published var availableVersion: String? = nil
    @Published var downloadedIpaURL: URL? = nil
    @Published var remoteIpaURLString: String? = nil
    @Published var isChecking = false

    private static let autoUpdateKey = "eink_nav_auto_update_enabled"
    private let latestJsonUrl = ["https://github.com", "trisanghy/trisanghy.github.io", "releases", "download", "eink-nav-latest", "ios-latest.json"].joined(separator: "/")
    private let tagPrefix = "eink-nav-v"
    private let ipaAssetName = "eink-nav-ios-unsigned.ipa"

    private var cachedEtag: String? = nil
    private var listenerTask: Task<Void, Never>? = nil
    private var lastLaunchedVersion: String? = nil

    init() {
        if UserDefaults.standard.object(forKey: Self.autoUpdateKey) == nil {
            self.autoUpdateEnabled = true
        } else {
            self.autoUpdateEnabled = UserDefaults.standard.bool(forKey: Self.autoUpdateKey)
        }
    }

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.4"
    }

    var hintText: String {
        if let msg = statusText, !msg.isEmpty { return msg }
        return autoUpdateEnabled
            ? "Đang tự nghe bản mới mỗi 8s · Bản hiện tại: v\(currentVersion)"
            : "Đang tắt tự động cập nhật · Bản hiện tại: v\(currentVersion)"
    }

    func syncAutoListener() {
        listenerTask?.cancel()
        listenerTask = nil
        guard autoUpdateEnabled else { return }

        listenerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            while !Task.isCancelled {
                guard let self, self.autoUpdateEnabled else { break }
                await self.checkAndAutoDownload(silentIfUpToDate: true, forceFresh: false)
                try? await Task.sleep(nanoseconds: 8_000_000_000)
            }
        }
    }

    func checkAndAutoDownload(silentIfUpToDate: Bool, forceFresh: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        if !silentIfUpToDate {
            statusText = "Đang kiểm tra bản mới..."
        }

        do {
            let urlString = forceFresh
                ? "\(latestJsonUrl)?t=\(Int(Date().timeIntervalSince1970))"
                : latestJsonUrl
            var req = URLRequest(url: URL(string: urlString)!, timeoutInterval: 6)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("EinkNav-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            if !forceFresh, let etag = cachedEtag, !etag.isEmpty {
                req.setValue(etag, forHTTPHeaderField: "If-None-Match")
            }

            let (data, resp) = try await URLSession.shared.data(for: req)
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? 0

            if code == 304 {
                if !silentIfUpToDate {
                    statusText = "✓ Đang dùng bản mới nhất (v\(currentVersion))"
                }
                return
            }

            guard (200...299).contains(code) else {
                if !silentIfUpToDate { statusText = "Không kiểm tra được GitHub (HTTP \(code))" }
                return
            }

            let jsonObj = try JSONSerialization.jsonObject(with: data)
            if let etag = http?.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
                cachedEtag = etag
            }

            var bestVer: String?
            var bestUrl: String?
            if let dict = jsonObj as? [String: Any] {
                if let rawVer = dict["version"] as? String,
                   let dlUrl = dict["ipaDownloadUrl"] as? String,
                   !dlUrl.isEmpty {
                    let ver = rawVer.hasPrefix("v") ? String(rawVer.dropFirst()) : rawVer
                    if compareSemver(ver, currentVersion) > 0 {
                        bestVer = ver
                        bestUrl = dlUrl
                    }
                }
            } else if let list = jsonObj as? [[String: Any]] {
                for rel in list {
                    if (rel["draft"] as? Bool) == true { continue }
                    guard let tag = rel["tag_name"] as? String, tag.hasPrefix(tagPrefix) else { continue }
                    let ver = String(tag.dropFirst(tagPrefix.count))
                    guard compareSemver(ver, currentVersion) > 0 else { continue }
                    guard let assets = rel["assets"] as? [[String: Any]],
                          let ipa = assets.first(where: { ($0["name"] as? String) == ipaAssetName }),
                          let dlUrl = ipa["browser_download_url"] as? String else { continue }
                    if bestVer == nil || compareSemver(ver, bestVer!) > 0 {
                        bestVer = ver
                        bestUrl = dlUrl
                    }
                }
            } else {
                if !silentIfUpToDate { statusText = "Không đọc được dữ liệu bản mới (HTTP \(code))" }
                return
            }

            guard let newVer = bestVer, let dlUrlStr = bestUrl, let dlUrl = URL(string: dlUrlStr) else {
                statusText = silentIfUpToDate ? nil : "✓ Đang dùng bản mới nhất (v\(currentVersion))"
                return
            }

            cachedEtag = nil
            availableVersion = newVer
            remoteIpaURLString = dlUrlStr

            let dest = FileManager.default.temporaryDirectory.appendingPathComponent("eink-nav-v\(newVer).ipa")
            if !FileManager.default.fileExists(atPath: dest.path) {
                statusText = "⬇ Đang tự tải bản mới v\(newVer)..."
                let (tmpFile, _) = try await URLSession.shared.download(from: dlUrl)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmpFile, to: dest)
            }

            downloadedIpaURL = dest
            statusText = "✓ Đã tải xong v\(newVer) — Bấm cập nhật qua LiveContainer!"
            if !silentIfUpToDate || lastLaunchedVersion != newVer {
                lastLaunchedVersion = newVer
                triggerLiveContainerInstall()
            }
        } catch {
            if !silentIfUpToDate {
                statusText = "⚠ Lỗi kiểm tra cập nhật: \(error.localizedDescription)"
            }
        }
    }

    func triggerLiveContainerInstall() {
        guard let urlStr = remoteIpaURLString,
              let encoded = urlStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let lcUrl = URL(string: "livecontainer://install?url=\(encoded)") else { return }
        if UIApplication.shared.canOpenURL(lcUrl) {
            UIApplication.shared.open(lcUrl)
        }
    }

    private func compareSemver(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va - vb }
        }
        return 0
    }
}
