/// What somebody typed or chose, by name, to hand over with a press. A view keeps it, and a text field can be bound to
/// it by a name that is known here, or by one that a component says:
///
///   @State private var typed = Values()
///   TextField("Reader", text: $typed.reader)
///   TextField(field["label"].text, text: $typed[field["name"].text])
///
/// Whatever can be encoded is a value too: `["book": book, "copies": 2, "due": date]`.
@dynamicMemberLookup
public struct Values: Hashable, Encodable, Sendable, ExpressibleByDictionaryLiteral {
    private(set) var all: [String: JSON] = [:]

    public init() {}
    public init(dictionaryLiteral elements: (String, any Encodable & Sendable)...) {
        for (name, value) in elements { all[name] = JSON(encoding: value) }
    }
    init(_ value: some Encodable) { if case .object(let object) = JSON(encoding: value) { all = object } }

    /// The text of that name; "" where there is none yet.
    public subscript(name: String) -> String {
        get { all[name]?.text ?? "" }
        set { all[name] = .string(newValue) }
    }
    public subscript(dynamicMember name: String) -> String {
        get { self[name] }
        set { self[name] = newValue }
    }

    public func encode(to encoder: any Encoder) throws { try all.encode(to: encoder) }
}
