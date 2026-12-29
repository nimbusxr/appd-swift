import Appd
import SwiftUI

/// The room a screen has, as the device says it: how wide it is, the strip a folding phone
/// keeps down one side for its clock and an app's bars, and where it folds.
struct Room: Equatable {
    /// What a page has, beside the strip.
    var width: CGFloat = 0
    /// How wide the strip is; none on a device whose bars are at the top and the bottom.
    var strip: CGFloat = 0
    /// Where the screen folds, while it is partly open: two pages, as an open book's.
    var fold: Fold?

    struct Fold: Equatable {
        let from: CGFloat, to: CGFloat
        /// The room between the two pages.
        var gutter: CGFloat { to - from }
    }

    init() {}

    init(_ proxy: GeometryProxy) {
        width = proxy.size.width
        // (Before Xcode 27.1 nothing is known of a phone that folds: an app that is built with an older one has none of this. It has the compiler
        // that 27.0 has, so what is asked for is the version of SwiftUI that came with it: 8.0.85, where 27.0 has 8.0.84.)
        #if canImport(SwiftUI, _version: 8.0.85)
        guard #available(iOS 27.1, *) else { return }
        // One side kept and not the other is the strip. A phone on its side keeps both, for its
        // corners and its camera.
        let kept = proxy.safeAreaInsets
        if kept.leading == 0, kept.trailing > 40 { strip = kept.trailing }
        // A fold down the screen parts it into pages side by side. One across it (the phone
        // turned) does not: a page that scrolls runs over it.
        if let bend = proxy.reservedRegions(kind: .division).first(where: { $0.isActive && $0.frame.height > $0.frame.width }) {
            fold = Fold(from: bend.frame.minX, to: bend.frame.maxX)
        }
        #endif
    }

    /// The columns that `count` cards are in, each at least so wide, and how wide the
    /// narrowest is. A folded screen has as many on each page, and the fold between them; another
    /// has no card alone on its last row, where one more column leaves none.
    func columns(_ count: Int, least: CGFloat, spacing: CGFloat, margin: CGFloat) -> (grid: [GridItem], card: CGFloat) {
        if let fold {
            let pages = [fold.from - margin, width - margin - fold.to]
            let small = pages.min()!
            let each = max(1, Int((small + spacing) / (min(least, 150) + spacing)))
            let cards = pages.map { ($0 - spacing * CGFloat(each - 1)) / CGFloat(each) }
            let grid = (0..<(2 * each)).map { GridItem(.fixed(cards[$0 / each]), spacing: $0 == each - 1 ? fold.gutter : spacing, alignment: .top) }
            return (grid, cards.min()!)
        }
        let all = width - 2 * margin
        var across = max(1, Int((all + spacing) / (least + spacing)))
        if across > 1, count > across, count % across == 1, (all - spacing * CGFloat(across)) / CGFloat(across + 1) >= least * 0.7 { across += 1 }
        return (Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: across), (all - spacing * CGFloat(across - 1)) / CGFloat(across))
    }
}

private struct RoomKey: EnvironmentKey { static let defaultValue: Room? = nil }
extension EnvironmentValues {
    /// The room of what runs the width of the screen; nothing for what is in a column of it.
    var room: Room? {
        get { self[RoomKey.self] }
        set { self[RoomKey.self] = newValue }
    }
}

/// What stands in the strip of a folding phone: the way back under its clock, and the ways in
/// at the bottom, by the thumb, as the system's own apps have theirs.
struct Strip: View {
    let stack: Stack
    @State private var free = CGRect.zero
    @State private var wide: CGFloat = 0

    /// The bars are under the clock, which is not quite in the middle of the strip.
    private var aside: CGFloat { free.width > 0 ? free.midX - wide / 2 : 0 }

    var body: some View {
        VStack(spacing: 0) {
            if stack.deep {
                Button { stack.back() } label: { Image(systemName: "chevron.left").font(.system(size: 19, weight: .medium)).frame(width: 52, height: 52).contentShape(Circle()) }
                    .buttonStyle(.plain).accessibilityLabel("Back")
                    .modifier(Raised(shape: Circle()))
            }
            Spacer(minLength: 12)
            if !stack.app.ways.isEmpty {
                VStack(spacing: 6) {
                    ForEach(stack.app.ways) { WayButton(way: $0, stack: stack, stacked: true, held: true) }
                }
                .padding(.vertical, 6).padding(.horizontal, 5)
                .modifier(Raised(shape: RoundedRectangle(cornerRadius: 32, style: .continuous)))
            }
        }
        .padding(.top, free.minY + 10).padding(.bottom, 20)
        .offset(x: aside)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GeometryReader { Clear(free: $free).onChange(of: $0.size.width, initial: true) { _, now in wide = now } })
    }

    /// Where the system lets a bar stand in the strip: under what it shows there itself, which
    /// grows and shrinks (its arrow, while the phone's place is being used).
    private struct Clear: UIViewRepresentable {
        @Binding var free: CGRect

        func makeUIView(context: Context) -> Asking { Asking() }
        func updateUIView(_ view: Asking, context: Context) { view.tell = { now in if now != free { free = now } } }

        final class Asking: UIView {
            var tell: (CGRect) -> Void = { _ in }
            private var guide: UILayoutGuide?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                #if canImport(SwiftUI, _version: 8.0.85)
                guard #available(iOS 27.1, *), guide == nil else { return }
                guide = layoutGuide(for: .bar(onEdge: NSDirectionalRectEdge.trailing, extent: 48))
                #endif
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                guard let found = guide?.layoutFrame, found.height > 0 else { return }
                DispatchQueue.main.async { [tell] in tell(found) }
            }
        }
    }

    /// A bar over a page: clear glass, where the system has it.
    private struct Raised<S: Shape>: ViewModifier {
        let shape: S

        func body(content: Content) -> some View {
            if #available(iOS 26.0, *) { content.glassEffect(.regular.interactive(), in: shape) } else { content.background(.regularMaterial, in: shape) }
        }
    }
}
