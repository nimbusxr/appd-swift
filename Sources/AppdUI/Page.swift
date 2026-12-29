import Appd
import AppdBlocks
import SwiftUI

/// An application's screens, as this device shows them; and where to type an address, while
/// nothing has said which application. The places somebody went to are the app's own: none is where the application
/// was opened.
public struct Page: View {
    let app: AppdApp
    let stack: Stack
    let design: Design
    /// It is light, however the device is set.
    let light: Bool
    @State private var forms = Forms()
    @State private var over = Over()
    @Environment(\.colorScheme) private var set

    public init(app: AppdApp, places: Binding<[Place]>, design: Design = Design(), light: Bool = true) {
        self.app = app
        self.design = design
        self.light = light
        stack = Stack(app: app, places: places)
    }

    public var body: some View {
        Group {
            if app.address == nil { Welcome { if app.open(address: $0) != nil { start() } } } else { ScreenView(stack: stack) }
        }
        .environment(app)
        .environment(forms)
        .environment(over)
        .environment(\.design, design)
        .environment(\.openPlace, OpenPlace { stack.open($0) })
        .foregroundStyle(Look.ink)
        .tint(Look.ink)
        .preferredColorScheme(light ? .light : nil)
        .onChange(of: Look.theme(app.shell), initial: true) { Palette.now.theme = $1 }
        .onChange(of: !light && set == .dark, initial: true) { Palette.now.dark = $1 }
        .onAppear { app.onGo = { stack.open($0) } }
        // One goes back here as everywhere on this device: with a finger from the side, or by VoiceOver's own gesture for it.
        .background { if stack.deep { FromTheSide { stack.back() }.accessibilityHidden(true) } }
        .accessibilityAction(.escape) { if stack.deep { stack.back() } }
        .onChange(of: app.who) { forms.somebodyElse(); over.scanning = nil; over.showing = nil }
        // The answer to the code that is shown was read.
        .onChange(of: app.slips) { over.showing = nil }
        .onOpenURL { link in
            // Another application has other screens, also where it is the same one opened anew.
            let top = app.address == nil ? nil : app.screen(app.home)
            guard let place = app.open(link: link) else { return }
            if app.screen(app.home) === top { stack.open(place) } else { start() }
        }
    }

    private func start() {
        stack.places = []
        forms = Forms()
        over = Over()
    }
}

/// A shell's screen: the brand and the ways in, and the panels in their slots. A narrow device
/// (a phone, a folding phone closed) has the ways in along the bottom and one column; a wide
/// one (the phone opened, a tablet) has them at the top and `side` beside `main`. A folding
/// phone has the ways in down its side, where the system's own apps have theirs; partly open,
/// `main` and `side` have a page each, and nothing to read is over the fold.
struct ScreenView: View {
    let stack: Stack
    @State private var room = Room()
    @State private var made = false
    /// The last screen that there was something of: it is drawn until the next one is there.
    @State private var last: Screen?
    @State private var stays = Stays()
    @Environment(AppdApp.self) private var app
    @Environment(Over.self) private var over
    @Environment(\.design) private var design

    private var here: Screen { stack.screen }
    private var screen: Screen { here.state == .opening ? last ?? here : here }

    private var wide: Bool { room.width >= 700 }
    private var margin: CGFloat { wide ? 24 : 16 }
    /// There is nothing on the screen itself, whatever is around it.
    private var bare: Bool { !screen.panels.contains { !["announce", "strip", "foot"].contains($0.slot) } }
    private var accent: Color { Palette.now("accent") }

