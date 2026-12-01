import Foundation
import SubclipComposition

/// Editing caption segments one by one (a "segment" is a page: the words shown together) and moving or
/// resizing all captions from the canvas. Captions live in `editorState.subtitleData`: `pages` (with tokens)
/// say what shows when; `captions` (one per word) carry each word's timing, key-word priority and style.
/// The renderer matches words to page tokens by time and text, so both are always changed together.
extension EditorModel {
    static func captionIndex(_ id: String?) -> Int? {
        guard let id, id.hasPrefix("caption-page-") else { return nil }
        return Int(id.dropFirst("caption-page-".count))
    }

    var captionPages: [JSON] { state["subtitleData"]?["pages"]?.arrayValue ?? [] }
    private var captionWords: [JSON] { state["subtitleData"]?["captions"]?.arrayValue ?? [] }

    /// Indices into `captions` of the words shown by page `i` (matched by token start time and text, else by time).
    private func wordIndices(page i: Int) -> [Int] {
        let pages = captionPages, words = captionWords
        guard pages.indices.contains(i) else { return [] }
        let tokens = pages[i]["tokens"]?.arrayValue ?? []
        let keys = Set(tokens.map { "\(Int($0["fromMs"]?.number ?? -1))|\($0["text"]?.string ?? "")" })
        var hit = words.indices.filter { keys.contains("\(Int(words[$0]["startMs"]?.number ?? -2))|\(words[$0]["text"]?.string ?? "")") }
        if hit.isEmpty {
            let s = pages[i]["startMs"]?.number ?? 0, e = s + (pages[i]["durationMs"]?.number ?? 0)
            hit = words.indices.filter { let w = words[$0]["startMs"]?.number ?? -1; return w >= s - 1 && w < e }
        }
        return hit
    }

    private func boundaries(_ pages: [JSON]) -> JSON {
        var out: [JSON] = [], n = 0
        for p in pages { n += p["tokens"]?.arrayValue?.count ?? 0; out.append(num(Double(n))) }
        return .array(out)
    }

    private func writeCaptions(pages: [JSON], words: [JSON], summary: String, source: String) throws {
        let base = "/editorState/subtitleData/"
        try apply([PatchOp(op: .add, path: base + "pages", value: .array(pages)),
                   PatchOp(op: .add, path: base + "captions", value: .array(words)),
                   PatchOp(op: .add, path: base + "sentenceBoundaries", value: boundaries(pages))], summary: summary, source: source)
    }

    /// Moves or trims one segment; it can't overlap its neighbours. Word timings stretch with it.
    func retimeCaption(_ i: Int, start: Double, end: Double, source: String) throws {
        var pages = captionPages, words = captionWords
        guard pages.indices.contains(i) else { throw EditError.notFound("caption \(i)") }
        let oldS = pages[i]["startMs"]?.number ?? 0, oldD = max(1, pages[i]["durationMs"]?.number ?? 1)
        let prevEnd = i > 0 ? (pages[i - 1]["startMs"]?.number ?? 0) + (pages[i - 1]["durationMs"]?.number ?? 0) : 0
        let nextStart = i + 1 < pages.count ? (pages[i + 1]["startMs"]?.number ?? .greatestFiniteMagnitude) : duration * 1000
        var s = (start * 1000).rounded(), e = (end * 1000).rounded()
        if e - s < 100 { throw EditError.invalid("caption too short") }
        let len = e - s
        s = max(prevEnd, s); e = min(nextStart, max(s + 100, e))
        if abs(len - (end - start) * 1000) < 1, e - s < len { // a move that hit a neighbour keeps its length
            if s == prevEnd { e = min(nextStart, s + len) } else { s = max(prevEnd, e - len) }
        }
        let k = (e - s) / oldD
        let map = { (t: Double) in (s + (t - oldS) * k).rounded() }
        let idx = wordIndices(page: i)
        var page = pages[i]
        page["startMs"] = num(s); page["durationMs"] = num(e - s)
        page["tokens"] = .array((page["tokens"]?.arrayValue ?? []).map { t in
            var t = t; t["fromMs"] = num(map(t["fromMs"]?.number ?? oldS)); t["toMs"] = num(map(t["toMs"]?.number ?? oldS)); return t
        })
        pages[i] = page
        for j in idx {
            var w = words[j]
            let ws = map(w["startMs"]?.number ?? oldS)
            w["startMs"] = num(ws); w["endMs"] = num(map(w["endMs"]?.number ?? oldS))
            if w["timestampMs"] != nil { w["timestampMs"] = num(ws) }
            words[j] = w
        }
        try writeCaptions(pages: pages, words: words, summary: "Retimed caption “\(page["text"]?.string?.prefix(24) ?? "")”", source: source)
    }

    func deleteCaption(_ i: Int, source: String) throws {
        var pages = captionPages, words = captionWords
        guard pages.indices.contains(i) else { throw EditError.notFound("caption \(i)") }
        let text = pages[i]["text"]?.string ?? ""
        let drop = Set(wordIndices(page: i))
        pages.remove(at: i)
        words = words.enumerated().filter { !drop.contains($0.offset) }.map(\.element)
        try writeCaptions(pages: pages, words: words, summary: "Deleted caption “\(text.prefix(24))”", source: source)
    }

