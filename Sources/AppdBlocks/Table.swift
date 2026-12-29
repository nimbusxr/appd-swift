import Appd
import SwiftUI

/// Rows whose cells stand in columns, each as wide as the widest thing in it. Only the rows in sight are drawn: a wider
/// one that comes into sight makes its column wider.
struct TableView: View {
    let block: Block, style: Style, letters: Letters, within: Within, around: Around
    @State private var known = Columns.Known()
    @State private var measures = Measures()

    var body: some View {
        let columns = Columns(said: block.it["columns"].list, known: known, gap: gap, measures: measures), header = block.it["header"].isTrue ? block.children.first : nil
        LazyVStack(alignment: .leading, spacing: style.gap, pinnedViews: .sectionHeaders) {
            Section { ForEach(header == nil ? block.children : Array(block.children.dropFirst())) { row($0, columns) } } header: {
                // What goes by under it is not seen through it.
                if let header { row(header, columns).when(!header.has("background")) { $0.background(around.theme.color("paper", dark: around.dark)) } }
            }
        }
        // (As in `Many`.)
        .environment(\.standing, nil)
        .onAppear { measures.tell = { known = $0 } }
        .onChange(of: block.children.map(\.id)) { _, now in measures.keep(Set(now)) }
    }
    /// Between two columns: what the first row has between its cells.
    private var gap: Double { block.children.first.map { around.style($0, within).gap } ?? 0 }

    private func row(_ row: Block, _ columns: Columns) -> some View {
        var within = within
        (within.place, within.letters, within.columns, within.alone) = (.column("stretch"), letters, columns, nil)
        return BlockView(block: row, within: within, around: around)
    }
}

/// The columns of a table, as far as they are known.
struct Columns: Equatable {
    /// How wide the widest thing in each is, and how much room a row has for all of them.
    struct Known: Equatable { var widest: [Double] = [], room = 0.0 }
    let widths: [Double], align: [String]
    /// Which of them there is room for: the one with the highest `rank` goes first, one without stays.
    let shown: [Int]
    let measures: Measures

    init(said: [JSON], known: Known, gap: Double, measures: Measures) {
        var shown = Array(said.indices), widest = known.widest + Array(repeating: 0, count: max(0, said.count - known.widest.count))
        let needs = { (shown: [Int]) in shown.reduce(gap * Double(max(0, shown.count - 1))) { $0 + widest[$1] } }
        while known.room > 0, needs(shown) > known.room + 0.5, let least = shown.filter({ said[$0]["rank"].number != nil }).max(by: { said[$0]["rank"].number! < said[$1]["rank"].number! }) { shown.removeAll { $0 == least } }
        if known.room > 0 { for (at, wide) in zip(shown, Self.shared(shown.map { widest[$0] }, in: known.room - gap * Double(max(0, shown.count - 1)))) { widest[at] = wide } }
        (self.shown, self.measures, widths, align) = (shown, measures, widest, said.map { $0["align"].text })
    }
    /// How wide each cell of one row is. Until the columns are known a row goes by its own: so it is as high at once as it will be.
    func widths(ofOneAlone own: [Double], in room: Double) -> [Double] {
        if widths.contains(where: { $0 > 0 }) { return shown.prefix(own.count).map { widths[$0] } }
        return Self.shared(own, in: room)
    }
    /// What is left is shared by all of them. What is missing is taken from the widest, so that a narrow one keeps what it has, as in a browser.
    static func shared(_ own: [Double], in room: Double) -> [Double] {
        let left = room - own.reduce(0, +)
        if left >= 0 { return own.map { $0 + left / Double(own.count) } }
        var rest = room, most = 0.0
        for (at, one) in own.sorted().enumerated() { most = max(0, rest) / Double(own.count - at); if one > most { break }; rest -= one }
        return own.map { min($0, most) }
    }
    static func == (a: Self, b: Self) -> Bool { a.widths == b.widths && a.align == b.align && a.shown == b.shown && a.measures === b.measures }
}

/// What the rows found out while they were laid out. It is told once they are, and not in the middle of it.
final class Measures: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [String: [Int: Double]] = [:], room = 0.0, told = Columns.Known(), telling = false
    @MainActor var tell: ((Columns.Known) -> Void)?

    func note(_ row: String, _ cells: [Int: Double], room: Double) {
        lock.withLock {
            rows[row, default: [:]].merge(cells) { $1 }
            if room.isFinite { self.room = room }
        }
        later()
    }
    func keep(_ ids: Set<String>) {
        lock.withLock { rows = rows.filter { ids.contains($0.key) } }
        later()
    }
    private func later() {
        guard lock.withLock({ defer { telling = true }; return !telling }) else { return }
        DispatchQueue.main.async { [self] in
            let now = lock.withLock { () -> Columns.Known? in
                telling = false
                let now = Columns.Known(widest: (0..<(rows.values.flatMap(\.keys).max() ?? -1) + 1).map { at in rows.values.compactMap { $0[at] }.max() ?? 0 }, room: room)
                defer { told = now }
                return now == told ? nil : now
            }
            if let now { tell?(now) }
        }
    }
}
