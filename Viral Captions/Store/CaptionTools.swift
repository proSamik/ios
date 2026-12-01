import Foundation
import SubclipComposition

/// Viral Captions' caption tools on top of the AI Editor's caption model (CaptionEdits.swift): canvas shape, export size,
/// words per line, position and colours. Every change is one undo step, written the way the renderer reads it.
extension EditorModel {
    // MARK: canvas (from the AI Editor's EditorTools)

    var refDimension: Double { min(canvas.width, canvas.height) }
    var aspectId: String { state["canvasConfig"]?["aspectRatio"]?.string ?? (canvas.height > canvas.width ? "9:16" : canvas.height == canvas.width ? "1:1" : "16:9") }

    /// Output size: 1080 on the short side (even numbers), like the AI Editor's default "2K".
    var exportSize: (Int, Int) {
        let f = 1080 / refDimension
        func even(_ d: Double) -> Int { Int((d * f / 2).rounded()) * 2 }
        return (even(canvas.width), even(canvas.height))
    }

    /// Changes the canvas shape. Clips that filled the old canvas fill the new one (letterboxed).
    func setAspect(_ id: String, source: String) throws {
        guard let a = ProjectStore.aspects.first(where: { $0.id == id }), id != aspectId || canvas.width != a.w || canvas.height != a.h else { return }
        let oldRef = refDimension, ow = canvas.width / oldRef, oh = canvas.height / oldRef
        let nref = min(a.w, a.h)
        var ops: [PatchOp] = [
            PatchOp(op: state["canvasConfig"]?["aspectRatio"] == nil ? .add : .replace, path: "/editorState/canvasConfig/aspectRatio", value: str(id)),
            PatchOp(op: .replace, path: "/editorState/canvasConfig/width", value: num(a.w)),
            PatchOp(op: .replace, path: "/editorState/canvasConfig/height", value: num(a.h)),
        ]
        for (i, m) in items("mediaData").enumerated() {
            let x = m["position"]?["x"]?.number ?? 0, y = m["position"]?["y"]?.number ?? 0
            let w = m["size"]?["width"]?.number ?? ow, h = m["size"]?["height"]?.number ?? oh
            guard abs(x) < 0.01, abs(y) < 0.01, abs(w - ow) < 0.02, abs(h - oh) < 0.02 else { continue }
            ops.append(PatchOp(op: .replace, path: "/editorState/mediaData/items/\(i)/size", value: obj(("width", num(a.w / nref)), ("height", num(a.h / nref)))))
            if m["fitMode"] == nil { ops.append(PatchOp(op: .add, path: "/editorState/mediaData/items/\(i)/fitMode", value: str("contain"))) }
        }
        try apply(ops, summary: "Canvas \(id)", source: source)
    }

    // MARK: captions

    var hasCaptions: Bool { !captionPages.isEmpty }
    var captionPresetID: String? { state["subtitleData"]?["dynamicCaptionStyleState"]?["activePresetId"]?.string }
    var wordsPerLine: Int { Int(state["subtitleData"]?["maxWordsPerPage"]?.number ?? Double(CaptionPresets.find(captionPresetID ?? "")?.maxWords ?? 3)) }
    var captionY: Double { captionLayout()?.y ?? 65 }

    /// Index of the caption page on screen at `t` seconds.
    func captionPage(at t: Double) -> Int? {
        let ms = t * 1000
        return captionPages.firstIndex { let s = $0["startMs"]?.number ?? 0; return ms >= s && ms < s + ($0["durationMs"]?.number ?? 0) }
    }

    /// Moves every caption to a height (percent from the top), keeping its size.
    func setCaptionY(_ y: Double, source: String) throws {
        guard let base = captionLayout() else { return }
        try setCaptionLayout(base, x: 50, y: min(92, max(8, y)), scale: 1, source: source)
    }

    /// Regroups the words into pages of at most `n` words (no new transcript, styles and key words stay).
    func setWordsPerLine(_ n: Int, source: String) throws {
        let words = state["subtitleData"]?["captions"]?.arrayValue ?? []
        guard !words.isEmpty else { return }
        let plain = words.enumerated().compactMap { i, c -> Captions.Word? in
            guard let t = c["text"]?.string, let s = c["startMs"]?.number, let e = c["endMs"]?.number else { return nil }
            return Captions.Word(w: t, s: s / 1000, e: e / 1000, priority: i)   // priority carries the index here
        }
        let groups = Captions.paginate(plain, maxWords: max(1, min(8, n)))
        let ms = { (d: Double) in (d * 1000).rounded() }
        var pages: [JSON] = [], counts: [JSON] = [], running = 0
        for g in groups where !g.isEmpty {
            let s = ms(g[0].s), e = ms(g[g.count - 1].e)
            pages.append(obj(("text", str(g.map(\.w).joined(separator: " "))), ("startMs", num(s)), ("durationMs", num(max(100, e - s))),
                             ("tokens", .array(g.map { obj(("text", str($0.w)), ("fromMs", num(ms($0.s))), ("toMs", num(ms($0.e)))) }))))
            running += g.count; counts.append(num(Double(running)))
        }
        let base = "/editorState/subtitleData/"
        try apply([PatchOp(op: .add, path: base + "pages", value: .array(pages)),
                   PatchOp(op: .add, path: base + "sentenceBoundaries", value: .array(counts)),
                   PatchOp(op: .add, path: base + "maxWordsPerPage", value: num(Double(n)))],
                  summary: n == 1 ? "One word at a time" : "\(n) words per line", source: source)
    }

