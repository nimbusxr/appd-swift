import Appd
import SwiftUI

/// Draws what a component made of blocks: rows, columns and layers, letters, pictures and lines, and what can be typed or
/// pressed, as SwiftUI's own. When its component says something else, that is there a moment later, and the app is the one
/// it was.
///
///     let piece = panel.pieces[at]
///     if piece.has("blocks") { Blocks(piece["blocks"], in: panel, pieces: ["map": AppleMap.self]) } else { … }
///
/// Nothing scrolls but what a component says does: a page is put into a `ScrollView`. Where something leads, `app.onGo`
/// is told, as everywhere. A screen whose panels are all made of blocks is drawn by `BlockScreen`.
public struct Blocks: View {
    private let said: JSON, panel: Panel?, theme: Theme?, pieces: [String: any PieceView.Type]

    /// `pieces`: what the app draws its own way, by the name a component calls it (`PieceView`).
    /// `theme`: the application's colours, if they are not the shell's.
    public init(_ blocks: JSON, in panel: Panel, theme: Theme? = nil, pieces: [String: any PieceView.Type] = [:]) {
        (said, self.panel, self.theme, self.pieces) = (blocks, panel, theme, pieces)
    }
    /// Blocks that nobody sent, for a preview: what is put or typed there is seen, and nothing is sent.
    public init(preview blocks: JSON, theme: Theme? = nil, pieces: [String: any PieceView.Type] = [:]) {
        (said, panel, self.theme, self.pieces) = (blocks, nil, theme, pieces)
    }

    /// Somebody else begins with nothing that was typed, chosen, opened or asked for before.
    public var body: some View { Theirs(said: said, panel: panel, theme: theme, pieces: pieces).id(panel?.screen?.app.who) }
}
private struct Theirs: View {
    let said: JSON, panel: Panel?, theme: Theme?, pieces: [String: any PieceView.Type]
    @State private var stage = Stage()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @ScaledMetric(relativeTo: .body) private var text = 100.0
    @ScaledMetric(relativeTo: .title2) private var title = 100.0
    @ScaledMetric(relativeTo: .largeTitle) private var large = 100.0

    var body: some View {
        let blocks = stage.take(said, panel, theme, pieces), _ = stage.motion.still = still
        let around = Around(stage: stage, theme: stage.theme, dark: scheme == .dark, still: still, grow: Grow(text: text / 100, title: title / 100, large: large / 100))
        Arrange(rule: .column, style: Style(.null), wide: true) {
            ForEach(blocks) { BlockView(block: $0, within: Within(), around: around) }
        }
        .coordinateSpace(.named(Sticky.around))
        .onGeometryChange(for: Double.self) { $0.size.width } action: { stage.width.now = $0 }
        .background { if stage.goesByTop { Scrolled(name: Motion.top, stage: stage) } }
        .onChange(of: panel?.signed ?? [:], initial: true) { stage.entries.stand($1) }
        .onAppear { stage.drawn = true }.onDisappear { stage.drawn = false }
    }
}

/// What all the blocks of a panel have together: what was typed, chosen and put, and what a press leads to.
@MainActor final class Stage {
    private(set) var theme = Theme(), media = "", pieces: [String: any PieceView.Type] = [:]
    let entries = Entries()
    /// What goes along with a finger, or with how far something was scrolled.
    private(set) lazy var motion = Motion(stage: self)
    /// What can be dragged, by the name of its number, whether it is there now or not.
    private(set) var drags: [String: Dragged] = [:]
    /// Something goes by how far the screen itself was scrolled.
    private(set) var goesByTop = false
    /// The pieces that cannot be here, by name.
    @Observable final class Gone { var pieces: Set<String> = [] }
    let gone = Gone()
    /// How wide the panel is, once that is known. Only what goes by it is drawn anew then: a condition that names a width.
    @Observable final class Width { var now: Double? }
    let width = Width()
    private(set) var panel: Panel?
    private var said = JSON.null, blocks: [Block] = [], looks: (accent: String?, theme: JSON?)
    /// The requests that these blocks make, and the inputs of which one of them says why they were refused.
    private var requests: [JSON] = [], explained: Set<String> = []
    /// What blocks of this panel say of how they look, read once for all that say the same.
    var styles: [JSON: Style] = [:]
    /// The blocks that pieces drew inside themselves.
    private var inside: [Block] = []

