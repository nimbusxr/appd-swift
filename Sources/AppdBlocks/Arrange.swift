import Appd
import SwiftUI

/// What a block says of its place among the others around it.
struct Spot: LayoutValueKey, Equatable {
    static let defaultValue: Spot? = nil
    var flex: Double?, width: Double?, height: Double?, alignSelf: String?, justifySelf: String?, left: Double?, top: Double?, right: Double?, bottom: Double?
    /// How much of what it stands in, and what is around it besides.
    var share: Double?, margins: Double
    /// The least and the most it may be given of what is left, in a row and in a column.
    var across: ClosedRange<Double>, down: ClosedRange<Double>

    init(_ style: Style) {
        (flex, width, height, alignSelf, justifySelf) = (style.flex, style.width, style.height, style.alignSelf, style.justifySelf)
        (left, top, right, bottom) = (style.left, style.top, style.right, style.bottom)
        (share, margins) = (style.share, style.margin.leading + style.margin.trailing)
        let range = { (least: Double?, most: Double?, margins: Double) in let least = max(0, (least ?? 0) + margins); return least...max(least, (most ?? .infinity) + margins) }
        across = range(style.minWidth, style.maxWidth, style.margin.leading + style.margin.trailing)
        down = range(style.minHeight, style.maxHeight, style.margin.top + style.margin.bottom)
    }
    /// How wide it is in so much room, where it says that as a share.
    func wide(in room: CGFloat) -> CGFloat? { share.map { min(max(room * $0 + margins, across.lowerBound), across.upperBound) } }
    /// It is somewhere by itself, and nothing around it is larger for it.
    var free: Bool { left != nil || top != nil || right != nil || bottom != nil }
}

/// The box of a block and how what is in it is placed: CSS's flexbox, and its grid. SwiftUI's stacks know no share of what
/// is left, no space that is put between, and nobody in them is as tall as the tallest.
struct Arrange: Layout {
    /// So many columns, or where `minColumn` is said as many as fit, each at least that wide, but no fewer than so many. A number that is none counts as not said.
    struct Grid: Equatable {
        let fewest: Int, least: Double?
        init(_ grid: JSON) {
            fewest = grid["columns"].number.map { max(1, Int($0)) } ?? 1
            least = grid["minColumn"].number.flatMap { $0 > 0 ? $0 : nil }
        }
        func beside(in room: Double, gap: Double) -> Int { max(fewest, least.map { Int((room + gap) / ($0 + gap)) } ?? 1) }
    }
    enum Rule: Equatable {
        case row, column, layers
        case grid(Grid)
        /// One beside the other, in the columns of a table.
        case cells(Columns, row: String)
        /// One thing, which has a size of its own, or this one.
        case one(natural: CGSize?)
    }
    let rule: Rule, style: Style
    /// As wide, or as tall, as the block around it lets it be.
    var wide = false, tall = false
    /// Where its letters are.
    var letters: TextAlignment = .leading
    /// It is around what scrolls.
    var scrolls = false
    /// Of a row that scrolls: the padding on both sides of it.
    var beside: CGFloat = 0

    /// What a share is a share of: the room there is; in a row that scrolls, what is in sight of it (`Sight`); or nothing, where it is only asked how
    /// wide it would like to be. CSS has it so too, and else a row would be wider for what is as wide as the row.
    enum Whole: Hashable { case room, sight(CGFloat), nothing }
    private func whole(_ all: Subviews, _ proposal: ProposedViewSize) -> Whole {
        guard rule == .row, let sight = all.first(where: { $0[Sight.Key.self] }) else { return .room }
        return proposal.height == .infinity ? .nothing : .sight(max(0, sight.sizeThatFits(.unspecified).width - beside))
    }

    typealias Cache = [Key: Placed]
    struct Key: Hashable { let width: CGFloat, height: CGFloat?, whole: Whole }
    struct Placed { var frames: [CGRect] = [], size = CGSize.zero }

    func makeCache(subviews: Subviews) -> Cache { [:] }

    private var inset: EdgeInsets {
        let line = style.borderWidth, by = style.padding
        return EdgeInsets(top: by.top + line, leading: by.leading + line, bottom: by.bottom + line, trailing: by.trailing + line)
    }
    private func between(_ value: CGFloat, _ least: Double?, _ most: Double?) -> CGFloat { max(min(value, most ?? .infinity), least ?? 0) }
    private static func finite(_ value: CGFloat?) -> CGFloat? { value.flatMap { $0.isFinite ? $0 : nil } }