    var body: some View {
        VStack(spacing: 0) {
            slot("announce")
            top
            Divider().overlay(Look.line)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("top")
                        slot("hero")
                        columns
                        slot("wide")
                        if screen.state == .away && bare {
                            VStack(spacing: 8) { Text(design.words.away).font(.title3.bold()).multilineTextAlignment(.center) }.frame(maxWidth: .infinity).padding(40)
                        } else if screen.state == .opening && screen.panels.isEmpty {
                            Opening()
                        } else if screen.state == .missing {
                            VStack(spacing: 8) { Text(design.words.missing).font(.title3.bold()); Text(design.words.missingMore).foregroundStyle(Look.soft) }.frame(maxWidth: .infinity).padding(40)
                        } else if bare {
                            Text(design.words.nothing).foregroundStyle(Look.soft).padding(24)
                        }
                        if !app.shell.brand.isEmpty { bottom }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .coordinateSpace(.named(Stays.page))
                    .onPreferenceChange(Standing.self) { now in MainActor.assumeIsolated { stays.placed(now, on: screen.id) } }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Stays.window)).minY } action: { stays.top = $0 }
                }
                .coordinateSpace(.named(Stays.window))
                // (What the phone keeps for itself at an edge is not in this. A share of less than this is a page that is scrolled too far, by more the further down it goes.)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stays.height = $0 }
                .onAppear { stays.scrolls = { reader.scrollTo("top", anchor: UnitPoint(x: 0, y: $0)) } }
                .onChange(of: here.id) { _, _ in reader.scrollTo("top", anchor: .top) }
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottom) { toast }
            // (The page goes on under it, and can be scrolled as much further.)
            .safeAreaInset(edge: .bottom, spacing: 0) { connection }
            if !wide && room.strip == 0 && !app.ways.isEmpty {
                Divider().overlay(Look.line)
                tabs
            }
        }
        .background(Look.paper)
        .modifier(Clock(announced: screen.panels.contains { $0.slot == "announce" }))
        .environment(\.accent, accent)
        .environment(\.wide, wide)
        .environment(\.room, room)
        .environment(\.made, made)
        .environment(\.here, here.place)
        .overlay(alignment: .trailing) { if room.strip > 0 { Strip(stack: stack).frame(width: room.strip).offset(x: room.strip).ignoresSafeArea() } }
        .background(GeometryReader { proxy in
            Color.clear.onChange(of: Room(proxy), initial: true) { _, now in room = now }
        })
        .sheet(item: Bindable(over).scanning) { ScanSheet(asked: $0) }
        .sheet(item: Bindable(over).showing) { ShowSheet(showing: $0) }
        .onChange(of: here.state == .opening ? nil : here.id, initial: true) { if here.state != .opening { last = here } }
        .task(id: here.id) { await here.show() }
    }

    // ---- the top: the brand, what the shell is being, the ways in -----------------------------

    private var top: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if stack.deep && room.strip == 0 {
                    Button { stack.back() } label: { Image(systemName: "chevron.left").font(.body.weight(.semibold)).frame(width: 30, height: 36) }
                        .accessibilityLabel("Back")
                }
                // (It is not known before the application answered for the first time.)
                if !app.shell.brand.isEmpty {
                    Button { stack.open(app.home) } label: {
                        HStack(spacing: 9) {
                            Mark(color: accent, brand: app.shell.brand, picture: app.shell.mark)
                            Text(app.shell.brand).font(.system(size: 22, weight: .bold)).tracking(-0.7).foregroundStyle(Look.ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.shell.brand)
                }
                if !app.mode.isEmpty {
                    Text(app.mode).font(.caption.weight(.semibold)).foregroundStyle(Look.good)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Look.tone("good").ground, in: Capsule())
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                if wide && room.strip == 0 { ForEach(app.ways) { WayButton(way: $0, stack: stack, stacked: false) } }
            }
            .padding(.horizontal, margin)
            .frame(height: wide ? 64 : 54)
            slot("strip")
        }
        .background(Look.paper)
    }

    /// What the device says about itself when it cannot reach the origin, or when something
    /// done while it could not was not applied afterwards. It is at the foot of the page, and nothing moves for it: what somebody
    /// is about to press stays where it is, and is still pressed where this has just come over it.
    @ViewBuilder private var connection: some View {
        let link = app.link, words: String? = link.down
            ? (link.waiting == 0 ? design.words.offline : design.words.offlineWaiting(link.waiting))
            : link.unapplied > 0 ? design.words.unapplied(link.unapplied) : nil
        if let words {
            let tone = Look.tone(link.down ? "warn" : "info")
            HStack(spacing: 8) {
                Image(systemName: link.down ? "wifi.slash" : "exclamationmark.circle").font(.footnote.weight(.semibold))
                Text(words).font(.footnote.weight(.medium)).lineLimit(2)
                Spacer(minLength: 0)
            }
            .foregroundStyle(tone.words)
            .padding(.horizontal, margin).padding(.vertical, 8)
            .background(tone.ground)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(words)
            .modifier(JustCame())
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(app.ways) { WayButton(way: $0, stack: stack, stacked: true).frame(maxWidth: .infinity) }
        }
        .padding(.top, 6)
        .background(Look.paper)
    }

    // ---- the slots -------------------------------------------------------------------------

    @ViewBuilder
    private var columns: some View {
        let main = screen.panels.filter { $0.slot == "main" }, side = screen.panels.filter { $0.slot == "side" }
        if wide && !main.isEmpty && !side.isEmpty {
            HStack(alignment: .top, spacing: room.fold?.gutter ?? 28) {
                stack(main).frame(width: room.fold.map { $0.from - margin })
                beside(side).frame(width: room.fold == nil ? min(max(room.width * 0.34, 300), 420) : nil)
            }
            .environment(\.room, nil)
            .padding(.horizontal, 24).padding(.top, 24)
        } else {
            VStack(alignment: .leading, spacing: 26) {
                if !main.isEmpty { stack(main) }
                if !side.isEmpty { beside(side) }
            }
            .padding(.horizontal, margin).padding(.top, main.isEmpty && side.isEmpty ? 0 : 18)
        }
    }

    /// A column of panels is as tall as its panels need. Side by side, two columns are both
    /// handed the height of the taller, and a column that shares a height out among its
    /// panels gives each an equal part of it first: a long text in one of them was then cut
    /// short to a line, with room left over under it.
    private func stack(_ panels: [Panel], gap: Double = 26, cards: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(panels) { PanelView(panel: $0, cards: cards) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// A screen that says how far its panels are apart has them in one column, and no card around each.
    private func beside(_ panels: [Panel]) -> some View { stack(panels, gap: screen.gap ?? 26, cards: screen.gap == nil) }

    @ViewBuilder
    private func slot(_ name: String) -> some View {
        let mine = screen.panels.filter { $0.slot == name }
        if !mine.isEmpty {
            switch name {
            case "announce":
                VStack(spacing: 2) { ForEach(mine) { PanelView(panel: $0) } }
                    .padding(.leading, margin).padding(.trailing, room.fold == nil ? margin : 0).padding(.vertical, 8)
                    .frame(maxWidth: room.fold.map { $0.from } ?? .infinity)
                    .frame(maxWidth: .infinity, alignment: room.fold == nil ? .center : .leading)
                    .background {
                        if room.strip > 0 { UnevenRoundedRectangle(bottomTrailingRadius: 14, style: .continuous).fill(Look.ink).ignoresSafeArea(.container, edges: [.top, .leading]) } else { Look.ink.ignoresSafeArea() }
                    }
            case "strip":
                // What runs past its end goes under the clock of a folding phone if it is not cut off.
                // (A row of links of this library has the margin in it. One that a component drew is given it here, and scrolls to the edge.)
                VStack(spacing: 0) { ForEach(mine) { panel in PanelView(panel: panel).padding(.horizontal, panel.pieces.contains { $0.has("blocks") } ? margin : 0) } }
                    .scrollClipDisabled()
                    .mask { if room.strip > 0 { Color.black } else { Color.black.ignoresSafeArea() } }
            case "hero":
                VStack(spacing: 14) { ForEach(mine) { PanelView(panel: $0) } }
                    .padding(.horizontal, wide ? 24 : 12).padding(.top, wide ? 20 : 12)
            default:
                VStack(alignment: .leading, spacing: 30) { ForEach(mine) { PanelView(panel: $0) } }
                    .padding(.horizontal, margin).padding(.top, 30)
            }
        }
    }

    // ---- the bottom: whose application it is, and what it is made of ---------------------------------

    private var bottom: some View {
        VStack(alignment: .leading, spacing: 14) {
            slot("foot")
            Divider().overlay(Look.line)
            VStack(alignment: .leading, spacing: 8) {
                (Text(app.shell.brand).fontWeight(.semibold) + Text(app.shell.tagline.isEmpty ? "" : "  \(app.shell.tagline)"))
                    .font(.footnote).foregroundStyle(Look.soft)
                if app.link.ready && !app.link.down { Text(design.words.ready).font(.footnote).foregroundStyle(Look.soft) }
                Button(made ? "Hide what this is made of" : "Show what this is made of") {
                    withAnimation(.snappy) { made.toggle() }
                }
                .font(.footnote.weight(.medium)).foregroundStyle(Look.ink).underline()
            }
            .padding(.horizontal, margin)
        }
        .padding(.top, 36).padding(.bottom, 28)
    }

    @ViewBuilder
    private var toast: some View {
        if let notice = app.notice, !design.words.of(notice).isEmpty {
            Text(design.words.of(notice))
                .font(.subheadline.weight(.medium)).foregroundStyle(notice.refused ? .white : Look.paper).multilineTextAlignment(.center)
                .padding(.horizontal, 18).padding(.vertical, 11)
                .background(notice.refused ? Look.signal : Look.ink, in: Capsule())
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                .padding(.horizontal, 20).padding(.bottom, wide ? 28 : 24)
                .frame(maxWidth: room.fold.map { room.width - $0.to } ?? .infinity)
                .frame(maxWidth: .infinity, alignment: room.fold == nil ? .center : .trailing)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
                .task(id: notice.at) {
                    // (That it takes a moment longer is so until it is answered.)
                    guard notice.what != .waiting else { return }
                    try? await Task.sleep(for: .seconds(notice.refused ? 5 : 2.6))
                    if !Task.isCancelled { app.told() }
                }
        }
    }
}

/// What somebody looks at stays where it is on the glass when a panel comes late, or goes, and when a row comes at the top of the list that they read: the page is
/// scrolled by as much. Of what is in view what is under the new panel keeps its place, and what is above it makes room, for the button that somebody is about
/// to press is further down than what they have read. At its top a page stays as it is.
@MainActor private final class Stays {
    nonisolated static let page = "page", window = "window"
    /// Where the page begins, from the top of what can be seen of it, and how much can be seen.
    var top: CGFloat = 0, height: CGFloat = 0
    /// Puts the beginning of the page at such a share of the window.
    var scrolls: (CGFloat) -> Void = { _ in }
    private var screen: Screen.ID?, places: [Standing.One] = []

    func placed(_ all: [Standing.One], on here: Screen.ID) {
        let before = here == screen ? places : []
        (screen, places) = (here, all)
        guard top < 0, height > 0, all != before else { return }
        let was = Standing.panels(before), now = Standing.panels(all)
        let seen = was.filter { now[$0.key] != nil && $0.value.maxY + top > 0 && $0.value.minY + top < height }.sorted { $0.value.minY < $1.value.minY }
        guard let first = seen.first else { return }
        // What changed above all of that, and what came or went between two of them. (Where there are two columns, one would move for the other.)
        var by = now[first.key]!.minY - first.value.minY
        if Set(seen.map(\.value.minX)).count == 1 {
            for (above, under) in zip(seen, seen.dropFirst()) { by += (now[under.key]!.minY - now[above.key]!.maxY) - (under.value.minY - above.value.maxY) }
        }
        // And in a panel that goes on above what is in view, what came above that which somebody reads there.
        if first.value.minY + top < 0 { by += Standing.moved(in: first.key, from: before, to: all, edge: -top) }
        if abs(by) >= 1 { scrolls(min(0, top - by) / height) }
    }
}

/// What has come over the page by itself lets a finger through at first: one that was on its way already is for what was there before.
/// Half a second is longer than a finger takes from where somebody looks to where they press.
private struct JustCame: ViewModifier {
    @State private var settled = false
    func body(content: Content) -> some View {
        content.allowsHitTesting(settled).task {
            try? await Task.sleep(for: .milliseconds(500))
            settled = true
        }
    }
}

/// The clock, and what else the phone says beside it, stands on what is announced, which is dark where the page is light.
/// (Before iOS 27, or built with Xcode 26, a page cannot say so, and it goes by the page.)
private struct Clock: ViewModifier {
    let announced: Bool
    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27, *) { content.toolbarColorScheme(announced ? (Palette.now.dark ? .light : .dark) : nil, for: .statusBar) } else { content }
        #else
        content
        #endif
    }
}

