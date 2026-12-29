import CryptoKit
import Foundation

/// What only looks: nothing changes by it, so it waits for nothing and has no key. For every host the core says so
/// (framework/core/src/method.rs, ADR 130); this is for an app that has none in it.
func onlyLooks(_ method: String) -> Bool { ["GET", "HEAD", "QUERY"].contains(method) }

/// How a request leaves this device: the network in an app, and something that stands in for it in the tests.
protocol Wire: Sendable {
    /// Throws where nobody answered.
    func ask(_ request: URLRequest) async throws -> (JSON, HTTPURLResponse)
    /// What is said on a socket, until it breaks.
    func hear(_ request: URLRequest) -> AsyncStream<JSON>
}

struct Network: Wire {
    func ask(_ request: URLRequest) async throws -> (JSON, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (JSON(data: data), http)
    }

    func hear(_ request: URLRequest) -> AsyncStream<JSON> {
        AsyncStream { heard in
            let socket = URLSession.shared.webSocketTask(with: request)
            heard.onTermination = { _ in socket.cancel(with: .goingAway, reason: nil) }
            socket.resume()
            Task {
                while let message = try? await socket.receive() {
                    if case .string(let text) = message { heard.yield(JSON(data: Data(text.utf8))) }
                }
                heard.finish()
            }
        }
    }
}

/// How long things take, so that a test need not take as long.
struct Pace: Sendable {
    /// For how long a change is asked for again while nobody answers.
    var patience = 60.0
    /// After so many seconds without an answer, whoever pressed is told that it takes a moment longer; and how that time goes by.
    var late = 3.0
    var goesBy: @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    /// The first wait before asking again. The next are longer each time.
    var wait = 0.3
    /// How often a node is asked what became of what it keeps, and everything where there is nothing to listen to.
    var look = 1.0, poll = 3.0
    /// Several things that change at once are one read of the screen. And whoever is back this soon never left it:
    /// a phone that is turned may draw everything anew.
    var together = 0.04
    /// A screen that led somewhere, and is still shown after this, has something over it only.
    var stayed = 1.0

    /// How many seconds to wait before asking again: about this many, and never as many as everybody else who was
    /// refused in the same moment, or all of them would be back in the same moment too. `said`: for how long whoever
    /// refused wants to be left alone, where that is more than a moment. Then it is no less.
    static func again(_ wait: Double, _ said: String? = nil) -> Double {
        if let least = said.flatMap(Double.init), least > 1 { return least * .random(in: 1...2) }
        return wait * .random(in: 0.5...1.5)
    }
}

/// An application at its address: where it is asked, and what is kept for it here.
struct Site {
    /// Where requests go: the origin, or the node this app carries.
    let base: String
    /// The scope's own address at the origin, whatever the app talks to; and the shell's name in it.
    let home: String, kind: String
    let node: Node?
    /// All of it is done here, in this app: nothing waits to be sent, and nobody is asked what became of it. What is listened for is
    /// that there is something to run, or a newer version of it.
    var alone = false

    var shell: String { home + kind }
    /// An address as a component said it, "/library/covers", and at which host that is.
    func whole(_ address: String) -> String { address.hasPrefix("/") ? URL(string: address, relativeTo: URL(string: home))?.absoluteString ?? address : address }
    /// "main": the scope that its screens are of.
    var scope: String { home.split(separator: "/").last.map { $0.removingPercentEncoding ?? String($0) } ?? "" }
    /// "main/desk": what a node calls it.
    var named: String { "\(home.split(separator: "/").last ?? "")/\(kind)" }
}

/// An answer of appd's.
struct Answer {
    let status: Int
    /// What the component said, and the screen, where that was asked for too.
    let answer: JSON, then: JSON
    /// This device gave it by itself, because the origin could not be reached.
    let alone: Bool
    /// This device has yet to tell the origin of it, under this name.
    let pending: String?

