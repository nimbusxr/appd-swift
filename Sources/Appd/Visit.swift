import Foundation

// A press that takes somebody to an address outside, where they do something that only they can do there: pay, put their name under a
// paper, let something else of theirs be used, say who they are. What they come back with goes into the press.
//
//   { "method": "POST", "path": "/fees", "body": { "loan": "l-7", "came": { "$value": "came" } }, "visit": { "to": "{address}", "came": "came" } }
//
// Where the address is known they leave at once, and the press is sent once they are back. Where only an answer has it (`{address}`) the press
// is sent first, and once more when they are back.

/// How this app takes somebody to an address outside and back, for a button that leads to one. The app hands it over: `app.visits = .window()`.
@MainActor public struct Visits {
    /// Where they come back to: an address of the app's own. Whoever sends people back wants to know it beforehand, letter for letter.
    public let back: String
    let open: (URL) async -> String?

    /// A way of the app's own. `open` says to which address they came back, or nil where they closed it.
    public init(back: String, open: @escaping @MainActor (URL) async -> String?) { (self.back, self.open) = (back, open) }

    /// The system's own window over the app, in which people are signed in as in their browser. This app sees nothing of what they do there. They come
    /// back to `back`: if the app names none, "<its bundle identifier>:/back", for which there is nothing to set up. One that is a page,
    /// "https://library.example/back", is for whoever sends people back to nothing else: the app's associated domains name that host.
    ///
    /// The system asks first whether somebody wants to go there; not where `alone` is true, and then they are signed in nowhere yet.
    public static func window(back: String? = nil, alone: Bool = false) -> Visits {
        let back = back ?? "\((Bundle.main.bundleIdentifier ?? "app").lowercased()):/back"
        return Visits(back: back) { await VisitWindow.open($0, back: back, alone: alone) }
    }
}

/// What a component says of such a press.
struct Visit {
    let to: String, came: String

    init?(_ said: JSON) {
        guard !said.isNull else { return nil }
        (to, came) = (said["to"].text, said["came"].text)
    }

    enum Leads: Equatable { case to(URL), nowhere, no }
    private static let names = try! NSRegularExpression(pattern: #"\{([\w.]+)\}"#)
    private static let known = "back"

    /// Has only the answer the address?
    var asksFirst: Bool { Self.names.matches(in: to, range: NSRange(to.startIndex..., in: to)).contains { to[Range($0.range(at: 1), in: to)!] != Self.known } }

    /// Where it leads. `nowhere`: the answer has no such address. `no`: it is none that a device opens. (The cases: sdk/schemas/visits.json.)
    func leads(back: String, answer: JSON = .null) -> Leads {
        var out = to, none = false
        for match in Self.names.matches(in: to, range: NSRange(to.startIndex..., in: to)).reversed() {
            let whole = Range(match.range, in: to)!, name = String(to[Range(match.range(at: 1), in: to)!]), said = name == Self.known ? back : answer.at(name).text
            if said.isEmpty { none = true }
            out.replaceSubrange(whole, with: name != Self.known && whole == to.startIndex..<to.endIndex ? said : said.inAddress)
        }
        if none { return .nowhere }
        guard Self.opens(out), let url = URL(string: out) else { return .no }
        return .to(url)
    }

    /// An address that a device opens: a page, encrypted on its way unless it is this machine's own, and none that looks like another's.
    private static func opens(_ to: String) -> Bool {
        guard to.utf8.allSatisfy({ (0x21...0x7e).contains($0) }), !to.contains("\\"), let from = to.range(of: "://") else { return false }
        let scheme = to[..<from.lowerBound].lowercased(), at = to[from.upperBound...].prefix { !"/?#".contains($0) }.lowercased()
        guard !at.isEmpty, !at.contains("@") else { return false }
        let name = at.replacing(#/:\d*$/#, with: "")
        return scheme == "https" || (scheme == "http" && (["localhost", "127.0.0.1", "[::1]"].contains(name) || name.hasSuffix(".localhost")))
    }

    /// What somebody came back with, or nil where that is no coming back.
    static func brought(by address: String, back: String) -> JSON? {
        let all = address.prefix { $0 != "#" }, at = all.prefix { $0 != "?" }
        var said: [String: JSON] = [:]
        for one in all.dropFirst(at.count + 1).split(separator: "&") {
            let name = plain(one.prefix { $0 != "=" }), value = one.contains("=") ? plain(one.drop { $0 != "=" }.dropFirst()) : ""
            if !name.isEmpty, said[name] == nil { said[name] = .string(value) }
        }
        return at == back && !said.isEmpty ? .object(["at": .string(back), "said": .object(said)]) : nil
    }
    private static func plain(_ part: Substring) -> String { let it = part.replacingOccurrences(of: "+", with: " "); return it.removingPercentEncoding ?? it }
}
