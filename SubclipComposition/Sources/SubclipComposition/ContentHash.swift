import CryptoKit
import Foundation

/// Swift port of the desktop's `stableStringify` (src/main/prerender-cache.ts)
/// and `projectContentHash` (src/main/cloud-sync.ts). Cloud sync decides
/// "ahead / behind / up-to-date" from this hash, so iOS must match it exactly.
public enum ContentHash {
    static let volatileKeys: Set<String> = ["activeTab", "currentTime", "isPlaying", "lastModified", "zoom", "projectId"]
    static let fileReferenceKeys: Set<String> = ["fileId", "mediaId", "audioFileId", "mediaFileId", "sourceFileId"]

    static func isUIStateKey(_ key: String) -> Bool {
        // /^(?:selected|hovered|focused|editing)[A-Z]|^selection$/
        if key == "selection" { return true }
        for prefix in ["selected", "hovered", "focused", "editing"] where key.hasPrefix(prefix) {
            if let next = key.dropFirst(prefix.count).unicodeScalars.first, ("A"..."Z").contains(next) { return true }
        }
        return false
    }

    static func isSessionURL(_ s: String) -> Bool {
        // /^https?:\/\/(?:127\.0\.0\.1|localhost):\d+\//
        for scheme in ["http://", "https://"] {
            for host in ["127.0.0.1:", "localhost:"] {
                let prefix = scheme + host
                guard s.hasPrefix(prefix) else { continue }
                let rest = s.dropFirst(prefix.count)
                let digits = rest.prefix(while: \.isNumber)
                if !digits.isEmpty, rest.dropFirst(digits.count).first == "/" { return true }
            }
        }
        return false
    }

    /// JS sorts keys with `<` on UTF-16 code units.
    static func jsLess(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

    public static func stableStringify(_ v: JSON) -> String {
        switch v {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let s): return jsNumberString(Double(s) ?? 0)
        case .string(let s): var o = ""; JSON.writeString(s, into: &o); return o
        case .array(let a): return "[" + a.map(stableStringify).joined(separator: ",") + "]"
        case .object(let o):
            let parts = o.keys.sorted(by: jsLess).map { k -> String in
                var key = ""; JSON.writeString(k, into: &key)
                return key + ":" + stableStringify(o[k]!)
            }
            return "{" + parts.joined(separator: ",") + "}"
        }
    }

    public static func projectContentHash(_ document: JSON) -> String {
        var state = document["editorState"]?.objectValue ?? JSONObject()
        for k in volatileKeys { state[k] = nil }
        for k in state.keys {
            guard case .object(var group) = state[k]! else { continue }
            for gk in group.keys where isUIStateKey(gk) { group[gk] = nil }
            state[k] = .object(group)
        }
        var fileKeys: [String: String] = [:]
        for groupName in ["mediaData", "audioData"] {
            guard var group = state[groupName]?.objectValue, let files = group["files"]?.arrayValue else { continue }
            group["files"] = .array(files.map { file in
                // JS `a ?? b ?? c` skips both undefined and null.
                let keySource = [file["projectRelativePath"], file["name"], file["id"]].first { $0 != nil && $0 != .null } ?? nil
                let key = jsString(keySource)
                if let id = file["id"]?.stringValue { fileKeys[id] = key }
                var o = JSONObject([("file", .string(key))])
                if let name = file["name"] { o["name"] = name } // undefined is dropped by stableStringify
                return .object(o)
            })
            state[groupName] = .object(group)
        }
        func normalize(_ v: JSON, key: String?) -> JSON {
            switch v {
            case .string(let s):
                if let key, fileReferenceKeys.contains(key) { return .string(fileKeys[s] ?? s) }
                return isSessionURL(s) ? .string("session-url") : v
            case .array(let a): return .array(a.map { normalize($0, key: nil) })
            case .object(let o):
                var out = JSONObject()
                for (k, child) in o.pairs where k != "thumbnail" && k != "waveform" { out[k] = normalize(child, key: k) }
                return .object(out)
            default: return v
            }
        }
        var root = JSONObject()
        if let name = document["name"] { root["name"] = name }
        root["state"] = normalize(.object(state), key: nil)
        let text = stableStringify(.object(root))
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// `String(value)` in JS for the values that can appear here.
    static func jsString(_ v: JSON?) -> String {
        switch v {
        case .string(let s): return s
        case .number(let n): return jsNumberString(Double(n) ?? 0)
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        case .none: return "undefined"
        default: return "[object Object]"
        }
    }
}
