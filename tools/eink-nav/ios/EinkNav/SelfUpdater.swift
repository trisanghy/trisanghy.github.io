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
    @Published var isDownloading = false

    private static let autoUpdateKey = "eink_nav_auto_update_enabled"
    private let latestJsonUrl = ["https://github.com", "trisanghy/trisanghy.github.io", "releases", "download", "eink-nav-latest", "ios-latest.json"].joined(separator: "/")
    private let releasesApiUrl = "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=15"
    private let tagPrefix = "eink-nav-v"
    private let ipaAssetName = "eink-nav-ios-unsigned.ipa"

    private var cachedEtag: String? = nil
    private var listenerTask: Task<Void, Never>? = nil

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

            var (data, resp) = try await URLSession.shared.data(for: req)
            var http = resp as? HTTPURLResponse
            var code = http?.statusCode ?? 0

            if code == 304 {
                if !silentIfUpToDate {
                    statusText = "✓ Đang dùng bản mới nhất (v\(currentVersion))"
                }
                return
            }

            if !(200...299).contains(code) {
                var apiReq = URLRequest(url: URL(string: releasesApiUrl)!, timeoutInterval: 8)
                apiReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                apiReq.setValue("EinkNav-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
                let (apiData, apiResp) = try await URLSession.shared.data(for: apiReq)
                data = apiData
                http = apiResp as? HTTPURLResponse
                code = http?.statusCode ?? 0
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

            guard let newVer = bestVer, let dlUrlStr = bestUrl else {
                statusText = silentIfUpToDate ? nil : "✓ Đang dùng bản mới nhất (v\(currentVersion))"
                return
            }

            cachedEtag = nil
            availableVersion = newVer
            remoteIpaURLString = dlUrlStr
            statusText = "Có bản mới v\(newVer)"
        } catch {
            if !silentIfUpToDate {
                statusText = "⚠ Lỗi kiểm tra cập nhật: \(error.localizedDescription)"
            }
        }
    }

    func downloadIpaAndSaveToDevice() async {
        guard !isDownloading else { return }
        if remoteIpaURLString == nil {
            await checkAndAutoDownload(silentIfUpToDate: false, forceFresh: true)
        }
        guard let ver = availableVersion, let urlStr = remoteIpaURLString, let dlUrl = URL(string: urlStr) else {
            if statusText == nil || statusText?.isEmpty == true {
                statusText = "Chưa có bản mới để tải (hiện tại v\(currentVersion))"
            }
            return
        }
        isDownloading = true
        defer { isDownloading = false }

        do {
            statusText = "⬇ Đang tải eink-nav-v\(ver).ipa..."
            let (tmpFile, _) = try await URLSession.shared.download(from: dlUrl)
            let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dest = docsDir.appendingPathComponent("eink-nav-v\(ver).ipa")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmpFile, to: dest)
            downloadedIpaURL = dest
            statusText = "✓ Đã lưu eink-nav-v\(ver).ipa — chọn Lưu vào Tệp hoặc mở bằng LiveContainer"
            presentShareSheet(for: dest)
        } catch {
            statusText = "⚠ Lỗi tải .ipa: \(error.localizedDescription)"
        }
    }

    private func presentShareSheet(for fileURL: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = scenes.first(where: { $0.activationState == .foregroundActive })?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        let ac = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let pop = ac.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        top.present(ac, animated: true)
    }

    func triggerLiveContainerInstall() {
        guard let urlStr = remoteIpaURLString else { return }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = urlStr.addingPercentEncoding(withAllowedCharacters: allowed),
              let lcUrl = URL(string: "livecontainer://install?url=\(encoded)") else { return }
        UIApplication.shared.open(lcUrl, options: [:]) { [weak self] ok in
            Task { @MainActor in
                if !ok {
                    self?.statusText = "Không mở được LiveContainer — dùng nút 'Tải bản mới lưu vào máy (.ipa)' trong Cài đặt"
                }
            }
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
