import Foundation
import Observation
import os

/// One part of a screen: whose it is, where it goes, and the pieces it is made of.
public struct Panel: Equatable, Identifiable, Sendable {
    /// The panel among all the screen's panels: "<scope>/<component>#<its id>".
    public let id: String
    /// Its id as its component gave it: what a value that is put on the screen is kept under.
    public let name: String
    public let from: String
    public let team: String
    public let slot: String
    public let title: String
    public let version: String
    public let pieces: [JSON]
    /// Its component could not describe it just now: it is asked again in a moment.
    public let failed: Bool
    /// It goes to the edge of the screen, whatever room the others have around them (`Screen.padding`).
    public let edge: Bool
    /// The screen it is on.
    package weak let screen: Screen?
    /// For whom it was made (`AppdApp.who`). In front of somebody else, nothing on it does anything any more.
    let who: Int

    @MainActor init(_ said: JSON, on screen: Screen) {
        (from, name, id) = (said["from"].text, said["id"].text, Self.id(said))
        (team, slot, title) = (said["team"].text, said["slot"].text, said["title"].text)
        (version, pieces, failed, edge) = (said["version"].text, said["blocks"].list, said["failed"].isTrue, said["edge"].isTrue)
        (self.screen, who) = (screen, screen.app.who)
    }
    static func id(_ said: JSON) -> String { "\(said["from"].text)#\(said["id"].text)" }

    public static func == (a: Panel, b: Panel) -> Bool {
        a.id == b.id && a.version == b.version && a.failed == b.failed && a.edge == b.edge && a.slot == b.slot && a.title == b.title && a.team == b.team && a.pieces == b.pieces
    }

    /// A button of this panel's, as it is now.
    @MainActor public func action(_ said: JSON) -> Action {
        let now = screen?.doing(said, in: self).now ?? Doing.Now(), some = { (text: String) in text.isEmpty ? nil : text }
        return Action(label: said["label"].text, name: some(said["name"].text), style: some(said["style"].text), sending: now.sending, underway: now.underway, outcome: now.outcome, json: said, panel: self)
    }

    /// The same, where a piece was read into a type of the app's own: `panel.action(loan.extend)`.
    @MainActor public func action(_ said: some Encodable) -> Action { action(JSON(encoding: said)) }

