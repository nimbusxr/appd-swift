import Foundation
import Observation

// A press and what comes of it.

/// A button of a component, and how it is doing: what a view needs to draw it, and to press it.
///
///   let lend = panel.action(it["lend"])
///   Button(lend.label) { lend.press(typed) }.disabled(lend.sending)
///   if let wrong = lend.outcome?.fields["reader"] { Text(wrong) }
///
/// It is a value: another one each time something in it changes, and the same one otherwise. Reading one in a view's
/// `body` draws that view again when this action changes, and no other.
public struct Action: Equatable, Sendable {
    /// What the component says is on it.
    public let label: String
    /// What it is called aloud, and by a test, where its label does not say enough: "Remove The Hobbit".
    public let name: String?
    /// How its component would have it look, in words that it and the views agree on.
    public let style: String?
    /// Each press counts, as of a key: a view that lets nobody press a button while it is `sending` leaves this one.
    public var each: Bool { json["each"].isTrue }
    /// It only looks. What was typed for it is not used up by it: whoever empties inputs once something is done leaves them.
    public var looks: Bool { onlyLooks(json["method"].text) }
    /// It was pressed, and there is no outcome yet. True at once, also while it waits for its turn.
    public let sending: Bool
    /// From the press until the screen has caught up with it: it is being sent, or kept, or it is done and the new
    /// screen is not there yet. A row that is being removed is hidden while this is true.
    public let underway: Bool
    /// What came of the last press, also where one before it is answered later. Gone when it is pressed again, or when the
    /// person has left the screen.
    public let outcome: Outcome?

    /// What the component sent, and the panel it is in. None in one that was made by hand.
    let json: JSON
    let panel: Panel?

    /// The inputs it asks for, by name: which are this button's, for whoever draws any form there is.
    public var asks: [String] { json["body"].asks }

    /// One made by hand, for a preview: pressing it does nothing.
    public init(label: String, name: String? = nil, style: String? = nil, sending: Bool = false, underway: Bool = false, outcome: Outcome? = nil) {
        self.init(label: label, name: name, style: style, sending: sending, underway: underway, outcome: outcome, json: .null, panel: nil)
    }

    init(label: String, name: String?, style: String?, sending: Bool, underway: Bool, outcome: Outcome?, json: JSON, panel: Panel?) {
        (self.label, self.name, self.style, self.sending, self.underway, self.outcome, self.json, self.panel) = (label, name, style, sending, underway, outcome, json, panel)
    }

    /// The same button on the same panel, whatever else has changed there.
    public static func == (a: Self, b: Self) -> Bool {
        a.json == b.json && a.panel?.id == b.panel?.id && a.label == b.label && a.name == b.name && a.style == b.style && a.sending == b.sending && a.underway == b.underway && a.outcome == b.outcome
    }
}

extension Action {
    /// Does it. What is handed over goes into the request: where the component left a place for that name, there, and
    /// else under its own name; what the component fixed stays as it said it.
    ///
    /// Presses are sent one after another, in the order they were made in. Pressed again before there is an outcome,
    /// with the same values, it is still that one change and has that one's outcome; unless the component says that
    /// each press counts, or something else was pressed at the same address since. Nobody has to wait for the outcome, and
    /// a view that goes away stops nothing.
    ///
    /// One that only looks (`"method": "GET"`: more rows of a long list, or what fits a word) has its answer in the
    /// outcome. It waits for no other and no other for it, nothing on the screens is asked for again after it, and it is
    /// given up when the person leaves the screen. With `"QUERY"` it is the same, and what it asks is in no address: for
    /// what is long, or is not to be written down on its way.
    @MainActor @discardableResult
    public func press(_ values: Values = [:]) -> Task<Outcome, Never> {
        guard let panel, let screen = panel.screen else { return Task { .unreachable(said: nil) } }
        return screen.app.press(json, in: panel, of: screen, with: values.all)
    }
    /// The same with a type of the app's own: each of its properties is handed over by its name.
    @MainActor @discardableResult
    public func press(_ values: some Encodable) -> Task<Outcome, Never> { press(Values(values)) }
}