    /// What its component says now. What is as it was stays the same object.
    func take(_ said: JSON, _ panel: Panel?, _ theme: Theme?, _ pieces: [String: any PieceView.Type]) -> [Block] {
        let shell = panel?.screen?.app.shell, elsewhere = panel?.screen !== self.panel?.screen
        (self.panel, self.pieces, media) = (panel, pieces, shell?.media ?? "")
        entries.panel = panel
        if elsewhere, let panel { panel.screen?.heeds(self, as: panel) { [weak self] in self?.hears($0) } }
        if let theme { self.theme = theme } else if shell?.accent != looks.accent || shell?.theme != looks.theme {
            looks = (shell?.accent, shell?.theme)
            self.theme = Theme(shell?.theme ?? .null, accent: shell?.accent ?? "")
        }
        guard said != self.said else { return blocks }
        self.said = said
        if styles.count > 500 { styles = [:] }
        blocks = Block.all(said.list, was: blocks)
        (requests, explained, drags, goesByTop) = ([], [], [:], false)
        begin(blocks + inside)
        return blocks
    }
    /// A block that a piece draws inside itself.
    func take(inside said: JSON, was: [Block]) -> [Block] {
        let now = Block.all([said], was: was)
        if now.first !== was.first {
            inside = inside.filter { one in !was.contains { $0 === one } } + now
            begin(now, more: true)
        }
        return now
    }
    /// The values that a component begins with. An input that says none has the one that is said for its name, beside it or around it.
    /// `more`: these come to what is there, and take back nothing that was said.
    func begin(_ blocks: [Block], more: Bool = false) {
        var first: [String: JSON] = [:]
        for block in blocks { begin(block, &first) }
        for (name, value) in first where !(more && value.isNull) { entries.begin(name, with: value, in: panel) }
    }
    private func begin(_ block: Block, _ first: inout [String: JSON]) {
        if case .object(let values) = block.json["values"] { first.merge(values) { $1 } }
        if let name = block.name, first[name] == nil || !block.it["value"].isNull { first[name] = block.it["value"] }
        requests += ([block.press, block.hold] + block.on.values + block.drag.flatMap { $0.stops.map(\.press) }).filter { !$0["path"].isNull }
        for one in block.drag { drags[one.name] = one }
        goesByTop = goesByTop || block.follow.contains { $0.name == Motion.top } || block.show?.name == Motion.top || block.states.contains { $0.holds.name == Motion.top }
        if let name = block.explains { explained.insert(name) }
        for child in block.children { begin(child, &first) }
        if let fallback = block.fallback { begin(fallback, &first) }
    }

    /// Whether it is still there: its component says it, and its panel is on a screen. What a finger holds, or a piece of the app's own
    /// looks for, is let go of when it goes.
    func has(_ block: Block) -> Bool { drawn && (blocks + inside).contains { $0.has(block.mark) } }
    /// Whoever drew the panel has it on a screen.
    var drawn = true
    /// Somebody held a finger on it, for as long as it takes.
    func hold(_ block: Block) { if has(block) { press(block.hold) } }

