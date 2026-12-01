import Foundation

/// Typed *lens* over the shared JSON document. Every typed property reads and
/// writes the underlying JSON, so fields Swift doesn't model yet (and fields
/// the web adds tomorrow) survive untouched. This is the key design choice
/// that keeps one canonical composition across web, desktop, cloud and iOS.
public struct Composition {
    public var document: JSON

    public init(document: JSON) { self.document = document }

    var editorState: JSONObject { document["editorState"]?.objectValue ?? JSONObject() }

    public var schemaVersion: Int { Int(document["schemaVersion"]?.doubleValue ?? 0) }
    public var revision: Int { Int(document["revision"]?.doubleValue ?? 0) }
    public var fps: Double { editorState["fps"]?.doubleValue ?? 30 }
    public var durationSeconds: Double { editorState["duration"]?.doubleValue ?? 0 }
    public var width: Int { Int(editorState["canvasConfig"]?["width"]?.doubleValue ?? 1920) }
    public var height: Int { Int(editorState["canvasConfig"]?["height"]?.doubleValue ?? 1080) }
    public var backgroundColor: String { editorState["canvasConfig"]?["backgroundColor"]?.stringValue ?? "#000000" }

    public static let layerCollections = [
        "mediaData", "audioData", "customTextData", "elementData",
        "customHtmlData", "hyperframeLayerData", "remotionLayerData", "threeDLayerData",
    ]

    public func items(in collection: String) -> [JSONObject] {
        editorState[collection]?["items"]?.arrayValue?.compactMap(\.objectValue) ?? []
    }

    public var mediaFiles: [JSONObject] {
        editorState["mediaData"]?["files"]?.arrayValue?.compactMap(\.objectValue) ?? []
    }

    public var captionPages: [CaptionPage] {
        (editorState["subtitleData"]?["pages"]?.arrayValue ?? []).compactMap { page in
            guard let start = page["startMs"]?.doubleValue, let dur = page["durationMs"]?.doubleValue else { return nil }
            let tokens = (page["tokens"]?.arrayValue ?? []).compactMap { t -> CaptionPage.Token? in
                guard let text = t["text"]?.stringValue, let from = t["fromMs"]?.doubleValue, let to = t["toMs"]?.doubleValue else { return nil }
                return .init(text: text, fromMs: from, toMs: to)
            }
            return CaptionPage(text: page["text"]?.stringValue ?? "", startMs: start, durationMs: dur, tokens: tokens)
        }
    }

    public var captionStyle: JSONObject { document["project"]?["style"]?.objectValue ?? JSONObject() }
}

public struct CaptionPage: Sendable {
    public struct Token: Sendable { public let text: String; public let fromMs: Double; public let toMs: Double }
    public let text: String
    public let startMs: Double
    public let durationMs: Double
    public let tokens: [Token]
}

// MARK: - Inventory: what could a native (AVFoundation/Metal) renderer draw?

public enum RenderTier: String, CaseIterable, Sendable {
    /// Drawable natively (AVFoundation + Core Image/Core Animation/Metal).
    case native
    /// Native only after porting a WebGL/Canvas effect shader to Metal.
    case nativeAfterShaderPort
    /// Native playback of a pre-rendered proxy (HyperFrames → HEVC-alpha).
    case proxy
    /// Needs a JS/web runtime (arbitrary React/HTML/three.js).
    case webRuntime
}

public struct InventoryEntry: Sendable {
    public let collection: String
    public let id: String
    public let tier: RenderTier
    public let seconds: Double
}

/// Effects with a trivial Core Image equivalent.
let coreImageEffects: Set<String> = [
    "blur", "brightness", "contrast", "saturation", "grayscale", "tint", "vignette", "dropShadow",
]

extension Composition {
    public func inventory() -> [InventoryEntry] {
        var out: [InventoryEntry] = []
        for collection in Self.layerCollections {
            for item in items(in: collection) {
                let id = item["id"]?.stringValue ?? "?"
                let secs = max(0, (item["endTime"]?.doubleValue ?? 0) - (item["startTime"]?.doubleValue ?? 0))
                out.append(InventoryEntry(collection: collection, id: id, tier: tier(of: item, in: collection), seconds: secs))
            }
        }
        return out
    }

    func tier(of item: JSONObject, in collection: String) -> RenderTier {
        switch collection {
        case "remotionLayerData", "customHtmlData", "threeDLayerData": return .webRuntime
        case "hyperframeLayerData": return .proxy
        case "audioData": return .native
        default:
            let effects = (item["effects"]?.arrayValue ?? []).compactMap { e -> String? in
                guard e["enabled"]?.boolValue != false else { return nil }
                return e["type"]?.stringValue
            }
            let transition = item["transition"]?["type"]?.stringValue
            let needsShader = effects.contains { !coreImageEffects.contains($0) }
                || transition == "light-leak"
                || item["lut"] != nil && item["lut"] != .null
            return needsShader ? .nativeAfterShaderPort : .native
        }
    }
}
