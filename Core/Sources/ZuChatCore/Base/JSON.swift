import Foundation

/// Any JSON value. Missing keys and wrong types read as nil, so data written by other versions never fails to load.
public enum JSON: Sendable, Hashable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])
}

extension JSON: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    public init(parsing data: Data) throws { self = try JSONDecoder().decode(JSON.self, from: data) }
    public init(parsing text: String) throws { try self.init(parsing: Data(text.utf8)) }

    public var data: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data("null".utf8)
    }

    public var text: String { String(decoding: data, as: UTF8.self) }
}

extension JSON {
    public subscript(key: String) -> JSON {
        guard case .object(let o) = self else { return .null }
        return o[key] ?? .null
    }

    public subscript(index: Int) -> JSON {
        guard case .array(let a) = self, a.indices.contains(index) else { return .null }
        return a[index]
    }

    public var isNull: Bool { self == .null }
    public var array: [JSON]? { if case .array(let a) = self { a } else { nil } }
    public var object: [String: JSON]? { if case .object(let o) = self { o } else { nil } }
    public var string: String? { if case .string(let s) = self { s } else { nil } }

    public var bool: Bool? {
        switch self {
        case .bool(let b): b
        case .string("true"): true
        case .string("false"): false
        default: nil
        }
    }

    public var int: Int? {
        switch self {
        case .int(let i): i
        case .double(let d) where d.magnitude < 9e15: Int(d)
        case .string(let s): Int(s)
        default: nil
        }
    }

    public var double: Double? {
        switch self {
        case .int(let i): Double(i)
        case .double(let d): d
        case .string(let s): Double(s)
        default: nil
        }
    }

    /// Strings, numbers and booleans as text
    public var content: String? {
        switch self {
        case .string(let s): s
        case .int(let i): String(i)
        case .double(let d): String(d)
        case .bool(let b): String(b)
        default: nil
        }
    }

    /// Objects merge key by key; anything else is replaced by `other`
    public func merging(_ other: JSON) -> JSON {
        guard case .object(let a) = self, case .object(let b) = other else { return other }
        return .object(a.merging(b) { $0.merging($1) })
    }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByFloatLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .int(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(arrayLiteral elements: JSON...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSON)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { $1 }))
    }

    /// An object without its null fields
    public static func fields(_ fields: [String: JSON?]) -> JSON {
        .object(fields.compactMapValues { $0 }.filter { !$0.value.isNull })
    }
}

/// A value stored as JSON in the same shape as the Android app, so backups can be read
public protocol JSONConvertible: Sendable {
    init(json: JSON)
    var json: JSON { get }
}

extension Array where Element: JSONConvertible {
    public init(json: JSON) { self = (json.array ?? []).map(Element.init(json:)) }
    public var json: JSON { .array(map(\.json)) }
}

extension Optional where Wrapped == String {
    public var json: JSON { map(JSON.string) ?? .null }
}

extension Optional where Wrapped == Int {
    public var json: JSON { map(JSON.int) ?? .null }
}

extension Optional where Wrapped == Double {
    public var json: JSON { map(JSON.double) ?? .null }
}
