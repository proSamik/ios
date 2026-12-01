import CryptoKit
import Foundation
import SubclipComposition

/// Cloud export, the same service and flow as the desktop AI Editor (cloud-render/INTEGRATION.md):
/// subclip-web (session cookie) gives the config, the credit quote, the job and the download; the render
/// service (job token) takes the uploads, starts the render and reports progress. Credits are reserved when
/// the job is created; a finished render pays its actual cost, a cancel the compute used, a failure nothing.
@MainActor
final class CloudRender: ObservableObject {
    struct Config { let qualities: [String]; let tiers: [String]; let defaultTier: String; let balance: Double; var reserveMargin: Double = CloudQuote.defaultReserveMargin }
    struct TierQuote: Identifiable { let tier: String; let readySeconds: Double; let credits: Double; let reserve: Double; var id: String { tier } }
    struct Quote { let quality: String; let tiers: [TierQuote]; let balance: Double }

    enum Phase: Equatable {
        case idle, preparing(String), uploading(Double), rendering(Int, String), downloading, done(URL), failed(String)
        var busy: Bool { switch self { case .preparing, .uploading, .rendering, .downloading: true; default: false } }
    }

    @Published private(set) var config: Config?
    @Published private(set) var available: Bool?
    @Published private(set) var quote: Quote?
    @Published private(set) var phase: Phase = .idle
    @Published var savedToPhotos: Bool?

    private let base = URL(string: "https://www.subclip.app")!
    private var jobId: String?
    private var token: String?
    private var service: URL?
    private var started = false
    private var task: Task<Void, Never>?

    // MARK: quote

    func loadConfig(auth: BetterAuthStore) async {
        guard let (code, j) = try? await web("GET", "/api/cloud-render/config", nil, auth: auth), code == 200, j["enabled"] as? Bool == true else {
            available = false; return
        }
        config = Config(qualities: j["qualities"] as? [String] ?? ["720p", "1080p"], tiers: j["tiers"] as? [String] ?? ["standard"],
                        defaultTier: j["defaultTier"] as? String ?? "standard", balance: Self.d(j["balance"]) ?? 0,
                        reserveMargin: Self.d(j["reserveMargin"]) ?? CloudQuote.defaultReserveMargin)
        available = true
    }

    /// The tiers' time and credits, computed on the phone at once (CloudQuote, same model as the render service and the
    /// desktop). The server quotes and reserves again when the job is created, so this is display only.
    func estimate(_ m: EditorModel, quality: String, auth: BetterAuthStore) async {
        let tiers = CloudQuote.estimate(durationSeconds: m.duration, fps: m.fps, width: m.canvas.width, height: m.canvas.height,
                                        quality: quality, heavySeconds: Self.heavySeconds(m), margin: config?.reserveMargin ?? CloudQuote.defaultReserveMargin)
            .map { TierQuote(tier: $0.tier, readySeconds: $0.readySeconds, credits: $0.credits, reserve: $0.reserve) }
        quote = tiers.isEmpty ? nil : Quote(quality: quality, tiers: tiers, balance: config?.balance ?? 0)
    }

    /// Seconds where 3D, HyperFrames or Remotion layers are on screen (they cost more to render).
    static func heavySeconds(_ m: EditorModel) -> Double {
        var spans: [(Double, Double)] = []
        for lane in ["threeDLayerData", "hyperframeLayerData", "remotionLayerData"] {
            for it in m.items(lane) { spans.append((it["startTime"]?.number ?? 0, it["endTime"]?.number ?? 0)) }
        }
        var total = 0.0, end = -Double.infinity
        for (s, e) in spans.sorted(by: { $0.0 < $1.0 }) where e > s {
            let a = max(s, end); if e > a { total += e - a }; end = max(end, e)
        }
        return min(m.duration, total)
    }

    // MARK: render

