import Foundation
import SubclipComposition

/// Copied from the AI Editor (Sources/AI/Captions.swift); Viral Captions passes the spoken language through.
/// Word-by-word captions from the on-device transcript, styled with the desktop editor's caption presets
/// (Resources/payload/caption-presets.json, exported by scripts/make-caption-presets.sh) and written exactly
/// the way the desktop's applyPreset does: `subtitleData.style`/`advancedStyle`, `dynamicCaptionStyleState`,
/// per-word `wordStyleOverride` from the preset's priority styles, and pages sized by the preset.
/// Key words (priority 1 = mildly important, 2 = important) come from subclip.app's caption AI, the same
/// endpoint the desktop uses (no sign-in, no credits); without it every word is plain.
/// Caption font sizes are in the player's 1920-wide reference, so 130 is about 73 px on a 1080-wide canvas.
@MainActor
enum Captions {
    static let referenceWidth = 1920.0

    struct Word { var w: String; var s: Double; var e: Double; var priority = 0; var hidden = false }

    /// Old style names (from earlier builds and AI prompts) mapped to presets.
    static func presetID(_ name: String?) -> String? {
        guard let n = name?.lowercased(), !n.isEmpty else { return nil }
        let legacy = ["bold": "bold-clean", "spotlight": "ivory-spotlight", "cinematic": "kinetic-yellow", "outline": "kinetic", "storyteller": "serif-storyteller", "clean": "minimalist-white"]
        return CaptionPresets.find(n)?.id ?? legacy[n]
    }

    /// Builds captions for the spoken words in the project (or one clip) and writes them as one undo step.
    /// `script` is the exact text that was spoken (for TTS or a known script): its words replace misheard ones and keep the speech timing.
    static func add(_ m: EditorModel, clip: String?, script: String?, maxWords: Int?, style name: String?, positionY: Double?, positionX: Double? = nil,
                    fontSize: Double?, textColor: String?, highlightColor: String?, emphasis: Bool = true, language: String = "auto", cloud: CloudTranscriber? = nil, source: String) async throws -> [String: Any] {
        let tx = try await MediaInsight.transcript(m, only: clip, language: language, cloud: cloud)
        var words = (tx["words"]?.arrayValue ?? []).compactMap { w -> Word? in
            guard let t = w["w"]?.string, let s = w["s"]?.number, let e = w["e"]?.number else { return nil }
            return Word(w: t, s: s, e: e)
        }
        if words.isEmpty, let failure = tx["clips"]?.arrayValue?.compactMap({ $0["error"]?.string }).first { throw EditError.invalid(failure) }
        guard !words.isEmpty else { return ["ok": false, "message": "No speech found in the clips with sound."] }
        if let script, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { words = align(script: script, to: words) }
        let preset = CaptionPresets.find(presetID(name) ?? activePresetID(m) ?? "bold-clean") ?? CaptionPresets.fallback
        return try await write(m, words: words, preset: preset, maxWords: maxWords, positionY: positionY, positionX: positionX, fontSize: fontSize,
                               textColor: textColor, highlightColor: highlightColor, emphasis: emphasis, keepPriorities: false, language: language, source: source)
    }

    /// Re-styles the captions already in the project with another preset (no new transcript).
    static func restyle(_ m: EditorModel, preset id: String, positionY: Double?, positionX: Double? = nil, maxWords: Int? = nil, textColor: String? = nil, highlightColor: String? = nil,
                        emphasis: Bool = true, source: String) async throws -> [String: Any] {
        let words = existingWords(m)
        guard !words.isEmpty else { return ["ok": false, "message": "There are no captions yet. Add captions first."] }
        let preset = CaptionPresets.find(presetID(id) ?? id) ?? CaptionPresets.fallback
        return try await write(m, words: words, preset: preset, maxWords: maxWords, positionY: positionY, positionX: positionX, fontSize: nil, textColor: textColor,
                               highlightColor: highlightColor, emphasis: emphasis, keepPriorities: true, source: source)
    }

    static func remove(_ m: EditorModel, source: String) throws {
        _ = try m.apply([PatchOp(op: .add, path: "/editorState/subtitleData/pages", value: .array([])),
                         PatchOp(op: .add, path: "/editorState/subtitleData/captions", value: .array([]))],
                        summary: "Remove captions", source: source)
    }

    static func activePresetID(_ m: EditorModel) -> String? {
        m.state["subtitleData"]?["dynamicCaptionStyleState"]?["activePresetId"]?.string
    }

    static func hasCaptions(_ m: EditorModel) -> Bool { !(m.state["subtitleData"]?["captions"]?.arrayValue ?? []).isEmpty }

    static func existingWords(_ m: EditorModel) -> [Word] {
        (m.state["subtitleData"]?["captions"]?.arrayValue ?? []).compactMap { c in
            guard let t = c["text"]?.string, let s = c["startMs"]?.number, let e = c["endMs"]?.number else { return nil }
            return Word(w: t, s: s / 1000, e: e / 1000, priority: Int(c["priority"]?.number ?? 0), hidden: c["hidden"]?.boolValue == true)
        }
    }

