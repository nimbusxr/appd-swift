import Appd
import SwiftUI

/// More than there is room for, and more than its component said at once where it says so.
struct Scroll: View {
    let block: Block, style: Style, stage: Stage
    let row: (Within.Place, Within.Alone?, Block) -> BlockView
    @State private var rest = Rest()
    @State private var begins = Begins()
    /// How much of it is in sight, where it is said how far it is of all there is.
    @State private var room = 0.0

    /// It stops where one of those in it begins.
    private var snaps: Bool { block.it["snap"].isTrue }
    /// What is in it says how far it was scrolled, where that has a name.
    private var name: String { block.it["name"].text }
    private var ofAll: Bool { block.it["ofAll"].isTrue }

    var body: some View {
        let across = block.it["direction"].text == "row", all = rest.after(block, reads: stage.panel?.screen?.reads ?? 0), many = all.count > 40 || rest.goesOn, inner = Style(.object(["gap": .number(style.gap), "alignItems": .string(style.alignItems)]))
        Group {
            if !across && style.isAsHighAsItsContent { content(all, across, many, inner).padding(style.padding) }
            else {
                // Its padding scrolls with what is in it: at the edge of the screen something begins that is only halfway there.
                ScrollView(across ? .horizontal : .vertical, showsIndicators: false) {
                    content(all, across, many, inner).coordinateSpace(.named(Begins.around))
                        .background { if !name.isEmpty { Scrolled(name: name, across: across, pages: block.it["ofSize"].isTrue, ofAll: ofAll, room: room, stage: stage) } }
                        .padding(style.padding)
                }
                .environment(\.standing, nil)
                .when(snaps) { $0.scrollTargetBehavior(begins) }
                .when(ofAll) { $0.onGeometryChange(for: Double.self) { [across] in across ? $0.size.width : $0.size.height } action: { room = $0 } }
            }
        }
        .task(id: rest.reads) { await rest.ask(on: stage) }
    }
    @ViewBuilder private func content(_ all: [Block], _ across: Bool, _ many: Bool, _ inner: Style) -> some View {
        let beside = style.padding.leading + style.padding.trailing
        if many, across { LazyHStack(alignment: .top, spacing: style.gap) { rows(all, .row("start"), .sight(padding: beside)); end(all) } }
        else if many { Many(all: all, gap: style.gap, end: rest.isMore ? AnyView(end(all)) : nil) { rows(all, .column("stretch"), .place, $0) } }
        else if across { Arrange(rule: .row, style: inner, beside: beside) { rows(all, .row(style.alignItems)); if all.contains(where: { $0.says.contains(.wide) }) { Sight() } } }
        else { Arrange(rule: .column, style: inner, wide: true) { rows(all, .column(style.alignItems)) } }
    }
    /// Ten before the last one what follows is asked for, so that it is there when somebody comes to it.
    @ViewBuilder private func rows(_ all: [Block], _ place: Within.Place, _ alone: Within.Alone? = nil, _ some: [Block]? = nil) -> some View {
        if rest.goesOn {
            let near = Set(all.suffix(10).map(\.id))
            ForEach(some ?? all) { one in
                row(place, alone, one)
                    .when(snaps) { $0.modifier(Beginning(id: one.id, across: block.it["direction"].text == "row", begins: begins)) }
                    .onAppear { rest.seen.insert(one.id); if near.contains(one.id) { rest.atEnd = true }; Task { await rest.ask(on: stage) } }
                    .onDisappear { rest.seen.remove(one.id) }
            }
        } else if snaps {
            ForEach(some ?? all) { one in
                let it = row(place, alone, one)
                // (Where it is asked for there, SwiftUI no longer tells the row what the block says of its own width. So it is said once more.)
                it.modifier(Beginning(id: one.id, across: block.it["direction"].text == "row", begins: begins)).layoutValue(key: Spot.self, value: it.spot)
            }
        }
        else { ForEach(some ?? all) { row(place, alone, $0) } }
    }
    /// And asked for again, as long as somebody is at the end and nobody answered.
    @ViewBuilder private func end(_ all: [Block]) -> some View {
        if rest.isMore {
            ProgressView().padding().task(id: all.count) {
                while !Task.isCancelled, rest.isMore {
                    rest.atEnd = true
                    if !(await rest.ask(on: stage)) { try? await Task.sleep(for: .seconds(3)) }
                }
            }
        }
    }
}

/// Where those in a scroll begin that stops at each. (SwiftUI's own `viewAligned` stops beside them: seen on iOS 27, with a layout of
/// ours and with its own stacks.)
@MainActor final class Begins: ScrollTargetBehavior {
    nonisolated static let around = "appd.scrolled"
    var at: [String: Double] = [:]

    nonisolated func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let across = context.axes.contains(.horizontal), wished = across ? target.rect.minX : target.rect.minY
        let last = max(0, across ? context.contentSize.width - context.containerSize.width : context.contentSize.height - context.containerSize.height)
        guard let to = MainActor.assumeIsolated({ Self.nearest(at.values.sorted(), to: wished, last: last) }) else { return }
        if across { target.rect.origin.x = to } else { target.rect.origin.y = to }
    }
    /// Of many, those are known that somebody came near to. The others begin as far from each other as these do. Those that begin past the
    /// end are all reached there.
    nonisolated static func nearest(_ begins: [Double], to wished: Double, last: Double) -> Double? {
        var all = begins
        let steps = zip(all, all.dropFirst()).map { $1 - $0 }.sorted(), apart = steps.isEmpty ? 0 : steps[steps.count / 2]
        if let known = all.last, wished > known, apart > 1 { let to = known + ((wished - known) / apart).rounded(.down) * apart; all += [to, to + apart] }
        return all.map { min($0, last) }.min { abs($0 - wished) < abs($1 - wished) }
    }
}
private struct Beginning: ViewModifier {
    let id: String, across: Bool, begins: Begins
    func body(content: Content) -> some View {
        content.onGeometryChange(for: Double.self) { [across] in let at = $0.frame(in: .named(Begins.around)); return across ? at.minX : at.minY } action: { begins.at[id] = $0 }
    }
}

