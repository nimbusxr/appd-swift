import Appd
import SwiftUI

// What of a finger, a scroll and a frame only the device knows. (A Mac runs our tests only: nothing is dragged there.)
#if canImport(UIKit)
import UIKit

/// Tells how far a finger drags the block that this is behind. SwiftUI's own drags do not say to the page around them that it is theirs, or
/// that it is not: a swiped row in a page that scrolls is one or the other, as everywhere on this device.
struct Grip: UIViewRepresentable {
    let block: Block, stage: Stage, padding: EdgeInsets

    func makeUIView(context: Context) -> Hold { Hold() }
    func updateUIView(_ view: Hold, context: Context) { view.says(block, stage, padding) }
    static func dismantleUIView(_ view: Hold, coordinator: ()) { view.ends() }

    final class Hold: UIView, UIGestureRecognizerDelegate {
        private lazy var pan = Pan(target: self, action: #selector(moved))
        private var block: Block?, stage: Stage?, padding = EdgeInsets()
        /// What was on its way when a finger came down on it, and where what the finger has hold of was.
        private var caught = false, began: [String: Double] = [:]

        func says(_ block: Block, _ stage: Stage, _ padding: EdgeInsets) {
            for one in self.block?.drag ?? [] where !block.drag.contains(where: { $0.name == one.name }) { stage.motion.ends(one.name) }
            (self.block, self.stage, self.padding) = (block, stage, padding)
            isUserInteractionEnabled = false
            for one in block.drag { stage.motion.begins(one) { [weak self] in self?.unit(one) ?? 1 } }
        }
        func ends() { for one in block?.drag ?? [] { stage?.motion.ends(one.name) }; pan.view?.removeGestureRecognizer(pan) }

        /// The view of the whole screen, or of what lies over it, is told of all touches in it.
        override func didMoveToWindow() {
            pan.view?.removeGestureRecognizer(pan)
            guard window != nil else { return }
            (pan.delegate, pan.hold, pan.maximumNumberOfTouches) = (self, self, 1)
            var next: UIResponder? = self
            while let one = next, !(one is UIViewController) { next = one.next }
            ((next as? UIViewController)?.view ?? window)?.addGestureRecognizer(pan)
        }
        /// How many points one of its number is. Where it goes to the finger, the block's padding is beside the way.
        private func unit(_ says: Dragged) -> Double {
            guard says.ofSize else { return 1 }
            let size = says.across ? bounds.width - (says.jump ? padding.leading + padding.trailing : 0) : bounds.height - (says.jump ? padding.top + padding.bottom : 0)
            return size > 0 ? size : 300
        }
        private func under(_ says: Dragged, _ finger: UIGestureRecognizer) -> Double {
            let at = finger.location(in: self)
            return (says.across ? at.x - padding.leading : at.y - padding.top) / unit(says)
        }

        func gestureRecognizer(_ one: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // What is typed in, and a slider, have their own way with a finger.
            one === pan && bounds.contains(touch.location(in: self)) && !(touch.view is UIControl) && !(touch.view is any UITextInput)
        }
        override func gestureRecognizerShouldBegin(_ one: UIGestureRecognizer) -> Bool {
            guard one === pan, let block, let host = pan.view else { return super.gestureRecognizerShouldBegin(one) }
            // (Asked for how far it moved, it leaves out what it took to be sure, and may say that this is nothing.)
            let at = pan.location(in: host), across = abs(at.x - pan.down.x) > abs(at.y - pan.down.y)
            guard block.drag.contains(where: { $0.across == across }) else { return false }
            // Something in it that scrolls the same way scrolls.
            let first = host.hitTest(pan.location(in: host), with: nil)
            for case let scroll as UIScrollView in sequence(first: first, next: { $0?.superview }) where !isDescendant(of: scroll) {
                if across ? scroll.contentSize.width > scroll.bounds.width : scroll.contentSize.height > scroll.bounds.height { return false }
            }
            // And something in it that can be dragged the same way is dragged.
            return !(host.gestureRecognizers ?? []).contains { other in
                guard let other = other as? Pan, other !== pan, let hold = other.hold, let inner = hold.block, inner.drag.contains(where: { $0.across == across }) else { return false }
                return hold.bounds.contains(other.location(in: hold)) && other.numberOfTouches > 0 && block.holds(inner)
            }
        }
        /// The page around it waits until it is known that this finger is not ours.
        func gestureRecognizer(_ one: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            one === pan && (other.view as? UIScrollView)?.panGestureRecognizer === other
        }

        @objc private func moved() {
            guard let block, let stage, let host = pan.view else { return }
            let motion = stage.motion
            switch pan.state {
            case .began:
                // Without the way that it took to be sure, or what is dragged would jump by it.
                pan.setTranslation(.zero, in: host)
                for one in block.drag { began[one.name] = motion.takes(one.name) }
                fallthrough
            case .changed:
                let by = pan.translation(in: host)
                for one in block.drag { motion.moves(one, to: one.jump ? under(one, pan) : (began[one.name] ?? 0) + (one.across ? by.x : by.y) / unit(one)) }
            case .ended:
                let speed = pan.velocity(in: host)
                for one in block.drag { motion.rests(one, speed: (one.across ? speed.x : speed.y) / 1000 / unit(one)) }
            case .cancelled: for one in block.drag { motion.rests(one, back: true) }
            default: break
            }
        }
        /// A finger came down on it. What was on its way stays under it.
        fileprivate func touched() { caught = block?.drag.map { stage?.motion.stops($0.name) ?? false }.contains(true) ?? false }
        /// And went up without having moved: what goes to a finger goes there, and what was on its way goes on.
        fileprivate func let_go(_ up: Bool) {
            guard let block, let stage else { return }
            let jumps = up && block.drag.contains(where: \.jump)
            if caught || jumps { for one in block.drag { stage.motion.rests(one, at: jumps && one.jump ? one.within(under(one, pan)) : nil) } }
            caught = false
        }
    }
    /// A drag that hears of a finger as soon as it is down, too.
    fileprivate final class Pan: UIPanGestureRecognizer {
        weak var hold: Hold?
        /// Where in the whole view the finger came down.
        private(set) var down = CGPoint.zero
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { super.touchesBegan(touches, with: event); if numberOfTouches == 1 { down = location(in: view); hold?.touched() } }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { if state == .possible { hold?.let_go(true) }; super.touchesEnded(touches, with: event) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { if state == .possible { hold?.let_go(false) }; super.touchesCancelled(touches, with: event) }
    }
}

/// Tells how far what this is in was scrolled, under that name, and scrolls it.
struct Scrolled: UIViewRepresentable {
    let name: String
    /// To the side; and counted in pages, or of all there is to scroll, and not in points.
    var across = false, pages = false, ofAll = false
    /// How much of it is in sight: with another one there is more to scroll, or less.
    var room = 0.0
    let stage: Stage

