import CryptoKit
import Foundation

/// A `.subclip` project folder: `project.json` + `data/<sha256>.json` sidecars
/// referenced as `{"$ref":"data/<sha>.json"}`, plus media/layers/context files.
public struct SubclipBundle {
    public let url: URL
    /// project.json exactly as stored (sidecar refs NOT resolved).
    public var stored: JSON

    public init(url: URL) throws {
        self.url = url
        stored = try JSON.parse(Data(contentsOf: url.appendingPathComponent("project.json")))
    }

    public var storedBytes: Data { Data((stored.serialized() + "\n").utf8) }

    /// Replace every `{"$ref": path}` with the sidecar's JSON value
    /// (the Swift equivalent of the app's `inlineLargeValues`).
    public func resolved() throws -> (document: JSON, refCount: Int) {
        var count = 0
        func walk(_ v: JSON) throws -> JSON {
            switch v {
            case .object(let o):
                if o.count == 1, let ref = o["$ref"]?.stringValue {
                    count += 1
                    let data = try Data(contentsOf: url.appendingPathComponent(ref))
                    return try JSON.parse(data)
                }
                var out = JSONObject()
                for (k, child) in o.pairs { out[k] = try walk(child) }
                return .object(out)
            case .array(let a): return .array(try a.map(walk))
            default: return v
            }
        }
        let doc = try walk(stored)
        return (doc, count)
    }

    /// Re-externalize large values the same way: content-addressed sidecars.
    /// Returns the stored document and the sidecar files that must exist.
    public static func externalize(_ document: JSON, refPaths: Set<String>) -> (stored: JSON, sidecars: [String: Data]) {
        var sidecars: [String: Data] = [:]
        func walk(_ v: JSON, path: String) -> JSON {
            if refPaths.contains(path) {
                let bytes = Data(v.serialized().utf8)
                let sha = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
                let rel = "data/\(sha).json"
                sidecars[rel] = bytes
                return .object(JSONObject([("$ref", .string(rel))]))
            }
            switch v {
            case .object(let o):
                var out = JSONObject()
                for (k, child) in o.pairs { out[k] = walk(child, path: path + "/" + k) }
                return .object(out)
            case .array(let a):
                return .array(a.enumerated().map { walk($1, path: path + "/\($0)") })
            default: return v
            }
        }
        return (walk(document, path: ""), sidecars)
    }

    /// JSON-pointer paths of every `$ref` in the stored document.
    public func refPaths() -> Set<String> {
        var paths = Set<String>()
        func walk(_ v: JSON, path: String) {
            switch v {
            case .object(let o):
                if o.count == 1, o["$ref"]?.stringValue != nil { paths.insert(path); return }
                for (k, c) in o.pairs { walk(c, path: path + "/" + k) }
            case .array(let a):
                for (i, c) in a.enumerated() { walk(c, path: path + "/\(i)") }
            default: break
            }
        }
        walk(stored, path: "")
        return paths
    }
}
