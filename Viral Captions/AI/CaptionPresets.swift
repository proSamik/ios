import Foundation

/// One of the desktop editor's caption styles (see scripts/make-caption-presets.sh).
struct CaptionPreset: Identifiable, @unchecked Sendable {
    let id: String
    let name: String
    let maxWords: Int
    /// Full base style: the desktop default with the preset's style on top.
    let style: [String: Any]
    /// `base`, `mildImportant`, `important` word styles, or nil when every word looks the same.
    let priorityStyles: [String: Any]?
    let clipTemplates: [String: Any]
    let thumbnail: URL?
    let video: URL?
}

enum CaptionPresets {
    static let all: [CaptionPreset] = {
        guard let url = Bundle.main.url(forResource: "payload/caption-presets", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["presets"] as? [[String: Any]] else { return [] }
        return list.compactMap { p in
            guard let id = p["id"] as? String, let style = p["style"] as? [String: Any] else { return nil }
            return CaptionPreset(id: id, name: p["name"] as? String ?? id, maxWords: p["maxWords"] as? Int ?? 3, style: style,
                                 priorityStyles: p["priorityStyles"] as? [String: Any], clipTemplates: p["clipTemplates"] as? [String: Any] ?? [:],
                                 thumbnail: (p["thumbnail"] as? String).flatMap(URL.init(string:)), video: (p["video"] as? String).flatMap(URL.init(string:)))
        }
    }()

    static func find(_ id: String) -> CaptionPreset? { all.first { $0.id == id } }

    /// Used only if the bundled file is missing.
    static let fallback = CaptionPreset(id: "bold-clean", name: "Bold", maxWords: 4,
                                        style: ["font": "Montserrat", "fontSize": 90, "fontWeight": 700, "textColor": "#FFFFFF", "textAlign": "center",
                                                "fontStyle": "normal", "textTransform": "none", "lineHeight": 1.05, "maxWidthPercent": 70,
                                                "shadowColor": "#000000", "shadowBlur": 30, "animationWordType": "noAnimation", "highlightMode": "none",
                                                "position": ["x": 50, "y": 65]],
                                        priorityStyles: nil, clipTemplates: [:], thumbnail: nil, video: nil)
}

/// Key words for a caption style from subclip.app's caption AI (POST /api/dynamic-captions/intelligence,
/// the endpoint the desktop uses). No sign-in or credits; rate-limited per network, so callers reuse results.
enum CaptionIntelligence {
    struct Result { let priorities: [Int]; let pages: [[Int]]? }

    static func analyze(_ words: [Captions.Word], templateId: String, language: String = "auto") async -> Result? {
        let base = "https://www.subclip.app/api/dynamic-captions/intelligence"
        var list: [[String: Any]] = []
        for (i, w) in words.enumerated() {
            let item: [String: Any] = ["id": "w\(i)", "text": w.w, "startMs": Int(w.s * 1000), "endMs": Int(w.e * 1000)]
            list.append(item)
        }
        let body: [String: Any] = ["language": language.isEmpty ? "auto" : language, "templateId": templateId, "words": list]
        guard let url = URL(string: base), let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
        req.httpBody = data
        guard let (resp, http) = try? await URLSession.shared.data(for: req), let code = (http as? HTTPURLResponse)?.statusCode else { return nil }
        var json = try? JSONSerialization.jsonObject(with: resp) as? [String: Any]
        if code == 202, let runId = json?["runId"] as? String {
            // Long transcripts run as a background job: poll for up to about 30 seconds (key words are a nice-to-have;
            // captions must not wait minutes for them).
            json = nil
            for _ in 0..<10 {
                if Task.isCancelled { return nil }
                try? await Task.sleep(for: .seconds(3))
                guard let u = URL(string: base + "/status?runId=\(runId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? runId)") else { return nil }
                var r = URLRequest(url: u, timeoutInterval: 10)
                r.setValue("ios-app", forHTTPHeaderField: "X-Subclip-Client")
                guard let (d, h) = try? await URLSession.shared.data(for: r), let hc = (h as? HTTPURLResponse)?.statusCode else { continue }
                if hc == 400 || hc == 403 { return nil } // failed or not ours
                guard hc == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                if j["status"] as? String == "COMPLETED", let out = j["data"] as? [String: Any] { json = out; break }
            }
        } else if code != 200 { return nil }
        guard let json, let list = json["words"] as? [[String: Any]] else { return nil }
        var priorities = [Int](repeating: 0, count: words.count)
        for w in list {
            guard let id = w["id"] as? String, let i = Int(id.dropFirst()), i < words.count else { continue }
            priorities[i] = min(2, max(0, (w["priority"] as? Int) ?? 0))
        }
        // Pages are used only if they cover every word exactly once, in order.
        var pages: [[Int]]? = (json["pages"] as? [[String: Any]])?.map { ($0["wordIds"] as? [String] ?? []).compactMap { Int($0.dropFirst()) } }
        if let p = pages, p.flatMap({ $0 }) != Array(0..<words.count) || p.contains(where: \.isEmpty) { pages = nil }
        return Result(priorities: priorities, pages: pages)
    }
}