    func makeUIView(context: Context) -> Mark { Mark() }
    func updateUIView(_ view: Mark, context: Context) { if view.says?.name != name { view.ends() }; view.says = self; view.begins() }
    static func dismantleUIView(_ view: Mark, coordinator: ()) { view.ends() }

    final class Mark: UIView {
        fileprivate var says: Scrolled?
        private var watched: [NSKeyValueObservation] = []
        private weak var scroll: UIScrollView?

        override func didMoveToWindow() { if window != nil { begins() } }
        fileprivate func begins() {
            isUserInteractionEnabled = false
            guard let says, window != nil else { return }
            guard watched.isEmpty else { if says.ofAll, let scroll { tells(scroll) }; return }
            guard let scroll = sequence(first: superview, next: { $0?.superview }).lazy.compactMap({ $0 as? UIScrollView }).first else { return }
            self.scroll = scroll
            watched = [scroll.observe(\.contentOffset, options: .initial) { [weak self] scroll, _ in MainActor.assumeIsolated { self?.tells(scroll) } }]
            if says.ofAll { watched.append(scroll.observe(\.contentSize) { [weak self] scroll, _ in MainActor.assumeIsolated { self?.tells(scroll) } }) }
            says.stage.motion.begins(says.name) { [weak scroll, weak self] to in
                guard let scroll, let self else { return }
                let inset = scroll.adjustedContentInset, to = to * self.unit(scroll)
                let at = says.across ? CGPoint(x: min(to, scroll.contentSize.width + inset.right + inset.left - scroll.bounds.width) - inset.left, y: scroll.contentOffset.y)
                    : CGPoint(x: scroll.contentOffset.x, y: min(to, scroll.contentSize.height + inset.top + inset.bottom - scroll.bounds.height) - inset.top)
                scroll.setContentOffset(at, animated: !says.stage.motion.still)
            }
        }
        /// How many points one of its number is.
        private func unit(_ scroll: UIScrollView) -> Double {
            guard let says, says.pages || says.ofAll else { return 1 }
            let inset = scroll.adjustedContentInset, room = says.across ? scroll.bounds.width : scroll.bounds.height
            return says.ofAll ? max(0, (says.across ? scroll.contentSize.width + inset.left + inset.right : scroll.contentSize.height + inset.top + inset.bottom) - room) : max(1, room)
        }
        /// No scroll says less than nothing, where it is pulled past its beginning either.
        private func tells(_ scroll: UIScrollView) {
            guard let says else { return }
            let at = says.across ? scroll.contentOffset.x + scroll.adjustedContentInset.left : scroll.contentOffset.y + scroll.adjustedContentInset.top
            let unit = unit(scroll)
            if says.ofAll { says.stage.motion.scrolled(says.name, unit < 1 ? nil : unit - at < 0.5 ? 1 : max(0, at) / unit) } else { says.stage.motion.scrolled(says.name, max(0, at) / unit) }
        }
        func ends() { watched = []; if let says { says.stage.motion.ends(says.name) } }
    }
}

/// Every frame, as long as something is on its way.
@MainActor final class Frames: NSObject {
    private let step: (Double) -> Bool
    private var link: CADisplayLink?
    var now: Double { CACurrentMediaTime() * 1000 }
    init(_ step: @escaping (Double) -> Bool) { self.step = step; super.init() }
    func begin() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }
    @objc private func frame(_ now: CADisplayLink) { if !step(now.targetTimestamp * 1000) { link?.invalidate(); link = nil } }
}
#else
struct Grip: View { let block: Block, stage: Stage, padding: EdgeInsets; var body: some View { Color.clear.onAppear { for one in block.drag { stage.motion.begins(one) { 1 } } } } }
struct Scrolled: View { let name: String; var across = false, pages = false, ofAll = false, room = 0.0; let stage: Stage; var body: some View { Color.clear } }
@MainActor final class Frames {
    /// The time is a test's to say.
    var now = 0.0
    init(_ step: @escaping (Double) -> Bool) {}
    func begin() {}
}
#endif
