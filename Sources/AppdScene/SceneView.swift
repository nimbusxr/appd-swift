#if canImport(UIKit)
import MetalKit

/// A view in three dimensions, as a view of UIKit's like any other: for whatever draws an app's screens and places a view in them. (In SwiftUI that is
/// `SolidScene`.) It draws the solids, and only when something changed. It has no word of components in it: who shows it draws the blocks, and what can be
/// heard of it, where `moved` says that they stand. All of it is on the main thread.
///
/// One finger that begins sideways turns it, and one that begins up or down is the page's; two come closer; one that only touches it presses what it sees
/// there. Whoever has the fingers to themselves (Flutter) says `goes` and `presses` in their place.
@objc(AppdSceneView) public final class SceneView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
    private struct Look { var turn = 0.0, tilt = 45.0, near = 1.0 }
    private struct Place: Equatable { let x: Double, y: Double, deep: Double, seen: Double }
    /// `at`: which of `things` it is. `isPlaced`: whoever shows it wants to know where it stands.
    private struct Thing { let at: Int, key: String?, isBlock: Bool, isPlaced: Bool; var solids: [Solid]; let to: [Solid]; var from: [Solid]?; var begun = 0.0, lasts = 0.0 }

    /// What has this key was pressed.
    @objc public var pressed: (String) -> Void = { _ in }
    /// Where the blocks stand now, and what has a key and a label. Five numbers for each: which of `things` it is, points from the left and from the
    /// top, how far away it is, and how much of it is seen, from 0 to 1. While somebody turns it that is so on every frame.
    @objc public var moved: ([Double]) -> Void = { _ in }
    /// There is no Metal here.
    @objc public var cannot: () -> Void = {}

    private var things: [Thing] = [], places: [Int: Place] = [:], still = false
    private var said = NSDictionary(), inks: [SIMD4<Double>] = [], look = Look(), want = Look(), from: [Double?]?, chosen: String?, built: Ink.Built?, last = 0.0
    private var eye = At(0, 0, 1), axes = (At(1, 0, 0), At(0, 1, 0), At(0, 0, 1)), size = CGSize(width: 1, height: 1)

    @objc public init() {
        super.init(frame: .zero, device: Ink.shared?.device)
        colorPixelFormat = .bgra8Unorm; depthStencilPixelFormat = .depth32Float; sampleCount = 4; clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        isOpaque = false; backgroundColor = .clear; isPaused = true; enableSetNeedsDisplay = true; delegate = self
        // (What stands in it is drawn by somebody else, and is to be where it belongs in the same picture.)
        if let layer = layer as? CAMetalLayer { layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB); layer.presentsWithTransaction = true }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(turned)), pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched)), tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        for one in [pan, pinch, tap] { one.delegate = self; addGestureRecognizer(one) }
        pan.maximumNumberOfTouches = 2; pan.allowedScrollTypesMask = []
    }
    required init(coder: NSCoder) { fatalError() }

    /// What there is to see, as `starters/pieces/scene.schema.json` has it, as dictionaries, arrays, numbers and texts. `chosen`: what has this key has the
    /// colour that is said for it. `still`: whoever looks wants less to move. `color`: a colour as it was said.
    @objc public func takes(_ scene: NSDictionary, chosen: String?, still: Bool, color: (String) -> UIColor) {
        guard Ink.works else { DispatchQueue.main.async { [weak self] in self?.cannot() }; return }
        self.still = still
        let says = Said(scene), known = says["things"].list.map(Self.known)
        var colors: [String: SIMD4<Double>] = [:]
        let inks = known.map { thing in
            guard let thing else { return SIMD4<Double>.zero }
            let word = chosen != nil && thing["key"].text == chosen && says.has("chosen") ? says["chosen"].text : thing.has("color") ? thing["color"].text : "line"
            var ink = colors[word] ?? color(word).numbers; colors[word] = ink
            ink.w *= thing["opacity"].number ?? 1; return ink
        }
        guard !scene.isEqual(said) || chosen != self.chosen || inks != self.inks else { return }
        (said, self.chosen, self.inks) = (scene, chosen, inks)
        let now = CACurrentMediaTime(); var were = Dictionary(things.map { ("\($0.isBlock) \($0.key ?? "#\($0.at)")", $0) }) { one, _ in one }, stood: [Int: Place] = [:]; let first = things.isEmpty
        things = known.enumerated().compactMap { n, thing in
            guard let thing else { return nil }
            let key = thing.has("key") ? thing["key"].text : nil, isBlock = thing.has("block"), at = thing["at"].list.map { $0.number ?? 0 } + [0, 0, 0]
            let to = isBlock ? [Solid(mesh: .box, at: At(at[0], at[1], at[2]), size: .one)] : Solid.made(thing, ink: inks[n]) ?? []
            var new = Thing(at: n, key: key, isBlock: isBlock, isPlaced: isBlock || key != nil && !thing["label"].text.isEmpty, solids: to, to: to)
            let one = were.removeValue(forKey: "\(isBlock) \(key ?? "#\(n)")"), was = key == nil ? nil : one, lasts = still ? 0 : (thing["transition"].number ?? 0) / 1000
            // (It stands where it stood, until it is drawn.)
            if new.isPlaced, let one, let place = places[one.at] { stood[n] = place }
            // (What is new beside others comes in.)
            if was == nil, key != nil, !first, lasts > 0 { new.solids = to.map { var one = $0; one.ink.w = 0; return one }; (new.from, new.begun, new.lasts) = (new.solids, now, lasts) }
            guard let was, was.to.map(\.mesh) == to.map(\.mesh) else { return new }
            if was.to == to { (new.from, new.begun, new.lasts, new.solids) = (was.from, was.begun, was.lasts, was.solids) }
            else if lasts > 0 { (new.from, new.begun, new.lasts, new.solids) = (was.solids, now, lasts, was.solids) }
            return new
        }
        built = nil
        if stood != places { places = stood; tells() }
        let view = says["view"], from = [view["turn"].number, view["tilt"].number]
        if from != self.from { want = Look(turn: from[0] ?? 0, tilt: min(max(from[1] ?? 45, 0), 90)); if self.from == nil { look = want }; self.from = from }
        setNeedsDisplay()
    }
    /// The thing itself, or what is said to be there where nobody knows its kind.
    private static func known(_ said: Said) -> Said? {
        var thing = said
        for _ in 0..<9 { if kinds.contains(where: thing.has) { return thing }; thing = thing["fallback"] }
        return nil
    }
    static let kinds = ["box", "sphere", "cylinder", "shape", "line", "block"]

    /// Turned by so many degrees, and so many times nearer: at once, as under a finger, or on its way there.
    @objc public func goes(turn: Double, tilt: Double, near: Double, now: Bool) {
        want = Look(turn: want.turn + turn, tilt: min(max(want.tilt + tilt, 0), 90), near: min(max(want.near * near, 1), 12))
        if now || still { look = want }
        setNeedsDisplay()
    }
    /// Somebody pressed here: what they see there first is `pressed`, if it has a key.
    @objc public func presses(_ at: CGPoint) {
        let x = at.x / size.width * 2 - 1, y = 1 - at.y / size.height * 2, wide = tall * size.width / size.height, way = axes.0 * (x * wide) + axes.1 * (y * tall) - axes.2
        var first = Double.infinity, key: String?
        for thing in things where !thing.isBlock { for solid in thing.solids { if let far = solid.met(from: eye, along: way, Ink.corners(of: solid.mesh)), far < first { (first, key) = (far, thing.key) } } }
        if let key { pressed(key) }
    }
    @objc private func turned(_ pan: UIPanGestureRecognizer) { let by = pan.translation(in: self); pan.setTranslation(.zero, in: self); goes(turn: -by.x * 0.4, tilt: by.y * 0.4, near: 1, now: true) }
    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) { goes(turn: 0, tilt: 0, near: pinch.scale, now: true); pinch.scale = 1 }
    @objc private func tapped(_ tap: UITapGestureRecognizer) { presses(tap.location(in: self)) }
    /// One finger that begins up or down is on its way over the page. (The page's own scrolling is asked about here too.)
    public override func gestureRecognizerShouldBegin(_ one: UIGestureRecognizer) -> Bool {
        guard one.view === self, let pan = one as? UIPanGestureRecognizer, pan.numberOfTouches < 2 else { return true }
        let way = pan.velocity(in: self); return abs(way.x) > abs(way.y)
    }
    public func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { other.view === self }

    private func tells() { moved(places.flatMap { [Double($0), $1.x, $1.y, $1.deep, $1.seen] }) }

    /// How much is seen above the middle, a metre away. As wide as it is high at least: a narrow place sees as much to its sides.
    private var tall: Double { tan(20 * .pi / 180) * max(1, size.height / size.width) }
    private func spot(_ at: At, _ seen: Double) -> Place? {
        let to = at - eye, deep = -dot(axes.2, to), wide = tall * size.width / size.height
        return deep > 1e-3 ? Place(x: (dot(axes.0, to) / deep / wide + 1) * size.width / 2, y: (1 - dot(axes.1, to) / deep / tall) * size.height / 2, deep: deep, seen: seen) : nil
    }

    /// One frame. Is anything still on its way?
    private func frame(_ size: CGSize, ink: Ink, into pass: MTLRenderPassDescriptor, _ buffer: MTLCommandBuffer) -> Bool {
        self.size = size
        let now = CACurrentMediaTime(), nearer = still ? 1 : 1 - exp(-min(now - last, 0.032) / 0.07); last = now
        var goes = false
        for way in [\Look.turn, \.tilt, \.near] { if abs(want[keyPath: way] - look[keyPath: way]) > 0.002 { look[keyPath: way] += (want[keyPath: way] - look[keyPath: way]) * nearer; goes = true } else { look[keyPath: way] = want[keyPath: way] } }
        for i in things.indices { if let from = things[i].from {
            let n = min(max((now - things[i].begun) / things[i].lasts, 0), 1), eased = n * n * (3 - 2 * n)
            things[i].solids = zip(from, things[i].to).map { $0.toward($1, eased) }; built = nil
            if n < 1 { goes = true } else { things[i].from = nil }
        } }
        let built = self.built ?? ink.build(things.filter { !$0.isBlock }.flatMap(\.solids), places: things.filter(\.isBlock).map { $0.solids[0].at }); self.built = built
        guard let low = built.low, let high = built.high else { ink.draw(nil, .init(1), back: axes.2, into: pass, buffer); return false }

        // From where all of it is in sight. Beside it there is room for the blocks that stand on something, and for the buttons.
        let turn = look.turn * .pi / 180, tilt = look.tilt * .pi / 180, (sT, cT, sE, cE) = (sin(turn), cos(turn), sin(tilt), cos(tilt)), right = At(cT, 0, -sT), up = At(-sE * sT, cE, -sE * cT), back = At(cE * sT, sE, cE * cT)
        let wide = tall * size.width / size.height, middle = (low + high) / 2, corners = (0..<8).map { n in At(n & 1 > 0 ? high.x : low.x, n & 2 > 0 ? high.y : low.y, n & 4 > 0 ? high.z : low.z) - middle }
        func room(_ points: Double, _ of: Double, _ seen: Double) -> Double { seen * max(1 - 2 * points / of, 0.1) }
        func reach(_ to: At, _ seen: Double) -> Double { corners.map { dot(to, $0) + seen * dot(back, $0) }.max()! }
        let hasWays = !Said(said)["view"]["labels"].isNull, side = room(12, size.width, wide), over = room(things.contains(where: \.isBlock) ? 44 : 12, size.height, tall), under = room(hasWays ? 60 : 12, size.height, tall)
        let (r, l, t, b) = (reach(right, side), reach(-right, side), reach(up, over), reach(-up, under)), all = max((r + l) / (2 * side), (t + b) / (over + under), 0.01), far = all / look.near
        let centre = middle + right * ((r - l) / 2) + up * ((t - b + (under - over) * all) / 2), to = things.first { $0.key != nil && $0.key == chosen && !$0.isBlock }?.solids.first?.at ?? middle
        eye = centre + (to - centre) * (1 - 1 / look.near) + back * far; axes = (right, up, back)
        let long = 2 * simd_length(corners[0]) + all, close = far / 50, depth = long / (close - long)
        let see = double4x4(rows: [SIMD4(right / wide, -dot(right, eye) / wide), SIMD4(up / tall, -dot(up, eye) / tall), SIMD4(back * depth, -dot(back, eye) * depth + close * depth), SIMD4(-back, dot(back, eye))])
        ink.draw(built, float4x4(SIMD4<Float>(see[0]), SIMD4<Float>(see[1]), SIMD4<Float>(see[2]), SIMD4<Float>(see[3])), back: back, into: pass, buffer)
        var stand: [Int: Place] = [:]
        for thing in things where thing.isPlaced { if let one = thing.solids.first, let place = spot(one.at, one.ink.w) { stand[thing.at] = place } }
        if stand != places { places = stand; tells() }
        return goes
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { setNeedsDisplay() }
    public func draw(in view: MTKView) {
        guard bounds.width > 0, let ink = Ink.shared, let pass = currentRenderPassDescriptor, let buffer = ink.queue.makeCommandBuffer() else { return }
        let goes = frame(bounds.size, ink: ink, into: pass, buffer)
        buffer.commit(); buffer.waitUntilScheduled(); currentDrawable?.present()
        // (Frame after frame only while something is on its way.)
        if isPaused == goes { enableSetNeedsDisplay = !goes; isPaused = !goes }
    }
}
private extension UIColor {
    var numbers: SIMD4<Double> { var (r, g, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0)); getRed(&r, green: &g, blue: &b, alpha: &a); return SIMD4(r, g, b, a) }
}
#endif