    /// Does what a press says: a request, a place to go to, or only another value on the screen. Where it names a reason to ask for
    /// this device's owner, nothing of it is done without their yes. Whether it was done, or is kept: false where it was refused, or
    /// nobody could be asked.
    @discardableResult func press(_ said: JSON) -> Task<Bool, Never> {
        // (What is signed asks by itself, and for the sentence first.)
        guard !said["owner"].isNull, said["sign"].isNull, let app = panel?.screen?.app else { return does(said) }
        return Task { if await app.isOwner(said["owner"].text) { await does(said).value } else { false } }
    }
    private func does(_ said: JSON) -> Task<Bool, Never> {
        if case .object(let put) = said["put"] { for (name, value) in put where !motion.goes(name, to: value) { entries.put(name, value, in: panel) } }
        if let to = said["to"].place { panel?.screen?.app.onGo?(to) }
        guard !said["path"].isNull, let action = panel?.action(said) else { return Task { true } }
        #if canImport(UIKit)
        // Whoever presses a button has finished typing: the keyboard is not left over what the button brings.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
        let given = action.asks.reduce(into: [String: JSON]()) { given, name in if let value = entries.known(name) { given[name] = value } }
        let pressed = action.press(given)
        return Task {
            switch await pressed.value {
            // A question leaves what was typed for it.
            case .done, .kept: if !action.looks { for (name, value) in given { entries.finish(name, with: value, in: panel) } }
            case .refused(let refused): panel?.explained(refused, at: explained); return false
            case .unreachable: return false
            }
            return true
        }
    }
    /// Why what is in this input was refused, until what asked for it is pressed again.
    func refusal(_ name: String) -> String? { requests.lazy.compactMap { self.panel?.action($0).outcome?.fields[name] }.first }
    /// Something else was put on the screen: under a name of this panel, or of another that something here goes by.
    private func hears(_ at: String) {
        guard let (name, now) = entries.isNews(at) else { return }
        if entries.isOthers(name) || !motion.goes(name, to: now) { entries.hears(name, now) }
    }
    /// What a piece is told: what its component says, and directly in it the value of a name, and this device's word on what it did.
    func told(_ says: JSON) -> JSON {
        guard case .object(let all) = says else { return says }
        return .object(all.mapValues { one in
            if !one["$value"].isNull { return entries.value(one["$value"].text) }
            if !one["$slip"].isNull { return panel?.handed(one["$slip"].text).slip.map(JSON.string) ?? .null }
            return one
        })
    }
    /// There is no answer to it yet.
    func isSending(_ said: JSON) -> Bool { said["path"].isNull ? false : panel?.action(said).sending ?? false }
    /// It puts what is there already: of several to choose from, this one is chosen.
    func isChosen(_ said: JSON) -> Bool {
        guard case .object(let put) = said["put"], !put.isEmpty else { return false }
        return put.allSatisfy { entries.holds($0, Condition.Value(equals: $1)) }
    }
}

/// What is typed, chosen and put on a panel, by name. Each is watched for itself: another value draws only the blocks that
/// go by it.
///
/// A name is this panel's own. "loan/back" is `back` in the panel `loan`, on the same screen: the screen has it, and says when it is another.
@MainActor final class Entries {
    @Observable final class Entry {
        private(set) var value = JSON.null
        /// What its component gave it to begin with.
        @ObservationIgnored var given = JSON.null
        /// Typed, and so done with once something was done with it. What was chosen stays.
        @ObservationIgnored var typed = false
        /// What stood here before this device put something there itself. While that is so nobody else changes it, and no request takes it along.
        @ObservationIgnored var before: JSON?
        /// Another panel had put this here before a component said what it is to begin with.
        @ObservationIgnored var left = false
        /// Whether something is so of it. Who asks that is told when the answer is another, and not each time the value is: of 24 texts,
        /// one for each month under a finger, two are drawn anew when it comes to the next.
        @ObservationIgnored private var answers: [Condition.Value: Answer] = [:]
        @Observable final class Answer { var holds: Bool; init(_ holds: Bool) { self.holds = holds } }

        var quietly: JSON { _value }
        func set(_ now: JSON) {
            guard now != _value else { return }
            value = now
            for (asked, answer) in answers { let holds = asked.holds(now); if answer.holds != holds { answer.holds = holds } }
        }
        func holds(_ asked: Condition.Value) -> Bool {
            if let known = answers[asked] { return known.holds }
            let answer = Answer(asked.holds(_value))
            answers[asked] = answer
            return answer.holds
        }
    }
    @Observable final class Typing { var name: String? }
    private var all: [String: Entry] = [:]
    /// Where somebody is typing.
    let typing = Typing()

    /// The panel these are of. Without one, in a preview, every name is its own.
    var panel: Panel? {
        didSet {
            begins = panel.map { $0.name + "/" }
            guard let screen = panel?.screen, screen !== oldValue?.screen else { return }
            for (name, entry) in all where isOthers(name) { entry.set(screen.given(name)) }
        }
    }
    private var begins: String?
    /// This panel is putting something on the screen just now.
    private var putting = false