    func start(_ m: EditorModel, tier: String, quality: String, saveToPhotos: Bool, auth: BetterAuthStore) {
        guard !phase.busy else { return }
        savedToPhotos = nil
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let url = try await self.run(m, tier: tier, quality: quality, auth: auth)
                self.phase = .done(url)
                if saveToPhotos {
                    do { try await WebEngine.saveToPhotos(url); self.savedToPhotos = true } catch { self.savedToPhotos = false }
                }
                Telemetry.capture("cloud_export_done", ["tier": tier, "quality": quality])
            } catch is CancellationError {
                self.phase = .idle
            } catch {
                await self.abandonIfNeeded(error.localizedDescription, auth: auth)
                self.phase = .failed(error.localizedDescription)
                Telemetry.capture("cloud_export_failed", ["tier": tier, "quality": quality, "error": String(error.localizedDescription.prefix(120))])
            }
        }
    }

    func cancel(auth: BetterAuthStore) {
        task?.cancel()
        let id = jobId, wasStarted = started
        Task {
            if let id {
                if wasStarted { _ = try? await web("POST", "/api/cloud-render/jobs/\(id)/cancel", [:], auth: auth) }
                else { _ = try? await web("POST", "/api/cloud-render/jobs/\(id)/client-state", ["state": "abandoned", "error": ["code": "cancelled", "message": "Cancelled on the phone"]], auth: auth) }
            }
        }
        reset()
    }

    func reset() { jobId = nil; token = nil; service = nil; started = false; phase = .idle }

    private func abandonIfNeeded(_ message: String, auth: BetterAuthStore) async {
        guard let id = jobId, !started else { return }
        _ = try? await web("POST", "/api/cloud-render/jobs/\(id)/client-state", ["state": "abandoned", "error": ["code": "client_error", "message": String(message.prefix(300))]], auth: auth)
    }

    private struct FileEntry { let path: String; let url: URL; let size: Int; let sha256: String; let md5: String? }

    private func run(_ m: EditorModel, tier: String, quality: String, auth: BetterAuthStore) async throws -> URL {
        // 1. A frozen copy of the project, so edits during the upload can't change what renders.
        phase = .preparing("Preparing the project…")
        try ProjectStore.save(m.doc, in: m.dir)
        let snap = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.copyItem(at: m.dir, to: snap)
        defer { try? FileManager.default.removeItem(at: snap) }
        let files = try await Task.detached(priority: .userInitiated) { try Self.collect(snap) }.value
        guard files.contains(where: { $0.path == "project.json" }) else { throw CloudError("The project file is missing.") }
        let inputBytes = files.reduce(0) { $0 + $1.size }
        let contentHash = files.first { $0.path == "project.json" }?.sha256 ?? UUID().uuidString.replacingOccurrences(of: "-", with: "")

        // 2. The job (reserves credits).
        phase = .preparing("Reserving credits…")
        let create: [String: Any] = [
            "clientRequestId": UUID().uuidString, "projectId": m.doc["id"]?.string ?? m.dir.lastPathComponent, "projectName": m.name,
            "revision": Int(m.doc["revision"]?.number ?? 1), "contentHash": contentHash, "tier": tier, "quality": quality,
            "durationSeconds": m.duration, "fps": m.fps, "width": Int(m.canvas.width), "height": Int(m.canvas.height),
            "heavySeconds": Self.heavySeconds(m), "inputBytes": inputBytes, "storage": "upload", "whenRunning": "keep", "whenFinished": "new",
        ]
        let (code, j) = try await web("POST", "/api/cloud-render/jobs", create, auth: auth)
        guard code == 201 || code == 200, let job = j["job"] as? [String: Any], let id = job["id"] as? String,
              let tok = j["token"] as? String, let svc = (j["serviceUrl"] as? String).flatMap(URL.init(string:)) else {
            throw CloudError(Self.message(code, j))
        }
        jobId = id; token = tok; service = svc
        _ = try? await web("POST", "/api/cloud-render/jobs/\(id)/client-state", ["state": "uploading"], auth: auth)

        // 3. Upload what the service doesn't have yet (files are stored by content hash).
        phase = .uploading(0)
        let planBody: [String: Any] = ["files": files.map { f -> [String: Any] in
            var o: [String: Any] = ["path": f.path, "size": f.size, "sha256": f.sha256]; if let md5 = f.md5 { o["md5"] = md5 }; return o
        }, "hint": ["durationSeconds": m.duration, "tier": tier]]
        let plan = try await svcCall("POST", "/v1/jobs/\(id)/upload-plan", planBody, auth: auth)
        let entries = plan["files"] as? [[String: Any]] ?? []
        let bySha = Dictionary(files.map { ($0.sha256, $0) }, uniquingKeysWith: { a, _ in a })
        let toSend = entries.filter { ($0["state"] as? String) != "present" }.compactMap { e in (e["sha256"] as? String).flatMap { bySha[$0] }.map { (e, $0) } }
        let totalBytes = max(1, toSend.reduce(0) { $0 + $1.1.size })
        var sent = 0
        for (entry, file) in toSend {
            try Task.checkCancellation()
            if entry["state"] as? String == "single", let u = (entry["url"] as? String).flatMap(URL.init(string:)) {
                var req = URLRequest(url: u, timeoutInterval: 600); req.httpMethod = "PUT"
                req.setValue(String(file.size), forHTTPHeaderField: "Content-Length")
                let (_, resp) = try await URLSession.shared.upload(for: req, fromFile: file.url)
                guard (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true else { throw CloudError("Upload of \(file.path) failed.") }
                sent += file.size
                phase = .uploading(Double(sent) / Double(totalBytes))
            } else if entry["state"] as? String == "multipart", let uploadId = entry["uploadId"] as? String {
                let partSize = (entry["partSize"] as? Int) ?? 33_554_432
                let count = (entry["partCount"] as? Int) ?? Int((Double(file.size) / Double(partSize)).rounded(.up))
                var done: [Int: String] = [:]
                for p in entry["parts"] as? [[String: Any]] ?? [] { if let n = p["n"] as? Int, let e = p["etag"] as? String { done[n] = e; sent += (p["size"] as? Int) ?? 0 } }
                let missing = (1...max(1, count)).filter { done[$0] == nil }
                let signed = try await svcCall("POST", "/v1/jobs/\(id)/uploads/\(file.sha256)/parts", ["uploadId": uploadId, "partNumbers": missing], auth: auth)
                let urls = signed["urls"] as? [String: String] ?? [:]
                let handle = try FileHandle(forReadingFrom: file.url)
                defer { try? handle.close() }
                for n in missing {
                    try Task.checkCancellation()
                    guard let u = urls[String(n)].flatMap(URL.init(string:)) else { throw CloudError("The upload link for part \(n) is missing.") }
                    try handle.seek(toOffset: UInt64((n - 1) * partSize))
                    let data = try handle.read(upToCount: partSize) ?? Data()
                    var req = URLRequest(url: u, timeoutInterval: 600); req.httpMethod = "PUT"
                    req.setValue(String(data.count), forHTTPHeaderField: "Content-Length")
                    let (_, resp) = try await URLSession.shared.upload(for: req, from: data)
                    guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), let etag = http.value(forHTTPHeaderField: "ETag") else {
                        throw CloudError("Upload of \(file.path) failed (part \(n)).")
                    }
                    done[n] = etag
                    sent += data.count
                    phase = .uploading(min(1, Double(sent) / Double(totalBytes)))
                }
                let parts = done.keys.sorted().map { ["n": $0, "etag": done[$0]!] as [String: Any] }
                _ = try await svcCall("POST", "/v1/jobs/\(id)/uploads/\(file.sha256)/complete", ["uploadId": uploadId, "parts": parts, "size": file.size], auth: auth)
            }
        }

        // 4. Start.
        phase = .rendering(0, "Starting…")
        let manifest: [[String: Any]] = files.map { ["path": $0.path, "size": $0.size, "sha256": $0.sha256] }
        _ = try await svcCall("POST", "/v1/jobs/\(id)/start", [
            "tier": tier, "quality": quality, "manifest": ["files": manifest], "frameRange": NSNull(),
            "hint": ["fps": m.fps, "totalFrames": m.totalFrames, "heavySeconds": Self.heavySeconds(m), "width": Int(m.canvas.width), "height": Int(m.canvas.height)],
        ], auth: auth)
        started = true
        _ = try? await web("POST", "/api/cloud-render/jobs/\(id)/client-state", ["state": "started"], auth: auth)

        // 5. Progress.
        while true {
            try Task.checkCancellation()
            try await Task.sleep(for: .seconds(3))
            guard let s = try? await svcCall("GET", "/v1/jobs/\(id)", nil, auth: auth) else { continue }
            let state = s["state"] as? String ?? "queued"
            let pct = Int(Self.d(s["percent"]) ?? 0)
            switch state {
            case "ready": break
            case "failed": throw CloudError((s["error"] as? [String: Any])?["message"] as? String ?? "The cloud render failed. No credits were charged.")
            case "cancelled": throw CloudError("The cloud render was cancelled.")
            default:
                let eta = Self.d(s["etaSeconds"]).map { ", about \(Self.duration($0)) left" } ?? ""
                let label = ["created": "Waiting", "queued": "In the queue", "preparing": "Preparing", "rendering": "Rendering", "stitching": "Finishing"][state] ?? "Rendering"
                phase = .rendering(pct, label + eta)
                continue
            }
            break
        }

        // 6. Download.
        phase = .downloading
        let (dc, dj) = try await web("GET", "/api/cloud-render/jobs/\(id)/download?format=json", nil, auth: auth)
        guard dc == 200, let link = (dj["url"] as? String).flatMap(URL.init(string:)) else { throw CloudError(Self.message(dc, dj)) }
        let (tmp, resp) = try await URLSession.shared.download(from: link)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw CloudError("Downloading the video failed. Try again from Export within 7 days.") }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appendingPathComponent("\(m.name.replacingOccurrences(of: "/", with: "-"))-cloud-\(Int(Date().timeIntervalSince1970)).mp4")
        try FileManager.default.moveItem(at: tmp, to: out)
        return out
    }

    // MARK: history (Settings → Exports)

    /// The account's cloud renders, newest first (server list: status, credits, download until it expires).
    func listJobs(auth: BetterAuthStore, limit: Int = 30) async -> [[String: Any]]? {
        guard let (code, j) = try? await web("GET", "/api/cloud-render/jobs?limit=\(limit)", nil, auth: auth), code == 200 else { return nil }
        return j["jobs"] as? [[String: Any]] ?? []
    }

    /// Downloads a finished cloud render (any device, any session) into Documents/Exports and returns the file.
    func downloadJob(_ id: String, name: String, auth: BetterAuthStore) async throws -> URL {
        let (dc, dj) = try await web("GET", "/api/cloud-render/jobs/\(id)/download?format=json", nil, auth: auth)
        guard dc == 200, let link = (dj["url"] as? String).flatMap(URL.init(string:)) else { throw CloudError(Self.message(dc, dj)) }
        let (tmp, resp) = try await URLSession.shared.download(from: link)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw CloudError("Downloading the video failed. Try again.") }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appendingPathComponent("\(name.replacingOccurrences(of: "/", with: "-"))-cloud-\(id.prefix(8)).mp4")
        try? FileManager.default.removeItem(at: out)
        try FileManager.default.moveItem(at: tmp, to: out)
        return out
    }

    // MARK: files

    nonisolated private static func collect(_ root: URL) throws -> [FileEntry] {
        var out: [FileEntry] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        let rootPath = root.standardizedFileURL.path
        for case let url as URL in e {
            let v = try url.resourceValues(forKeys: Set(keys))
            guard v.isRegularFile == true else { continue }
            let rel = String(url.standardizedFileURL.path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let size = v.fileSize ?? 0
            let (sha, md5) = try hash(url, md5: size <= 94_371_840)
            out.append(FileEntry(path: rel, url: url, size: size, sha256: sha, md5: md5))
        }
        return out
    }

    nonisolated private static func hash(_ url: URL, md5 wantMD5: Bool) throws -> (String, String?) {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var sha = SHA256(), md5 = Insecure.MD5()
        while let chunk = try h.read(upToCount: 4 << 20), !chunk.isEmpty {
            sha.update(data: chunk); if wantMD5 { md5.update(data: chunk) }
        }
        let hex = { (d: any Sequence<UInt8>) in d.map { String(format: "%02x", $0) }.joined() }
        return (hex(sha.finalize()), wantMD5 ? hex(md5.finalize()) : nil)
    }

    // MARK: networking

    private func web(_ method: String, _ path: String, _ body: [String: Any]?, auth: BetterAuthStore) async throws -> (Int, [String: Any]) {
        guard let url = URL(string: path, relativeTo: base) else { throw CloudError("Bad address") }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
        req.setValue("subclip://", forHTTPHeaderField: "Origin")
        if let cookie = auth.client.getCookie() { req.setValue("\(cookie.name)=\(cookie.value)", forHTTPHeaderField: "Cookie") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body); req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:])
    }

    /// Render-service call with the job token; a 401 refreshes the token once.
    private func svcCall(_ method: String, _ path: String, _ body: [String: Any]?, auth: BetterAuthStore, retry: Bool = true) async throws -> [String: Any] {
        guard let service, let token, let url = URL(string: service.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path) else { throw CloudError("No render job") }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body); req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if code == 401, retry, let id = jobId {
            let (tc, tj) = try await web("POST", "/api/cloud-render/jobs/\(id)/token", [:], auth: auth)
            if tc == 200, let t = tj["token"] as? String { self.token = t; if let s = (tj["serviceUrl"] as? String).flatMap(URL.init(string:)) { self.service = s } }
            return try await svcCall(method, path, body, auth: auth, retry: false)
        }
        guard (200..<300).contains(code) else { throw CloudError(Self.message(code, j)) }
        return j
    }

    static func message(_ code: Int, _ j: [String: Any]) -> String {
        if let m = j["message"] as? String, !m.isEmpty { return m }
        switch j["error"] as? String {
        case "insufficient_credits": return "Not enough credits for this render."
        case "too_many_active_jobs": return "You already have the most cloud renders running. Try again when one finishes."
        case "too_long": return "This video is too long for a cloud render."
        case "quality_not_allowed": return "That quality isn't available for your account."
        case "service_unavailable", "rate_limit_unavailable": return "Cloud rendering is busy right now. Try again in a minute."
        case "rate_limited": return "Too many requests. Wait a moment and try again."
        case "expired": return "This render has expired (renders are kept for 7 days)."
        default: return code == 401 ? "Sign in again to use cloud rendering." : "Cloud render failed (\(code))."
        }
    }

    static func d(_ v: Any?) -> Double? { (v as? Double) ?? (v as? Int).map(Double.init) ?? (v as? NSNumber)?.doubleValue }
    static func duration(_ s: Double) -> String { s < 90 ? "\(Int(s.rounded())) s" : s < 5400 ? "\(Int((s / 60).rounded())) min" : String(format: "%.1f h", s / 3600) }
}

struct CloudError: LocalizedError { let message: String; init(_ m: String) { message = m }; var errorDescription: String? { message } }
