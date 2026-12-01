import Foundation
import SubclipComposition

func obj(_ pairs: (String, JSON)...) -> JSON { .object(JSONObject(pairs)) }
func str(_ s: String) -> JSON { .string(s) }
func num(_ d: Double) -> JSON { .num(d) }

extension JSON {
    var number: Double? { doubleValue }
    var string: String? { stringValue }

    /// Foundation value, for APIs that want `[String: Any]`.
    var foundation: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let s): return Double(s) ?? 0
        case .string(let s): return s
        case .array(let a): return a.map(\.foundation)
        case .object(let o): return Dictionary(uniqueKeysWithValues: o.pairs.map { ($0.0, $0.1.foundation) })
        }
    }

    static func from(foundation value: Any) -> JSON {
        switch value {
        case is NSNull: return .null
        case let b as Bool: return .bool(b)
        case let n as NSNumber: return CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .num(n.doubleValue)
        case let s as String: return .string(s)
        case let a as [Any]: return .array(a.map(JSON.from(foundation:)))
        case let d as [String: Any]: return .object(JSONObject(d.keys.sorted().map { ($0, JSON.from(foundation: d[$0]!)) }))
        default: return .null
        }
    }

    /// Set a value at a JSON pointer, creating objects along the way.
    mutating func set(_ value: JSON, at pointer: String) {
        let tokens = pointer.split(separator: "/").map(String.init)
        func put(_ node: inout JSON, _ rest: ArraySlice<String>) {
            guard let head = rest.first else { node = value; return }
            switch node {
            case .array(var a):
                if let i = Int(head), a.indices.contains(i) { put(&a[i], rest.dropFirst()); node = .array(a) }
            default:
                var o = node.objectValue ?? JSONObject()
                var child = o[head] ?? .object(JSONObject())
                put(&child, rest.dropFirst())
                o[head] = child
                node = .object(o)
            }
        }
        put(&self, tokens[...])
    }
}

extension String {
    var jsonString: String { var s = ""; JSONEncoderHelper.write(self, into: &s); return s }
}
