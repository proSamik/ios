import AVFoundation
import Foundation
import SubclipComposition
import SwiftUI
import UniformTypeIdentifiers

struct Annotation: Codable, Identifiable, Hashable {
    var id: String
    var time: Double
    var createdAt: Date
    /// "note" = comment on a moment; "request" = an instruction for the AI agent (voice command / typed ask).
    var kind: String
    var text: String
    var transcript: String?
    var drawing: String?
    var audio: String?
    var status: String // open | resolved
    var reply: String?
}

struct ActivityItem: Identifiable, Hashable {
    let id: Int
    let date: Date
    let source: String // you | agent
    let summary: String
}

enum EditError: Error, LocalizedError {
    case notFound(String), invalid(String)
    var errorDescription: String? {
        switch self { case .notFound(let s): return "Not found: \(s)"; case .invalid(let s): return s }
    }
}

/// One open project (copied from the AI Editor): the document, edits as patches (undo/redo), and the live link to the engine.
@MainActor
final class EditorModel: ObservableObject {
    let dir: URL
    @Published private(set) var doc: JSON
    @Published var selection: String?
    @Published var playheadFrame = 0
    @Published var playing = false
    @Published private(set) var annotations: [Annotation] = []
    @Published private(set) var activity: [ActivityItem] = []
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published var exportState: ExportState = .idle
    /// Layer copied with Copy, pasted at the playhead from the main tools.
    @Published var clipboard: (lane: String, value: JSON)?

    enum ExportState: Equatable { case idle, running(progress: Double), done(URL), failed(String) }
    /// nil = saving to Photos still pending (e.g. the permission prompt is open); otherwise the outcome.
    @Published var savedToPhotos: Result<Bool, PhotosError>?
    struct PhotosError: Error, Equatable { let message: String }

    private struct Step { let forward: [PatchOp]; let inverse: [PatchOp]; let summary: String }
    private var undoStack: [Step] = []
    private var redoStack: [Step] = []
    private var saveTask: Task<Void, Never>?
    weak var engine: WebEngine?
    private(set) var eventSeq = 0
    private(set) var events: [(seq: Int, json: JSON)] = []

    init(dir: URL) throws {
        self.dir = dir
        self.doc = try ProjectStore.load(dir)
        if let data = try? Data(contentsOf: dir.appendingPathComponent("annotations.json")) {
            annotations = (try? JSONDecoder.iso.decode([Annotation].self, from: data)) ?? []
        }
    }

    // MARK: derived

    var state: JSON { doc["editorState"] ?? obj() }
    var fps: Double { state["fps"]?.number ?? 30 }
    var duration: Double { state["duration"]?.number ?? 0 }
    var totalFrames: Int { max(1, Int((duration * fps).rounded(.up))) }
    var canvas: CGSize { CGSize(width: state["canvasConfig"]?["width"]?.number ?? 1920, height: state["canvasConfig"]?["height"]?.number ?? 1080) }
    var name: String { doc["name"]?.string ?? "Untitled" }
    var playheadSeconds: Double { Double(playheadFrame) / fps }

    static let lanes: [(key: String, title: String, color: Color)] = [
        ("mediaData", "Video", .blue), ("customTextData", "Text", .orange), ("captions", "Captions", .yellow),
        ("remotionLayerData", "Remotion", .purple), ("hyperframeLayerData", "HyperFrames", .pink),
        ("customHtmlData", "HTML", .teal), ("threeDLayerData", "3D", .green), ("elementData", "Shapes", .mint), ("audioData", "Audio", .cyan),
    ]

    func items(_ lane: String) -> [JSON] {
        if lane == "captions" {
            return (state["subtitleData"]?["pages"]?.arrayValue ?? []).enumerated().map { i, p in
                obj(("id", str("caption-page-\(i)")), ("name", str(p["text"]?.string ?? "")),
                    ("startTime", num((p["startMs"]?.number ?? 0) / 1000)), ("endTime", num(((p["startMs"]?.number ?? 0) + (p["durationMs"]?.number ?? 0)) / 1000)))
            }
        }
        return state[lane]?["items"]?.arrayValue ?? []
    }

    func item(_ id: String) -> (lane: String, index: Int, value: JSON)? {
        for lane in Self.lanes.map(\.key) where lane != "captions" {
            if let i = items(lane).firstIndex(where: { $0["id"]?.string == id }) { return (lane, i, items(lane)[i]) }
        }
        return nil
    }