    private static func write(_ m: EditorModel, words input: [Word], preset: CaptionPreset, maxWords: Int?, positionY: Double?, positionX: Double? = nil, fontSize: Double?,
                              textColor: String?, highlightColor: String?, emphasis: Bool, keepPriorities: Bool, language: String = "auto", source: String) async throws -> [String: Any] {
        var words = input
        let perPage = max(1, min(8, maxWords ?? preset.maxWords))
        // Key words: reuse the ones we have (re-style), else ask the caption AI (best effort).
        var aiPages: [[Int]]?
        var emphasisNote: String?
        let havePriorities = keepPriorities && words.contains { $0.priority > 0 }
        if !emphasis {
            for i in words.indices { words[i].priority = 0 }
        } else if !havePriorities && preset.priorityStyles != nil {
            if let r = await CaptionIntelligence.analyze(words, templateId: preset.id, language: language) {
                for i in words.indices { words[i].priority = r.priorities[i] }
                aiPages = r.pages
            } else { emphasisNote = "Key-word highlights need a connection to subclip.app; captions were added without them." }
        }
        let groups: [[Int]] = {
            if let aiPages, aiPages.allSatisfy({ $0.count <= perPage }) { return aiPages }
            var out: [[Int]] = [], i = 0
            for page in paginate(words, maxWords: perPage) { out.append(Array(i..<(i + page.count))); i += page.count }
            return out
        }()

        // Base style: the preset's (already merged onto the desktop default), then the caller's tweaks.
        var st = preset.style
        var y = positionY
        var burned: String?
        if y == nil {
            let preferred = dbl((st["position"] as? [String: Any])?["y"]) ?? 65
            let scan = await BurnedText.scan(m)
            let fs = dbl(st["fontSize"]) ?? 100
            let half = (fs * m.canvas.width / referenceWidth * (dbl(st["lineHeight"]) ?? 1.1) * Double(perPage > 3 ? 2 : 1) / 2 + fs * m.canvas.width / referenceWidth * 0.4) / m.canvas.height
            if let clear = BurnedText.clearCaptionY(scan.hits, samples: scan.samples, preferred: preferred, halfHeight: half) {
                y = clear.y
                burned = "The video already has text burned in around \(Int(clear.textY.rounded()))% down (maybe its own captions). New captions sit at \(Int(clear.y.rounded()))% to stay clear of it."
            }
        }
        // A caption the user dragged sideways stays where they put it.
        if let y { st["position"] = ["x": max(5, min(95, positionX ?? 50)), "y": max(10, min(90, y))] }
        if let fontSize { st["fontSize"] = fontSize }
        if let textColor { st["textColor"] = textColor }
        if let highlightColor { st["highlighterColor"] = highlightColor }

        let ms = { (d: Double) in Int((d * 1000).rounded()) }
        let pri = preset.priorityStyles
        func override(_ p: Int) -> [String: Any]? {
            guard let pri else { return nil }
            var o = pri["base"] as? [String: Any] ?? [:]
            if p == 1, let x = pri["mildImportant"] as? [String: Any] { o.merge(x) { $1 } }
            if p == 2, let x = pri["important"] as? [String: Any] { o.merge(x) { $1 } }
            if p == 0, let textColor { o["textColor"] = textColor }
            if let fontSize, let f = dbl(o["fontSize"]), let base = dbl(preset.style["fontSize"]), base > 0 { o["fontSize"] = f * fontSize / base }
            return o
        }
        let capJSON: [[String: Any]] = words.enumerated().map { i, w in
            var c: [String: Any] = ["id": "cap-\(i)", "text": w.w, "startMs": ms(w.s), "endMs": ms(w.e), "timestampMs": ms(w.s),
                                    "priority": w.priority, "isPowerWord": w.priority == 2]
            if let o = override(w.priority) { c["wordStyleOverride"] = o }
            if w.hidden { c["hidden"] = true }   // hidden words stay hidden through restyles
            return c
        }
        let pageJSON: [[String: Any]] = groups.map { g in
            let s = ms(words[g[0]].s), e = ms(words[g[g.count - 1]].e)
            return ["text": g.map { words[$0].w }.joined(separator: " "), "startMs": s, "durationMs": max(100, e - s),
                    "tokens": g.map { ["text": words[$0].w, "fromMs": ms(words[$0].s), "toMs": ms(words[$0].e)] }]
        }
        var counts: [Int] = [], running = 0
        for g in groups { running += g.count; counts.append(running) }
        var state: [String: Any] = ["styleMode": "advanced", "style": st, "advancedStyle": st, "activePresetId": preset.id,
                                    "clipTemplates": preset.clipTemplates, "clipStyles": [Any]()]
        if let pri { state["priorityStyles"] = pri }
        let base = "/editorState/subtitleData/"
        let ops: [PatchOp] = [
            PatchOp(op: .add, path: base + "pages", value: try JSON.from(pageJSON)),
            PatchOp(op: .add, path: base + "captions", value: try JSON.from(capJSON)),
            PatchOp(op: .add, path: base + "sentenceBoundaries", value: try JSON.from(counts)),
            PatchOp(op: .add, path: base + "styleMode", value: .string("advanced")),
            PatchOp(op: .add, path: base + "style", value: try JSON.from(st)),
            PatchOp(op: .add, path: base + "advancedStyle", value: try JSON.from(st)),
            PatchOp(op: .add, path: base + "clipStyles", value: .array([])),
            PatchOp(op: .add, path: base + "maxWordsPerPage", value: num(Double(perPage))),
            PatchOp(op: .add, path: base + "autoRearrange", value: .bool(false)),
            PatchOp(op: .add, path: base + "showDynamicCaptionsLayer", value: .bool(true)),
            PatchOp(op: .add, path: base + "showSubtitleLayer", value: .bool(false)),
            PatchOp(op: .add, path: base + "dynamicCaptionStyleState", value: try JSON.from(state)),
        ]
        _ = try m.apply(ops, summary: "Captions: \(preset.name) (\(groups.count) pages)", source: source)
        var out: [String: Any] = ["ok": true, "style": preset.id, "words": words.count, "pages": groups.count,
                                  "keyWords": words.filter { $0.priority > 0 }.count,
                                  "preview": groups.prefix(4).map { $0.map { words[$0].w }.joined(separator: " ") },
                                  "next": "Run check_layout and check_timing, then view_frame on a few caption pages."]
        if let burned { out["burnedInText"] = burned }
        if let emphasisNote { out["note"] = emphasisNote }
        return out
    }