/// One way in: its icon and label, a count when its component gives one, and whose it is.
struct WayButton: View {
    let way: Way
    let stack: Stack
    /// Icon over label, as along the bottom of a phone; or side by side, as at the top.
    let stacked: Bool
    /// In a bar of its own down the side of a folding phone.
    var held = false
    @Environment(\.made) private var made

    var body: some View {
        let here = way.holds(stack.screen.place)
        Button { stack.open(way.to) } label: {
            VStack(spacing: 2) {
                if stacked {
                    VStack(spacing: 3) {
                        icon
                        Text(way.label).font(.system(size: 10.5, weight: here ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(width: held ? 54 : nil, height: held ? 54 : nil)
                    .background(here && held ? Look.ink.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 27, style: .continuous))
                } else {
                    HStack(spacing: way.badge.isEmpty ? 7 : 15) {
                        icon
                        Text(way.label).font(.subheadline.weight(here ? .semibold : .medium)).lineLimit(1)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(here ? Look.wash : .clear, in: Capsule())
                }
                if made { Made(words: way.team.isEmpty ? way.from : way.team) }
            }
            .foregroundStyle(here || !stacked || held ? Look.ink : Look.soft)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(way.name)
        .accessibilityAddTraits(here ? .isSelected : [])
    }

    private var icon: some View {
        Icon(way.icon).font(.system(size: stacked ? 21 : 17, weight: .regular))
            .frame(height: stacked ? 24 : 20)
            .overlay(alignment: .topTrailing) {
                if !way.badge.isEmpty {
                    Text(way.badge).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white).fixedSize()
                        .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                        .background(Look.signal, in: Capsule())
                        .offset(x: 11, y: -6)
                }
            }
    }
}

/// Whose a part is, shown when someone asks what the screen is made of.
struct Made: View {
    let words: String

    var body: some View {
        Text(words)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(Look.made)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Look.tone("info").ground, in: RoundedRectangle(cornerRadius: 5))
            .lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// Which component something in a panel is from, for whoever asks what the screen is made of.
struct By: View {
    let whose: String
    @Environment(\.made) private var made

    var body: some View {
        if made, !whose.isEmpty { Text("from \(whose)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Look.made) }
    }
}

/// A panel: its title where its slot has titles, whose it is when asked, and its pieces.
struct PanelView: View {
    let panel: Panel
    /// Beside `main` each has a card of its own.
    var cards = true
    @Environment(Forms.self) private var forms
    @Environment(\.made) private var made
    @Environment(\.wide) private var wide
    @Environment(\.room) private var room
    @Environment(\.design) private var design

    /// What is read along a line (a name and what it is) is on the first page of a screen partly
    /// open, where it would run over the fold; pictures and cards have both.
    private func page(_ piece: JSON) -> CGFloat? {
        guard let fold = room?.fold, !design.spread.contains(where: piece.has) else { return nil }
        return fold.from - 24
    }

    var body: some View {
        let plain = ["announce", "strip", "hero"].contains(panel.slot), card = cards && panel.slot == "side" && wide && !made
        // What is announced is a line of its own where a line has room for it.
        let line = panel.slot == "announce" && wide && !made
        let laid = line ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12)) : AnyLayout(VStackLayout(alignment: panel.slot == "announce" ? .center : .leading, spacing: plain ? 6 : 14))
        laid {
            if made {
                Made(words: "\(panel.team.isEmpty ? "" : "\(panel.team) team · ")\(panel.from)")
            }
            if !panel.title.isEmpty && !plain {
                Text(panel.title).font(.system(size: wide ? 24 : 21, weight: .bold)).tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
            }
            if panel.failed { Text(design.words.failed).foregroundStyle(Look.soft) }
            ForEach(Array(panel.pieces.enumerated()), id: \.offset) { _, piece in
                PieceView(piece: piece, panel: panel)
                    .frame(maxWidth: plain ? nil : page(piece), alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: panel.slot == "announce" && room?.fold == nil ? .center : .leading)
        .padding(made ? 8 : 0)
        .overlay {
            if made { RoundedRectangle(cornerRadius: 10).strokeBorder(Look.made.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])) }
        }
        .padding(card ? 20 : 0)
        .background {
            if card { RoundedRectangle(cornerRadius: 16).fill(Look.wash) }
        }
        .stands(as: panel.id, in: Stays.page)
        .environment(forms.of(panel))
    }
}

/// What a screen shows before its first answer: nothing for a moment, so that a quick one does
/// not flicker, then that it is on its way.
struct Opening: View {
    @State private var shown = false
    @Environment(\.design) private var design

    var body: some View {
        VStack(spacing: 12) {
            if shown {
                ProgressView()
                Text(design.words.opening).font(.subheadline).foregroundStyle(Look.soft)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .accessibilityElement(children: .combine)
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeIn(duration: 0.2)) { shown = true }
        }
    }
}

/// Asks which application to show, when no link said.
struct Welcome: View {
    let open: (String) -> Void
    @State private var address = ""
    @Environment(AppdApp.self) private var app
    @Environment(\.design) private var design

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open an application").font(.largeTitle.bold())
            Text("By its address, as a browser would.").foregroundStyle(.secondary)
            TextField("Screen address", text: $address)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Screen address")
            Button("Open") { open(address) }.buttonStyle(.borderedProminent)
            if let notice = app.notice { Text(design.words.of(notice)).foregroundStyle(Look.signal) }
            Spacer()
        }
        .padding(24)
        .background(Look.wash)
    }
}