    var ok: Bool { (200..<300).contains(status) }
    /// A node keeps it, and it is not done yet.
    var kept: Bool { status == 202 && answer["pending"].isTrue }

    /// Nobody there can do it now, and it is not kept.
    var away: Bool { status == 503 && answer["error"]["code"].text == "OFFLINE" }

    /// One of several that were asked for together.
    init(one: JSON) {
        (status, answer, then) = (Int(one["status"].number ?? 0), one["answer"], .null)
        let said = one["headers"]
        alone = said["x-appd-offline"].text == "true"
        pending = said["x-appd-pending"].text.isEmpty ? nil : said["x-appd-pending"].text
    }
    init(_ body: JSON, _ http: HTTPURLResponse, to request: URLRequest) {
        status = http.statusCode
        // Both are in one answer where both were asked for; where it did not come to that, there is only why.
        let both = ["x-then", "x-then-as"].contains { request.value(forHTTPHeaderField: $0) != nil } && body.has("answer") && body.has("then")
        (answer, then) = both ? (body["answer"], body["then"]) : (body, .null)
        alone = http.value(forHTTPHeaderField: "x-appd-offline") == "true"
        pending = http.value(forHTTPHeaderField: "x-appd-pending")
    }
}

/// An application, asked as somebody. Another application, or somebody else, is another one of these: what was asked
/// of this one, and what waits to be sent, ends with it.
@MainActor final class Talk {
    enum Heard { case answer(Answer), nobody(said: String?) }

    let site: Site
    let session: String
    let keys: Keys
    private let wire: any Wire
    private let pace: Pace
    /// What was pressed and has no outcome yet, in the order it was pressed in. The first is being sent.
    var line: [Press] = []
    /// What had its turn, and nobody waits for (`aside`): it is being sent while others are.
    var aside: [Press] = []
    /// What only looks: it never waits for a turn.
    var looking: [Press] = []
    /// Whose person is at an address outside: it is sent when they are back.
    var away: [Press] = []
    var working = false
    /// Nobody there takes several in one request: they are sent one by one, until the app is opened again.
    var apart = false
    /// So much goes in one request: this many presses, and this many bytes (four times that is what appd takes in, and text may grow on its way).
    private static let most = 32, much = 1_000_000
    /// What goes out now: the first, whose turn it is, and what was pressed after it, up to something that goes by itself or was pressed on
    /// another screen.
    func joined() -> [Press] {
        guard let first = line.first else { return [] }
        let may = { (one: Press) in !one.alone && !one.action["aside"].isTrue && !one.action.has("session") && one.leads == nil && one.screen === first.screen }
        guard !apart, may(first) else { return [first] }
        var much = 0
        return Array(line.prefix(Self.most).prefix { one in
            much += (one.body.flatMap { try? JSONSerialization.data(withJSONObject: $0.any, options: .fragmentsAllowed).count } ?? 0) + one.action["path"].text.utf8.count
            return one === first || (may(one) && much <= Self.much)
        })
    }
    /// These in one request, each as it would be sent by itself.
    func together(_ all: [URLRequest], then: String?, watch: String?, presented: String?) -> URLRequest? {
        let base = site.base.dropLast(), scope = base.split(separator: "/").last ?? ""
        let asks = all.map { one in
            var it: [String: JSON] = ["key": .string(one.value(forHTTPHeaderField: "idempotency-key") ?? ""), "method": .string(one.httpMethod ?? ""), "path": .string("/" + (one.url?.absoluteString.dropFirst(site.base.count) ?? ""))]
            // (Letter for letter what it would be by itself: a change is known again by that.)
            it["body"] = one.httpBody.map { .string(String(decoding: $0, as: UTF8.self)) }
            return JSON.object(it)
        }
        return request("POST", at: base.dropLast(scope.count) + "_together", body: .object(["scope": .string(String(scope)), "asks": .array(asks)]), then: then, watch: watch, presented: presented)
    }
    /// Whether it still counts: not where somebody signed out meanwhile, or another application was opened.
    func has(_ press: Press) -> Bool { line.first === press || (aside + looking + away).contains { $0 === press } }
    func over(_ press: Press) {
        line.removeAll { $0 === press }
        aside.removeAll { $0 === press }
        looking.removeAll { $0 === press }
        away.removeAll { $0 === press }
    }

