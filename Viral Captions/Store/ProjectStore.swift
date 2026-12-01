import AVFoundation
import Foundation
import SubclipComposition

struct ProjectSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let duration: Double
    let updatedAt: Date
    let dir: URL
}

/// Projects live on the phone only: Documents/Projects/<id>/project.json (the same document
/// schema as the desktop app), media/, remote-assets.json, annotations.json.
enum ProjectStore {
    static var root: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static var payload: URL { Bundle.main.url(forResource: "payload", withExtension: nil)! }

    static func list() -> [ProjectSummary] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("project.json")), let doc = try? JSON.parse(data) else { return nil }
            let updated = ISO8601DateFormatter().date(from: doc["updatedAt"]?.string ?? "") ?? .distantPast
            return ProjectSummary(id: dir.lastPathComponent, name: doc["name"]?.string ?? "Untitled",
                                  duration: doc["editorState"]?["duration"]?.number ?? 0, updatedAt: updated, dir: dir)
        }.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func newID() -> String { "p-" + UUID().uuidString.lowercased().prefix(8) }

    /// A blank document built from a saved project schema (so every field the renderer expects exists).
    static func template() throws -> JSON {
        let open = try JSON.parse(Data(contentsOf: payload.appendingPathComponent("blank-project.json")))
        var doc = open["document"] ?? obj()
        let now = ISO8601DateFormatter().string(from: Date())
        doc["createdAt"] = str(now); doc["updatedAt"] = str(now); doc["revision"] = num(1); doc["lastEditSource"] = str("manual")
        doc["ownerScope"] = nil; doc["cloudLink"] = nil
        doc["videoFile"] = nil; doc["thumbnailFile"] = nil; doc["directorFile"] = nil
        doc["project"]?["video"] = nil
        doc.set(.null, at: "/editorState/mediaData/selectedFileId"); doc.set(.null, at: "/editorState/mediaData/selectedItemId")
        doc.set(.null, at: "/editorState/customTextData/selectedItemId")
        doc.set(.array([]), at: "/editorState/mediaData/files"); doc.set(.array([]), at: "/editorState/mediaData/items")
        doc.set(.array([]), at: "/editorState/audioData/files"); doc.set(.array([]), at: "/editorState/audioData/items")
        for lane in ["customTextData", "elementData", "customHtmlData", "hyperframeLayerData", "remotionLayerData", "threeDLayerData"] {
            doc.set(.object(JSONObject([("items", .array([]))])), at: "/editorState/\(lane)")
        }
        for key in ["captions", "pages", "frames", "speakers", "sentenceBoundaries", "clipBoundaries"] { doc.set(.array([]), at: "/editorState/subtitleData/\(key)") }
        doc.set(.array([]), at: "/project/words"); doc.set(.array([]), at: "/project/pages")
        return doc
    }

    static func createBlank(aspect: String) throws -> URL {
        let dir = root.appendingPathComponent(newID())
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("media/imports"), withIntermediateDirectories: true)
        var doc = try template()
        let (w, h) = aspect == "9:16" ? (1080, 1920) : aspect == "1:1" ? (1080, 1080) : (1920, 1080)
        doc["id"] = str(dir.lastPathComponent); doc["name"] = str("Untitled \(aspect)")
        stamp(&doc, id: dir.lastPathComponent, name: "Untitled \(aspect)")
        doc.set(str(aspect), at: "/editorState/canvasConfig/aspectRatio")
        doc.set(num(Double(w)), at: "/editorState/canvasConfig/width"); doc.set(num(Double(h)), at: "/editorState/canvasConfig/height")
        doc.set(str("#ffffff"), at: "/editorState/canvasConfig/backgroundColor")
        doc.set(num(10), at: "/editorState/duration")
        doc.set(blankVideo(id: dir.lastPathComponent, name: "Untitled \(aspect)"), at: "/project/video")
        try save(doc, in: dir)
        return dir
    }

    /// Projects without a source video still need project.video: the player treats a "blank-" id with an image type
    /// as an empty canvas (loadTimeline throws "no valid video" without it).
    static func blankVideo(id: String, name: String) -> JSON {
        obj(("id", str("blank-\(id)")), ("name", str(name)), ("mediaUrl", str("")), ("mimeType", str("image/png")))
    }

    /// Canvas sizes by shape (the AI Editor's list).
    static let aspects: [(id: String, w: Double, h: Double)] = [("9:16", 1080, 1920), ("3:4", 1080, 1440), ("1:1", 1080, 1080), ("4:5", 1080, 1350), ("16:9", 1920, 1080)]

    /// New project around one imported video. `aspect` "auto" keeps the video's own shape (the nearest canvas
    /// shape); a fixed shape fits the video inside it (centred, letterboxed).
    static func createFromVideo(_ source: URL, name: String? = nil, aspect: String = "9:16") async throws -> URL {
        let dir = root.appendingPathComponent(newID())
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("media/imports"), withIntermediateDirectories: true)
        let fileId = UUID().uuidString.lowercased()
        let rel = "media/imports/\(fileId).\(source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased())"
        try FileManager.default.copyItem(at: source, to: dir.appendingPathComponent(rel))
        let asset = AVURLAsset(url: dir.appendingPathComponent(rel))
        let duration = try await asset.load(.duration).seconds
        var w = 1920.0, h = 1080.0
        if let track = try await asset.loadTracks(withMediaType: .video).first {
            let size = try await track.load(.naturalSize).applying(try await track.load(.preferredTransform))
            w = abs(size.width); h = abs(size.height)
        }
        let shape = aspect == "auto"
            ? aspects.min { abs(log(($0.w / $0.h) / (w / h))) < abs(log(($1.w / $1.h) / (w / h))) } ?? aspects[0]
            : aspects.first { $0.id == aspect } ?? aspects[0]
        let (cw, ch) = (shape.w, shape.h)
        var doc = try template()
        let projectName = name ?? source.deletingPathExtension().lastPathComponent
        doc["id"] = str(dir.lastPathComponent); doc["name"] = str(projectName)
        stamp(&doc, id: dir.lastPathComponent, name: projectName)
        doc["videoFile"] = str(rel)
        doc.set(str(shape.id), at: "/editorState/canvasConfig/aspectRatio")
        doc.set(num(cw), at: "/editorState/canvasConfig/width"); doc.set(num(ch), at: "/editorState/canvasConfig/height")
        doc.set(str("#000000"), at: "/editorState/canvasConfig/backgroundColor")
        doc.set(num(duration.rounded(.up)), at: "/editorState/duration")
        let unit = min(cw, ch)
        doc.set(.array([obj(("id", str(fileId)), ("name", str(source.lastPathComponent)), ("type", str("video")), ("mimeType", str("video/mp4")),
                            ("duration", num(duration)), ("width", num(w)), ("height", num(h)), ("projectRelativePath", str(rel)), ("isProjectFile", .bool(true)))]),
                at: "/editorState/mediaData/files")
        doc.set(.array([obj(("id", str("media-\(fileId.prefix(8))")), ("type", str("video")), ("name", str(source.lastPathComponent)), ("fileId", str(fileId)),
                            ("startTime", num(0)), ("endTime", num(duration)), ("sourceStartTime", num(0)), ("sourceEndTime", num(duration)),
                            ("position", obj(("x", num(0)), ("y", num(0)))), ("size", obj(("width", num(cw / unit)), ("height", num(ch / unit)))),
                            ("fitMode", str("contain")), ("rotation", num(0)), ("scale", num(1)), ("opacity", num(1)))]),
                at: "/editorState/mediaData/items")
        doc.set(obj(("id", str(fileId)), ("name", str(source.lastPathComponent)), ("mimeType", str("video/mp4"))), at: "/project/video")
        doc.set(num(duration * 1000), at: "/project/durationMs")
        try save(doc, in: dir)
        return dir
    }

    /// Every project carries its own id everywhere the player looks (document id and editorState.projectId).
    static func stamp(_ doc: inout JSON, id: String, name: String) {
        doc["id"] = str(id)
        doc.set(str(id), at: "/editorState/projectId"); doc.set(str(name), at: "/editorState/projectName")
    }

    static func save(_ doc: JSON, in dir: URL) throws {
        try Data((doc.serialized() + "\n").utf8).write(to: dir.appendingPathComponent("project.json"), options: .atomic)
    }

    static func load(_ dir: URL) throws -> JSON { try JSON.parse(Data(contentsOf: dir.appendingPathComponent("project.json"))) }

    static func delete(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
        NotificationCenter.default.post(name: .projectsChanged, object: nil)
    }
}
