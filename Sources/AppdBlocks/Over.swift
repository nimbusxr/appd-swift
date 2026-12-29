import Appd
import SwiftUI

/// What lies over the whole screen: a sheet, a question. It takes no room where it is said, and what is behind it is out of reach.
struct Over: View {
    let block: Block, within: Within, around: Around
    /// Whether it is to be there. It goes when its `show` says so, and never by itself.
    let there: Bool
    @State private var up = false
    /// It comes and goes in as long as its block says.
    @State private var seen = false
    /// The page it belongs to is the one in sight. Another may come on top of that at any time, from a link say, and it does not lie over that one.
    @State private var here = true

    var body: some View {
        Color.clear.frame(width: 0, height: 0).layoutValue(key: Aside.self, value: true)
            #if os(iOS)
            .fullScreenCover(isPresented: Binding { up } set: { if !$0 { closes() } }) { whole.environment(\.standing, nil).presentationBackground(.clear) }
            .onChange(of: there && here, initial: true) { _, there in
                if there { Self.atOnce { up = true } }
                else if up { withAnimation(around.motion(block.motion)) { seen = false } completion: { if !(self.there && here) { Self.atOnce { up = false } } } }
            }
            .onAppear { here = true }.onDisappear { here = false }
            #endif
    }
    /// The device has a movement of its own for this, and what is dragged has another.
    private static func atOnce(_ change: () -> Void) {
        var at = Transaction()
        at.disablesAnimations = true
        withTransaction(at, change)
    }
    private func closes() { let close = Block.does(block.it["close"]); if !close.isNull { around.stage.press(close) } }

    private var whole: some View {
        GeometryReader { room in
            let rim = Rim(top: room.safeAreaInsets.top, bottom: room.safeAreaInsets.bottom), style = around.style(block, within), letters = within.letters.with(style, around.theme)
            ZStack {
                // Beside all that is in it: what only darkens the screen is no more than that.
                Color.clear.contentShape(.rect).onTapGesture { closes() }.accessibilityHidden(true)
                Arrange(rule: .layers, style: style, wide: true, tall: true, letters: letters.alignment) {
                    ForEach(block.children) { one in
                        let align = around.style(one, within).alignSelf ?? style.alignItems, ends = align == "stretch" || align == "end", begins = align == "stretch" || align == "start"
                        BlockView(block: one, within: Within(place: .layers(style.alignItems), letters: letters, over: true, rim: Rim(top: begins ? rim.top : 0, bottom: ends ? rim.bottom : 0)), around: around)
                            // What stands in the middle is in the middle of what is free.
                            .when(align == "center") { $0.padding(EdgeInsets(top: rim.top, leading: 0, bottom: rim.bottom, trailing: 0)) }
                            .allowsHitTesting(!one.children.isEmpty || one.says.contains(.touch) || !one.drag.isEmpty || ![.row, .column, .layers].contains(one.kind))
                    }
                }
            }
            .ignoresSafeArea()
        }
        .opacity(seen ? 1 : 0)
        .onAppear { withAnimation(around.motion(block.motion)) { seen = true } }
        .accessibilityElement(children: .contain).accessibilityLabel(block.label).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { closes() }
        #if os(iOS)
        .background { FromTheSide(does: closes).accessibilityHidden(true) }
        #endif
    }
}

/// It stands nowhere among the others, and there is no gap for it.
struct Aside: LayoutValueKey { static let defaultValue = false }

#if os(iOS)
/// A finger from the edge of the screen, with which one goes back everywhere on this device: here that closes what lies over the screen.
/// For an app that keeps the ways between its screens itself, and not in a `NavigationStack`:
/// `.background { FromTheSide { back() }.accessibilityHidden(true) }`.
public struct FromTheSide: UIViewRepresentable {
    private let does: () -> Void
    public init(does: @escaping () -> Void) { self.does = does }
    public func makeUIView(context: Context) -> Side { Side() }
    public func updateUIView(_ view: Side, context: Context) { view.does = does }

    public final class Side: UIView, UIGestureRecognizerDelegate {
        var does = {}
        private var fromRight: Bool { effectiveUserInterfaceLayoutDirection == .rightToLeft }

        public override func didMoveToWindow() {
            guard window != nil, let host = sequence(first: self as UIResponder, next: \.next).lazy.compactMap({ $0 as? UIViewController }).first?.view else { return }
            let finger = UIPanGestureRecognizer(target: self, action: #selector(came))
            finger.delegate = self
            host.addGestureRecognizer(finger)
        }
        @objc private func came(_ finger: UIPanGestureRecognizer) {
            if finger.state == .ended, (fromRight ? -1 : 1) * finger.translation(in: self).x > 60 { does() }
        }
        public func gestureRecognizer(_ finger: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let host = finger.view else { return false }
            let at = touch.location(in: host).x
            return (fromRight ? host.bounds.width - at : at) < 24
        }
        public override func gestureRecognizerShouldBegin(_ finger: UIGestureRecognizer) -> Bool {
            guard let finger = finger as? UIPanGestureRecognizer, finger.delegate === self else { return super.gestureRecognizerShouldBegin(finger) }
            let speed = finger.velocity(in: self)
            return abs(speed.x) > abs(speed.y) && (speed.x < 0) == fromRight
        }
        /// What is under it waits until it is known that nobody means to go back.
        public func gestureRecognizer(_ finger: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { true }
    }
}
#endif

/// Stays at the upper edge while what it is in is in sight, so far from it. SwiftUI does this on every frame by itself.
struct Sticky: ViewModifier {
    let top: Double
    /// What it is in is called that.
    nonisolated static let around = "appd.sticky"

    func body(content: Content) -> some View {
        content.visualEffect { [top] view, place in
            let at = place.frame(in: .scrollView(axis: .vertical)).minY, room = place.bounds(of: .named(Self.around))
            return view.offset(y: min(max(0, top - at), max(0, (room?.maxY ?? .infinity) - place.size.height)))
        }
        .zIndex(1)
    }
}
