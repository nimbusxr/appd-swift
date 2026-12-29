import Foundation

/// Any JSON value. A screen is read as what it is, with no types of any business in here.
public enum JSON: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    public init(_ any: Any?) {
        switch any {
        case let text as String: self = .string(text)
        case let number as NSNumber:
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let list as [Any]: self = .array(list.map(JSON.init))
        case let object as [String: Any]: self = .object(object.mapValues(JSON.init))
        default: self = .null
        }
    }

    public init(data: Data) {
        self.init(try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    /// Whatever can be encoded, as JSON: a text, a number, a type of the app's own. A date is written as in "2026-12-26T09:00:00Z".
    public init(encoding value: any Encodable) {
        switch value {
        case let json as JSON: self = json
        case let text as String: self = .string(text)
        case let yes as Bool: self = .bool(yes)
        case let number as Int: self = .number(Double(number))
        default:
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            self = (try? encoder.encode(value)).map(JSON.init(data:)) ?? .null
        }
    }

    /// The same as a type of the app's own: `try piece["loan"].read(Loan.self)`.
    public func read<T: Decodable>(_ type: T.Type) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: JSONSerialization.data(withJSONObject: any, options: .fragmentsAllowed))
    }

    /// The value as JSONSerialization takes it.
    public var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value): return !value.isFinite ? NSNull() : value == value.rounded() && abs(value) < 1e15 ? Int(value) as Any : value
        case .string(let value): return value
        case .array(let list): return list.map(\.any)
        case .object(let object): return object.mapValues(\.any)
        }
    }

    public subscript(key: String) -> JSON {
        if case .object(let object) = self { return object[key] ?? .null }
        return .null
    }

    public var list: [JSON] {
        if case .array(let list) = self { return list }
        return []
    }

    public var isNull: Bool { self == .null }

    /// Whether an object has the property at all: `"session": null` says something that no
    /// `session` does not.
    public func has(_ key: String) -> Bool {
        if case .object(let object) = self { return object[key] != nil }
        return false
    }

    public var number: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    public var isTrue: Bool { self == .bool(true) }

    /// The value as a person reads it.
    public var text: String {
        switch self {
        case .string(let value): return value
        case .number(let value): return value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
        case .bool(let value): return value ? "true" : "false"
        default: return ""
        }
    }

    /// The value at a path like `order.id`.
    public func at(_ path: String) -> JSON {
        path.split(separator: ".").reduce(self) { $0[String($1)] }
    }

    /// Where this leads (`"to": "book/42"`), if it is a place at all.
    public var place: Place? {
        if case .string(let address) = self, !address.isEmpty { return Place(address) }
        return nil
    }
}

extension String {
    /// As one part of an address, or as one value in it: "a b/c" is "a%20b%2Fc".
    var inAddress: String { addingPercentEncoding(withAllowedCharacters: Self.plain) ?? "" }
    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

extension JSON: Codable {
    public init(from decoder: any Decoder) throws {
        let it = try decoder.singleValueContainer()
        if it.decodeNil() { self = .null }
        else if let yes = try? it.decode(Bool.self) { self = .bool(yes) }
        else if let number = try? it.decode(Double.self) { self = .number(number) }
        else if let text = try? it.decode(String.self) { self = .string(text) }
        else if let list = try? it.decode([JSON].self) { self = .array(list) }
        else { self = .object(try it.decode([String: JSON].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var it = encoder.singleValueContainer()
        switch self {
        case .null: try it.encodeNil()
        case .bool(let yes): try it.encode(yes)
        case .number(let number): if let whole = any as? Int { try it.encode(whole) } else { try it.encode(number) }
        case .string(let text): try it.encode(text)
        case .array(let list): try it.encode(list)
        case .object(let object): try it.encode(object)
        }
    }
}
