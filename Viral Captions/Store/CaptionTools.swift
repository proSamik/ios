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
    var captionX: Double { captionLayout()?.x ?? 50 }

    /// Index of the caption page on screen at `t` seconds.
    func captionPage(at t: Double) -> Int? {
        let ms = t * 1000
        return captionPages.firstIndex { let s = $0["startMs"]?.number ?? 0; return ms >= s && ms < s + ($0["durationMs"]?.number ?? 0) }
    }

    /// Moves every caption to a height (percent from the top), keeping its size. A preset spot also re-centres it.
    func setCaptionY(_ y: Double, source: String) throws {
        guard let base = captionLayout() else { return }
        try setCaptionLayout(base, x: 50, y: min(92, max(8, y)), scale: 1, summary: "Moved captions", source: source)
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

    // MARK: one change to every caption style

    /// Applies one change to every place a caption's look is stored, as one undo step:
    /// - the page style (`style`, `advancedStyle` and their copies in `dynamicCaptionStyleState`), which the renderer draws
    ///   plain words with;
    /// - the key-word styles (`dynamicCaptionStyleState.priorityStyles`: `base`, `mildImportant`, `important`), which words
    ///   added later by Edit text take;
    /// - each word's own `wordStyleOverride` (`word` gets the override and the word's priority). The renderer reads a word's
    ///   field from its override first and the page style second, so a page-only change would miss every word that has one.
    /// `from` is a snapshot of `subtitleData` (a live gesture restyles from the state it started with, so steps don't compound).
    func restyleCaptions(from snapshot: JSON? = nil, summary: String, source: String, touchWords: Bool = true, page: (JSON) -> JSON,
                         priority: (String, JSON) -> JSON, word: (JSON, Int) -> JSON) throws {
        guard let sd = snapshot ?? state["subtitleData"], hasCaptions else { throw EditError.invalid("There are no captions yet. Add captions first.") }
        let base = "/editorState/subtitleData/"
        var ops: [PatchOp] = []
        for key in ["style", "advancedStyle"] where sd[key] != nil && sd[key] != .null {
            ops.append(PatchOp(op: .add, path: base + key, value: page(sd[key]!)))
        }
        if let dyn = sd["dynamicCaptionStyleState"], dyn != .null {
            for key in ["style", "advancedStyle"] where dyn[key] != nil && dyn[key] != .null {
                ops.append(PatchOp(op: .add, path: base + "dynamicCaptionStyleState/" + key, value: page(dyn[key]!)))
            }
            if var pri = dyn["priorityStyles"], pri != .null {
                for key in ["base", "mildImportant", "important"] where pri[key] != nil && pri[key] != .null { pri[key] = priority(key, pri[key]!) }
                ops.append(PatchOp(op: .add, path: base + "dynamicCaptionStyleState/priorityStyles", value: pri))
            }
        }
        // A gesture restyles from its snapshot: the words go back to the snapshot too, even when this step leaves them
        // as they are (an earlier step of the same gesture may have changed them).
        if touchWords || snapshot != nil {
            let words: [JSON] = (sd["captions"]?.arrayValue ?? []).map { c in
                guard touchWords, let o = c["wordStyleOverride"], o != .null else { return c }
                var c = c; c["wordStyleOverride"] = word(o, Int(c["priority"]?.number ?? 0)); return c
            }
            ops.append(PatchOp(op: .add, path: base + "captions", value: .array(words)))
        }
        try apply(ops, summary: summary, source: source)
    }

    /// The page style captions are drawn with.
    var captionStyle: JSON? { captionLayout()?.style }

    // MARK: size

    /// Caption text size in the player's 1920-wide reference (the page style's `fontSize`).
    var captionFontSize: Double { captionStyle?["fontSize"]?.number ?? 64 }
    static let captionSizeRange: ClosedRange<Double> = 24...240

    /// What a size gesture starts from.
    struct CaptionSizeBase { let subtitleData: JSON; let size: Double }
    func captionSizeBase() -> CaptionSizeBase? {
        guard let sd = state["subtitleData"], hasCaptions else { return nil }
        return CaptionSizeBase(subtitleData: sd, size: max(1, captionFontSize))
    }

    /// Sizes every caption: the page style takes `size`; key-word styles and word overrides scale by the same factor
    /// (key words stay as much bigger or smaller than plain words as before).
    func setCaptionFontSize(_ size: Double, from base: CaptionSizeBase, source: String) throws {
        let size = min(Self.captionSizeRange.upperBound, max(Self.captionSizeRange.lowerBound, size.rounded()))
        let k = size / base.size
        func scale(_ o: JSON) -> JSON {
            guard let f = o["fontSize"]?.number else { return o }
            var o = o; o["fontSize"] = num((f * k).rounded()); return o
        }
        try restyleCaptions(from: base.subtitleData, summary: "Caption size \(Int(size))", source: source,
                            page: { var p = $0; p["fontSize"] = num(size); return p },
                            priority: { scale($1) }, word: { o, _ in scale(o) })
    }

    // MARK: font

    var captionFont: String? { captionStyle?["font"]?.string }

    /// Font rule: one family for every word. The page style, all key-word styles and every word override take it,
    /// so key words change font too; they keep their own weight, italic, size and colour.
    func setCaptionFont(_ family: String, source: String) throws {
        func put(_ o: JSON) -> JSON { var o = o; o["font"] = str(family); return o }
        try restyleCaptions(summary: "Caption font \(family)", source: source, page: put, priority: { put($1) }, word: { o, _ in put(o) })
    }

    // MARK: colours

    /// Text colour (plain words) and key-word colour. nil leaves that one as it is. Key words that had the old text
    /// colour (no colour of their own) follow a new text colour.
    func setCaptionColors(text: String?, highlight: String?, source: String) throws {
        guard let sd = state["subtitleData"], text != nil || highlight != nil else { return }
        let oldText = (captionTextColor ?? "#FFFFFF").uppercased()
        let base = "/editorState/subtitleData/"
        var ops: [PatchOp] = []
        func keyColor(_ current: String?) -> String? {
            if let highlight { return highlight }
            if let text, (current?.uppercased() ?? oldText) == oldText { return text }
            return nil
        }
        func page(_ s: JSON) -> JSON { var s = s; if let text { s["textColor"] = str(text); s["textColorOpacity"] = num(100) }; return s }
        for key in ["style", "advancedStyle"] where sd[key] != nil && sd[key] != .null { ops.append(PatchOp(op: .add, path: base + key, value: page(sd[key]!))) }
        if let dyn = sd["dynamicCaptionStyleState"], dyn != .null {
            for key in ["style", "advancedStyle"] where dyn[key] != nil && dyn[key] != .null {
                ops.append(PatchOp(op: .add, path: base + "dynamicCaptionStyleState/" + key, value: page(dyn[key]!)))
            }
            if var pri = dyn["priorityStyles"], pri != .null {
                if let text, var b = pri["base"], b != .null { b["textColor"] = str(text); pri["base"] = b }
                for k in ["mildImportant", "important"] {
                    if var o = pri[k], o != .null, let c = keyColor(o["textColor"]?.string) { o["textColor"] = str(c); pri[k] = o }
                }
                ops.append(PatchOp(op: .add, path: base + "dynamicCaptionStyleState/priorityStyles", value: pri))
            }
        }
        let words: [JSON] = (sd["captions"]?.arrayValue ?? []).map { c in
            var c = c
            var o = c["wordStyleOverride"] ?? obj()
            if o == .null { o = obj() }
            let color = (c["priority"]?.number ?? 0) == 0 ? text : keyColor(o["textColor"]?.string)
            guard let color else { return c }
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
    /// Key words with no colour of their own (the same as the text).
    var captionKeyWordsPlain: Bool { (captionHighlightColor ?? captionTextColor)?.uppercased() == (captionTextColor ?? "#FFFFFF").uppercased() }

    /// The spoken word's highlight: "none", "emphasis" (it takes the highlight colour) or "highlight" (a box behind it).
    /// The renderer reads `highlightMode` (older styles: `animationWordType: "emphasis"`) and `highlighterColor`.
    var captionSpokenMode: String {
        captionStyle?["highlightMode"]?.string ?? (captionStyle?["animationWordType"]?.string == "emphasis" ? "emphasis" : "none")
    }
    var captionSpokenColor: String? { captionSpokenMode == "none" ? nil : captionStyle?["highlighterColor"]?.string }

    func setCaptionSpokenHighlight(mode: String, color: String?, source: String) throws {
        try restyleCaptions(summary: mode == "none" ? "No spoken-word highlight" : "Spoken-word highlight", source: source,
                            page: { s in
                                var s = s
                                s["highlightMode"] = str(mode)
                                if s["animationWordType"]?.string == "emphasis" || s["animationWordType"]?.string == "highlight" { s["animationWordType"] = str("noAnimation") }
                                if let color { s["highlighterColor"] = str(color); s["highlighterColorOpacity"] = num(100) }
                                return s
                            },
                            // A word's own highlight colour would win over the new one.
                            priority: { _, o in var o = o; if color != nil { o["highlighterColor"] = nil }; return o },
                            word: { o, _ in var o = o; if color != nil { o["highlighterColor"] = nil }; return o })
    }

    /// The box behind each caption (the page style's `backgroundColor`; "transparent" or opacity 0 is none).
    var captionBoxColor: String? {
        guard let bg = captionStyle?["backgroundColor"]?.string, bg != "transparent", bg.hasPrefix("#") else { return nil }
        return (captionStyle?["backgroundColorOpacity"]?.number ?? 100) > 0 ? bg : nil
    }

    func setCaptionBox(_ color: String?, source: String) throws {
        try restyleCaptions(summary: color == nil ? "No caption box" : "Caption box", source: source,
                            page: { s in
                                var s = s
                                s["backgroundColor"] = str(color ?? "transparent")
                                let o = s["backgroundColorOpacity"]?.number ?? 0
                                s["backgroundColorOpacity"] = num(color == nil ? 0 : (o > 0 ? o : 75))
                                // Blend styles (Composite uses "difference") make a box invisible or inverted: a box
                                // means normal drawing.
                                if color != nil { s["compositeMode"] = str("normal") }
                                return s
                            },
                            priority: { _, o in var o = o; if color != nil, o["compositeMode"] != nil { o["compositeMode"] = str("normal") }; return o },
                            word: { o, _ in var o = o; if color != nil, o["compositeMode"] != nil { o["compositeMode"] = str("normal") }; return o })
    }

    /// Outline round every letter (`strokeColor`/`strokeWidth`; words carry their own width, so they all change).
    var captionOutlineColor: String? { (captionStyle?["strokeWidth"]?.number ?? 0) > 0 ? captionStyle?["strokeColor"]?.string : nil }

    func setCaptionOutline(_ color: String?, source: String) throws {
        let width = color == nil ? 0 : max(6, captionStyle?["strokeWidth"]?.number ?? 0)
        func put(_ o: JSON) -> JSON {
            var o = o
            o["strokeWidth"] = num(width)
            if let color { o["strokeColor"] = str(color); o["strokeColorOpacity"] = num(100) }
            return o
        }
        try restyleCaptions(summary: color == nil ? "No caption outline" : "Caption outline", source: source,
                            page: put, priority: { put($1) }, word: { o, _ in put(o) })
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