    static func label(_ item: JSON) -> String {
        item["name"]?.string ?? item["text"]?.string ?? item["preset"]?.string ?? item["modelId"]?.string ?? item["id"]?.string ?? "item"
    }

    // MARK: editing (every change is a forward patch with its exact inverse)

    private func inverse(of ops: [PatchOp], on start: JSON) throws -> (JSON, [PatchOp]) {
        var cur = start
        var inv: [PatchOp] = []
        for op in ops {
            let old = try cur.value(at: op.path)
            switch op.op {
            case .replace:
                guard let old else { throw EditError.invalid("nothing at \(op.path)") }
                inv.append(PatchOp(op: .replace, path: op.path, value: old))
            case .add:
                let parentPath = String(op.path[..<(op.path.lastIndex(of: "/") ?? op.path.startIndex)])
                if case .array = try cur.value(at: parentPath) ?? .null {
                    let last = op.path.split(separator: "/").last.map(String.init) ?? "-"
                    let index = last == "-" ? ((try cur.value(at: parentPath))?.arrayValue?.count ?? 0) : (Int(last) ?? 0)
                    inv.append(PatchOp(op: .remove, path: "\(parentPath)/\(index)", value: nil))
                } else if let old {
                    inv.append(PatchOp(op: .replace, path: op.path, value: old))
                } else {
                    inv.append(PatchOp(op: .remove, path: op.path, value: nil))
                }
            case .remove:
                guard let old else { throw EditError.invalid("nothing at \(op.path)") }
                inv.append(PatchOp(op: .add, path: op.path, value: old))
            }
            try cur.apply([op])
        }
        return (cur, inv.reversed())
    }

    @discardableResult
    func apply(_ ops: [PatchOp], summary: String, source: String) throws -> Int {
        let (next, inv) = try inverse(of: ops, on: doc)
        doc = stamp(next, source: source)
        undoStack.append(Step(forward: ops, inverse: inv, summary: summary))
        redoStack.removeAll()
        changed(summary: summary, source: source)
        return doc["revision"]?.number.map(Int.init) ?? 0
    }

    func undo(source: String = "you") {
        guard let step = undoStack.popLast() else { return }
        if let next = try? patched(doc, step.inverse) { doc = stamp(next, source: source); redoStack.append(step); changed(summary: "Undo: \(step.summary)", source: source) }
    }

    func redo(source: String = "you") {
        guard let step = redoStack.popLast() else { return }
        if let next = try? patched(doc, step.forward) { doc = stamp(next, source: source); undoStack.append(step); changed(summary: "Redo: \(step.summary)", source: source) }
    }

    private func patched(_ d: JSON, _ ops: [PatchOp]) throws -> JSON { var c = d; try c.apply(ops); return c }

    private func stamp(_ d: JSON, source: String) -> JSON {
        var d = d
        d["revision"] = num((d["revision"]?.number ?? 0) + 1)
        d["updatedAt"] = str(ISO8601DateFormatter().string(from: Date()))
        d["lastEditSource"] = str(source == "agent" ? "agent" : "manual")
        return d
    }

    /// Housekeeping that isn't a user edit (no undo step), e.g. upgrading generated keyframe scripts.
    func patchSilently(_ ops: [PatchOp]) {
        guard !ops.isEmpty, let next = try? patched(doc, ops) else { return }
        doc = next
        scheduleSave()
        engine?.documentChanged()
    }

    // MARK: live gestures (a drag or pinch on the canvas updates the picture as it moves, and lands as one undo step)

    private var gestureMark: Int?
    var isCoalescing: Bool { gestureMark != nil }

    func beginCoalescing() { if gestureMark == nil { gestureMark = undoStack.count } }

    func endCoalescing(summary: String, source: String = "you") {
        guard let m = gestureMark else { return }
        gestureMark = nil
        guard undoStack.count > m else { return }
        let steps = Array(undoStack[m...])
        undoStack.removeSubrange(m...)
        undoStack.append(Step(forward: steps.flatMap(\.forward), inverse: steps.reversed().flatMap(\.inverse), summary: summary))
        changed(summary: summary, source: source, pushEngine: false)
    }

