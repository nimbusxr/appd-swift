import Foundation

/// Where a screen is. An app opens it (`app.screen(place)`), compares it, and keeps it: in the path of a
/// `NavigationStack`, on the disk. What it says is for the application's components, which own their addresses and change
/// them when they like: so it cannot be read here, and nobody makes one up. One comes from a piece (`it["to"].place`, or
/// `Place(loan.to)` where the piece was read into a type), from `app.home`, from a way in, or from a link.
public struct Place: Hashable, Codable, Sendable {
    /// As it stands in an address: "book/42", "shelf/a%20b". The shell's own is "", or the name of the screen that is there.
    let address: String

    /// From what a component wrote: "shelf/a b" and "shelf/a%20b" are one place.
    public init(_ address: String) { self.init(parts: Self.parts(of: address)) }
    /// From what each of its parts says.
    init(parts: [String]) { address = parts.filter { !$0.isEmpty }.map(\.inAddress).joined(separator: "/") }
    var parts: [String] { Self.parts(of: address) }
    private static func parts(of address: String) -> [String] { address.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) } }

    /// With what it leaves open filled in: "book/{id}" is "book/42" then. What is filled in is one part of it, whatever that says.
    func filled(with values: JSON) -> Place { Place(parts: parts.map(values.says)) }

    public init(from decoder: any Decoder) throws { self.init(try decoder.singleValueContainer().decode(String.self)) }
    public func encode(to encoder: any Encoder) throws {
        var it = encoder.singleValueContainer()
        try it.encode(address)
    }

    /// Whether this is that place, or one below it: "loans/7" is below "loans".
    func within(_ other: Place) -> Bool { address == other.address || address.hasPrefix(other.address + "/") }
}

/// One way in: a destination a component put in the shell's navigation.
public struct Way: Equatable, Identifiable, Sendable {
    public let id: String
    public let from: String
    public let team: String
    public let label: String
    public let icon: String
    public let to: Place
    public let badge: String

    /// What it is called aloud, and by a test: "Loans (2)".
    public var name: String { badge.isEmpty ? label : "\(label) (\(badge))" }
    /// Whether this place is this way in, or one below it: to mark the one somebody is on.
    public func holds(_ place: Place) -> Bool { place.within(to) }
}