    init(_ site: Site, as session: String, wire: any Wire, pace: Pace, defaults: UserDefaults) {
        (self.site, self.session, self.wire, self.pace) = (site, session, wire, pace)
        keys = Keys(of: site.shell, in: defaults)
    }

    /// One request, as it is sent; none where a component did not say which. `then`: the address of a screen to have in
    /// the same answer. `theirs`: that of whoever is here from this answer on (`Screen.asks(as:)`).
    func request(_ method: String, _ path: String, body: JSON? = nil, then: String? = nil, theirs: String? = nil, watch: String? = nil, presented: String? = nil) -> URLRequest? {
        request(method, at: site.base + path, body: body, then: then, theirs: theirs, watch: watch, presented: presented)
    }
    private func request(_ method: String, at address: String, body: JSON?, then: String?, theirs: String? = nil, watch: String?, presented: String?) -> URLRequest? {
        guard !method.isEmpty, let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = method
        if site.node != nil { Node.say(in: &request) }
        request.setValue("application/json", forHTTPHeaderField: "accept")
        if !session.isEmpty { request.setValue("Bearer \(session)", forHTTPHeaderField: "authorization") }
        request.setValue(watch, forHTTPHeaderField: "x-watch")
        request.setValue(then, forHTTPHeaderField: "x-then")
        request.setValue(theirs, forHTTPHeaderField: "x-then-as")
        request.setValue(presented, forHTTPHeaderField: "x-appd-presented")
        if let body, method != "GET" {
            request.httpBody = try? JSONSerialization.data(withJSONObject: body.any, options: [.fragmentsAllowed, .sortedKeys])
            request.setValue("application/json", forHTTPHeaderField: "content-type")
        }
        if !onlyLooks(method) { request.setValue(Keys.new(), forHTTPHeaderField: "idempotency-key") }
        return request
    }

    /// What this person did through the node while the origin could not be reached, and what became of each: nobody else's.
    /// Nil: it cannot say just now, and is asked again.
    func changes() async -> [JSON]? {
        guard let request = request("GET", "_changes"), let (told, http) = try? await wire.ask(request), http.statusCode != 503 else { return nil }
        return http.statusCode == 200 ? told["changes"].list : []
    }

    /// Asks, and asks again while whoever holds this is being taken over by another process, or another region: that
    /// takes seconds, or half a minute. A read is given up where nobody is there at all; a change (`again`) is not,
    /// unless this device knows that it has no connection.
    func ask(_ request: URLRequest?, again: Bool = false) async -> Heard {
        guard let request else { return .nobody(said: nil) }
        let until = Date.now.addingTimeInterval(pace.patience)
        var wait = pace.wait
        while true {
            var said: String?, why: String?
            do {
                let (body, http) = try await wire.ask(request)
                // What does not say that it is appd's is no answer (ADR 118): a proxy's page, a hotel's, a firewall's.
                if http.value(forHTTPHeaderField: "x-appd") != nil {
                    let error = (body.has("answer") ? body["answer"] : body)["error"]
                    said = http.value(forHTTPHeaderField: "retry-after")
                    why = error["message"].text.isEmpty ? nil : error["message"].text
                    if said == nil {
                        // This device cannot do it alone, and does not keep it.
                        if http.statusCode == 503, error["code"].text == "OFFLINE" { return .nobody(said: why) }
                        return .answer(Answer(body, http, to: request))
                    }
                } else if !again { return .nobody(said: nil) }
            } catch {
                if !again || Task.isCancelled || Self.cut(error) { return .nobody(said: nil) }
            }
            let pause = Pace.again(wait, said)
            guard Date.now.addingTimeInterval(pause) < until else { return .nobody(said: why) }
            try? await Task.sleep(for: .seconds(pause))
            if Task.isCancelled { return .nobody(said: nil) }
            wait = min(wait * 1.6, 2.5)
        }
    }