    /// Without those that lie over the screen: they stand nowhere here.
    private func among(_ all: Subviews) -> Subviews { all.contains { $0[Aside.self] } ? all[all.indices.filter { !all[$0][Aside.self] }] : all }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let whole = whole(subviews, proposal), subviews = among(subviews)
        let room = Self.finite(proposal.width), inset = inset, x = inset.leading + inset.trailing, y = inset.top + inset.bottom
        var width = style.width.map { CGFloat($0) } ?? (wide ? room : nil), height = style.height.map { CGFloat($0) } ?? (tall ? Self.finite(proposal.height) : nil)
        // What is drawn has a shape of its own: one side says the other.
        var ratio = style.aspectRatio.map { CGFloat($0) }
        if ratio == nil, case .one(let natural?) = rule, natural.height > 0, (width == nil) != (height == nil) { ratio = natural.width / natural.height }
        if let ratio { if let width, height == nil { height = width / ratio } else if let height, width == nil { width = height * ratio } }
        let across = width.map { between($0, style.minWidth, style.maxWidth) } ?? between(min(natural(subviews, whole) + x, room ?? .infinity), style.minWidth, style.maxWidth)
        if let ratio, style.height == nil, !tall { height = across / ratio }
        let down = height ?? place(subviews, in: CGSize(width: max(0, across - x), height: 0), tall: nil, whole, &cache).size.height + y
        return CGSize(width: across, height: between(down, style.minHeight, style.maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let all = subviews, subviews = among(all)
        if all.count != subviews.count { for one in all where one[Aside.self] { one.place(at: bounds.origin, proposal: .zero) } }
        let inset = inset, room = CGSize(width: max(0, bounds.width - inset.leading - inset.trailing), height: max(0, bounds.height - inset.top - inset.bottom))
        let placed = place(subviews, in: room, tall: room.height, whole(all, proposal), &cache)
        for (view, frame) in zip(subviews, placed.frames) {
            // What is placed by an edge goes by the edge of the box, not by the padding in it.
            let free = rule == .layers && view[Spot.self]?.free == true
            view.place(at: CGPoint(x: bounds.minX + frame.minX + (free ? 0 : inset.leading), y: bounds.minY + frame.minY + (free ? 0 : inset.top)), proposal: ProposedViewSize(frame.size))
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGFloat? {
        let whole = whole(subviews, proposal), subviews = among(subviews)
        guard guide == .firstTextBaseline, let first = subviews.first else { return nil }
        let room = CGSize(width: max(0, bounds.width - inset.leading - inset.trailing), height: max(0, bounds.height - inset.top - inset.bottom))
        guard let frame = place(subviews, in: room, tall: room.height, whole, &cache).frames.first else { return nil }
        return inset.top + frame.minY + first.dimensions(in: ProposedViewSize(frame.size))[.firstTextBaseline]
    }

    /// How wide what is in it would be if there were all the room in the world.
    private func natural(_ views: Subviews, _ whole: Whole) -> CGFloat {
        // (To what scrolls, so high says that it is only asked: see `whole`.)
        let asked = ProposedViewSize(width: nil, height: scrolls ? .infinity : nil), sight: CGFloat? = if case .sight(let sight) = whole { sight } else { nil }
        let gaps = style.gap * Double(max(0, views.count - 1)), wide = { (view: LayoutSubview) -> CGFloat in sight.flatMap { view[Spot.self]?.wide(in: $0) } ?? view.sizeThatFits(asked).width }
        switch rule {
        case .row: return views.reduce(gaps) { $0 + wide($1) }
        case .cells(let columns, _): return columns.shown.reduce(gaps) { $0 + columns.widths[$1] }
        case .column: return views.map(wide).max() ?? 0
        case .layers: return views.filter { $0[Spot.self]?.free != true }.map(wide).max() ?? 0
        case .grid(let grid): return ((grid.least ?? views.map(wide).max() ?? 0) + style.gap) * Double(grid.fewest) - style.gap
        case .one(let natural): return natural?.width ?? views.first.map(wide) ?? 0
        }
    }

    /// Where each of them is. `tall`: how tall it is altogether, once that is known.
    private func place(_ views: Subviews, in room: CGSize, tall: CGFloat?, _ whole: Whole, _ cache: inout Cache) -> Placed {
        let key = Key(width: room.width, height: tall, whole: whole)
        if let known = cache[key] { return known }
        let placed = switch rule {
        case .row: row(views, room.width, tall, whole)
        case .cells(let columns, let id): cells(views, room.width, tall, columns, id)
        case .column: column(views, room.width, tall)
        case .layers: layers(views, room.width, tall)
        case .grid(let one): grid(views, room.width, one.beside(in: room.width, gap: style.gap))
        case .one(let natural): one(views, room.width, tall, natural)
        }
        cache[key] = placed
        return placed
    }

    // ---- one beside the other -----------------------------------------------------------------

    private func row(_ views: Subviews, _ width: CGFloat, _ tall: CGFloat?, _ whole: Whole) -> Placed {
        let spots = views.map { $0[Spot.self] }, whole: CGFloat? = switch whole { case .room: width; case .sight(let sight): sight; case .nothing: nil }
        // (Its types are written out: the compiler of Xcode 26 does not find them in reasonable time.)
        var widths: [CGFloat] = zip(views, spots).map { (view: LayoutSubview, spot: Spot?) -> CGFloat in
            if let spot, spot.flex != nil { return spot.across.lowerBound }
            return whole.flatMap { (room: CGFloat) -> CGFloat? in spot?.wide(in: room) } ?? view.sizeThatFits(.unspecified).width
        }
        var lines: [Range<Int>] = [views.indices]
        if style.wraps {
            var first = 0, used: CGFloat = 0
            lines = []
            for (at, one) in widths.enumerated() {
                if at > first, used + style.gap + one > width + 0.5 { lines.append(first..<at); (first, used) = (at, one) } else { used += (at > first ? style.gap : 0) + one }
            }
            lines.append(first..<widths.count)
        }
        var placed = Placed(frames: Array(repeating: .zero, count: views.count), size: CGSize(width: width, height: 0))
        for line in lines {
            let left = width - line.reduce(style.gap * Double(max(0, line.count - 1))) { $0 + widths[$1] }, sharing = line.filter { spots[$0]?.flex != nil }
            if !sharing.isEmpty, left > 0 {
                for (at, one) in zip(sharing, Self.shared(left + sharing.reduce(0) { $0 + widths[$1] }, sharing.map { (spots[$0]!.flex!, spots[$0]!.across) })) { widths[at] = one }
            } else if left < -0.5 {
                // Too wide: whoever has no width of its own gives way, as much as it has.
                let giving = line.filter { spots[$0]?.width == nil }, have = giving.reduce(0) { $0 + widths[$1] }
                if have > 0 { for at in giving { widths[at] = max(0, widths[at] * (1 + left / have)) } }
            }
            let sizes = line.map { views[$0].dimensions(in: ProposedViewSize(width: widths[$0], height: nil)) }
            let around = lines.count == 1 && tall != nil ? tall! : sizes.map(\.height).max() ?? 0
            let base = line.indices.map { sizes[$0 - line.lowerBound][.firstTextBaseline] }.max() ?? 0
            var (x, apart) = justified(width - line.reduce(0) { $0 + widths[$1] }, line.count)
            for at in line {
                let size = sizes[at - line.lowerBound], align = spots[at]?.alignSelf ?? style.alignItems, height = align == "stretch" ? around : size.height
                let y = align == "baseline" ? base - size[.firstTextBaseline] : Self.offset(align, around - height)
                placed.frames[at] = CGRect(x: x, y: placed.size.height + y, width: widths[at], height: height)
                x += widths[at] + apart
            }
            placed.size.height += around + (line.upperBound < views.count ? style.gap : 0)
        }
        return placed
    }

    private func cells(_ views: Subviews, _ width: CGFloat, _ tall: CGFloat?, _ columns: Columns, _ id: String) -> Placed {
        let cells = Array(zip(views, columns.shown)), own = cells.map { Double($0.0.sizeThatFits(.unspecified).width) }
        columns.measures.note(id, zip(cells, own).reduce(into: [Int: Double]()) { $0[$1.0.1] = $1.1 }, room: width)
        let widths = columns.widths(ofOneAlone: own, in: width - style.gap * Double(max(0, own.count - 1)))
        let sizes = zip(cells, widths).map { $0.0.dimensions(in: ProposedViewSize(width: $0.0[Spot.self]?.wide(in: $1) ?? $1, height: nil)) }
        let tallest = sizes.map(\.height).max() ?? 0, base = sizes.map { $0[.firstTextBaseline] }.max() ?? 0, around = tall ?? tallest
        var placed = Placed(size: CGSize(width: width, height: around)), x: CGFloat = 0
        for (((view, at), size), wide) in zip(zip(cells, sizes), widths) {
            let align = view[Spot.self]?.alignSelf ?? style.alignCells, height = align == "stretch" ? around : size.height
            let y = align == "baseline" ? base - size[.firstTextBaseline] : Self.offset(align, around - height)
            placed.frames.append(CGRect(x: x + Self.offset(columns.align[at], wide - size.width), y: y, width: size.width, height: height))
            x += wide + style.gap
        }
        return placed
    }

    private func column(_ views: Subviews, _ width: CGFloat, _ tall: CGFloat?) -> Placed {
        let spots = views.map { $0[Spot.self] }
        var sizes = zip(views, spots).map { $0.sizeThatFits(ProposedViewSize(width: $1?.wide(in: width) ?? width, height: nil)) }
        let sharing = spots.indices.filter { spots[$0]?.flex != nil }
        if let tall, !sharing.isEmpty {
            let left = tall - style.gap * Double(max(0, views.count - 1)) - zip(sizes, spots).reduce(0) { $0 + ($1.1?.flex == nil ? $1.0.height : 0) }
            for (at, one) in zip(sharing, Self.shared(left, sharing.map { (spots[$0]!.flex!, spots[$0]!.down) })) { sizes[at].height = one }
        }
        let used = sizes.reduce(0) { $0 + $1.height }
        var (y, apart) = tall.map { justified($0 - used, views.count) } ?? (0, style.gap), placed = Placed(size: CGSize(width: width, height: 0))
        for (size, spot) in zip(sizes, spots) {
            placed.frames.append(CGRect(origin: CGPoint(x: Self.offset(spot?.alignSelf ?? style.alignItems, width - size.width), y: y), size: size))
            y += size.height + apart
        }
        placed.size.height = used + style.gap * Double(max(0, views.count - 1))
        return placed
    }

    /// What there is, shared out by `flex`. Who may not have so little, or so much, has what it may, and the others share the
    /// rest: as CSS has it, first those of the two that are more out.
    static func shared(_ there: Double, _ who: [(flex: Double, may: ClosedRange<Double>)]) -> [Double] {
        var given = who.map(\.may.lowerBound), open = Array(who.indices), left = there
        while !open.isEmpty {
            let shares = open.reduce(0) { $0 + who[$1].flex }
            let wished = open.map { shares > 0 ? max(0, left) * who[$0].flex / shares : 0 }, held = zip(open, wished).map { min(max($1, who[$0].may.lowerBound), who[$0].may.upperBound) }
            let over = zip(held, wished).reduce(0) { $0 + $1.0 - $1.1 }
            let done = Set(open.indices.filter { over == 0 || (over > 0 ? held[$0] > wished[$0] : held[$0] < wished[$0]) })
            for at in done { given[open[at]] = held[at]; left -= held[at] }
            open = open.indices.filter { !done.contains($0) }.map { open[$0] }
        }
        return given
    }

    /// Where the first of them is, and how far apart they are. `left`: what they leave of the room without any gap.
    private func justified(_ left: CGFloat, _ count: Int) -> (CGFloat, CGFloat) {
        let gaps = style.gap * Double(max(0, count - 1)), free = max(0, left - gaps)
        return switch style.justifyContent {
        case "center": ((left - gaps) / 2, style.gap)
        case "end": (left - gaps, style.gap)
        case "space-between" where count > 1: (0, style.gap + free / CGFloat(count - 1))
        case "space-around" where count > 0: (free / CGFloat(count) / 2, style.gap + free / CGFloat(count))
        case "space-evenly": (free / CGFloat(count + 1), style.gap + free / CGFloat(count + 1))
        default: (0, style.gap)
        }
    }
    private static func offset(_ align: String?, _ left: CGFloat) -> CGFloat {
        switch align { case "center": left / 2; case "end": left; default: 0 }
    }

    // ---- one over the other, in columns, or alone ---------------------------------------------

    private func layers(_ views: Subviews, _ width: CGFloat, _ tall: CGFloat?) -> Placed {
        let inset = inset
        let sizes = views.map { view in
            let spot = view[Spot.self], over = spot?.free == true ? width + inset.leading + inset.trailing : width
            return view.sizeThatFits(ProposedViewSize(width: spot?.wide(in: over) ?? over - (spot?.left ?? 0) - (spot?.right ?? 0), height: nil))
        }
        let height = tall ?? zip(views, sizes).filter { $0.0[Spot.self]?.free != true }.map(\.1.height).max() ?? 0
        let frames = zip(views, sizes).map { view, size -> CGRect in
            guard let spot = view[Spot.self] else { return CGRect(origin: .zero, size: size) }
            guard spot.free else {
                let align = spot.alignSelf ?? style.alignItems, tall = spot.height == nil && align == "stretch" ? height : size.height
                return CGRect(x: Self.offset(spot.justifySelf, width - size.width), y: Self.offset(align, height - tall), width: size.width, height: tall)
            }
            let over = CGSize(width: width + inset.leading + inset.trailing, height: height + inset.top + inset.bottom)
            var frame = CGRect(origin: CGPoint(x: spot.left ?? 0, y: spot.top ?? 0), size: size)
            if spot.left == nil { frame.origin.x = spot.right.map { over.width - $0 - size.width } ?? Self.offset(spot.justifySelf, over.width - size.width) }
            if let top = spot.top, let bottom = spot.bottom { frame.size.height = max(0, over.height - top - bottom) }
            else if spot.top == nil { frame.origin.y = spot.bottom.map { over.height - $0 - size.height } ?? Self.offset(spot.alignSelf, over.height - size.height) }
            return frame
        }
        return Placed(frames: frames, size: CGSize(width: width, height: height))
    }

    private func grid(_ views: Subviews, _ width: CGFloat, _ columns: Int) -> Placed {
        let one = max(0, (width - style.gap * Double(columns - 1)) / CGFloat(columns))
        var placed = Placed(size: CGSize(width: width, height: 0))
        for first in stride(from: 0, to: views.count, by: columns) {
            let line = first..<min(first + columns, views.count), wide = { (at: Int) -> CGFloat in views[at][Spot.self]?.wide(in: one) ?? one }
            let height = line.map { views[$0].sizeThatFits(ProposedViewSize(width: wide($0), height: nil)).height }.max() ?? 0
            if first > 0 { placed.size.height += style.gap }
            for at in line { placed.frames.append(CGRect(x: CGFloat(at - first) * (one + style.gap), y: placed.size.height, width: wide(at), height: height)) }
            placed.size.height += height
        }
        return placed
    }

    private func one(_ views: Subviews, _ width: CGFloat, _ tall: CGFloat?, _ natural: CGSize?) -> Placed {
        guard let view = views.first else { return Placed(size: CGSize(width: width, height: 0)) }
        if let natural { return Placed(frames: [CGRect(x: 0, y: 0, width: width, height: tall ?? natural.height)], size: CGSize(width: width, height: natural.height)) }
        var size = view.sizeThatFits(ProposedViewSize(width: width, height: tall))
        if let tall, size.height < tall { size.height = view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let x = letters == .leading ? 0 : (width - size.width) / (letters == .center ? 2 : 1)
        return Placed(frames: [CGRect(origin: CGPoint(x: x, y: 0), size: size)], size: CGSize(width: width, height: size.height))
    }
}

/// As wide as what is in sight of the row around it that scrolls. It takes no room there, and says it to those that are a share of that.
struct Sight: View {
    struct Key: LayoutValueKey { static let defaultValue = false }
    var body: some View { Color.clear.frame(height: 0).containerRelativeFrame(.horizontal).layoutValue(key: Key.self, value: true).layoutValue(key: Aside.self, value: true) }
}

/// For one in a stack of SwiftUI's that says its width as a share: it is offered all of its place there.
struct Alone: ViewModifier {
    let spot: Spot, within: Within.Alone

    func body(content: Content) -> some View {
        switch within {
        case .place: Part(spot: spot) { content }
        case .sight(let padding):
            if spot.share == nil { content } else { content.containerRelativeFrame(.horizontal, alignment: .topLeading) { sight, _ in spot.wide(in: max(0, sight - padding)) ?? sight } }
        }
    }
    private struct Part: Layout {
        let spot: Spot

        private func offered(_ all: ProposedViewSize) -> ProposedViewSize { ProposedViewSize(width: all.width.map { $0.isFinite ? spot.wide(in: $0) ?? $0 : $0 }, height: all.height) }
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { subviews.first?.sizeThatFits(offered(proposal)) ?? .zero }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: bounds.origin, proposal: offered(proposal)) }
    }
}
