import Appd
import SwiftUI

/// One block: whether it is there, what can be done with it, and where it is among the others.
struct BlockView: View {
    let block: Block, within: Within, around: Around

    var body: some View {
        if block.kind == .over { Over(block: block, within: within, around: around, there: block.show.map { around.holds($0, block, within) } ?? true) }
        else if block.show != nil || block.explains != nil || block.agreed != nil {
            let there = (block.show.map { around.holds($0, block, within) } ?? true) && (block.explains.map { around.stage.refusal($0) != nil } ?? true) && (block.agreed.map { around.stage.panel?.handed($0).agrees != nil } ?? true)
            Group { if there { placed.transition(.opacity) } }.animation(around.motion(block.motion), value: there)
        } else { placed }
    }

    @ViewBuilder private var placed: some View {
        if case .piece(let name) = block.kind, around.stage.pieces[name] == nil || around.stage.gone.pieces.contains(name) { fallback }
        else if block.kind == .unknown { fallback }
        else {
            let style = around.style(block, within)
            followed(style)
                // (What stays at the edge, and what is in it, says nothing of where the page is.)
                .when(block.sticky) { $0.environment(\.standing, nil) }
                .when(block.isKeyed && !block.sticky) { $0.modifier(Stood(mark: block.mark)) }
                .when(block.says.contains(.margin)) { $0.padding(style.margin) }
                .when(block.sticky) { $0.modifier(Sticky(top: style.top ?? 0)) }
                .when(block.says.contains(.zIndex)) { $0.zIndex(style.zIndex) }
                .when(within.alone != nil && block.says.contains(.wide)) { $0.modifier(Alone(spot: Spot(style), within: within.alone ?? .place)) }
                .layoutValue(key: Spot.self, value: Spot(style))
        }
    }
    /// What it says to whatever it stands in.
    var spot: Spot { Spot(around.style(block, within)) }
    /// What can be dragged, and what goes along with that.
    @ViewBuilder private func followed(_ style: Style) -> some View {
        if block.drag.isEmpty && block.follow.isEmpty { named(style) }
        else {
            named(style)
                .when(!block.drag.isEmpty) { $0.background { Grip(block: block, stage: around.stage, padding: style.padding) }.modifier(Stops(block: block, stage: around.stage)) }
                .when(!block.follow.isEmpty) { $0.modifier(Following(block: block, style: style, within: within, around: around)) }
        }
    }
    /// What is cut off is not there for whoever hears the screen either. (From iOS 18 on: `hushed`.)
    @ViewBuilder private func named(_ style: Style) -> some View {
        if #available(iOS 18, macOS 15, *) { touched.when(!within.cuts.isEmpty && block.isNamed) { $0.modifier(Named(cuts: within.cuts, moved: block.follow.isEmpty ? style.move : .zero)) } } else { touched }
    }
    @ViewBuilder private var fallback: some View { if let other = block.fallback { BlockView(block: other, within: within, around: around) } }

    @ViewBuilder private var touched: some View {
        switch within.told {
        case nil: done(within)
        // (Its room is kept. Only kept from whoever hears the screen, it would still be a button there for what looks for one by its name.)
        case .words: if block.actsItself { done(within).hidden() } else { done(within) }
        case .doing: if block.actsItself { done(within.telling(nil)) } else { done(within).when(!block.acts) { $0.accessibilityHidden(true) } }
        }
    }
    @ViewBuilder private func done(_ within: Within) -> some View {
        if block.says.contains(.hover) { Hovered(block: block, within: within, around: around) }
        else if block.says.contains(.touch) { Touched(block: block, within: within, around: around) }
        else { Drawn(block: block, within: within, around: around) }
    }
}

/// Not named while all of it is cut off by a box around it: nobody sees it, and there is nothing to scroll that would bring it. As soon as
/// some of it comes in, it is named again.
private struct Named: ViewModifier {
    let cuts: [ObjectIdentifier], moved: CGSize
    @State private var gone = false

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Bool.self) { [cuts, moved] here in
            let it = CGRect(origin: CGPoint(x: moved.width, y: moved.height), size: here.size)
            return !it.isEmpty && cuts.contains { here.bounds(of: .named($0)).map { it.maxX <= $0.minX || it.minX >= $0.maxX || it.maxY <= $0.minY || it.minY >= $0.maxY } ?? false }
        } action: { gone = $0 }.hushed(gone)
    }
}