    /// New words for one segment, spread evenly over its time. They take the plain word style.
    func editCaptionText(_ i: Int, text: String, source: String) throws {
        var pages = captionPages, words = captionWords
        guard pages.indices.contains(i) else { throw EditError.notFound("caption \(i)") }
        let parts = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
        guard !parts.isEmpty else { try deleteCaption(i, source: source); return }
        let s = pages[i]["startMs"]?.number ?? 0, d = max(100, pages[i]["durationMs"]?.number ?? 100)
        let idx = wordIndices(page: i)
        let wasHidden = isCaptionHidden(i)
        // Plain-word style: an existing plain word's override, else the style's base.
        let plain = idx.compactMap { words[$0]["priority"]?.number == 0 ? words[$0]["wordStyleOverride"] : nil }.first
            ?? state["subtitleData"]?["dynamicCaptionStyleState"]?["priorityStyles"]?["base"]
        let step = d / Double(parts.count)
        var tokens: [JSON] = [], newWords: [JSON] = []
        for (k, w) in parts.enumerated() {
            let a = (s + Double(k) * step).rounded(), b = (s + Double(k + 1) * step).rounded()
            tokens.append(obj(("text", str(w)), ("fromMs", num(a)), ("toMs", num(b))))
            var c = obj(("id", str("cap-e\(i)-\(k)-\(Int(Date().timeIntervalSince1970) % 100000)")), ("text", str(w)), ("startMs", num(a)), ("endMs", num(b)),
                        ("timestampMs", num(a)), ("priority", num(0)), ("isPowerWord", .bool(false)))
            if let plain, plain != .null { c["wordStyleOverride"] = plain }
            if wasHidden { c["hidden"] = .bool(true) }
            newWords.append(c)
        }
        var page = pages[i]
        page["text"] = str(parts.joined(separator: " ")); page["tokens"] = .array(tokens)
        pages[i] = page
        let at = idx.min() ?? words.firstIndex { ($0["startMs"]?.number ?? 0) >= s } ?? words.count
        let drop = Set(idx)
        var out = words.enumerated().filter { !drop.contains($0.offset) }.map(\.element)
        out.insert(contentsOf: newWords, at: min(at, out.count))
        words = out
        try writeCaptions(pages: pages, words: words, summary: "Edited caption", source: source)
    }

    // MARK: hiding a segment

    /// True when every word of segment `i` carries `hidden: true` (the shared caption format: the desktop's SubtitleLayer
    /// and the bundled web renderer skip hidden words, in the preview and in exports).
    func isCaptionHidden(_ i: Int) -> Bool {
        let words = captionWords, idx = wordIndices(page: i)
        return !idx.isEmpty && idx.allSatisfy { words[$0]["hidden"]?.boolValue == true }
    }

    /// Hides or shows segment `i` (sets or removes `hidden` on its words). One undo step.
    func setCaptionHidden(_ i: Int, _ hidden: Bool, source: String) throws {
        var words = captionWords
        guard captionPages.indices.contains(i) else { throw EditError.notFound("caption \(i)") }
        let idx = wordIndices(page: i)
        guard !idx.isEmpty else { throw EditError.invalid("This caption has no words to hide.") }
        for j in idx {
            words[j]["hidden"] = hidden ? .bool(true) : nil
        }
        let text = captionPages[i]["text"]?.string?.prefix(24) ?? ""
        try apply([PatchOp(op: .add, path: "/editorState/subtitleData/captions", value: .array(words))],
                  summary: hidden ? "Hid caption “\(text)”" : "Showed caption “\(text)”", source: source)
    }

    // MARK: moving and resizing all captions from the canvas

    struct CaptionLayout { let style: JSON; let words: [JSON]; let x: Double; let y: Double }

    func captionLayout() -> CaptionLayout? {
        guard let sd = state["subtitleData"], !captionWords.isEmpty else { return nil }
        let st = sd["dynamicCaptionStyleState"]?["advancedStyle"] ?? sd["advancedStyle"] ?? sd["style"] ?? obj()
        return CaptionLayout(style: st, words: captionWords, x: st["position"]?["x"]?.number ?? 50, y: st["position"]?["y"]?.number ?? 65)
    }

    /// Writes the captions' centre (percent) and size (scale of the starting size) from a gesture.
    func setCaptionLayout(_ base: CaptionLayout, x: Double, y: Double, scale: Double, source: String) throws {
        var st = base.style
        st["position"] = obj(("x", num((x * 10).rounded() / 10)), ("y", num((y * 10).rounded() / 10)))
        let s = min(6, max(0.2, scale))
        if abs(s - 1) > 0.001, let f = st["fontSize"]?.number { st["fontSize"] = num((f * s).rounded()) }
        let sdp = "/editorState/subtitleData/"
        var ops = [PatchOp(op: .add, path: sdp + "style", value: st), PatchOp(op: .add, path: sdp + "advancedStyle", value: st)]
        if state["subtitleData"]?["dynamicCaptionStyleState"] != nil {
            ops.append(PatchOp(op: .add, path: sdp + "dynamicCaptionStyleState/style", value: st))
            ops.append(PatchOp(op: .add, path: sdp + "dynamicCaptionStyleState/advancedStyle", value: st))
        }
        if abs(s - 1) > 0.001 {
            let words: [JSON] = base.words.map { w in
                guard let f = w["wordStyleOverride"]?["fontSize"]?.number else { return w }
                var w = w; var o = w["wordStyleOverride"]!; o["fontSize"] = num((f * s).rounded()); w["wordStyleOverride"] = o; return w
            }
            ops.append(PatchOp(op: .add, path: sdp + "captions", value: .array(words)))
        }
        try apply(ops, summary: "Moved captions", source: source)
    }
}