/// What came of a press.
public enum Outcome: Equatable, Sendable {
    /// It is so.
    case done(Done)
    /// Nothing was done, and this is why.
    case refused(Refused)
    /// This device has written it down, and sends it as soon as there is a connection.
    case kept(Change)
    /// Nobody answered: nobody knows whether it was done. Or appd says so itself, in `said`, where whatever did it died over it and a person
    /// has to look. Pressed again it is still that one change, never a second one.
    case unreachable(said: String?)

    public struct Done: Equatable, Sendable {
        /// What the component answered. `try answer.read(Loan.self)` makes a type of the app's own of it.
        public let answer: JSON
        /// The action's own words for it, if it has any: "Lent to Ada".
        public let said: String?
        /// Where it leads, if it leads somewhere. Whoever is still on the screen is taken there by `app.onGo`.
        public let go: Place?
        /// This device did it by itself, and the origin has yet to agree.
        public let change: Change?

        public init(answer: JSON = .null, said: String? = nil, go: Place? = nil, change: Change? = nil) {
            (self.answer, self.said, self.go, self.change) = (answer, said, go, change)
        }
    }

    public struct Refused: Equatable, Sendable {
        /// The reason, in the component's words.
        public let said: String?
        /// The same as one word, if the component gave one, to go by: it says it to a person in another way tomorrow.
        public let why: String?
        /// What is wrong with an input, by its name. Empty where it is about none.
        public let fields: [String: String]
        /// 400 to 499 where the component refused; 500 and above where it broke down over it.
        public let status: Int

        public init(said: String? = nil, why: String? = nil, fields: [String: String] = [:], status: Int = 422) {
            (self.said, self.why, self.fields, self.status) = (said, why, fields, status)
        }

        /// What is still to be said of it where these inputs say what is wrong with them: nothing, its reason, or that and
        /// what is wrong with the others. (Of one that is empty a component says `"name" is missing` to whoever asked, and
        /// "This is missing" at the input.)
        func left(by inputs: Set<String>) -> String? {
            let words = said.flatMap { $0.isEmpty ? nil : $0 }
            let covers = { (name: String, why: String) in words == why || (why.hasPrefix("This") && words == "\"\(name)\"" + why.dropFirst(4)) }
            let others = fields.sorted { $0.key < $1.key }.filter { !inputs.contains($0.key) && !covers($0.key, $0.value) }.map(\.value)
            let reason = fields.contains { inputs.contains($0.key) && covers($0.key, $0.value) } ? nil : words
            let left = [reason].compactMap { $0 } + others
            return left.isEmpty ? nil : left.joined(separator: " ")
        }
    }

    // Without taking it apart.
    public var said: String? {
        switch self {
        case .done(let done): done.said
        case .refused(let refused): refused.said
        case .unreachable(let said): said
        case .kept: nil
        }
    }
    public var why: String? { if case .refused(let refused) = self { refused.why } else { nil } }
    public var fields: [String: String] { if case .refused(let refused) = self { refused.fields } else { [:] } }
    public var isDone: Bool { if case .done = self { true } else { false } }
    /// What the origin has not heard of yet: it is kept here, or was done here alone.
    public var change: Change? {
        switch self {
        case .done(let done): done.change
        case .kept(let change): change
        case .refused, .unreachable: nil
        }
    }
}

/// A change that the origin has not heard of yet.
public struct Change: Identifiable, Equatable, Sendable {
    public let id: String
    let decided: @MainActor @Sendable () async -> Outcome