extension View {
    /// Whether it is kept from whoever hears the screen, with all that is in it. (`accessibilityHidden(false)` names what something in it
    /// keeps from them, and until iOS 18 there is nothing else to say.)
    @ViewBuilder func hushed(_ so: Bool) -> some View {
        if #available(iOS 18, macOS 15, *) { accessibilityHidden(true, isEnabled: so) } else { accessibilityHidden(so) }
    }
}

/// Knows whether something points at it.
private struct Hovered: View {
    let block: Block, within: Within, around: Around
    @State private var hovered = false

    var body: some View {
        var within = within
        within.hovered = hovered || within.hovered
        return Touched(block: block, within: within, around: around).onHover { hovered = $0 }
    }
}

/// What can be done with it: what has a press is a button, with all that a button has on this device.
private struct Touched: View {
    let block: Block, within: Within, around: Around
    /// It was held, and letting go of it is no press.
    @State private var held = false

    var body: some View {
        let hold = block.hold, stage = around.stage
        pressed
            .when(!hold.isNull) {
                $0.simultaneousGesture(LongPressGesture().onEnded { _ in held = true; stage.hold(block) })
                    .when(!block.hasOthers) { $0.accessibilityAction(named: Text(verbatim: hold["label"].text)) { stage.hold(block) } }
            }
            .when(block.hasOthers) { $0.accessibilityRepresentation { WithOthers(block: block, within: within, around: around) } }
    }
    @ViewBuilder private var pressed: some View {
        if block.press.isNull || block.name != nil { Drawn(block: block, within: within, around: around) }
        else {
            let stage = around.stage, press = block.press
            Button { if held { held = false } else { stage.press(press) } } label: { Color.clear }
                .buttonStyle(Pressed(block: block, within: within, around: around, sending: stage.isSending(press)))
                .disabled(press["disabled"].isTrue)
                .accessibilityAddTraits(stage.traits(press))
        }
    }
}

/// A button with others in it, for whoever hears the screen: first it, by its name or by its words, and then each of those. SwiftUI makes one of
/// all that is in a button, and nobody would get at them. Nothing of this is seen, and it is made only while somebody listens.
///
/// The two are kept together, or being first would put it before all else that is on the screen: an iPhone, unlike a Mac, goes by where things are,
/// and comes to what is in it before it. Its place is all of the button, also where only another one is.
private struct WithOthers: View {
    let block: Block, within: Within, around: Around

    var body: some View {
        let stage = around.stage, press = block.press, hold = block.hold
        ZStack(alignment: .topLeading) {
            Drawn(block: block, within: within.telling(.words), around: around).accessibilityElement(children: .combine).contentShape(.accessibility, .rect)
                .accessibilityAddTraits(.isButton).accessibilityAddTraits(stage.traits(press)).accessibilityAction { stage.press(press) }
                .when(!hold.isNull) { $0.accessibilityAction(named: Text(verbatim: hold["label"].text)) { stage.hold(block) } }
                .disabled(press["disabled"].isTrue).accessibilitySortPriority(1)
            Drawn(block: block, within: within.telling(.doing), around: around)
        }.accessibilityElement(children: .contain)
    }
}
extension Stage {
    fileprivate func traits(_ press: JSON) -> AccessibilityTraits { press["to"].place != nil ? .isLink : isChosen(press) ? .isSelected : [] }
}
extension Within {
    fileprivate func telling(_ what: Told?) -> Within { var it = self; it.told = what; return it }
}

/// How a button looks is the block's to say, pressed or not.
private struct Pressed: ButtonStyle {
    let block: Block, within: Within, around: Around, sending: Bool

    func makeBody(configuration: Configuration) -> some View {
        var within = within
        (within.pressed, within.sending, within.disabled) = (configuration.isPressed, sending, block.press["disabled"].isTrue)
        return Drawn(block: block, within: within, around: around).contentShape(.rect)
    }
}

/// The block itself: its box, what is in it, and how it looks.
///
/// Whether a block has a border, say, is a condition around the view so far, and holds that view's type twice. Several in a row double
/// it each time, and then Swift takes longer to make the types than to draw the screen. So what is in the box is a view of its own, and
/// how it looks is in steps with few conditions in each, which only those blocks have that say something of it.
struct Drawn: View {
    let block: Block, within: Within, around: Around

