import Foundation

/// RFC 6902 JSON Patch operation — the wire format every client (Swift agent,
/// web editor, desktop MCP tools) can exchange and the server can apply.
public struct PatchOp: Equatable, Sendable {
    public enum Kind: String, Sendable { case add, remove, replace }
    public let op: Kind
    public let path: String
    public let value: JSON?

    public init(op: Kind, path: String, value: JSON?) {
        self.op = op
        self.path = path
        self.value = value
    }

    public var json: JSON {
        var o = JSONObject([("op", .string(op.rawValue)), ("path", .string(path))])
        if let value { o["value"] = value }
        return .object(o)
    }
}

/// High-level edit intents — what an AI agent (or a UI gesture) asks for.
public enum EditOp: Sendable {
    case setTiming(itemId: String, start: Double, end: Double)
    case setText(itemId: String, text: String)
    case moveText(itemId: String, x: Double, y: Double)
    case addText(id: String, text: String, start: Double, end: Double, x: Double, y: Double)
    case delete(itemId: String)
}

public struct EditError: Error, CustomStringConvertible {
    public let description: String
}

extension Composition {
    /// Locate an item by id → its JSON pointer.
    public func pointer(forItem id: String) -> String? {
        for collection in Self.layerCollections {
            for (i, item) in items(in: collection).enumerated() where item["id"]?.stringValue == id {
                return "/editorState/\(collection)/items/\(i)"
            }
        }
        return nil
    }

    /// Compile an intent into forward + inverse patches against this document.
    public func compile(_ edit: EditOp) throws -> (forward: [PatchOp], inverse: [PatchOp]) {
        func require(_ id: String) throws -> String {
            guard let p = pointer(forItem: id) else { throw EditError(description: "No item with id \(id)") }
            return p
        }
        func replace(_ path: String, _ value: JSON) throws -> (PatchOp, PatchOp) {
            guard let old = try document.value(at: path) else { throw EditError(description: "Missing \(path)") }
            return (PatchOp(op: .replace, path: path, value: value), PatchOp(op: .replace, path: path, value: old))
        }

        switch edit {
        case .setTiming(let id, let start, let end):
            guard end > start, start >= 0 else { throw EditError(description: "Invalid range \(start)…\(end)") }
            let p = try require(id)
            let a = try replace(p + "/startTime", .num(start))
            let b = try replace(p + "/endTime", .num(end))
            return ([a.0, b.0], [b.1, a.1])
        case .setText(let id, let text):
            let r = try replace(try require(id) + "/text", .string(text))
            return ([r.0], [r.1])
        case .moveText(let id, let x, let y):
            let r = try replace(try require(id) + "/style/position", .object(JSONObject([("x", .num(x)), ("y", .num(y))])))
            return ([r.0], [r.1])
        case .addText(let id, let text, let start, let end, let x, let y):
            // Clone the style of an existing text item so the new one matches
            // the house look; fall back to a minimal style.
            var style = items(in: "customTextData").first?["style"]?.objectValue ?? JSONObject()
            style["position"] = .object(JSONObject([("x", .num(x)), ("y", .num(y))]))
            let item = JSON.object(JSONObject([
                ("id", .string(id)), ("text", .string(text)),
                ("startTime", .num(start)), ("endTime", .num(end)), ("style", .object(style)),
            ]))
            let count = items(in: "customTextData").count
            let path = "/editorState/customTextData/items/\(count)"
            return ([PatchOp(op: .add, path: path, value: item)], [PatchOp(op: .remove, path: path, value: nil)])
        case .delete(let id):
            let p = try require(id)
            let old = try document.value(at: p)
            return ([PatchOp(op: .remove, path: p, value: nil)], [PatchOp(op: .add, path: p, value: old)])
        }
    }

    /// Apply an intent; returns the patches so they can be synced + undone.
    @discardableResult
    public mutating func apply(_ edit: EditOp, source: String = "ios-agent") throws -> (forward: [PatchOp], inverse: [PatchOp]) {
        let patches = try compile(edit)
        try document.apply(patches.forward)
        return patches
    }
}

// MARK: - JSON Pointer + Patch application

extension JSON {
    static func tokens(_ pointer: String) -> [String] {
        pointer.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map {
            $0.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
        }
    }

    public func value(at pointer: String) throws -> JSON? {
        var cur: JSON? = self
        for t in JSON.tokens(pointer) {
            switch cur {
            case .object(let o): cur = o[t]
            case .array(let a): guard let i = Int(t), a.indices.contains(i) else { return nil }; cur = a[i]
            default: return nil
            }
        }
        return cur
    }

    public mutating func apply(_ patch: [PatchOp]) throws {
        for op in patch { try apply(op, tokens: JSON.tokens(op.path)[...]) }
    }

    private mutating func apply(_ op: PatchOp, tokens: ArraySlice<String>) throws {
        guard let head = tokens.first else { throw EditError(description: "Empty path") }
        let rest = tokens.dropFirst()
        switch self {
        case .object(var o):
            if rest.isEmpty {
                switch op.op {
                case .add, .replace: o[head] = op.value
                case .remove: o[head] = nil
                }
            } else {
                guard var child = o[head] else { throw EditError(description: "Missing \(op.path)") }
                try child.apply(op, tokens: rest)
                o[head] = child
            }
            self = .object(o)
        case .array(var a):
            let index = head == "-" ? a.count : (Int(head) ?? -1)
            if rest.isEmpty {
                switch op.op {
                case .add: guard (0...a.count).contains(index), let v = op.value else { throw EditError(description: "Bad index \(op.path)") }; a.insert(v, at: index)
                case .replace: guard a.indices.contains(index), let v = op.value else { throw EditError(description: "Bad index \(op.path)") }; a[index] = v
                case .remove: guard a.indices.contains(index) else { throw EditError(description: "Bad index \(op.path)") }; a.remove(at: index)
                }
            } else {
                guard a.indices.contains(index) else { throw EditError(description: "Bad index \(op.path)") }
                try a[index].apply(op, tokens: rest)
            }
            self = .array(a)
        default:
            throw EditError(description: "Cannot descend into scalar at \(op.path)")
        }
    }
}