    /// Text colour (plain words) and highlight colour (key words). nil leaves that one as it is.
    func setCaptionColors(text: String?, highlight: String?, source: String) throws {
        guard let sd = state["subtitleData"], text != nil || highlight != nil else { return }
        let base = "/editorState/subtitleData/"
        var ops: [PatchOp] = []
        var st = sd["dynamicCaptionStyleState"]?["advancedStyle"] ?? sd["advancedStyle"] ?? sd["style"] ?? obj()
        if let text { st["textColor"] = str(text) }
        ops += [PatchOp(op: .add, path: base + "style", value: st), PatchOp(op: .add, path: base + "advancedStyle", value: st)]
        if sd["dynamicCaptionStyleState"] != nil {
            ops += [PatchOp(op: .add, path: base + "dynamicCaptionStyleState/style", value: st),
                    PatchOp(op: .add, path: base + "dynamicCaptionStyleState/advancedStyle", value: st)]
            if var pri = sd["dynamicCaptionStyleState"]?["priorityStyles"], pri != .null {
                if let text, var b = pri["base"] { b["textColor"] = str(text); pri["base"] = b }
                if let highlight {
                    for k in ["mildImportant", "important"] { if var o = pri[k] { o["textColor"] = str(highlight); pri[k] = o } }
                }
                ops.append(PatchOp(op: .add, path: base + "dynamicCaptionStyleState/priorityStyles", value: pri))
            }
        }
        let words: [JSON] = (sd["captions"]?.arrayValue ?? []).map { c in
            var c = c
            let p = Int(c["priority"]?.number ?? 0)
            let color = p == 0 ? text : highlight
            guard let color else { return c }
            var o = c["wordStyleOverride"] ?? obj()
            if o == .null { o = obj() }
            o["textColor"] = str(color)
            c["wordStyleOverride"] = o
            return c
        }
        ops.append(PatchOp(op: .add, path: base + "captions", value: .array(words)))
        try apply(ops, summary: "Caption colours", source: source)
    }

    /// Current colours, for the swatches.
    var captionTextColor: String? {
        let sd = state["subtitleData"]
        return (sd?["captions"]?.arrayValue ?? []).first { ($0["priority"]?.number ?? 0) == 0 }?["wordStyleOverride"]?["textColor"]?.string
            ?? (sd?["dynamicCaptionStyleState"]?["advancedStyle"] ?? sd?["style"])?["textColor"]?.string
    }
    var captionHighlightColor: String? {
        let sd = state["subtitleData"]
        return (sd?["captions"]?.arrayValue ?? []).first { ($0["priority"]?.number ?? 0) > 0 }?["wordStyleOverride"]?["textColor"]?.string
            ?? sd?["dynamicCaptionStyleState"]?["priorityStyles"]?["important"]?["textColor"]?.string
    }

    // MARK: Viral Captions project facts (vc-meta.json next to project.json)

    struct Meta: Codable { var language: String?; var lastExport: String?; var exportedAt: Date? }

    var meta: Meta { ProjectMeta.load(dir) }
    func updateMeta(_ change: (inout Meta) -> Void) { var m = ProjectMeta.load(dir); change(&m); ProjectMeta.save(m, dir) }
}

enum ProjectMeta {
    static func load(_ dir: URL) -> EditorModel.Meta {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("vc-meta.json")), let m = try? JSONDecoder.iso.decode(EditorModel.Meta.self, from: d) else { return .init() }
        return m
    }
    static func save(_ m: EditorModel.Meta, _ dir: URL) {
        if let d = try? JSONEncoder.iso.encode(m) { try? d.write(to: dir.appendingPathComponent("vc-meta.json"), options: .atomic) }
        NotificationCenter.default.post(name: .projectsChanged, object: nil)
    }
}

extension Notification.Name {
    static let projectsChanged = Notification.Name("projectsChanged")
    /// A project's thumb.jpg was written (object: the project id, its folder name).
    static let projectThumbSaved = Notification.Name("projectThumbSaved")
}
