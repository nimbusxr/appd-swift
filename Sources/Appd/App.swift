import Foundation
import Observation

// The appd SDK for iOS: what an app needs to be the face of an application. It draws nothing and
// says nothing in words.
//
// The application's components own its addresses and its screens. This asks them what is at an
// address, keeps that as it is now, and sends what a person presses, as them, once. A screen comes
// as panels, and a panel as pieces: an object with one key that says what it is (`{ "table": … }`).
// Which pieces there are is between the application's components and whatever draws them; here
// they are only passed on. What is understood in them is what a person can do:
//
//   an action   { method, path, body?, done?, go?, session?, each?, aside? }   `panel.action(…)`, to press
//   a place     a string, "book/42"                             `it["to"].place`, to open; `app.to(…)` fills in what it leaves open
//   an input    { "$value": name } in an action's body          what is handed over with a press
//   visit       { to, came }    in an action: an address outside, where somebody goes first (Visit.swift)
//   follow      { path }        while shown, where the device is goes to that address
//   renew       { path, every } while shown, that address is asked every so many seconds
//
// The app has the rest: which screens are open and how one gets back, what is typed, and what moves.
//
//   @State private var app = AppdApp()
//   @State private var places: [Place] = []
//
//   NavigationStack(path: $places) {
//       ScreenView(screen: app.screen(app.home))
//           .navigationDestination(for: Place.self) { ScreenView(screen: app.screen($0)) }
//   }
//   .onAppear { app.onGo = { places.append($0) } }

/// What the shell says of itself: the brand, where pictures are, whether it wants to know
/// where the device is.
public struct Shell: Equatable, Sendable {
    public var kind = ""
    public var brand = ""
    /// The application's mark (a picture, as a `data:` address) and its colour, when it gave them.
    public var mark = ""
    public var accent = ""
    /// Its other colours, and how its letters look, by the words that building blocks have for them; null where it says nothing.
    public var theme = JSON.null
    public var tagline = ""
    public var media = ""
    public var place = false
    /// The screen everyone signs in on first, where the shell is only for people who have. None where
    /// anyone may look around.
    public var signIn: Place?
    /// The screen at the shell's own address, and the one for what somebody's device showed here.
    var home = ""
    var shown = ""
    /// What the shell calls all of this together. Whoever says that they have it is not sent it again; empty where it says none.
    var version = ""
}

/// How the device is doing with the origin.
public struct Link: Equatable, Sendable {
    /// The origin cannot be reached, or has yet to hear what was done here without it: this device
    /// answers by itself.
    public var down = false
    /// What this device needs to go on by itself is on it: if it is cut off now, these screens
    /// still open.
    public var ready = false
    /// How much was done here and is still to be sent; and was sent and could not be applied.
    public var waiting = 0
    public var unapplied = 0
}

/// Something to tell the person. `said` is the application's own wording, when it gave one.
public struct Notice: Equatable, Sendable {
    public enum What: Sendable {
        case done, refused, kept, unreachable, read, unread
        /// Something was pressed three seconds ago, and has no answer yet. It goes with the answer: show it until then, however long that is.
        case waiting
        /// Not the address of a screen. This device has no lock; whoever holds it is not its owner.
        case notAnAddress, unlocked, notOwner
        /// This app has no way to ask for the owner (`AppdApp.owner`).
        case unasked
    }
    public let what: What
    public let said: String
    public let at: Date
    /// Whether something did not happen.
    public var refused: Bool { ![.done, .kept, .read, .waiting].contains(what) }
}

/// What this device's person is showing someone: the piece that offered it, and the code.
public struct Showing: Identifiable, Sendable {
    public let id: String
    public let offer: JSON
    public let panel: Panel
    /// What to hold up for the other device.
    public let code: String
    public let minutes: Int
}

/// One press: what waits to be sent, or is being sent.
@MainActor final class Press {
    let action: JSON, body: JSON?
    let panel: Panel
    let doing: Doing
    /// Which press of that button it is.
    let number: Int
    let screen: Screen
    /// The person's visit to the screen that it was pressed on.
    let visit: Int
    let outcome = Promise<Outcome>()
    /// What is under way of one that only looks.
    var looks: Task<Void, Never>?
    /// The key it was sent with, from the first time; and whether it goes in a request of its own.
    var key: String?, alone = false
    /// To which address outside it leads, if to one; what its component is told of that, for which `body` has a place; and whether they were there.
    let leads: Visit?
    var came: JSON, went = false
    /// What is sent.
    var sends: JSON? { leads.map { it in (body ?? .null).filled(with: [it.came: came]) { .object(["$value": .string($0)]) } } ?? body }
    /// What says after a while that it takes a moment longer, and what is done once it is over.
    var late: Task<Void, Never>?, over: (() -> Void)?

    init(_ action: JSON, _ body: JSON?, _ doing: Doing, in panel: Panel, on screen: Screen, leads: Visit? = nil, back: String = "") {
        (self.action, self.body, self.doing, self.panel, self.screen, visit, self.leads, came) = (action, body, doing, panel, screen, screen.visit, leads, .object(["at": .string(back)]))
        number = doing.pressed()
    }
    /// The person is still where they pressed it.
    var there: Bool { screen.shown && screen.visit == visit }

    /// Nobody waits for it now.
    func rests() { late?.cancel(); over?() }
    func end(_ what: Outcome, seen: Bool = false, at clock: Int = 0) {
        rests()
        doing.came(of: number, what, seen: seen, at: clock, shown: there)
        outcome.keep(what)
    }
    /// It is not sent any more, or nobody wants to know.
    func giveUp() {
        looks?.cancel()
        end(.unreachable(said: nil))
    }
}