    var body: some View {
        let style = around.style(block, within), letters = within.letters.with(style, around.theme)
        Arrange(rule: rule(style), style: block.kind == .scroll ? style.bare : style, wide: within.isWide(block, style), tall: within.isTall(block, style), letters: letters.alignment, scrolls: block.kind == .scroll) { Inner(block: block, within: within, around: around) }
            .when(!block.says.isDisjoint(with: .paint)) { $0.modifier(Painted(block: block, style: style, over: within.over, around: around)) }
            .when(!block.says.isDisjoint(with: .motion)) { $0.modifier(Moved(block: block, style: style, around: around)) }
            // (What a button is called says the first of the two, `WithOthers`.)
            .when(block.says.contains(.heard) && !(within.told == .doing && block.hasOthers)) { $0.modifier(Heard(block: block)) }
            .when(block.says.contains(.sticks)) { $0.coordinateSpace(.named(Sticky.around)) }
    }

    private func rule(_ style: Style) -> Arrange.Rule {
        switch block.kind {
        case .row: within.columns.map { .cells($0, row: block.id) } ?? .row
        case .column: block.isLong(style) ? .one(natural: nil) : .column
        case .layers: .layers
        case .grid: block.isLong(style) ? .one(natural: nil) : .grid(Arrange.Grid(block.it))
        case .path: .one(natural: block.drawing?.box.size)
        default: .one(natural: nil)
        }
    }
}

/// A grid of which only what is in sight is made. How many columns it has goes by how wide it is, and until that is known by how wide the panel is.
private struct LongGrid<Cells: View>: View {
    let grid: Arrange.Grid, gap: Double, room: Double
    @ViewBuilder let cells: Cells
    @State private var wide: Double?

    var body: some View {
        let one = GridItem(.flexible(minimum: 0), spacing: gap, alignment: .topLeading)
        LazyVGrid(columns: Array(repeating: one, count: grid.beside(in: wide ?? room, gap: gap)), alignment: .leading, spacing: gap) { cells }.environment(\.standing, nil)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { wide = $0 }
    }
}

/// What is in its box.
private struct Inner: View {
    let block: Block, within: Within, around: Around

    var body: some View {
        let style = around.style(block, within), letters = within.letters.with(style, around.theme), within = cutting
        switch block.kind {
        case .row: if let columns = within.columns { cells(columns, style, letters) } else { children(.row(style.alignItems), letters) }
        case .table: TableView(block: block, style: style, letters: letters, within: within, around: around)
        case .column: if block.isLong(style) { Many(all: block.children, gap: style.gap) { children(.column("stretch"), letters, alone: .place, $0) } } else { children(.column(style.alignItems), letters) }
        case .layers: children(.layers(style.alignItems), letters)
        case .grid:
            if block.isLong(style) {
                LongGrid(grid: Arrange.Grid(block.it), gap: style.gap, room: around.stage.width.now ?? 0) { children(.grid, letters, alone: .place) }
            } else { children(.grid, letters) }
        case .scroll: Scroll(block: block, style: style, stage: around.stage) { [within] place, alone, one in
            var within = within
            (within.place, within.letters, within.alone) = (place, letters, alone)
            // (As high as what is in it, it scrolls nothing.)
            within.scroll = block.it["direction"].text == "row" ? .horizontal : style.isAsHighAsItsContent ? nil : .vertical
            return BlockView(block: one, within: within, around: around)
        }
        case .text: Words(it: block.it, style: style, letters: letters, around: around)
        case .path: if let drawing = block.drawing { PathView(drawing: drawing, it: block.it, style: style, around: around) }
        case .image: Picture(it: block.it, media: around.stage.media)
        case .input: Typed(block: block, letters: letters, around: around)
        case .toggle, .slider, .choice: Chosen(block: block, around: around)
        case .piece(let name): if let view = around.stage.pieces[name] { AnyView(Self.made(view, Piece(name: name, block: block, letters: letters, within: within, around: around))) }
        case .over, .unknown: EmptyView()
        }
    }
    /// What it cuts off is gone. What it only scrolls away can be scrolled back, and stays named.
    private var cutting: Within {
        var within = within
        if block.kind == .scroll { within.cuts = [] } else if block.has("overflow") { within.cuts.append(ObjectIdentifier(block)) }
        return within
    }
    private static func made<Own: PieceView>(_ view: Own.Type, _ piece: Piece) -> any View { view.init(piece) }
    private func children(_ place: Within.Place, _ letters: Letters, alone: Within.Alone? = nil, _ some: [Block]? = nil) -> some View {
        var within = cutting
        (within.place, within.letters, within.alone) = (place, letters, alone)
        guard within.rim != Rim() else { return ForEach(some ?? block.children) { [within] in BlockView(block: $0, within: within, around: around) } }
        let rim = around.block(block, takes: within) ? Rim() : within.rim, first = block.children.first, last = block.children.last
        return ForEach(some ?? block.children) { [within] one in BlockView(block: one, within: within.handing(rim, to: one, first: one === first, last: one === last), around: around) }
    }
    /// The cells of a row of a table, without those that there is no room for.
    private func cells(_ columns: Columns, _ style: Style, _ letters: Letters) -> some View {
        var within = cutting
        (within.place, within.columns, within.alone) = (.row(style.alignCells), nil, nil)
        return ForEach(columns.shown.filter(block.children.indices.contains), id: \.self) { [within] at in
            var one = within
            one.letters = letters
            if letters.align.isEmpty { one.letters.align = columns.align[at] }
            return BlockView(block: block.children[at], within: one, around: around)
        }
    }
}