    private static func dbl(_ v: Any?) -> Double? { (v as? Double) ?? (v as? Int).map(Double.init) ?? (v as? NSNumber)?.doubleValue }

    /// 2-`maxWords` words per page, breaking at sentence ends, pauses and commas, never leaving a one-word page when it can join a neighbour.
    static func paginate(_ words: [Word], maxWords: Int) -> [[Word]] {
        var groups: [[Word]] = [], cur: [Word] = []
        for w in words {
            if let last = cur.last, cur.count >= maxWords || w.s - last.e > 0.5 || ".?!".contains(last.w.last ?? " ") || (last.w.hasSuffix(",") && cur.count >= 2) {
                groups.append(cur); cur = []
            }
            cur.append(w)
        }
        if !cur.isEmpty { groups.append(cur) }
        guard maxWords > 1 else { return groups }
        var out: [[Word]] = []
        for g in groups {
            if var prev = out.last, g.count == 1 || prev.count == 1, prev.count + g.count <= maxWords + 1, !".?!".contains(prev.last?.w.last ?? " ") || prev.count == 1 {
                prev += g; out[out.count - 1] = prev
            } else { out.append(g) }
        }
        return out
    }

    /// Puts the script's words on the recognised timing (longest common subsequence on normalised words);
    /// unmatched script words share the time between their matched neighbours.
    static func align(script: String, to heard: [Word]) -> [Word] {
        let sw = script.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let norm = { (s: String) in s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" } }
        let a = sw.map(norm), b = heard.map { norm($0.w) }
        let n = a.count, k = b.count
        guard n > 0, k > 0 else { return heard }
        var dp = Array(repeating: Array(repeating: 0, count: k + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) { for j in stride(from: k - 1, through: 0, by: -1) {
            dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
        } }
        var match = [Int?](repeating: nil, count: n)
        var i = 0, j = 0
        while i < n && j < k {
            if a[i] == b[j] { match[i] = j; i += 1; j += 1 } else if dp[i + 1][j] >= dp[i][j + 1] { i += 1 } else { j += 1 }
        }
        var out: [Word] = []
        var idx = 0
        while idx < n {
            if let m = match[idx] { out.append(Word(w: sw[idx], s: heard[m].s, e: heard[m].e)); idx += 1; continue }
            // run of unmatched script words between two matched ones: spread over the unmatched heard words' span
            var end = idx; while end < n && match[end] == nil { end += 1 }
            let prevHeard = idx > 0 ? match[idx - 1] : nil, nextHeard = end < n ? match[end] : nil
            let from = prevHeard.map { heard[$0].e } ?? heard[0].s
            let to = nextHeard.map { heard[$0].s } ?? heard[k - 1].e
            let count = end - idx, span = max(0.15 * Double(count), to - from)
            for q in 0..<count {
                let s = from + span * Double(q) / Double(count)
                out.append(Word(w: sw[idx + q], s: s, e: s + span / Double(count)))
            }
            idx = end
        }
        return out
    }
}

extension JSON {
    static func from(_ any: Any) throws -> JSON { try JSON.parse(JSONSerialization.data(withJSONObject: any)) }
}