/// An application, as this device has it: what its shell says, the ways in, its screens, and what
/// is pressed on them.
///
/// It knows no component and no business. A panel a team installs is here a moment later, with no
/// release of this app.
@MainActor @Observable
public final class AppdApp {
    /// The shell's address: what a browser would open, like https://host/library/main/desk. None
    /// until something is opened.
    public private(set) var address: URL?
    public private(set) var shell = Shell()
    public private(set) var ways: [Way] = []
    /// What the shell is being just now, when a component says so: "At the desk · …".
    public private(set) var mode = ""
    public private(set) var link = Link()
    /// There is no connection: what is asked reaches nobody but this device. Its node says so, or else that a screen could not be read.
    public var away: Bool { link.down || lost }
    private var lost = false
    /// What somebody waits for and was told so.
    @ObservationIgnored private var late: Set<ObjectIdentifier> = []
    /// The last thing to tell the person, for an app that has one place for that.
    public private(set) var notice: Notice?
    /// Whether there is a node to show and to read with: the app's own, or the one it was
    /// opened through.
    public private(set) var keyed = false
    /// How many slips were read: what shows them asks again when there is another.
    public private(set) var slips = 0
    /// Another number each time somebody signs in or out: what was typed before was somebody else's, and the app drops it.
    public private(set) var who = 0
    let hands = Hands()

    /// Where something leads that was done or read here: the app opens that place as it opens others.
    @ObservationIgnored public var onGo: (@MainActor (Place) -> Void)?

    /// The top of the application.
    public var home: Place { Place(shell.home) }
    /// Where the application was opened: at its top, unless the address said more.
    public var start: Place { below.parts.isEmpty ? home : below }
    private var below = Place("")
    /// Which application this is of those that were opened: each has screens of its own.
    private var opened = 0

    @ObservationIgnored private(set) var talk: Talk?
    @ObservationIgnored private var changes: Changes?
    @ObservationIgnored let wire: any Wire
    @ObservationIgnored private let library: NodeLibrary?
    @ObservationIgnored let pace: Pace
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let sessions: Sessions

    /// Those that are shown now, the last one to be so at the end; those that somebody still has; and the
    /// last few there were, so that going back to one shows it at once.
    @ObservationIgnored private(set) var shown: [Screen] = []
    @ObservationIgnored private var screens: [String: Weakly] = [:]
    @ObservationIgnored private var recent: [Screen] = []
    private struct Weakly { weak var screen: Screen? }

    /// Counts what is asked for of screens: of two answers, the one asked for later is how it is.
    @ObservationIgnored private(set) var clock = 0
    @ObservationIgnored private var heard = 0
    /// What the origin calls this device's watch, while it listens.
    @ObservationIgnored private var watch = ""
    @ObservationIgnored private var living: [Task<Void, Never>] = []
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private(set) var position: (lat: Double, lng: Double)?
    @ObservationIgnored private let locator = Locator()

    /// The application whose shell is `at` that address, "https://library.example/library/main/desk"; where an app says none, the one
    /// it opened last. Started with `-at <address>` (and `-session <token>`) it is that one: how a script or a kiosk's configuration
    /// says which shell this device is for. An app that goes on without a connection says what starts its node: `.linked`, of the
    /// product `AppdNode`.
    public convenience init(at first: String? = nil, node library: NodeLibrary? = nil) {
        self.init(by: Network(), node: library)
        let given = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        if let at = given["at"] as? String {
            open(address: at, session: given["session"] as? String)
        } else if let first = first ?? UserDefaults.standard.string(forKey: "address") {
            open(address: first)
        }
    }

    /// An application that this app does all by itself, with a connection and without: nothing of what somebody does in it is
    /// sent anywhere. `address` is that of its shell, "https://library.example/library/main/desk". Its components come from
    /// there when the app is opened for the first time, and newer versions of them while it is used; that is all that is asked there. Until
    /// they are here a screen is `away`, and it goes on by itself.
    ///
    /// `file`, for an app that is to work before it ever had a connection: the application as `appd carry` wrote it, among the app's
    /// own files. Where `address` names the shell only then, "library/main/desk", newer versions come with a newer version of the app.
    public convenience init(alone address: String, carried file: URL? = nil, node library: NodeLibrary) {
        self.init(by: Network(), node: library)
        if let (origin, parts) = Self.alone(at: address), let node = Node.start(by: library, alone: parts[0], origin: origin, carried: file) {
            let home = "\(parts[0])/\(parts[1])/"
            begin(Site(base: node.base + home, home: home, kind: parts[2], node: node, alone: true))
        } else { tell(.notAnAddress) }
    }
    /// Where its components are, if anywhere, and the application, the scope and the shell.
    static func alone(at place: String) -> (origin: String?, parts: [String])? {
        guard let url = URL(string: place) else { return nil }
        let parts = parts(url)
        if parts.count != 3 { return nil }
        guard let scheme = url.scheme else { return (nil, parts) }
        guard ["http", "https"].contains(scheme), let host = url.host else { return nil }
        return ("\(scheme)://\(host)\(url.port.map { ":\($0)" } ?? "")", parts)
    }

    init(by wire: any Wire, node library: NodeLibrary? = nil, pace: Pace = Pace(), defaults: UserDefaults = .standard, safe: any Safe = safe(Sessions.name)) {
        (self.wire, self.library, self.pace, self.defaults) = (wire, library, pace, defaults)
        sessions = Sessions(in: safe, beside: defaults)
    }

    // ---- which application --------------------------------------------------------------------