extension View {
    /// Only by what never changes for a block: it would become another view. Not many of them in a row (`Drawn`).
    @ViewBuilder func when(_ so: Bool, _ change: (Self) -> some View) -> some View { if so { change(self) } else { self } }
}

/// What is behind it and around it.
private struct Painted: ViewModifier {
    let block: Block, style: Style, over: Bool, around: Around

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: style.radius, style: .circular)
        content
            .when(style.clips || block.kind == .image || !block.piece.isEmpty) { $0.clipShape(shape).coordinateSpace(.named(ObjectIdentifier(block))) }
            .when(block.says.contains(.ground)) { $0.background { Ground(style: style, shape: shape, around: around).allowsHitTesting(over) } }
            .when(block.says.contains(.border)) { $0.overlay { shape.strokeBorder(style.borderColor?.color(around) ?? .clear, lineWidth: style.borderWidth).allowsHitTesting(false) } }
    }
}

/// How much of it is seen, how it is turned, and how long a change of it takes.
private struct Moved: ViewModifier {
    let block: Block, style: Style, around: Around
    /// What goes along with a number is not its style's to say.
    private func follows(_ word: Follower.Word) -> Bool { block.follow.contains { $0.word == word } }
    /// What is seen to change.
    private struct Moves: Equatable { let style: Style, from: JSON, to: JSON }

    func body(content: Content) -> some View {
        content
            // All of it together: what is behind another in it does not shine through that.
            .when(block.says.contains(.opacity)) { $0.modifier(Seen(block: block, opacity: follows(.opacity) ? 1 : style.opacity)) }
            .when(block.says.contains(.turned)) { $0.scaleEffect(follows(.scale) ? 1 : style.scale).rotationEffect(.degrees(follows(.rotate) ? 0 : style.rotate)).offset(block.follow.isEmpty ? style.move : .zero) }
            .when(block.motion != nil) { $0.animation(around.motion(block.motion), value: Moves(style: style, from: block.it["from"], to: block.it["to"])) }
    }
}

/// `line`: how tall each line is altogether, if somebody said it, for letters of that size. As in CSS, what that is more than the letters have by
/// themselves (1.193 of their size, with the system's own) is above them and below, in halves, and so is what it is less.
private struct Apart: ViewModifier {
    let line: Double?, size: Double
    @ViewBuilder func body(content: Content) -> some View {
        if let line {
            let more = line - 1.193 * size
            if #available(iOS 26, macOS 26, *) {
                // SwiftUI has the letters stand their size below the top of a line, however tall it is, where they reach up 0.952 of that by themselves.
                let lower = more / 2 - 0.048 * size
                content.lineHeight(.exact(points: line)).fixedSize(horizontal: false, vertical: true).padding(.top, lower).padding(.bottom, -lower)
            }
            // Before, they cannot be closer than they are by themselves.
            else { content.lineSpacing(max(0, more)).fixedSize(horizontal: false, vertical: true).padding(.vertical, max(0, more) / 2) }
        } else { content.fixedSize(horizontal: false, vertical: true) }
    }
}