    private func changed(summary: String, source: String, pushEngine: Bool = true) {
        canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty
        if gestureMark != nil { engine?.documentChanged(); return }
        let entry = ActivityItem(id: (activity.first?.id ?? 0) + 1, date: Date(), source: source, summary: summary)
        activity.insert(entry, at: 0)
        emit(obj(("type", str("edit")), ("source", str(source)), ("summary", str(summary)), ("revision", doc["revision"] ?? num(0))))
        // A caption segment stays selected through edits (text, restyle, re-paging: moved to the last segment if there
        // are fewer now); only a layer that no longer exists is dropped. (Before, every edit dropped a caption selection.)
        if let sel = selection {
            if let i = Self.captionIndex(sel) {
                let n = captionPages.count
                selection = n == 0 ? nil : (i < n ? sel : "caption-page-\(n - 1)")
            } else if item(sel) == nil { selection = nil }
        }
        scheduleSave()
        if pushEngine { engine?.documentChanged() }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let doc = self.doc, dir = self.dir
        saveTask = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { try? ProjectStore.save(doc, in: dir) } }
    }

    // MARK: intents (used by the UI and the agent API)

    func pointer(_ id: String) throws -> String {
        guard let found = item(id) else { throw EditError.notFound("layer \(id)") }
        return "/editorState/\(found.lane)/items/\(found.index)"
    }

    func addItem(lane: String, item: JSON, source: String) throws -> String {
        guard Self.lanes.contains(where: { $0.key == lane }), lane != "captions" else { throw EditError.invalid("unknown lane \(lane)") }
        var item = item
        let id = item["id"]?.string ?? "\(lane.replacingOccurrences(of: "Data", with: ""))-\(UUID().uuidString.lowercased().prefix(8))"
        item["id"] = str(id)
        var ops: [PatchOp] = []
        if state[lane] == nil { ops.append(PatchOp(op: .add, path: "/editorState/\(lane)", value: obj(("items", .array([]))))) }
        ops.append(PatchOp(op: .add, path: "/editorState/\(lane)/items/\(items(lane).count)", value: item))
        let end = item["endTime"]?.number ?? 0
        if end > duration { ops.append(PatchOp(op: .replace, path: "/editorState/duration", value: num(end.rounded(.up)))) }
        try apply(ops, summary: "Added \(Self.label(item))", source: source)
        return id
    }

    /// Visual layers (not captions or audio), top of the stack first.
    var stackedLayers: [(lane: String, item: JSON)] {
        Self.lanes.map(\.key).filter { $0 != "captions" && $0 != "audioData" }
            .flatMap { lane in items(lane).map { (lane: lane, item: $0) } }
            .enumerated()
            .sorted { a, b in
                let za = a.element.item["zIndex"]?.number ?? 10, zb = b.element.item["zIndex"]?.number ?? 10
                return za != zb ? za > zb : a.offset > b.offset
            }
            .map(\.element)
    }

    var topZ: Double { stackedLayers.first?.item["zIndex"]?.number ?? 10 }

    /// Rewrites zIndex so the layers stack in this order (first = on top). One undo step.
    func reorder(topFirst ids: [String], source: String) throws {
        var ops: [PatchOp] = []
        for (i, id) in ids.enumerated() {
            guard let found = item(id) else { continue }
            let z = Double(10 + ids.count - 1 - i)
            if found.value["zIndex"]?.number == z { continue }
            ops.append(PatchOp(op: found.value["zIndex"] == nil ? .add : .replace, path: "/editorState/\(found.lane)/items/\(found.index)/zIndex", value: num(z)))
        }
        guard !ops.isEmpty else { return }
        try apply(ops, summary: "Reordered layers", source: source)
    }

    func update(id: String, set: [(String, JSON)], summary: String? = nil, source: String) throws {
        let base = try pointer(id)
        var ops: [PatchOp] = []
        var scratch = doc
        for (path, value) in set {
            let full = base + "/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            // Create missing parent objects (e.g. style when absent).
            let parts = full.split(separator: "/").map(String.init)
            var walk = ""
            for part in parts.dropLast() {
                walk += "/" + part
                if (try? scratch.value(at: walk)) == nil || (try? scratch.value(at: walk)) ?? nil == nil {
                    let op = PatchOp(op: .add, path: walk, value: obj()); ops.append(op); try scratch.apply([op])
                }
            }
            let op = PatchOp(op: (try scratch.value(at: full)) == nil ? .add : .replace, path: full, value: value)
            ops.append(op); try scratch.apply([op])
        }
        try apply(ops, summary: summary ?? "Edited \(Self.label(item(id)!.value))", source: source)
    }

    func setTiming(id: String, start: Double, end: Double, source: String) throws {
        guard end > start, start >= 0 else { throw EditError.invalid("end must be after start") }
        let base = try pointer(id)
        var ops = [PatchOp(op: .replace, path: base + "/startTime", value: num(start)), PatchOp(op: .replace, path: base + "/endTime", value: num(end))]
        if end > duration { ops.append(PatchOp(op: .replace, path: "/editorState/duration", value: num(end.rounded(.up)))) }
        try apply(ops, summary: "Moved \(Self.label(item(id)!.value)) to \(fmt(start))–\(fmt(end))", source: source)
    }

    /// Move (same length) or trim (new length) a clip. For video/audio, trimming the start also moves the
    /// source in-point so the picture/sound stays where it was instead of sliding.
    func retime(id: String, start: Double, end: Double, source: String) throws {
        if let i = Self.captionIndex(id) { try retimeCaption(i, start: start, end: end, source: source); return }
        guard let found = item(id) else { throw EditError.notFound("layer \(id)") }
        guard end - start >= 0.1, start >= 0 else { throw EditError.invalid("clip too short") }
        let base = "/editorState/\(found.lane)/items/\(found.index)"
        let v = found.value
        let oldStart = v["startTime"]?.number ?? 0, oldEnd = v["endTime"]?.number ?? 0
        var ops = [PatchOp(op: .replace, path: base + "/startTime", value: num(start)), PatchOp(op: .replace, path: base + "/endTime", value: num(end))]
        let trimmed = abs((end - start) - (oldEnd - oldStart)) > 0.001
        if trimmed, found.lane == "mediaData" || found.lane == "audioData" {
            let srcStart = max(0, (v["sourceStartTime"]?.number ?? 0) + (start - oldStart))
            ops.append(PatchOp(op: v["sourceStartTime"] == nil ? .add : .replace, path: base + "/sourceStartTime", value: num(srcStart)))
            ops.append(PatchOp(op: v["sourceEndTime"] == nil ? .add : .replace, path: base + "/sourceEndTime", value: num(srcStart + end - start)))
        }
        if end > duration { ops.append(PatchOp(op: .replace, path: "/editorState/duration", value: num(end.rounded(.up)))) }
        try apply(ops, summary: "\(trimmed ? "Trimmed" : "Moved") \(Self.label(v)) to \(fmt(start))–\(fmt(end))", source: source)
    }

    /// Music / voice-over from Files: copied into the project, placed at the playhead with gentle fades.
    func addAudio(from url: URL, source: String) async throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fileId = UUID().uuidString.lowercased()
        let rel = "audio/imports/\(fileId).\(url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased())"
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("audio/imports"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: url, to: dir.appendingPathComponent(rel))
        let assetDuration = try await AVURLAsset(url: dir.appendingPathComponent(rel)).load(.duration).seconds
        let start = playheadSeconds
        let end = duration > start + 0.5 ? min(start + assetDuration, duration) : start + assetDuration
        let file = obj(("id", str(fileId)), ("name", str(url.lastPathComponent)), ("type", str("audio")),
                       ("mimeType", str(UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "audio/mp4")),
                       ("duration", num(assetDuration)), ("projectRelativePath", str(rel)), ("isProjectFile", .bool(true)))
        let item = obj(("id", str("audio-item-\(fileId.prefix(8))")), ("fileId", str(fileId)), ("name", str(url.deletingPathExtension().lastPathComponent)),
                       ("startTime", num(start)), ("endTime", num(end)), ("sourceStartTime", num(0)), ("sourceEndTime", num(end - start)),
                       ("volume", num(0.8)), ("fadeIn", num(0.5)), ("fadeOut", num(1)), ("muted", .bool(false)), ("loop", .bool(false)))
        var ops: [PatchOp] = []
        if state["audioData"] == nil { ops.append(PatchOp(op: .add, path: "/editorState/audioData", value: obj(("files", .array([])), ("items", .array([]))))) }
        let files = state["audioData"]?["files"]?.arrayValue?.count ?? 0, items = state["audioData"]?["items"]?.arrayValue?.count ?? 0
        ops.append(PatchOp(op: .add, path: "/editorState/audioData/files/\(files)", value: file))
        ops.append(PatchOp(op: .add, path: "/editorState/audioData/items/\(items)", value: item))
        if end > duration { ops.append(PatchOp(op: .replace, path: "/editorState/duration", value: num(end.rounded(.up)))) }
        try apply(ops, summary: "Added audio \(url.lastPathComponent)", source: source)
        return item["id"]?.string ?? ""
    }

    func delete(id: String, source: String) throws {
        if let i = Self.captionIndex(id) { try deleteCaption(i, source: source); return }
        let label = Self.label(item(id)?.value ?? obj())
        try apply([PatchOp(op: .remove, path: try pointer(id), value: nil)], summary: "Deleted \(label)", source: source)
    }

    /// Renames the project (shown in the editor title, Recent and exports).
    func renameProject(_ name: String, source: String) throws {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { throw EditError.invalid("name is empty") }
        guard n != self.name else { return }
        try apply([PatchOp(op: doc["name"] == nil ? .add : .replace, path: "/name", value: str(String(n.prefix(120))))], summary: "Renamed project to “\(n.prefix(40))”", source: source)
    }

    /// Renames a layer: its label on the timeline and what AI agents see (video, photo, audio, text, Remotion, HyperFrames…).
    func renameLayer(id: String, name: String, source: String) throws {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { throw EditError.invalid("name is empty") }
        guard let found = item(id) else { throw EditError.notFound("layer \(id)") }
        let path = "/editorState/\(found.lane)/items/\(found.index)/name"
        try apply([PatchOp(op: found.value["name"] == nil ? .add : .replace, path: path, value: str(String(n.prefix(120))))], summary: "Renamed layer to “\(n.prefix(40))”", source: source)
    }

    func setCanvas(background: String?, source: String) throws {
        var ops: [PatchOp] = []
        if let background { ops.append(PatchOp(op: .replace, path: "/editorState/canvasConfig/backgroundColor", value: str(background))) }
        try apply(ops, summary: "Canvas background \(background ?? "")", source: source)
    }

    /// A text layer in the house style (white text, soft shadow), centred at (x, y)% of the canvas.
    func addText(_ text: String, start: Double, end: Double, x: Double = 50, y: Double = 50, fontSize: Double? = nil, color: String? = nil, source: String) throws -> String {
        let size = fontSize ?? (canvas.height > canvas.width ? 72 : 64)
        let style = obj(("font", str("Inter")), ("fontSize", num(size)), ("fontWeight", num(700)), ("fontStyle", str("normal")),
                        ("textColor", str(color ?? "#FFFFFF")), ("compositeMode", str("normal")), ("highlighterColor", str("#FFFFFF")),
                        ("backgroundColor", str("transparent")), ("backgroundBorderRadius", num(12)), ("shadowColor", str("#000000")),
                        ("shadowColorOpacity", num(60)), ("shadowOffsetX", num(0)), ("shadowOffsetY", num(2)), ("shadowBlur", num(8)),
                        ("position", obj(("x", num(x)), ("y", num(y)))), ("textAlign", str("center")), ("textTransform", str("none")),
                        ("animationDirection", str("horizontal")), ("animationTextType", str("noAnimation")), ("animationWordType", str("noAnimation")),
                        ("strokeWidth", num(0)), ("strokeColor", str("#000000")))
        return try addItem(lane: "customTextData", item: obj(("text", str(text)), ("startTime", num(start)), ("endTime", num(end)), ("style", style)), source: source)
    }

    // MARK: annotations

    func addAnnotation(_ a: Annotation) {
        annotations.append(a)
        saveAnnotations()
        activity.insert(ActivityItem(id: (activity.first?.id ?? 0) + 1, date: Date(), source: "you",
                                     summary: a.kind == "request" ? "Asked the agent: \(a.transcript ?? a.text)" : "Comment at \(fmt(a.time))"), at: 0)
        emit(obj(("type", str("annotation")), ("id", str(a.id)), ("kind", str(a.kind)), ("time", num(a.time)),
                 ("text", str(a.transcript.map { a.text.isEmpty ? $0 : a.text + " — " + $0 } ?? a.text))))
    }

    func resolveAnnotation(_ id: String, reply: String?, source: String) throws {
        guard let i = annotations.firstIndex(where: { $0.id == id }) else { throw EditError.notFound("annotation \(id)") }
        annotations[i].status = "resolved"; annotations[i].reply = reply
        saveAnnotations()
        activity.insert(ActivityItem(id: (activity.first?.id ?? 0) + 1, date: Date(), source: source,
                                     summary: "Resolved comment at \(fmt(annotations[i].time))\(reply.map { ": \($0)" } ?? "")"), at: 0)
        emit(obj(("type", str("annotation-resolved")), ("id", str(id))))
    }

    /// Writes the document now (skipping the 400 ms debounce), e.g. before the project is packaged for sync.
    func flush() { saveTask?.cancel(); saveTask = nil; try? ProjectStore.save(doc, in: dir) }
    /// Drops a save still waiting to run (the project is being deleted: it must not write the folder back).
    func discardPendingSave() { saveTask?.cancel(); saveTask = nil }

    private func saveAnnotations() {
        if let data = try? JSONEncoder.iso.encode(annotations) { try? data.write(to: dir.appendingPathComponent("annotations.json"), options: .atomic) }
    }

    // MARK: agent events (long-poll)

    func emit(_ event: JSON) {
        eventSeq += 1
        var e = event; e["seq"] = num(Double(eventSeq)); e["at"] = str(ISO8601DateFormatter().string(from: Date()))
        events.append((eventSeq, e)); if events.count > 500 { events.removeFirst(events.count - 500) }
    }

    func waitForEvents(after seq: Int, timeout: Double) async -> [JSON] {
        let deadline = Date().addingTimeInterval(timeout)
        while eventSeq <= seq && Date() < deadline { try? await Task.sleep(for: .milliseconds(200)) }
        return events.filter { $0.seq > seq }.map(\.json)
    }

    // MARK: engine document (URLs pointing at the phone's local server)

    func hydratedOpenResult(base: String) -> JSON {
        var d = doc
        var urlById: [String: String] = [:]
        for group in ["mediaData", "audioData"] {
            guard var files = d["editorState"]?[group]?["files"]?.arrayValue else { continue }
            for i in files.indices {
                guard let rel = files[i]["projectRelativePath"]?.string else { continue }
                let url = base + rel.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
                files[i]["url"] = str(url)
                if group == "audioData" { files[i]["mediaUrl"] = str(url) }
                if files[i]["type"]?.string == "image" { files[i]["thumbnail"] = str(url) }
                files[i]["isProjectFile"] = .bool(true)
                if let id = files[i]["id"]?.string { urlById[id] = url }
            }
            d.set(.array(files), at: "/editorState/\(group)/files")
        }
        if !urlById.isEmpty, let text = Optional(d.serialized()), text.contains("subclip-media://asset/") {
            var t = text
            for (id, url) in urlById { t = t.replacingOccurrences(of: "subclip-media://asset/\(id)", with: url) }
            if let parsed = try? JSON.parse(t) { d = parsed }
        }
        let videoFile = d["videoFile"]?.string
        let mediaUrl = videoFile.map { base + $0 } ?? ""
        if d["project"]?["video"] != nil { d.set(str(mediaUrl), at: "/project/video/mediaUrl") }
        let video = obj(("id", d["project"]?["video"]?["id"] ?? str("project-video")), ("name", str(name)), ("mediaUrl", str(mediaUrl)),
                        ("mimeType", str(videoFile?.hasSuffix(".png") == true ? "image/png" : "video/mp4")))
        let result = obj(("projectPath", str("/project")), ("document", d), ("video", video))
        return Self.rebaseLocalURLs(result, base: base)
    }

    /// Projects and templates made on the desktop (or an earlier app launch) carry absolute
    /// http://127.0.0.1:<port>/ URLs, e.g. HyperFrames `<script src=".../vendor/gsap.min.js">`.
    /// The phone's server port changes, so point them all at the current one or GSAP never loads.
    static func rebaseLocalURLs(_ json: JSON, base: String) -> JSON {
        guard let origin = base.range(of: "/project/").map({ String(base[..<$0.lowerBound]) }) else { return json }
        let text = json.serialized()
        let re = try! NSRegularExpression(pattern: #"http:(\\?/)(\\?/)127\.0\.0\.1:\d+"#)
        let ns = text as NSString
        guard re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil else { return json }
        let escaped = origin.replacingOccurrences(of: "/", with: "\\/")
        var out = ""
        var last = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += ns.substring(with: m.range).contains("\\/") ? escaped : origin
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return (try? JSON.parse(out)) ?? json
    }
}

/// Whole seconds as m:ss (0:05, 1:20). No decimals in the UI.
func fmt(_ s: Double) -> String {
    let total = max(0, Int(s.isFinite ? s.rounded(.down) : 0))
    return String(format: "%d:%02d", total / 60, total % 60)
}

extension JSONDecoder { static var iso: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d } }
extension JSONEncoder { static var iso: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted]; return e } }