    /// A name as it is called here: "loan/back" is `back` in the panel `loan` itself.
    private func called(_ name: String) -> String { if let begins, name.hasPrefix(begins) { String(name.dropFirst(begins.count)) } else { name } }
    func isOthers(_ name: String) -> Bool { begins != nil && name.contains("/") && name != Motion.top }
    private func entry(_ said: String) -> Entry {
        let name = called(said)
        if let entry = all[name] { return entry }
        let entry = Entry()
        all[name] = entry
        if isOthers(name), let now = panel?.screen?.given(name), !now.isNull { entry.set(now); entry.left = true }
        return entry
    }
    /// What now stands under a name of the screen, if anything here goes by it and has something else. Not where this device put something itself: that is
    /// there as long as it `stand`s.
    func isNews(_ at: String) -> (name: String, now: JSON)? {
        let name = called(at)
        guard let screen = panel?.screen, name != Motion.top, all[name] != nil || name != at else { return nil }
        if name != at, putting || all[name]?.before != nil { return nil }
        let now = screen.given(at)
        return now == quietly(name) ? nil : (name, now)
    }
    func hears(_ name: String, _ now: JSON) {
        let entry = entry(name)
        entry.left = entry.left || entry.given.isNull
        entry.typed = false
        entry.set(now)
    }
    func value(_ name: String) -> JSON { entry(name).value }
    /// The same, for whoever does not go by it: they are not told when it is another.
    func quietly(_ name: String) -> JSON { all[called(name)]?.quietly ?? .null }
    func holds(_ name: String, _ asked: Condition.Value) -> Bool { entry(name).holds(asked) }
    /// What a request takes along of it. (Of another panel's it asks the screen, which knows what is for nobody to take along.)
    func known(_ name: String) -> JSON? { isOthers(called(name)) ? nil : all[called(name)].flatMap { $0.value.isNull || $0.before != nil ? nil : $0.value } }
    /// This stands there because the device put it there, and nothing else does: whatever else it had put there is as it was before.
    func stand(_ texts: [String: String]) {
        for (name, entry) in all where texts[name] == nil { if let before = entry.before { entry.before = nil; entry.set(before) } }
        for (name, text) in texts {
            let entry = entry(name)
            if entry.before == nil { entry.before = entry.quietly }
            entry.set(.string(text))
        }
    }

    /// It has that until somebody says something else. Another one later is taken over, but not where somebody is typing.
    func begin(_ name: String, with value: JSON, in panel: Panel?) {
        let entry = entry(name)
        guard value != entry.given, typing.name != name else { return }
        entry.given = value
        if entry.left { entry.left = false } else { put(name, value, in: panel) }
    }
    func put(_ name: String, _ value: JSON, typed: Bool = false, in panel: Panel?) {
        let name = called(name), entry = entry(name)
        if entry.before != nil { entry.before = value; return }
        // (What is another panel's stands here as soon as the screen says so: not at all where this device has put something there.)
        if panel == nil || !isOthers(name) { entry.typed = typed; entry.set(value) }
        // For the other panels, which know it as "this panel/name". How far the screen is scrolled each sees for itself.
        guard name != Motion.top else { return }
        putting = true
        panel?.put(name, value.isNull ? nil : value)
        putting = false
    }
    /// What it was about is not there any more: it is what its component gave it.
    func forget(_ name: String, in panel: Panel?) { put(name, all[called(name)]?.given ?? .null, in: panel) }
    /// Something was done with it: a field is empty again, unless something else was typed there since.
    func finish(_ name: String, with value: JSON, in panel: Panel?) {
        if let entry = all[called(name)], entry.typed, entry.value == value { put(name, .null, in: panel) }
    }
}

/// What a block is drawn by besides what it says: the device, the person's settings, and the panel.
struct Around: Equatable {
    let stage: Stage
    /// How the application looks. It is said here too, because a block that says the same as before is drawn anew only if something here is another.
    let theme: Theme
    let dark: Bool
    /// The person wants less to move.
    let still: Bool
    let grow: Grow

    static func == (a: Self, b: Self) -> Bool { a.stage === b.stage && a.theme == b.theme && a.dark == b.dark && a.still == b.still && a.grow == b.grow }

    @MainActor var accent: Color? { theme.color("accent", dark: dark) }