/// What somebody hears who does not see it.
private struct Heard: ViewModifier {
    let block: Block
    @ViewBuilder func body(content: Content) -> some View {
        switch block.role {
        case _ where block.isMute: content.accessibilityHidden(true)
        case "heading": content.accessibilityAddTraits(.isHeader).when(!block.label.isEmpty) { $0.accessibilityLabel(block.label) }
        case "button": content.accessibilityAddTraits(.isButton).when(!block.label.isEmpty) { $0.accessibilityLabel(block.label) }
        case "image": content.accessibilityElement(children: .ignore).accessibilityLabel(block.label).accessibilityAddTraits(.isImage)
        default:
            // Something in it can be pressed or typed, as it may be in a piece: whoever hears the screen is told where they are, and gets at each of these.
            if !block.label.isEmpty, block.press.isNull, block.hold.isNull, !block.piece.isEmpty || block.children.contains(where: \.acts) { content.accessibilityElement(children: .contain).accessibilityLabel(block.label) }
            else if !block.label.isEmpty { content.when(!block.children.isEmpty) { $0.accessibilityElement(children: .ignore) }.accessibilityLabel(block.label) }
            else { content }
        }
    }
}

/// What is behind a block.
private struct Ground: View {
    let style: Style, shape: RoundedRectangle, around: Around

    var body: some View {
        ZStack {
            if let shadow = style.shadow {
                // Around the block and never under it, whatever can be seen through: as CSS has it.
                let far = shadow.blur * 2 + max(abs(shadow.x), abs(shadow.y))
                shape.fill(.black.shadow(.drop(color: shadow.color?.color(around) ?? .clear, radius: shadow.blur / 2, x: shadow.x, y: shadow.y)))
                    .mask { Rectangle().padding(-far).overlay { shape.blendMode(.destinationOut) }.compositingGroup() }
            }
            shape.fill(style.background?.color(around) ?? .clear)
            if let gradient = style.gradient {
                GeometryReader { room in
                    let (from, to) = Self.ends(gradient.angle, room.size)
                    // Mixed as on the web, and not as the eye would have it.
                    shape.fill(.linearGradient(Gradient(colors: gradient.colors.map { $0.color(around) }).colorSpace(.device), startPoint: from, endPoint: to))
                }
            }
        }
    }
    /// As CSS has it: 0 is upwards, 90 to the right, and the first and the last colour are just in the corners.
    private static func ends(_ angle: Double, _ size: CGSize) -> (UnitPoint, UnitPoint) {
        let turn = angle * .pi / 180, x = sin(turn), y = -cos(turn), half = (abs(size.width * x) + abs(size.height * y)) / 2
        let dx = size.width > 0 ? x * half / size.width : 0, dy = size.height > 0 ? y * half / size.height : 0
        return (UnitPoint(x: 0.5 - dx, y: 0.5 - dy), UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
    }
}

/// Letters, in one way or in several.
struct Words: View {
    let it: JSON, style: Style, letters: Letters, around: Around

    var body: some View {
        // "3 min ago" goes on counting, from minute to minute.
        let counts = ([it] + it["spans"].list).first { $0["format"].text == "relative" }, size = letters.size * around.grow.of(letters.size)
        Group { if let counts { TimelineView(.periodic(from: time(counts), by: 60)) { _ in text } } else { text } }
            .when(it["selectable"].isTrue) { $0.textSelection(.enabled) }
            .font(letters.font(around))
            .tracking(letters.spacing)
            .foregroundStyle(letters.color.color(around))
            .underline(style.decoration == "underline")
            .strikethrough(style.decoration == "line-through")
            .multilineTextAlignment(letters.alignment)
            .lineLimit(it["lines"].number.map { Int($0) })
            .modifier(Apart(line: letters.height.map { $0 * size }, size: size))
    }
    private var text: Text { it["spans"].isNull ? Text(verbatim: words(it)) : Text(spans) }