    /// What the origin made of it, once it has: `done` or `refused`. It is watched for as long as somebody waits, also
    /// when the person has left the screen. `unreachable` where somebody signed out, or this device knows nothing of it
    /// any more.
    public var settled: Outcome { get async { await decided() } }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Something that comes once, for however many wait for it.
@MainActor final class Promise<Value: Sendable>: Sendable {
    private var kept: Value?
    private var waiting: [CheckedContinuation<Value, Never>] = []

    func keep(_ value: Value) {
        guard kept == nil else { return }
        kept = value
        for one in waiting { one.resume(returning: value) }
        waiting = []
    }
    var value: Value {
        get async {
            if let kept { return kept }
            return await withCheckedContinuation { waiting.append($0) }
        }
    }
}

/// How an action is doing. Kept apart from the action, which its component sends anew with each screen: it is the same
/// one as long as it asks for the same and leads to the same, whatever it is called by then.
@MainActor @Observable
final class Doing {
    struct Key: Hashable {
        let panel: String, asks: JSON
        init(_ action: JSON, in panel: Panel) {
            self.panel = panel.id
            if case .object(let all) = action { asks = .object(all.filter { !["label", "name", "style"].contains($0.key) }) } else { asks = action }
        }
    }
    struct Now: Equatable { var sending = false, underway = false, outcome: Outcome? }
    private(set) var now = Now()

    /// Its presses, by number: the last one, how many have no outcome yet, and those that this device keeps. And since
    /// which read of the screen something of it is done, while none that was asked for later has come.
    @ObservationIgnored private var last = 0
    @ObservationIgnored private var waiting = 0
    @ObservationIgnored private var kept: Set<Int> = []
    @ObservationIgnored private var since: Int?
    @ObservationIgnored private var outcome: Outcome?

    /// It is pressed. Says which press of it this is.
    func pressed() -> Int {
        last += 1
        waiting += 1
        outcome = nil
        tell()
        return last
    }
    /// What came of one press. The button shows it if it was the last: one made before that may be answered later.
    /// `seen`: the screen shows it already. `shown`: the person is still there, where the button is.
    func came(of press: Int, _ what: Outcome, seen: Bool, at clock: Int, shown: Bool) {
        waiting -= 1
        if case .kept = what { kept.insert(press) }
        now(what, of: press, seen: seen, at: clock, shown: shown || kept.contains(press))
    }
    /// What became of one that was kept.
    func decided(_ press: Int, _ what: Outcome, at clock: Int, shown: Bool) {
        if kept.remove(press) != nil { now(what, of: press, seen: false, at: clock, shown: shown) }
    }
    private func now(_ what: Outcome, of press: Int, seen: Bool, at clock: Int, shown: Bool) {
        if what.isDone, !seen { since = clock }
        if press == last { outcome = shown ? what : nil }
        tell()
    }
    /// The screen as it was at that read is there.
    func caughtUp(with read: Int) {
        guard let since, read > since else { return }
        self.since = nil
        tell()
    }
    /// The person has left the screen. What is being sent or kept goes on.
    func left() {
        since = nil
        if case .kept? = outcome {} else { outcome = nil }
        tell()
    }
    /// Somebody else is here now, or nobody.
    func forget() {
        (kept, since, outcome) = ([], nil, nil)
        tell()
    }
    var idle: Bool { now == Now() }

    private func tell() {
        let next = Now(sending: waiting > 0, underway: waiting > 0 || !kept.isEmpty || since != nil, outcome: outcome)
        if next != now { now = next }
    }
}

// ---- what is sent -------------------------------------------------------------------------------

extension JSON {
    /// The name of the input whose value goes here: `{ "$value": "reader" }`.
    var asked: String? {
        if case .object(let object) = self, case .string(let name)? = object["$value"] { return name }
        return nil
    }

    /// The names of the inputs whose values go somewhere in here.
    var asks: [String] {
        if let asked { return [asked] }
        switch self {
        case .object(let object): return Array(Set(object.values.flatMap(\.asks))).sorted()
        case .array(let list): return Array(Set(list.flatMap(\.asks))).sorted()
        default: return []
        }
    }