    @MainActor func holds(_ it: Condition, _ block: Block, _ within: Within) -> Bool {
        if it.unknown { return false }
        switch it.state {
        case .pressed: if !within.pressed { return false }
        case .sending: if !within.sending { return false }
        case .hover: if !within.hovered { return false }
        case .disabled: if !within.disabled { return false }
        case .focused: if !(stage.entries.typing.name.map(block.inputs.contains) ?? false) { return false }
        case .refused: if !block.inputs.contains(where: { stage.refusal($0) != nil }) { return false }
        case .away: if !(stage.panel?.screen?.app.away ?? false) { return false }
        case nil: break
        }
        if let name = it.name, !stage.entries.holds(name, it.value) { return false }
        if let least = it.minWidth, (stage.width.now ?? 0) < least { return false }
        if let most = it.maxWidth, (stage.width.now ?? 0) > most { return false }
        return true
    }
    /// Whether the room that the device keeps at the edges of the screen is kept by this one, or by what is in it.
    @MainActor func block(_ block: Block, takes within: Within) -> Bool { style(block, Within(pressed: within.pressed, disabled: within.disabled, sending: within.sending, hovered: within.hovered)).takes(block) }
    /// Its style as it is now.
    @MainActor func style(_ block: Block, _ within: Within) -> Style {
        var holding = 0
        for (at, one) in block.states.enumerated().prefix(60) where holds(one.holds, block, within) { holding |= 1 << at }
        let style = block.style(holding, &stage.styles)
        return within.rim == Rim() || !style.takes(block) ? style : style.within(within.rim)
    }
    /// As CSS's `ease`.
    func motion(_ seconds: Double?) -> Animation? { seconds.flatMap { still ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: $0) } }
}

/// What a block has from those around it.
struct Within: Equatable {
    /// With how those in it are aligned.
    enum Place: Equatable { case column(String), row(String), layers(String), grid }
    var place = Place.column("stretch"), letters = Letters()
    /// It stands in a stack of SwiftUI's, which offers it all of its place: so it works out itself how much a share of that is.
    enum Alone: Equatable { case place, sight(padding: Double) }
    var alone: Alone?
    /// Which way it scrolls that it is in, if it is in something that does.
    var scroll: Axis?
    /// The boxes that cut off what reaches out of them, and do not scroll.
    var cuts: [ObjectIdentifier] = []
    /// It is a row of a table.
    var columns: Columns?
    /// How the button is doing that it is in, or is.
    var pressed = false, disabled = false, sending = false, hovered = false
    /// It is in something that lies over the screen, and reaches so far into what the device keeps for itself.
    var over = false, rim = Rim()
    /// Whoever hears the screen is told of a button first and then of those in it (`WithOthers`): once of its words alone, and once only of what is in it to be done.
    enum Told: Equatable { case words, doing }
    var told: Told?

    /// For one that is in a block which does not keep that room itself: those that reach the same edge do.
    func handing(_ rim: Rim, to one: Block, first: Bool, last: Bool) -> Within {
        var it = self
        let align = one.json["style"]["alignSelf"], own = if case .string(let word) = align { word } else { "" }
        switch place {
        case .row(let all), .layers(let all): let is_ = own.isEmpty ? all : own; it.rim = Rim(top: is_ == "stretch" || is_ == "start" ? rim.top : 0, bottom: is_ == "stretch" || is_ == "end" ? rim.bottom : 0)
        case .column: it.rim = Rim(top: first ? rim.top : 0, bottom: last ? rim.bottom : 0)
        case .grid: it.rim = Rim()
        }
        return it
    }

    /// Whether a block is as wide as its place, where it does not say how wide it is. A line has a size of its own.
    func isWide(_ block: Block, _ style: Style) -> Bool {
        if style.width != nil { return false }
        // (Whoever has a share is offered no more than that.)
        if style.share != nil { return true }
        if style.left != nil && style.right != nil { return true }
        return switch place {
        case .row: style.flex != nil
        case .column(let align): block.kind != .path && (style.alignSelf ?? align) == "stretch"
        case .layers: !Spot(style).free && (style.justifySelf ?? "stretch") == "stretch"
        case .grid: true
        }
    }
    func isTall(_ block: Block, _ style: Style) -> Bool {
        if style.height != nil { return false }
        if style.top != nil && style.bottom != nil { return true }
        return switch place {
        case .column: style.flex != nil
        case .row(let align): block.kind != .path && (style.alignSelf ?? align) == "stretch"
        case .layers(let align): !Spot(style).free && (style.alignSelf ?? align) == "stretch"
        case .grid: true
        }
    }
}