    /// A link goes to a screen of what the app shows already, by its whole address:
    /// appd-screen://open?at=https://host/library/main/desk/book/42. It may come from anybody,
    /// in a message, on a page or from another app, so it says nothing else: not which server is asked,
    /// nor as whom. What the app opens first is for the app to say (`open(address:)`), or for whoever holds it.
    /// The place is the app's to show; none if it is not one here.
    ///
    /// Where a domain says that its pages are this app's, a link of the web comes in here as well, and is that address itself.
    ///
    /// In a simulator a link opens any shell, which is how a script starts from where it needs to
    /// (unless it says &as=released: then it is taken as anywhere else). It may say whose session it
    /// is (&session=…), and which port the app's node listens on (&edge=…), for a script that cuts it
    /// off. A device of the operator's names the scopes it works for (&scopes=north,main); it is
    /// one once they have enrolled it, under the name the link gives it where there are several
    /// (&node=desk-tablet), and may name the other devices it can reach with no network in between
    /// (&peers=http://…/_mesh/{node},…).
    @discardableResult
    public func open(link: URL) -> Place? {
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? [], web = ["http", "https"].contains(link.scheme)
        let said = { (name: String) in items.first { $0.name == name }.map { $0.value ?? "" } }
        guard !web, Node.development, said("as") != "released" else {
            let to = place(web ? link.absoluteString : said("at") ?? "")
            if to == nil { tell(.notAnAddress) }
            return to
        }
        if let port = said("edge").flatMap({ Int($0) }) { Node.port = port }
        return open(address: said("at") ?? "", session: said("session"), scopes: said("scopes"), peers: said("peers"), node: said("node"))
    }

    /// The place at a whole address ("https://host/library/main/desk/book/42"), if it is one of what is open.
    public func place(_ address: String) -> Place? {
        guard let shell = self.address, let to = URL(string: address), to.scheme == shell.scheme, to.host == shell.host, to.port == shell.port else { return nil }
        let here = Self.parts(shell), there = Self.parts(to)
        guard there.starts(with: here), !there.contains(where: { $0 == "." || $0 == ".." }) else { return nil }
        return there.count == here.count ? home : Place(parts: Array(there.dropFirst(here.count)))
    }

    private static func parts(_ url: URL) -> [String] { Place(url.path(percentEncoded: true)).parts }