    /// Whether this device knows that it has no connection: then nobody will answer a moment from now either.
    private static func cut(_ error: any Error) -> Bool {
        [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive].contains((error as? URLError)?.code)
    }
}

/// The key of the last change that was asked for at each address, while it has no answer: of several, where they went in one
/// request, for nobody knows of any of them whether it was done. The same thing asked for again is
/// still that one change, unless something else was asked for there since; also when the app was closed in between: so a key
/// is written down before it is sent.
@MainActor final class Keys {
    /// `what`: which change it is.
    private struct Held: Codable { let what: String, key: String, at: Date, written: Bool }
    private let place: String, defaults: UserDefaults
    /// By their addresses. That and what each is are fingerprints: what was sent is nobody's business but the application's.
    private var held: [String: [Held]]

    init(of shell: String, in defaults: UserDefaults) {
        (place, self.defaults) = ("unanswered:\(shell)", defaults)
        let read = JSONDecoder(), kept = defaults.data(forKey: place) ?? Data()
        // (As it was written down before several could go in one request.)
        held = (try? read.decode([String: [Held]].self, from: kept)) ?? (try? read.decode([String: Held].self, from: kept))?.mapValues { [$0] } ?? [:]
    }

    static func new() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

    /// Gives a request the key of the change it is, and says which that is. `each`: it is another one each time. `write`:
    /// also for after a restart. `had`: it was sent before, with this one. `with`: those of what waits with it, which are other changes.
    func give(_ request: inout URLRequest, at path: String, each: Bool, write: Bool, had: String? = nil, with others: [String] = []) -> String {
        if let had {
            request.setValue(had, forHTTPHeaderField: "idempotency-key")
            return had
        }
        let print = { (data: Data) in SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        let said = [request.httpMethod ?? "", path, request.value(forHTTPHeaderField: "authorization") ?? "", ""].joined(separator: "\n")
        let at = print(Data(path.utf8)), what = each ? "" : print(Data(said.utf8) + (request.httpBody ?? Data()))
        held = held.compactMapValues { all in
            let left = all.filter { $0.at > Date.now.addingTimeInterval(-12 * 3600) }
            return left.isEmpty ? nil : left
        }
        let there = held[at] ?? [], known = each ? nil : there.last { $0.what == what && !others.contains($0.key) }
        let one = known ?? Held(what: what, key: Self.new(), at: .now, written: write)
        if known == nil {
            held[at] = there.filter { others.contains($0.key) } + [one]
            // The app may be gone in a moment.
            if write || there.contains(where: \.written) { save(); defaults.synchronize() }
        }
        request.setValue(one.key, forHTTPHeaderField: "idempotency-key")
        return one.key
    }
    /// The change with this key has an answer: asked for again, it is another. `kept`: this device has it, and it is still that one. What
    /// was asked for before it at the same address is over either way.
    func over(_ key: String, kept: Bool = false) {
        guard let (at, all) = held.first(where: { $0.value.contains { $0.key == key } }), let i = all.firstIndex(where: { $0.key == key }) else { return }
        let left = Array(all[(kept ? i : i + 1)...])
        guard left.count < all.count else { return }
        held[at] = left.isEmpty ? nil : left
        if all.contains(where: \.written) { save() }
    }
    func forget() {
        held = [:]
        save()
    }

    private func save() {
        let all = held.compactMapValues { all in all.contains(where: \.written) ? all.filter(\.written) : nil }
        if all.isEmpty { defaults.removeObject(forKey: place) } else { defaults.set(try? JSONEncoder().encode(all), forKey: place) }
    }
}