    /// A piece as a type of the app's own: `if let loan = panel.read(Loan.self, piece["loan"]) { LoanView(loan) }`. A
    /// component may be newer than the app: what does not fit the type costs that one piece, and the log says which and why.
    public func read<T: Decodable>(_ type: T.Type, _ said: JSON) -> T? {
        do { return try said.read(type) } catch {
            Self.log.error("\(name, privacy: .public): not a \(String(describing: type), privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }
    private static let log = Logger(subsystem: "appd", category: "pieces")

    /// Puts a value on the screen, for a button that asks for it and is not handed it: one in another panel asks for
    /// "<this panel>/<name>". None takes it off again. Nothing is drawn anew for it.
    @MainActor public func put(_ name: String, _ value: (any Encodable & Sendable)?) { if let screen, who == screen.app.who { screen.put(value.map(JSON.init(encoding:)), for: name, in: self) } }

    /// What follows in a list of this panel's that said there is more: its component is asked with what it said to go on
    /// with, and the pieces it answers are returned, the next `more` among them. Nil where nobody can be asked now.
    @MainActor public func more(_ values: JSON) async -> [JSON]? {
        guard let screen, let (said, ok) = await screen.ask("GET", screen.asking(for: self, more: values)), ok else { return nil }
        return said.list
    }

    /// Where a view shows at these inputs what was wrong with them (`outcome.fields`), `app.notice` need not say it once more.
    /// It says what none of them does, so that nothing of a refusal is lost.
    @MainActor public func explained(_ refused: Outcome.Refused, at inputs: Set<String>) {
        guard !refused.fields.isEmpty, let app = screen?.app, app.notice?.what == .refused, app.notice?.said == refused.said ?? "" else { return }
        if let left = refused.left(by: inputs) { if left != refused.said { app.tell(.refused, left) } } else { app.told() }
    }

    // ---- what one device hands another --------------------------------------------------------
    // With no connection between them: a person's own device signs it, and one of the operator's reads it. What comes back is
    // signed too. Both are checked by the nodes, not here.

    /// What this device put on the panel under these names: what it signed (`"sign"` of a button says where), and what the other device said to it. It is
    /// gone when its time is over.
    @MainActor public var signed: [String: String] { screen?.signed(on: self) ?? [:] }
    /// What this device knows of something that was handed to it, by the id of what was agreed to. It may be nothing yet: a view that
    /// reads it is drawn again when it is more.
    @MainActor public func handed(_ id: String) -> Handed { screen.map { $0.handed(id) } ?? Handed() }
    /// Something was read, with a camera or in any other way. True: another device handed it over, and this one reads it. It is for no component.
    @MainActor public func takes(_ text: String) -> Bool {
        guard Handed.isOne(text), let screen else { return false }
        Task { await screen.app.read(text, on: screen) }
        return true
    }

    /// What was scanned (or typed in its place) goes where what asked for it says: `{ to }`, to a screen, or
    /// `{ method, path, body }`, with that request as `code`.
    @MainActor public func scanned(_ code: String, for asked: JSON) {
        guard let app = screen?.app, !takes(code) else { return }
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        if let to = asked["to"].place { app.onGo?(app.to(to, ["code": code])) }
        else if asked["path"].text.isEmpty { app.tell(.unread) }
        else { action(asked).press(["code": code]) }
    }

    /// Shows who this device's person is, for the one request the offer names: once whoever holds
    /// the device has shown it that they are its owner. `reason` is what they are told it is for.
    @MainActor public func show(_ offer: JSON, reason: String) async -> Showing? {
        guard let screen else { return nil }
        let talk = screen.app.talk
        guard await screen.app.isOwner(reason, by: screen.app.owner ?? Owner.ask) else { return nil }
        guard let code = await screen.ask("POST", "_present", .object(["for": offer["for"], "records": offer["records"]])) else {
            if talk === screen.app.talk { screen.app.tell(.refused) }
            return nil
        }
        guard code.ok else { screen.app.tell(.refused, code.said["error"]["message"].text); return nil }
        let minutes = ((code.said["expires"].number ?? 0) - (code.said["made"].number ?? 0)) / 60_000
        return Showing(id: code.said["id"].text, offer: offer, panel: self, code: code.said["code"].text, minutes: Int(minutes.rounded()))
    }

    /// The last slip given for an offer to show, if there is one.
    @MainActor public func slip(for offer: JSON) async -> JSON? {
        guard let all = await screen?.ask("GET", "_present"), all.ok else { return nil }
        return all.said["presentations"].list.first { $0["for"] == offer["for"] && !$0["slip"].isNull }?["slip"]
    }

    /// The slip to give for what was shown here, once something was done for it.
    @MainActor public func slip(shown id: String) async -> String {
        guard let one = await screen?.ask("GET", "_shown/\(id)"), one.ok else { return "" }
        return one.said["slip"]["code"].text
    }
}

/// What is at a place: the panels that components put there, as they are now.
///
///   struct ScreenView: View {
///       let screen: Screen
///       var body: some View {
///           List { ForEach(screen.panels) { PanelView(panel: $0) } }
///               .navigationTitle(screen.title)
///               .task(id: screen.id) { await screen.show() }
///       }
///   }
@MainActor @Observable
public final class Screen: Identifiable {
    public enum State: Sendable {
        /// Nothing is known of it yet.
        case opening
        case here
        /// No screen is at this place.
        case missing
        /// It needs a connection, or a part of it does: the panels are those that are here without one.
        case away
    }
    public private(set) var title = ""
    public private(set) var panels: [Panel] = []
    public private(set) var state = State.opening
    /// How much room its owner wants between its panels, and around all of them. Nil: whoever draws decides.
    public private(set) var gap: Double?
    public private(set) var padding: Double?
    /// How often it was read: what was asked for beside it may be another way since the last time.
    package private(set) var reads = 0
    /// Where it is.
    public var place: Place { at.isEmpty ? app.home : Place(at) }

    @ObservationIgnored package let app: AppdApp
    /// Its address under the shell's own, which is "".
    @ObservationIgnored let at: String
    /// What the origin calls it among those that are shown.
    @ObservationIgnored var name = ""
    /// It is not what it was: it is read again as soon as that can be.
    @ObservationIgnored var stale = false
    /// How often the person has left it.
    @ObservationIgnored private(set) var visit = 0
    @ObservationIgnored private var showing = 0

    /// The read that is under way, whether another is to follow it, and the last one that counted.
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var last = 0
    /// What failed on the way is asked for again: in a second, then less often, up to every fifteen.
    @ObservationIgnored private var retrying: Task<Void, Never>?
    @ObservationIgnored private var tries = 0

    @ObservationIgnored private var doings: [Doing.Key: Doing] = [:]
    @ObservationIgnored private var values: [String: JSON] = [:]
    /// Of these, what one panel put under a name of another, by that name: it is the other's to begin with, whenever that one is drawn.
    @ObservationIgnored private var others: Set<String> = []
    private struct Heeds { weak var who: AnyObject?; let changed: @MainActor (String) -> Void }
    @ObservationIgnored private var heeding: [Heeds] = []
    /// What this device put there itself, by panel and name.
    private var texts: [String: String] = [:]
    @ObservationIgnored private(set) lazy var own: Own = { let own = Own(); own.changed = { [weak self] in self?.stands($0) }; return own }()
    /// What was handed to this device and is spoken of here, by its id; and the buttons here for which another device may have answered something, also
    /// before the app was opened again.
    @ObservationIgnored private var speaks: Set<String> = []
    @ObservationIgnored private var mayCome: [Doing.Key: (panel: Panel, action: JSON)] = [:]
    @ObservationIgnored private var hearing: Task<Void, Never>?
    @ObservationIgnored private var renewals: [String: Task<Void, Never>] = [:]
    /// What a panel follows the device for, and the position last sent to it.
    @ObservationIgnored private(set) var following: JSON?
    @ObservationIgnored private var sent: (lat: Double, lng: Double)?
    @ObservationIgnored private var telling = false

    init(_ at: String, of app: AppdApp) { (self.at, self.app) = (at, app) }

    // ---- while it is shown --------------------------------------------------------------------

    /// Shows it: asks what is on it, and hears when something of it changes, until the task this runs in is cancelled.
    /// That is what `.task` of a SwiftUI view does when the view goes. What was there before is there at once.
    ///
    /// The view says so, because nobody else knows: that something is no longer drawn, or is covered by the next
    /// screen of a stack, an object is not told.
    public func show() async {
        showing += 1
        if showing == 1, !shown { app.began(self) }
        load()
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
        showing -= 1
        // Whoever turns the phone may have everything drawn anew, and has not left.
        try? await Task { try await Task.sleep(for: .seconds(app.pace.together)) }.value
        if showing == 0, shown { left() }
    }
    var shown: Bool { app.shown.contains { $0 === self } }

    private func left() {
        app.ended(self)
        visit += 1
        retrying?.cancel()
        renew([])
        for doing in doings.values { doing.left() }
    }

    /// Asks what is on it now: for `.refreshable`, or for somebody who goes where they are already.
    public func refresh() async {
        load()
        await reading?.value
    }

    /// Somebody else is here now, or nobody: what the one before was shown is not for them.
    func forget() {
        reading?.cancel()
        retrying?.cancel()
        renew([])
        (reading, following, sent, tries, title, gap, padding, panels, state, values) = (nil, nil, nil, 0, "", nil, nil, [], .opening, [:])
        own.forget()
        (speaks, mayCome, others) = ([], [:], [])
        forgetPresses()
    }
    func forgetPresses() { for doing in doings.values { doing.forget() } }

    // ---- asking -----------------------------------------------------------------------------

    /// The address it is asked for at: the shell's own, or one below it. Asked for as data, it is what the
    /// screen is made of. What is here of it already is not sent again.
    var asks: String { asks(having: panels) }
    /// The same for whoever is here once somebody has signed in, with the property of the answer that has their session: nothing of it is here yet for them.
    func asks(as session: String) -> String? { session.range(of: #"^[\w.-]+$"#, options: .regularExpression) == nil || !session.allSatisfy(\.isASCII) ? nil : "\(session) \(asks(having: []))" }
    private func asks(having panels: [Panel]) -> String {
        var here: [String: JSON] = [:]
        let has = (app.shell.version.isEmpty ? [] : ["shell=\(app.shell.version)"]) + panels.map { "\($0.id)=\($0.version)" }
        if !has.isEmpty { here["have"] = .string(has.joined(separator: "|")) }
        if let position = app.position { (here["lat"], here["lng"]) = (.string(String(format: "%.6f", position.lat)), .string(String(format: "%.6f", position.lng))) }
        return JSON.object(here).asking(address)
    }
    private var address: String { let kind = app.shell.kind.inAddress; return at.isEmpty ? kind : "\(kind)/\(at)" }
    func asking(for panel: Panel, more: JSON) -> String { JSON.object(["panel": .string(panel.name), "part": .string("blocks"), "more": more]).asking(address) }
    /// On the screen of what somebody's own node showed, everything is asked on the strength of it.
    var presented: String? {
        let parts = Place(at).parts
        return parts.count > 1 && parts[0] == app.shell.shown ? parts.dropFirst().joined(separator: "/") : nil
    }

    /// Asks something else from here, and says whether it was granted.
    func ask(_ method: String, _ path: String, _ body: JSON? = nil) async -> (said: JSON, ok: Bool)? {
        guard let talk = app.talk, app.has(self), case .answer(let answer) = await talk.ask(talk.request(method, path, body: body, presented: presented)), talk === app.talk else { return nil }
        app.answered(answer, by: talk, changed: !onlyLooks(method))
        return (answer.answer, answer.ok)
    }

    /// Asks the shell what the screen is made of now. One read of it at a time: one asked for while
    /// it is under way happens right after it.
    func load() {
        if reading != nil { again = true } else { reading = Task { await read() } }
    }
    private func read() async {
        repeat {
            again = false
            guard let talk = app.talk, app.has(self) else { break }
            stale = false
            let read = app.tick(), presented = presented
            let heard = await talk.ask(talk.request("GET", asks, watch: app.noted(self, read), presented: presented))
            // Given up: somebody else is here, and it is read for them.
            if Task.isCancelled { return }
            if talk !== app.talk { again = true; continue }
            // An address no screen is at is answered too, with a screen that has no name.
            if case .answer(let answer) = heard {
                app.answered(answer, by: talk)
                if answer.ok || (answer.status == 404 && !answer.answer["screen"].isNull) {
                    take(answer.answer, read, by: talk, alone: answer.alone)
                    // It said that somebody else is here now, and it is read for them.
                    if Task.isCancelled { return }
                    // Only now is it known that this is the screen of what a device showed, on whose strength it is asked.
                    if self.presented != presented { again = true }
                    continue
                }
            } else {
                app.unreached()
                if state == .opening { state = .away }
            }
            retry()
        } while again
        reading = nil
    }
    private func retry() {
        retrying?.cancel()
        guard shown else { return }
        let wait = Pace.again(Double(min(1 << min(tries, 4), 15)))
        tries += 1
        retrying = Task {
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { load() }
        }
    }

    /// The screen as it was at one read. False where that says nothing any more: a later one is here, or it rests on
    /// panels that are not. Then it is asked for once more.
    @discardableResult
    func take(_ view: JSON, _ read: Int, by talk: Talk, alone: Bool) -> Bool {
        guard read > last, talk === app.talk else { load(); return false }
        let held = Dictionary(panels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var next: [Panel] = []
        for said in view["panels"].list {
            if said["same"].isTrue {
                // "The same as you have": and if it is not had after all, everything is asked for again.
                guard let had = held[Panel.id(said)] else { panels = []; load(); return false }
                next.append(had)
            } else { next.append(Panel(said, on: self)) }
        }
        // What is left out because this device is cut off stays if it is on the screen already: it is not gone.
        var without = false
        for id in view["screen"]["away"].list.map(\.text) {
            if let had = held[id], let at = panels.firstIndex(where: { $0.id == id }) { next.insert(had, at: min(at, next.count)) } else { without = true }
        }
        last = read
        if next != panels { panels = next }
        reads += 1
        let missing = view["screen"]["name"].text.isEmpty, now = missing ? State.missing : without ? .away : .here
        if now != state { state = now }
        if view["screen"]["title"].text != title { title = view["screen"]["title"].text }
        if (gap, padding) != (view["screen"]["gap"].number, view["screen"]["padding"].number) { (gap, padding) = (view["screen"]["gap"].number, view["screen"]["padding"].number) }
        for doing in doings.values { doing.caughtUp(with: read) }
        prune()
        app.again(speaks, on: self)
        answers()
        app.hear(view, read, by: talk, alone: alone)
        // (It said that somebody else is here now: it is read for them.)
        guard talk === app.talk else { return false }
        if next.contains(where: \.failed) { retry() } else { retrying?.cancel(); tries = 0 }
        let pieces = panels.flatMap(\.pieces), follows = pieces.first { $0.has("follow") }?["follow"]
        if follows?["path"] != following?["path"] { following = follows; sent = nil }
        if shown {
            app.locate()
            report()
            renew(pieces.filter { $0.has("renew") }.map { $0["renew"] })
        }
        return true
    }

    // ---- what is asked for while it is shown ------------------------------------------------
    // Each address on its own, at once and then as often as its panel says. That something came
    // of it the watch says, as of any change.
    private func renew(_ wanted: [JSON]) {
        let now = Dictionary(wanted.map { ("\($0["method"].text) \($0["path"].text)", $0) }, uniquingKeysWith: { first, _ in first })
        for (key, task) in renewals where now[key] == nil { task.cancel(); renewals[key] = nil }
        for (key, what) in now where renewals[key] == nil {
            let every = max(what["every"].number ?? 10, 2)
            renewals[key] = Task { [weak self] in
                while !Task.isCancelled {
                    _ = await self?.ask(what["method"].text, what["path"].text, .object([:]))
                    try? await Task.sleep(for: .seconds(every))
                }
            }
        }
    }

    /// Tells the panel that follows the device where it is.
    func report() {
        guard shown, let to = following, let at = app.position, !telling else { return }
        if let sent, sent.lat == at.lat, sent.lng == at.lng { return }
        telling = true
        Task {
            let lat = (at.lat * 1e6).rounded() / 1e6, lng = (at.lng * 1e6).rounded() / 1e6
            let said = await ask(to["method"].text.isEmpty ? "POST" : to["method"].text, to["path"].text, .object(["lat": .number(lat), "lng": .number(lng)]))
            telling = false
            guard said?.ok == true, following?["path"] == to["path"] else { return }
            sent = at
            load()
            report()
        }
    }

    // ---- its buttons, and what is put on it for them ------------------------------------------

    func doing(_ action: JSON, in panel: Panel) -> Doing {
        let key = Doing.Key(action, in: panel)
        if let doing = doings[key] { return doing }
        let doing = Doing()
        doings[key] = doing
        if !action["sign"]["came"].isNull { mayCome[key] = (panel, action); answers() }
        return doing
    }
    /// Buttons come and go with what is on the screen (an entry of a list has some of its own): those that are gone are
    /// let go of, once they are many.
    private func prune() {
        guard doings.count > 400 else { return }
        var here: Set<Doing.Key> = []
        func look(_ json: JSON, in panel: Panel) {
            switch json {
            case .object(let object):
                if object["path"] != nil { here.insert(Doing.Key(json, in: panel)) }
                for value in object.values { look(value, in: panel) }
            case .array(let list): for value in list { look(value, in: panel) }
            default: break
            }
        }
        for panel in panels { for piece in panel.pieces { look(piece, in: panel) } }
        doings = doings.filter { !$0.value.idle || here.contains($0.key) }
        mayCome = mayCome.filter { here.contains($0.key) }
    }

    private func slot(_ name: String, _ panel: Panel) -> String { name.contains("/") ? name : "\(panel.name)/\(name)" }
    func put(_ value: JSON?, for name: String, in panel: Panel) {
        let at = slot(name, panel)
        values[at] = value
        if at.hasPrefix(panel.name + "/") { others.remove(at) } else { others.insert(at) }
        heard(at)
    }
    /// What stands on the screen under a name with its panel's before it, "loan/back": what this device put there itself, or whatever was put there last.
    package func given(_ at: String) -> JSON { texts[at].map(JSON.string) ?? values[at] ?? .null }
    /// Whoever draws a panel hears of whatever is put on this screen, by its name with the panel's before it, for as long as they are there: and
    /// first of what others have put under a name of that panel. (Not of what this device put on the panel itself, which is `Panel.signed`.)
    package func heeds(_ who: AnyObject, as panel: Panel, _ changed: @escaping @MainActor (String) -> Void) {
        let begins = panel.name + "/", hears = { [weak self] (at: String) in if self?.own.has(at) != true || !at.hasPrefix(begins) { changed(at) } }
        heeding.removeAll { $0.who == nil || $0.who === who }
        heeding.append(Heeds(who: who, changed: hears))
        for at in others where at.hasPrefix(begins) { hears(at) }
    }
    private func heard(_ at: String) { for one in heeding where one.who != nil { one.changed(at) } }
    /// What a request may take along of what stands under a name: nothing that this device put there itself.
    func put(for name: String, in panel: Panel) -> JSON? { let at = slot(name, panel); return own.has(at) ? nil : values[at] }

    // ---- what this device signed, and was handed ----------------------------------------------

    private func stands(_ now: [String: String]) {
        let was = texts
        texts = now
        for at in Set(was.keys).union(now.keys) where was[at] != now[at] { heard(at) }
    }
    func signed(on panel: Panel) -> [String: String] {
        let begins = "\(panel.name)/"
        return texts.isEmpty ? [:] : texts.reduce(into: [:]) { if $1.key.hasPrefix(begins) { $0[String($1.key.dropFirst(begins.count))] = $1.value } }
    }
    func signed(_ panel: Panel, _ made: JSON, into name: String, came: String) {
        let left = (made["expires"].number ?? 0) - Date.now.timeIntervalSince1970 * 1000
        own.signed(made["code"].text, id: made["id"].text, for: .milliseconds(max(0, left)), into: slot(name, panel), came: came.isEmpty ? nil : slot(came, panel))
    }
    func handed(_ id: String) -> Handed { speaks.insert(id); return app.handed(id, on: self) }
    /// What the other device said to something that was signed for one of these buttons, also before the app was opened again.
    private func answers() {
        guard app.keyed, !mayCome.isEmpty, hearing == nil else { return }
        hearing = Task {
            let who = app.who, said = await ask("GET", "_present")
            hearing = nil
            guard let said, said.ok, who == app.who else { return }
            for (panel, action) in mayCome.values {
                let asks = app.purpose(action, action["body"].isNull ? nil : action["body"].filled(with: [:]) { put(for: $0, in: panel) })
                guard let one = said.said["presentations"].list.first(where: { $0["for"] == asks && !$0["slip"].isNull }) else { continue }
                own.came(one["slip"]["says"].text, to: one["id"].text, at: slot(action["sign"]["came"].text, panel))
            }
        }
    }
}