    /// A body as it is sent: each place in it filled with what was handed over for its name, or else with what was put
    /// on the screen, or else with nothing; and what was handed over and has no place, under its own name.
    func filled(with values: [String: JSON], else put: (String) -> JSON?) -> JSON {
        var placed: Set<String> = []
        func fill(_ value: JSON) -> JSON {
            if let name = value.asked {
                placed.insert(name)
                return values[name] ?? put(name) ?? .null
            }
            switch value {
            case .object(let object): return .object(object.mapValues(fill))
            case .array(let list): return .array(list.map(fill))
            default: return value
            }
        }
        let body = fill(self), more = values.filter { !placed.contains($0.key) }
        if case .object(let object) = body { return .object(object.merging(more) { fixed, _ in fixed }) }
        return isNull ? .object(more) : body
    }

    /// A part of the body ("due", "reader.email", "copies.0") by the name of the input that filled it, "dueBack". Of an input
    /// that is more than one value it is the part of that: "reader.email". One that no input filled is called what it is.
    func input(at part: String) -> String {
        let steps = part.split(separator: ".").map(String.init)
        var at = self
        for (i, step) in steps.enumerated() {
            if let name = at.asked { return ([name] + steps[i...]).joined(separator: ".") }
            if case .array(let list) = at { at = Int(step).flatMap { list.indices.contains($0) ? list[$0] : nil } ?? .null } else { at = at[step] }
        }
        return at.asked ?? part
    }

    /// The address of a GET: what is handed over is in it, a text as it is and anything else as JSON. What
    /// is null is left out. (A tool's is written the same way: framework/core/src/tools.rs.)
    func asking(_ path: String) -> String {
        guard case .object(let all) = self else { return path }
        let query = all.filter { !$0.value.isNull }.sorted { $0.key < $1.key }.map { name, value in
            let written = if case .string(let text) = value { text } else { String(decoding: (try? JSONSerialization.data(withJSONObject: value.any, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self) }
            return "\(name.inAddress)=\(written.inAddress)"
        }
        return query.isEmpty ? path : path + (path.contains("?") ? "&" : "?") + query.joined(separator: "&")
    }

    /// A description's words with the answer's values in them: "{book} is lent".
    func says(in words: String) -> String {
        var out = words
        let pattern = try! NSRegularExpression(pattern: #"\{([\w.]+)\}"#)
        for match in pattern.matches(in: words, range: NSRange(words.startIndex..., in: words)).reversed() {
            guard let whole = Range(match.range, in: out), let name = Range(match.range(at: 1), in: words) else { continue }
            out.replaceSubrange(whole, with: at(String(words[name])).text)
        }
        return out
    }
}

extension JSON {
    /// It was begun, and nobody knows how far it got: that is no refusal, and a second change beside it may do all of it twice.
    var isUnknown: Bool { self["error"]["code"].text == "HALF_DONE" }
}

extension Outcome {
    /// What an action's answer comes to.
    static func of(_ action: JSON, status: Int, answer: JSON, change: Change? = nil) -> Self {
        let some = { (text: String) in text.isEmpty ? nil : text }
        guard (200..<300).contains(status) else {
            if answer.isUnknown { return .unreachable(said: some(answer["error"]["message"].text)) }
            var fields: [String: String] = [:]
            if case .object(let wrong) = answer["error"]["fields"] {
                // Two parts that one input filled: what is said of the first of them.
                for (part, why) in wrong.sorted(by: { $0.key > $1.key }) { fields[action["body"].input(at: part)] = why.text }
            }
            return .refused(Refused(said: some(answer["error"]["message"].text), why: some(answer["error"]["why"].text), fields: fields, status: status))
        }
        return .done(Done(answer: answer, said: some(answer.says(in: action["done"].text)), go: action["go"].place?.filled(with: answer), change: change))
    }
}