/// A list that says there is more, with what came after it: the first part, which its component says with the screen, and
/// those that were asked for besides. When something changed, each part of which something is in sight is asked for again,
/// and the others when somebody comes to them. Which row is which goes by its `key`.
struct Parts {
    /// `ask`: what it was asked for with. `stale`: something changed since.
    private struct Part { var ask: JSON, blocks: [JSON], stale = false }
    private var first: [JSON] = [], parts: [Part] = []
    private(set) var more = JSON.null

    /// All of it, each once: the first that says so is right.
    var rows: [JSON] {
        var had = Set<String>()
        return (first + parts.flatMap(\.blocks)).filter { $0["key"].isNull || had.insert($0["key"].text).inserted }
    }
    var goesOn: Bool { !more.isNull || !parts.isEmpty }

    /// Its component says it anew. Where none of the rows that are here is among the first, the list begins anew too.
    mutating func begin(_ list: [JSON], more: JSON) {
        let there = Self.keys(list)
        guard !more.isNull, rows.contains(where: { there.contains($0["key"].text) }) else { (first, parts, self.more) = (list, [], more); return }
        if parts.isEmpty { self.more = more } else { follow(0, Self.left(of: first, in: list), ask: more) }
        first = list
    }
    /// The screen was read again.
    mutating func changed() { for at in parts.indices { parts[at].stale = true } }

    /// What to ask for next: again what is in sight, or what follows for somebody at the end.
    func wanted(seen: Set<String>, atEnd: Bool) -> (at: Int?, ask: JSON)? {
        if let at = parts.firstIndex(where: { $0.stale && !Self.keys($0.blocks).isDisjoint(with: seen) }) { return (at, parts[at].ask) }
        return atEnd && !more.isNull ? (nil, more) : nil
    }
    /// What was answered to that. Where it goes on somewhere else by now, it says nothing any more.
    mutating func came(_ said: [JSON], to asked: (at: Int?, ask: JSON)) {
        let blocks = said.flatMap { $0["blocks"].list }, next = said.first { !$0["more"].isNull }?["more"] ?? .null
        guard let at = asked.at else {
            if asked.ask == more { parts.append(Part(ask: asked.ask, blocks: blocks)); more = next }
            return
        }
        guard parts.indices.contains(at), parts[at].ask == asked.ask else { return }
        if next.isNull { parts.removeSubrange((at + 1)...) }
        if parts.indices.contains(at + 1) { follow(at + 1, Self.left(of: parts[at].blocks, in: blocks), ask: next) } else { more = next }
        (parts[at].blocks, parts[at].stale) = (blocks, false)
    }
    /// What stood at the end of the part before and is not in it any more is this one's, until that is asked for again.
    private mutating func follow(_ at: Int, _ left: [JSON], ask: JSON) {
        parts[at].blocks = left + parts[at].blocks
        if parts[at].ask != ask { (parts[at].ask, parts[at].stale) = (ask, true) }
    }
    private static func left(of was: [JSON], in now: [JSON]) -> [JSON] {
        let there = keys(now)
        return Array(was[((was.lastIndex { there.contains($0["key"].text) } ?? -1) + 1)...])
    }
    private static func keys(_ blocks: [JSON]) -> Set<String> { Set(blocks.filter { !$0["key"].isNull }.map { $0["key"].text }) }
}

/// The parts of a list on the screen: what is in sight of it, and what is asked for.
@MainActor @Observable private final class Rest {
    private var drawn = 0
    @ObservationIgnored private var parts = Parts()
    @ObservationIgnored private var block: Block?
    @ObservationIgnored private var all: [Block] = []
    @ObservationIgnored private var asking = false
    @ObservationIgnored private(set) var reads = 0
    @ObservationIgnored var seen: Set<String> = []
    @ObservationIgnored var atEnd = false
    var isMore: Bool { !parts.more.isNull }
    var goesOn: Bool { parts.goesOn }

    func after(_ list: Block, reads: Int) -> [Block] {
        _ = drawn
        if reads != self.reads { self.reads = reads; parts.changed() }
        guard list !== block else { return all }
        parts.begin(list.children.map(\.json), more: list.it["more"])
        block = list
        all = parts.goesOn ? Block.all(parts.rows, was: all + list.children) : list.children
        return all
    }

    /// Asks for what is wanted, one after the other. Whether somebody answered; false too while that is under way.
    @discardableResult func ask(on stage: Stage) async -> Bool {
        guard !asking else { return false }
        asking = true
        defer { asking = false }
        while let asked = parts.wanted(seen: seen, atEnd: atEnd) {
            // With no connection nothing comes. What is there stays, and is asked for again when something is heard of.
            guard let said = await stage.panel?.more(asked.ask) else { return false }
            if asked.at == nil { atEnd = false }
            parts.came(said, to: asked)
            let before = Set(all.map(ObjectIdentifier.init))
            all = Block.all(parts.rows, was: all)
            stage.begin(all.filter { !before.contains(ObjectIdentifier($0)) }, more: true)
            drawn += 1
        }
        return true
    }
}