    /// Opens an application by the address of its shell, or of a screen below it. Returns the place that is.
    @discardableResult
    public func open(address text: String, session given: String? = nil, scopes: String? = nil, peers: String? = nil, node named: String? = nil) -> Place? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme, scheme == "http" || scheme == "https", let host = url.host else {
            tell(.notAnAddress)
            return nil
        }
        var parts = Self.parts(url)
        // An address may name a node that is already there ("/@desk-1/library/north/desk"):
        // a node the operator enrolled, which this device talks to as it is.
        let at = parts.first.map { $0.hasPrefix("@") } ?? false ? parts.removeFirst() + "/" : ""
        guard parts.count >= 3 else {
            tell(.notAnAddress)
            return nil
        }
        let origin = "\(scheme)://\(host)\(url.port.map { ":\($0)" } ?? "")", home = "\(origin)/\(at)\(parts[0])/\(parts[1])/"
        // Otherwise an app that has the library for it carries a node of its own for the application, and talks to that:
        // the same requests, answered through the origin while it can be reached, and by the
        // components embedded on this device when it cannot.
        // Which of the two it is, a device remembers from the link that set it up.
        if let scopes { defaults.set(scopes, forKey: "scopes:\(home)") }
        if let peers { defaults.set(peers, forKey: "peers:\(home)") }
        if let named { defaults.set(named, forKey: "node:\(home)") }
        // The port it listens on is kept too: the operator's other devices reach it there, so
        // started again (by itself, at its last address), it listens where it did.
        if let port = Node.port { defaults.set(port, forKey: "port:\(home)") } else if defaults.object(forKey: "port:\(home)") != nil { Node.port = defaults.integer(forKey: "port:\(home)") }
        let node = at.isEmpty ? Node.start(by: library, origin: origin, app: parts[0], scopes: defaults.string(forKey: "scopes:\(home)") ?? "", peers: defaults.string(forKey: "peers:\(home)") ?? "", named: defaults.string(forKey: "node:\(home)") ?? "") : nil
        // (An app that says whose certificates it believes asks through its node, or not at all.)
        if Node.authority != nil, at.isEmpty, node == nil { tell(.notAnAddress); return nil }
        let site = Site(base: node.map { "\($0.base)\(parts[0])/\(parts[1])/" } ?? home, home: home, kind: parts[2], node: node)
        defaults.set(site.shell, forKey: "address")
        if let given { sessions[site.shell] = given }
        begin(site, below: Place(parts: Array(parts.dropFirst(3))), keyed: node != nil || !at.isEmpty)
        return start
    }

    /// Shows that one from here on. What waited to be sent to the one before is not sent.
    func begin(_ site: Site, below: Place = Place(""), keyed: Bool = false) {
        end()
        talk = Talk(site, as: sessions[site.shell], wire: wire, pace: pace, defaults: defaults)
        changes = site.alone ? nil : site.node.map { Changes(at: $0, by: wire, pace: pace) { [weak self] in await self?.talk?.changes() } }
        address = URL(string: site.shell)
        shell = Shell(kind: site.kind)
        self.below = below
        self.keyed = keyed
    }

    public func close() {
        end()
        defaults.removeObject(forKey: "address")
    }

    private func end() {
        if let talk { stop(talk) }
        changes?.forget()
        for screen in all { screen.forget() }
        stopLiving()
        (talk, changes, shown, screens, recent) = (nil, nil, [], [:], [])
        (address, ways, mode, link, lost, notice, keyed, below) = (nil, [], "", Link(), false, nil, false, Place(""))
        opened += 1
    }

    /// Asks as somebody else from here on, or as nobody. What the one before had pressed is not sent any more, and what was said to them is gone.
    private func become(_ session: String) {
        guard let was = talk, session != was.session else { return }
        stop(was)
        was.keys.forget()
        changes?.forget()
        for screen in all { screen.forgetPresses() }
        hands.forget()
        told()
        sessions[was.site.shell] = session
        talk = Talk(was.site, as: session, wire: wire, pace: pace, defaults: defaults)
    }

    /// Nothing of whoever was here is there any more. The ways in stay, or the app would jump: without what they say of somebody.
    private func forget() {
        who += 1
        mode = ""
        ways = ways.map { Way(id: $0.id, from: $0.from, team: $0.team, label: $0.label, icon: $0.icon, to: $0.to, badge: "") }
        for screen in all { screen.forget() }
    }

    private func stop(_ talk: Talk) {
        let all = talk.aside + talk.line + talk.looking + talk.away
        (talk.aside, talk.line, talk.looking, talk.away) = ([], [], [], [])
        for press in all { press.giveUp() }
    }

    // ---- its screens --------------------------------------------------------------------------

    /// The screen at a place: the same object for the same place.
    public func screen(_ place: Place) -> Screen {
        // Whoever draws one draws another when another application is opened, and when it is known what the top is called.
        _ = opened
        let at = place == home ? "" : place.address
        let screen = screens[at]?.screen ?? Screen(at, of: self)
        if recent.last !== screen {
            recent.removeAll { $0 === screen }
            recent.append(screen)
            if recent.count > 40 { recent.removeFirst() }
            screens = screens.filter { $0.value.screen != nil }
            screens[at] = Weakly(screen: screen)
        }
        return screen
    }

    func has(_ screen: Screen) -> Bool { screens[screen.at]?.screen === screen }
    var all: [Screen] { screens.values.compactMap(\.screen) }

    /// The place that something leads to which leaves parts of it open, "book/{id}": each is that property of what is given.
    /// So a list says once where its rows lead, also those that come later in an answer: `app.to(list.to, row)`.
    public func to(_ way: Place, _ values: some Encodable) -> Place { way.filled(with: JSON(encoding: values)) }

    /// Somebody shows a screen, or nobody does any more. While one is shown, this listens for what changes.
    func began(_ screen: Screen) {
        // What the origin calls it: another name than the others that are shown. The next one shown in its place takes it over.
        let taken = Set(shown.map(\.name))
        screen.name = (1...).lazy.map { "s\($0)" }.first { !taken.contains($0) }!
        shown.append(screen)
        if living.isEmpty, let talk { living = [Task { await listen(at: talk.site) }, Task { await poll() }] }
    }
    func ended(_ screen: Screen) {
        shown.removeAll { $0 === screen }
        if shown.isEmpty { stopLiving() }
        // Whoever only wanted to look has gone on.
        for press in talk?.looking ?? [] where press.screen === screen {
            talk?.over(press)
            press.giveUp()
        }
    }
    private func stopLiving() {
        for task in living { task.cancel() }
        living = []
        watch = ""
    }

    func tick() -> Int { clock += 1; return clock }
    /// What reads a screen is noted: this device hears when something of it changes.
    func noted(_ screen: Screen, _ read: Int) -> String? { watch.isEmpty || !screen.shown ? nil : "\(watch)/\(screen.name);n=\(read)" }

    /// What a read of a screen says of the application around it. `by`: as whom it was asked. `alone`: this device said it by itself.
    func hear(_ view: JSON, _ read: Int, by talk: Talk, alone: Bool) {
        guard read > heard else { return }
        heard = read
        let told = view["shell"]
        if told["same"].isTrue {
            // (It has become another since this was asked for: the next read says what is here now.)
            if told["version"].text != shell.version { for screen in shown { screen.load() } }
        } else {
            let said = Shell(kind: told["kind"].text, brand: told["brand"].text, mark: told["mark"].text, accent: told["accent"].text, theme: told["theme"], tagline: told["tagline"].text, media: talk.site.whole(told["media"].text), place: told["place"].isTrue, signIn: told["signIn"].place, home: told["home"].text, shown: told["shown"].text, version: told["version"].text)
            if said != shell { shell = said }
        }
        let nav = view["nav"].list
        let now = nav.map { Way(id: "\($0["from"].text)#\($0["id"].text)", from: $0["from"].text, team: $0["team"].text, label: $0["label"].text, icon: $0["icon"].text, to: Place($0["to"].text), badge: $0["badge"].text) }
        if now != ways { ways = now }
        let being = nav.map { $0["mode"].text }.first { !$0.isEmpty } ?? ""
        if being != mode { mode = being }
        locate()
        // The shell hands out a session only when the request came with none it knows: take it. Was there one, it is over, and so is
        // whatever is here of whoever's that was. But a device that is cut off may only not know whose it is.
        let handed = view["session"]["token"].text
        if !handed.isEmpty, handed != talk.session, !alone || talk.session.isEmpty {
            become(handed)
            if talk.session.isEmpty { for screen in shown { screen.load() } } else {
                forget()
                Task {
                    await talk.site.node?.leave(by: wire)
                    for screen in shown { screen.load() }
                }
            }
        }
    }

    // ---- what is pressed ----------------------------------------------------------------------

    /// One press after another, for the whole application: a button in one panel may rest on what another did.
    func press(_ action: JSON, in panel: Panel, of screen: Screen, with values: [String: JSON]) -> Task<Outcome, Never> {
        // The panel may be one of another application, or one that was somebody else's: a finger was on it still.
        guard let talk, has(screen), panel.who == who else { return Task { .unreachable(said: nil) } }
        let signs = !action["sign"].isNull, looks = signs || onlyLooks(action["method"].text), leads = looks ? nil : Visit(action["visit"])
        // (What somebody came back with only the device says.)
        let values = leads.map { it in values.filter { $0.key != it.came } } ?? values
        // What another device handed over is for this one to read, and not for a component.
        if let text = (action["body"].asks + values.keys).lazy.compactMap({ values[$0] ?? screen.put(for: $0, in: panel) }).first(where: { Handed.isOne($0.text) }) {
            return Task { await read(text.text, on: screen); return .done(.init()) }
        }
        let body = action.has("body") || !values.isEmpty ? action["body"].filled(with: values) { $0 == leads?.came ? .object(["$value": .string($0)]) : screen.put(for: $0, in: panel) } : nil
        // Nothing is sent for what cannot be done here to its end.
        if leads != nil, visits == nil { tell(.unasked); return Task { .refused(.init(why: "visit", status: 0)) } }
        let doing = screen.doing(action, in: panel)
        // Pressed again meanwhile it is still that one change, which is what somebody means who pays and is impatient. With
        // something else pressed there since it is another: small, large, and small again ends with small.
        let before = (looks ? talk.looking : talk.away + talk.aside + talk.line).last { $0.action["path"] == action["path"] }
        if !action["each"].isTrue, let before, before.doing === doing, before.body == body { return Task { await before.outcome.value } }
        let press = Press(action, body, doing, in: panel, on: screen, leads: leads, back: visits?.back ?? "")
        // (What is signed is done here, once the person has agreed.)
        if !signs { slows(press) }
        if looks {
            talk.looking.append(press)
            press.looks = Task { if signs { await sign(press, of: talk) } else { await look(press, of: talk) } }
        } else if let leads, !leads.asksFirst {
            leaves(press, to: leads.leads(back: press.came["at"].text), of: talk)
        } else { waits(press, in: talk) }
        return Task { await press.outcome.value }
    }
    /// It is sent when it is its turn.
    private func waits(_ press: Press, in talk: Talk) {
        talk.line.append(press)
        guard !talk.working else { return }
        talk.working = true
        Task { await work(talk) }
    }

    /// Whoever pressed it goes to an address outside. When they are back it is sent, with what they came back with.
    private func leaves(_ press: Press, to way: Visit.Leads, of talk: Talk) {
        talk.over(press)
        talk.away.append(press)
        press.rests()
        let no = { [self] (what: Notice.What?, outcome: Outcome) in
            talk.over(press)
            press.end(outcome, seen: true)
            if let what { tell(what) }
        }
        guard case .to(let url) = way, let visits else { return no(.refused, .refused(.init(why: "visit", status: 0))) }
        // From where there is no connection nobody is sent into nothing, away from what they have here.
        guard !away else { return no(.unreachable, .unreachable(said: nil)) }
        Task {
            let at = await visits.open(url)
            guard talk.has(press) else { return }
            guard let came = at.flatMap({ Visit.brought(by: $0, back: visits.back) }) else { return no(nil, .refused(.init(why: "visit", status: 0))) }
            (press.came, press.went, press.key) = (came, true, nil)
            talk.over(press)
            slows(press)
            waits(press, in: talk)
        }
    }

    /// Whoever pressed it is told if it takes longer than a moment: from when they pressed it, or are back from outside, whatever it waits for.
    /// Where this device knows that it has no connection it says so, which is more. (Nobody waits for what is done aside.)
    private func slows(_ press: Press) {
        guard !press.action["aside"].isTrue else { return }
        let it = ObjectIdentifier(press)
        press.over = { [weak self] in
            guard let self, late.remove(it) != nil, late.isEmpty, notice?.what == .waiting else { return }
            notice = nil
        }
        press.late = Task { [weak self, pace] in
            guard (try? await pace.goesBy(pace.late)) != nil, !Task.isCancelled, let self, !away else { return }
            late.insert(it)
            tell(.waiting)
        }
    }
    /// This device knows of no connection now, and says so: that takes the place of what was said to whoever waits, and stays the last of the two.
    private func cutOff() {
        for press in talk.map({ $0.line + $0.aside + $0.looking }) ?? [] { press.late?.cancel() }
        late = []
        if notice?.what == .waiting { notice = nil }
    }

    /// One that only looks changes nothing: it waits for nobody, nobody waits for it, and no screen is another for it.
    private func look(_ press: Press, of talk: Talk) async {
        let action = press.action, method = action["method"].text, path = action["path"].text, presented = press.screen.presented
        let request = method == "GET" ? talk.request(method, (press.body ?? .null).asking(path), presented: presented) : talk.request(method, path, body: press.body ?? .object([:]), presented: presented)
        let heard = await talk.ask(request, again: true)
        guard talk.has(press) else { return }
        switch heard {
        case .nobody(let said): alone(talk, press, said)
        case .answer(let answer):
            talk.over(press)
            answered(answer, by: talk)
            let outcome = Outcome.of(action, status: answer.status, answer: answer.answer), there = press.there
            press.end(outcome, seen: true)
            tell(outcome)
            if there, case .done(let done) = outcome, let go = done.go { onGo?(go) }
        }
    }

    private func work(_ talk: Talk) async {
        while let next = talk.line.first {
            // Nothing rests on what is done aside, which its component says: nobody waits until it is.
            if next.action["aside"].isTrue, !next.action.has("session") {
                talk.over(next)
                talk.aside.append(next)
                Task { await send(next, of: talk, aside: true) }
                // It goes first all the same.
                await Task.yield()
            } else {
                let all = talk.joined()
                if all.count > 1 { await send(all, of: talk) } else { await send(next, of: talk) }
            }
        }
        talk.working = false
        catchUp()
    }

    /// Sends what waits, in one request (framework/core/src/together.rs, ADR 141): appd does one after the other, and says of each what came of it.
    private func send(_ all: [Press], of talk: Talk) async {
        let first = all[0], from = first.screen.shown ? first.screen : shown.last, read = tick()
        let on = all.count == talk.line.count && all.last!.action["go"].text.isEmpty ? from : nil
        let asks = all.compactMap { one in asking(one, of: talk).map { (one, $0) } }
        // (A component that did not say what to ask for: whoever pressed that hears so by itself.)
        guard asks.count == all.count else { return all.forEach { $0.alone = true } }
        let request = talk.together(asks.map(\.1), then: on?.asks, watch: on.flatMap { noted($0, read) }, presented: first.screen.presented)
        let heard = await talk.ask(request, again: true)
        guard talk.has(first) else { return }
        guard case .answer(let answer) = heard else {
            if case .nobody(let said) = heard { stop(talk, first, said) }
            return
        }
        guard case .array(let answers) = answer.answer["answers"] else {
            // Nobody there takes several at once, or not these: nothing of it was done, and each goes by itself.
            all.forEach { $0.alone = true }
            // (An appd that knows nothing of it takes it for an address where nothing is.)
            if answer.status == 404 { talk.apart = true }
            return
        }
        answered(answer, by: talk, changed: true)
        // The screen shows what came of all of them. What has no answer was not begun, and goes in the next request.
        let done = Array(zip(asks, answers.map(Answer.init(one:)))), go = done.contains { it in it.1.ok && it.0.0.there && onGo != nil && !it.0.0.action["go"].text.isEmpty }
        let then = answer.answer["then"], seen = !then.isNull && !go && on?.take(then, read, by: talk, alone: answer.alone) == true
        for ((press, request), answer) in done {
            guard talk.has(press) else { return }
            if answer.away { return stop(talk, press, answer.answer["error"]["message"].text.isEmpty ? nil : answer.answer["error"]["message"].text) }
            came(press, answer, request, of: talk, on: nil, read, seen: seen && on === press.screen)
        }
        if let on, !seen, !go { on.load() }
    }
    /// One as it is sent by itself, with the key that it keeps from now on.
    private func asking(_ press: Press, of talk: Talk, _ body: JSON?? = nil, then: String? = nil, theirs: String? = nil, watch: String? = nil) -> URLRequest? {
        let action = press.action, path = action["path"].text, each = action["each"].isTrue
        guard var request = talk.request(action["method"].text, path, body: body ?? press.sends, then: then, theirs: theirs, watch: watch, presented: press.screen.presented) else { return nil }
        // Each press of a key is another one. What starts a session may hold a password: no trace of it is written down.
        press.key = talk.keys.give(&request, at: path, each: each, write: !action.has("session") && !each, had: press.key, with: talk.line.compactMap(\.key))
        return request
    }

    /// Sends one and says what came of it: to whoever waits, at the button, and in the notice.
    private func send(_ press: Press, of talk: Talk, aside: Bool = false) async {
        let action = press.action, sessions = action.has("session")
        // A request that starts or ends a session says which session it replaces.
        let body = sessions ? (press.sends ?? .null).filled(with: ["session": .string(talk.session)]) { _ in nil } : press.sends
        // Whoever is led somewhere else by the answer comes back first.
        let asks = press.leads != nil && !press.went
        // The screen as it is afterwards comes with the answer; if others wait behind it, the last one of them brings it.
        // One that leads somewhere else has no use for it; and what is done aside may be older than what others brought.
        // Where the answer says who somebody is from now on, it is theirs.
        let last = !aside && talk.line.count == 1, from = press.screen.shown ? press.screen : shown.last
        let on = last && !asks && action["go"].text.isEmpty ? from : nil, read = tick(), theirs = sessions ? on?.asks(as: action["session"].text) : nil
        let request = asking(press, of: talk, body, then: sessions ? nil : on?.asks, theirs: theirs, watch: sessions && theirs == nil ? nil : on.flatMap { noted($0, read) })
        let heard = await talk.ask(request, again: true)
        guard talk.has(press) else { return }
        // The screens are asked for again when it is over, and once no other waits.
        defer { if aside { again() } }
        guard case .answer(let answer) = heard else {
            guard case .nobody(let said) = heard else { return }
            // Nobody knows whether it was done, and what waits behind it may rest on it.
            if aside { alone(talk, press, said) } else { stop(talk, press, said) }
            return
        }
        answered(answer, by: talk, changed: true)
        if asks, answer.ok, !answer.kept, let way = press.leads?.leads(back: press.came["at"].text, answer: answer.answer), way != .nowhere {
            if let key = press.key { talk.keys.over(key) }
            return leaves(press, to: way, of: talk)
        }
        guard sessions, answer.ok, !answer.kept else {
            came(press, answer, request, of: talk, on: last ? from : nil, read)
            return
        }
        if let key = press.key { talk.keys.over(key) }
        let outcome = Outcome.of(action, status: answer.status, answer: answer.answer)
        let named = action["session"].text, next = named.isEmpty ? "" : answer.answer[named].text
        if !talk.session.isEmpty, next != talk.session { await talk.site.node?.leave(by: wire) }
        guard talk.has(press) else { return }
        talk.over(press)
        become(next)
        let leaves = finish(press, outcome, on: nil, .null, read, by: talk)
        forget()
        let has = !answer.then.isNull && self.talk.map { on?.take(answer.then, read, by: $0, alone: answer.alone) == true } == true
        // (A node hears who is here by what they ask it. That is little, for all of it is there.)
        for screen in shown where !(leaves && screen === press.screen) && !(has && screen === on && talk.site.node == nil) { screen.load() }
    }
    /// One has its answer, and nobody is another for it. `on`: the screen that comes with it. `seen`: it shows this already.
    private func came(_ press: Press, _ answer: Answer, _ request: URLRequest?, of talk: Talk, on: Screen?, _ read: Int, seen: Bool = false) {
        let action = press.action
        talk.over(press)
        if let key = press.key { talk.keys.over(key, kept: answer.kept || answer.answer.isUnknown) }
        if answer.kept {
            keep(press, answer, request, press.key, of: talk)
            if let on { if answer.then.isNull { on.load() } else { on.take(answer.then, read, by: talk, alone: answer.alone) } }
            return
        }
        var change: Change?
        if answer.ok, let id = answer.pending, let changes { change = Change(id: id) { await changes.settled(id, action) } }
        finish(press, Outcome.of(action, status: answer.status, answer: answer.answer, change: change), on: on, answer.then, read, by: talk, seen: seen, alone: answer.alone)
    }

    /// What came of a press, and the screen as it is now, in one update of whatever shows them. Says whether it leads
    /// somewhere else.
    @discardableResult
    private func finish(_ press: Press, _ outcome: Outcome, on: Screen?, _ then: JSON, _ read: Int, by talk: Talk, seen had: Bool = false, alone: Bool = false) -> Bool {
        let there = press.there
        var go: Place?
        if case .done(let done) = outcome, there, onGo != nil { go = done.go }
        // Where it leads somewhere else, the screen that is left does not change under whoever leaves it.
        let seen = go == nil && !then.isNull && on?.take(then, read, by: talk, alone: alone) == true
        press.end(outcome, seen: had || (seen && on === press.screen), at: clock)
        tell(outcome)
        if let go {
            onGo?(go)
            // Whatever has only opened over it, a sheet say, leaves it there to be seen.
            Task {
                try? await Task.sleep(for: .seconds(pace.stayed))
                if press.there { press.screen.load() }
            }
        } else if !seen { on?.load() }
        return go != nil
    }

    /// Nobody answered one that no other waits for: none ends with it.
    private func alone(_ talk: Talk, _ press: Press, _ said: String?) {
        talk.over(press)
        press.end(.unreachable(said: said))
        tell(.unreachable, said ?? "")
    }
    private func again() {
        for screen in shown { screen.stale = true }
        catchUp()
    }

    /// Nobody answered one of them.
    private func stop(_ talk: Talk, _ press: Press, _ said: String?) {
        let line = talk.line
        talk.line = []
        for one in line { one.end(.unreachable(said: one === press ? said : nil)) }
        tell(.unreachable, said ?? "")
        // Something may have been done all the same, by this one or by those before it.
        for screen in shown { screen.load() }
    }

    /// A node keeps it until the origin can be reached. What the origin makes of it, the button says once that is known.
    private func keep(_ press: Press, _ answer: Answer, _ request: URLRequest?, _ key: String?, of talk: Talk) {
        let action = press.action, id = answer.pending ?? answer.answer["id"].text, changes = changes
        let decided = Promise<Outcome>()
        let change = Change(id: id) { await decided.value }
        press.end(.kept(change))
        tell(.kept)
        Task {
            // A node on another machine says what it keeps to nobody: there the same is asked for again, which does nothing twice.
            var came = if let changes { await changes.settled(id, action) } else { await ask(request, again: action, of: talk) }
            // (Hours later nobody is sent anywhere. Pressed again it begins anew.)
            if !press.went, case .done(let done) = came, let leads = press.leads, leads.leads(back: "", answer: done.answer) != .nowhere { came = .unreachable(said: nil) }
            decided.keep(came)
            guard talk === self.talk else { return }
            // (Where only that is said of it that nobody knows how far it got, it is still this change.)
            if let key { if case .unreachable(said: .some) = came {} else { talk.keys.over(key) } }
            press.doing.decided(press.number, came, at: clock, shown: press.screen.shown)
            guard press.screen.shown else { return }
            tell(came)
            if press.there, case .done(let done) = came, let go = done.go { onGo?(go) } else { press.screen.load() }
        }
    }
    private func ask(_ request: URLRequest?, again action: JSON, of talk: Talk) async -> Outcome {
        var request = request
        for name in ["x-then", "x-then-as", "x-watch"] { request?.setValue(nil, forHTTPHeaderField: name) }
        while talk === self.talk {
            try? await Task.sleep(for: .seconds(pace.look))
            if case .answer(let answer) = await talk.ask(request), !answer.kept { return .of(action, status: answer.status, answer: answer.answer) }
        }
        return .unreachable(said: nil)
    }

    // ---- what is told -------------------------------------------------------------------------

    /// How this app takes somebody to an address outside and back, for a button that leads to one (`"visit"`: to pay, to sign a paper). The app
    /// hands it over, as it does `owner`: `app.visits = .window()`, or a way of its own. While there is none, nothing of such a button is done.
    @ObservationIgnored public var visits: Visits?

    /// How this app asks the person whether they agree to a sentence, before this device signs something for them (`"sign"` of a button): over
    /// everything else there is on the screen. The app hands it over, as it does `owner`. While there is none, nothing is signed.
    @ObservationIgnored public var agree: (@MainActor (_ sentence: String) async -> Bool)?

    /// How this app asks whoever holds the device to show that it is theirs. The app hands it over (`app.owner = Owner.ask`, or its own
    /// way). Without it, what needs the owner is not done.
    /// Say it in `.onAppear`, or before the app's object becomes a `State`: in an `init`, each use of a `State` makes another object.
    @ObservationIgnored public var owner: (@MainActor (_ reason: String) async -> Owner.Answer)?

    /// Whether it is their device, as `owner` says. If not, `notice` says why. It protects somebody whose phone lies there unlocked,
    /// and proves nothing to a component.
    public func isOwner(_ reason: String) async -> Bool { await isOwner(reason, by: owner) }
    func isOwner(_ reason: String, by owner: (@MainActor (String) async -> Owner.Answer)?) async -> Bool {
        let was = who, says = await owner?(reason) ?? Owner.Answer.none
        // It was asked for somebody who is not here any more.
        guard was == who else { return false }
        switch says {
        case .yes: return true
        case .no: tell(.notOwner)
        case .noLock: tell(.unlocked)
        case .none: tell(.unasked, Owner.lacked)
        }
        return false
    }

    func tell(_ what: Notice.What, _ said: String = "") { notice = Notice(what: what, said: said, at: .now) }
    private func tell(_ outcome: Outcome) {
        switch outcome {
        case .done(let done):
            if let said = done.said { tell(.done, said) }
            // It went well: what is still said of what went wrong before is over.
            else if let what = notice?.what, [.refused, .unreachable].contains(what) { told() }
        case .refused(let refused): tell(.refused, refused.said ?? "")
        case .unreachable(let said): tell(.unreachable, said ?? "")
        case .kept: tell(.kept)
        }
    }
    /// It was told: nothing more is to be said of it.
    public func told() { notice = nil }

    func read() { slips += 1; tell(.read) }

    // ---- hearing when what is shown has changed ----------------------------------------------

    private func listen(at site: Site) async {
        var wait = 0.0
        while true {
            if wait > 0 { try? await Task.sleep(for: .seconds(Pace.again(wait))) }
            guard !Task.isCancelled, let url = URL(string: site.base.replacingOccurrences(of: "http", with: "ws", options: .anchored) + "_watch") else { return }
            var request = URLRequest(url: url), heard = false
            if site.node != nil { Node.say(in: &request) }
            for await told in wire.hear(request) {
                if told.has("watch") {
                    (watch, heard) = (told["watch"].text, true)
                    for screen in shown { screen.load() }
                } else {
                    let names = told.has("changed") ? told["changed"].list.map(\.text) : nil
                    for screen in shown where names?.contains(screen.name) ?? true { screen.stale = true }
                    soon()
                }
            }
            if Task.isCancelled { return }
            watch = ""
            wait = heard ? 0.5 : min(max(wait, 0.5) * 2, 8)
        }
    }

    /// A read a moment from now: several things changing at once are one read.
    private func soon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(pace.together))
            if !Task.isCancelled { catchUp() }
        }
    }
    /// Reads those that are not as they were; not while something is being sent, whose answer brings the screen.
    private func catchUp() {
        guard talk?.line.isEmpty ?? false else { return }
        for screen in shown where screen.stale { screen.load() }
    }

    /// Without a watch (it could not be opened, or it broke), the app asks now and then.
    private func poll() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(pace.poll))
            await check()
            if watch.isEmpty, !Task.isCancelled { for screen in shown { screen.load() } }
        }
    }

    /// The node says when it answered by itself. After anything that may have changed what
    /// is waiting, it is asked how it is doing.
    func answered(_ answer: Answer, by talk: Talk, changed: Bool = false) {
        if lost { lost = false }
        if talk.site.node != nil, !talk.site.alone, changed || answer.alone != link.down || link.waiting > 0 { Task { await check() } }
    }

    /// Nobody answered when a screen was read. It is read again until somebody does.
    func unreached() { if !lost { lost = true; cutOff() } }

    /// Asks the node whether it can reach the origin and what is waiting to be sent.
    private func check() async {
        guard let site = talk?.site, !site.alone, let node = site.node, let told = await node.told(by: wire), talk?.site.base == site.base else { return }
        let count = { (name: String) in Int(told["outbox"][name].number ?? 0) }
        // Whether it could go on without the origin: this shell, and what it had to catch up with, are here.
        let ready = !told["behind"].isTrue && told["components"].list.contains { $0.text.hasPrefix("\(site.named) ") }
        let now = Link(down: told["link"].text == "down", ready: ready, waiting: count("pending"), unapplied: count("refused") + count("held")), was = link
        if now != was { link = now }
        if now.down, !was.down { cutOff() }
        // Back in reach: what is shown may have been this device's guess.
        if was.down && !now.down { for screen in shown { screen.load() } }
    }

    // ---- where the device is, for shells and panels that want to know --------------------------

    func locate() {
        guard shell.place || shown.contains(where: { $0.following != nil }) else { return }
        locator.start { [weak self] lat, lng in self?.moved(lat, lng) }
    }
    private func moved(_ lat: Double, _ lng: Double) {
        if let position, abs(lat - position.lat) <= 0.000015, abs(lng - position.lng) <= 0.000015 { return }
        position = (lat, lng)
        for screen in shown {
            if shell.place { screen.stale = true }
            screen.report()
        }
        if shell.place { soon() }
    }
}