    /// What is said, what somebody chose, why an input was refused; or a number or a time, as the person reads them.
    private func words(_ it: JSON) -> String {
        let format = it["format"].text
        if !it["$value"].isNull { return around.stage.entries.value(it["$value"].text).text }
        if !it["$refusal"].isNull { return around.stage.refusal(it["$refusal"].text) ?? "" }
        if !it["$agreed"].isNull { return around.stage.panel?.handed(it["$agreed"].text).agrees ?? "" }
        if let number = it["number"].number {
            let currency = it["currency"].text, short = format == "compact"
            if !currency.isEmpty {
                if short, #available(iOS 18, macOS 15, *) { return number.formatted(.currency(code: currency).notation(.compactName)) }
                return number.formatted(.currency(code: currency))
            }
            return short ? number.formatted(.number.notation(.compactName)) : number.formatted()
        }
        if !it["date"].isNull { return Self.day(it["date"].text, briefly: format == "day") }
        guard !it["time"].isNull else { return it["value"].text }
        let time = time(it)
        switch format {
        case "time": return time.formatted(date: .omitted, time: .shortened)
        case "date": return time.formatted(date: .abbreviated, time: .omitted)
        case "day": return Self.briefly(time, in: .current)
        // Whole minutes: less than one is "now".
        case "relative": return Self.ago(time.timeIntervalSinceNow)
        default: return time.formatted(date: .abbreviated, time: .shortened)
        }
    }
    private func time(_ it: JSON) -> Date { Date(timeIntervalSince1970: (it["time"].number ?? 0) / 1000) }
    /// A day is the same day everywhere: no time zone has a part in it.
    static func day(_ said: String, briefly: Bool = false, now: Date = .now, at here: TimeZone = .current) -> String {
        guard said.count == 10, let day = try? Date(said, strategy: Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()) else { return "" }
        return briefly ? Self.briefly(day, in: .gmt, now: now, at: here) : day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }
    /// A day with its year only where that is not this year, which is the year where the reader is (the cases: sdk/schemas/days.json).
    static func briefly(_ day: Date, in zone: TimeZone, now: Date = .now, at here: TimeZone = .current) -> String {
        func year(_ time: Date, _ zone: TimeZone) -> Int { var calendar = Calendar.current; calendar.timeZone = zone; return calendar.component(.year, from: time) }
        let brief = Date.FormatStyle(timeZone: zone).month(.abbreviated).day()
        return day.formatted(year(day, zone) == year(now, here) ? brief : brief.year())
    }
    /// In whole ones of the largest that fits, as on the web.
    private static func ago(_ seconds: Double) -> String {
        let units: [(Calendar.Component, Double)] = [(.year, 31_557_600), (.month, 2_629_800), (.day, 86400), (.hour, 3600), (.minute, 60)]
        let (unit, long) = units.first { abs(seconds) >= $0.1 } ?? (.second, 60)
        var parts = DateComponents()
        parts.setValue(Int(seconds / long), for: unit)
        let words = RelativeDateTimeFormatter()
        (words.dateTimeStyle, words.unitsStyle) = (.named, .short)
        return words.localizedString(from: parts)
    }
    private var spans: AttributedString {
        it["spans"].list.reduce(into: AttributedString()) { all, span in
            let style = Style(span["style"]), letters = letters.with(style, around.theme)
            var one = AttributedString(words(span))
            one.font = letters.font(around)
            one.foregroundColor = letters.color.color(around)
            one.kern = letters.spacing
            if style.decoration == "underline" { one.underlineStyle = .single }
            if style.decoration == "line-through" { one.strikethroughStyle = .single }
            if let ground = style.background { one.backgroundColor = ground.color(around) }
            all += one
        }
    }
}

/// What a path encloses, and its line.
private struct PathView: View {
    let drawing: Drawing, it: JSON, style: Style, around: Around

    var body: some View {
        let fit = it["fit"].text, from = it["from"].number ?? 0, to = it["to"].number ?? 1
        ZStack {
            if let fill = style.fill { Line(drawing: drawing, fit: fit, from: from, to: to).fill(fill.color(around)) }
            if let stroke = style.stroke { Line(drawing: drawing, fit: fit, width: style.strokeWidth, cap: style.cap, from: from, to: to).fill(stroke.color(around)) }
        }
        // Its box is a window, as in SVG.
        .clipped()
    }
}

/// A picture, from where the application keeps its own or from anywhere.
private struct Picture: View {
    let it: JSON, media: String

    var body: some View {
        let source = it["source"].text, fit = it["fit"].text
        Photo(URL(string: source.contains(":") ? source : "\(media)/\(source)-1280.webp"), comes: .easeOut(duration: 0.2)) { image in
            if let image {
                // Where nothing says how tall it is, it is as tall as the picture is for its width.
                image.resizable().aspectRatio(contentMode: .fit).hidden().frame(maxWidth: .infinity, maxHeight: .infinity).overlay {
                    // One that fills its box is larger than it: what is cut off must not be touched in place of what is beside it.
                    image.resizable().when(fit != "fill") { $0.aspectRatio(contentMode: fit == "contain" ? .fit : .fill) }.allowsHitTesting(false)
                }
            } else { Color.clear }
        }
    }
}
