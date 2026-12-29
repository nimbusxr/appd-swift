import Appd
import SwiftUI

// What goes along with a finger, and with how far somebody scrolled. A component says it beforehand, and it is done here on every
// frame: nobody is asked while the finger is down.
//
//   drag    how far somebody dragged a block is a number, under a name on the screen, and it comes to rest at one of its `stops`
//   scroll  so is how far a `scroll` was scrolled that has a `name`
//   sight   so is how much of a block is in sight of the scroll that it is in: that is known where it is drawn, and stands under no name
//   follow  where a block is, how large, how turned and how faint, by such a number: straight from one point to the next, held at the ends
//
// Only these five words can follow: they move what is drawn already, and lay nothing out again.

/// One word of a block that goes by a number.
struct Follower: Equatable {
    enum Word: String, CaseIterable { case translateX, translateY, scale, rotate, opacity }
    let word: Word, name: String
    /// The points, and what it is at each of them. Without any it is the number itself.
    let from: [Double], to: [Double]
    /// Of the block's own size, and not in points.
    let share: Bool

    /// What a block says of this, and nothing that cannot be done: as many points as numbers, and the points in their order.
    static func all(_ said: JSON) -> [Follower] {
        Word.allCases.compactMap { word in
            let one = said[word.rawValue]
            guard case .string(let name) = one["$value"] else { return nil }
            let from = one["from"].list.compactMap(\.number), to = one["to"].list.compactMap(\.number), share = one["ofSize"].isTrue && (word == .translateX || word == .translateY)
            if one["from"].isNull && one["to"].isNull { return Follower(word: word, name: name, from: [], to: [], share: share) }
            guard from.count > 1, from.count == one["from"].list.count, to.count == one["to"].list.count, from.count == to.count, zip(from, from.dropFirst()).allSatisfy(<=) else { return nil }
            return Follower(word: word, name: name, from: from, to: to, share: share)
        }
    }
    /// Straight from one point to the next, and as at the first or the last one beyond them.
    func along(_ at: Double) -> Double {
        guard !from.isEmpty else { return at }
        if at < from[0] { return to[0] }
        guard let next = from.firstIndex(where: { at < $0 }) else { return to[to.count - 1] }
        return to[next - 1] + (to[next] - to[next - 1]) * (at - from[next - 1]) / (from[next] - from[next - 1])
    }
}

/// One way that a block can be dragged.
struct Dragged: Equatable {
    struct Stop: Equatable { let at: Double, label: String, press: JSON }
    let name: String, across: Bool, stops: [Stop], ends: ClosedRange<Double>, ofSize: Bool, jump: Bool

    static func all(_ said: JSON) -> [Dragged] {
        ["x", "y"].compactMap { way in
            let one = said[way]
            guard case .string(let name) = one["name"] else { return nil }
            let stops = one["stops"].list.compactMap { stop in stop["at"].number.map { Stop(at: $0, label: stop["label"].text, press: Block.does(stop["press"])) } }.sorted { $0.at < $1.at }
            let least = one["min"].number ?? stops.first?.at ?? -.infinity
            return Dragged(name: name, across: way == "x", stops: stops, ends: least...max(least, one["max"].number ?? stops.last?.at ?? .infinity), ofSize: one["ofSize"].isTrue, jump: one["jump"].isTrue)
        }
    }
    func within(_ at: Double) -> Double { min(max(at, ends.lowerBound), ends.upperBound) }
    func nearest(_ at: Double) -> Stop? { stops.min { abs($0.at - at) < abs($1.at - at) } }
}

/// How far things are dragged and scrolled, on their way or at rest. The numbers themselves are among what was typed and chosen.
@MainActor final class Motion {
    /// How far the screen itself was scrolled, in points: the one name that nobody has to give.
    static let top = "screen/top"
    /// How much of a block is in sight of the scroll that it is in: each has its own.
    static let sight = "block/sight"
    /// How hard the spring pulls that brings a block to where it rests, for each millisecond.
    private static let stiff = 0.018

    private struct Run { let from: Double, to: Double, speed: Double, begun: Double, over: () -> Void }
    private unowned let stage: Stage
    /// The person wants less to move.
    var still = false
    /// What can be dragged and is there now, and how many points one of its number is.
    private var grips: [String: (says: Dragged, unit: () -> Double)] = [:]
    /// What is scrolled, and how to scroll it to one of its number.
    private var scrolls: [String: (Double) -> Void] = [:]
    private var runs: [String: Run] = [:]
    /// Where each was when it last came to rest.
    @Observable final class Rests { var at: [String: Double] = [:] }
    let rests = Rests()
    /// Under a finger.
    private var held: Set<String> = []
    /// Where it goes as soon as it is there: a sheet that is opened comes up.
    private var comes: [String: Double] = [:]
    private lazy var frames = Frames { [weak self] in self?.step($0) ?? false }

    init(stage: Stage) { self.stage = stage }

    /// (Whoever asks for it here is not told when it is another.)
    private func at(_ name: String) -> Double { stage.entries.quietly(name).number ?? 0 }
    private func put(_ name: String, _ at: Double) { stage.entries.put(name, .number(at), in: stage.panel) }

    /// What a word is now. Whoever wants less motion sees a block at one of its points and never between them, unless it is under their finger.
    func now(_ line: Follower) -> Double {
        // (Where nothing is scrolled all of a block is in sight, and for whoever wants less motion it is as if.)
        if line.name == Self.sight { return line.along(0) }
        let at = stage.entries.value(line.name).number ?? 0
        guard still, line.word != .opacity, !held.contains(line.name), let nearest = line.from.min(by: { abs($0 - at) < abs($1 - at) }) else { return line.along(at) }
        return line.along(nearest)
    }

    // ---- what is there ---------------------------------------------------------------------------
    /// It can be dragged, from now on, or as it is said now.
    func begins(_ says: Dragged, unit: @escaping () -> Double) {
        let new = grips[says.name] == nil
        grips[says.name] = (says, unit)
        if stage.entries.quietly(says.name).number == nil { put(says.name, says.within(0)) }
        if let to = comes.removeValue(forKey: says.name) { return run(says, to) {} }
        if new, runs[says.name] == nil { rests.at[says.name] = at(says.name) }
    }
    func begins(_ scroll: String, goes: @escaping (Double) -> Void) { scrolls[scroll] = goes }
    /// Nil: there is nothing to scroll.
    func scrolled(_ name: String, _ at: Double?) { if let at { put(name, at) } else if !stage.entries.quietly(name).isNull { stage.entries.put(name, .null, in: stage.panel) } }
    /// It is not there any more, and neither is how far it was dragged: whoever comes under that name begins anew.
    func ends(_ name: String) {
        guard grips.removeValue(forKey: name) != nil || scrolls.removeValue(forKey: name) != nil else { return }
        (runs[name], rests.at[name]) = (nil, nil)
        held.remove(name)
        stage.entries.forget(name, in: stage.panel)
    }
    /// Said by a press: it goes there, and is seen to. False: nothing here has that name.
    func goes(_ name: String, to value: JSON) -> Bool {
        guard let to = value.number else { return false }
        if let says = grips[name]?.says { run(says, says.within(to)) { [weak self] in self?.rests.at[name] = to }; return true }
        if let scroll = scrolls[name] { scroll(to); return true }
        // It is not there yet, but may come with this. (A little on its way: where it was, it is perhaps not to be seen.)
        guard !still, stage.drags[name] != nil, let was = stage.entries.quietly(name).number, was != to else { return false }
        put(name, was + (to - was) / 1000)
        (comes[name], rests.at[name]) = (to, to)
        Task { try? await Task.sleep(for: .milliseconds(500)); if comes.removeValue(forKey: name) != nil { put(name, to) } }
        return true
    }

    // ---- a finger --------------------------------------------------------------------------------
    /// A finger came down on it: what was on its way stays there. Whether it was.
    func stops(_ name: String) -> Bool { runs.removeValue(forKey: name) != nil }
    /// A finger has hold of it. Where it is.
    func takes(_ name: String) -> Double { runs[name] = nil; held.insert(name); return at(name) }
    func moves(_ says: Dragged, to: Double) { put(says.name, says.within(to)) }
    /// It is let go, as fast as that for each millisecond, and comes to rest at the stop where it would have got to. What that one
    /// says is done. `back`: it was taken from under the finger, and goes to where it was.
    func rests(_ says: Dragged, at: Double? = nil, speed: Double = 0, back: Bool = false) {
        let name = says.name, was = rests.at[name] ?? self.at(name)
        held.remove(name)
        let stop = says.nearest(back ? was : (at ?? self.at(name)) + speed * 150)
        run(says, stop?.at ?? says.within(back ? was : (at ?? self.at(name)) + speed * 100), speed) { [weak self] in self?.rested(says, stop, was) }
    }
    /// Somebody chose that stop who does not drag.
    func goes(_ says: Dragged, to stop: Dragged.Stop) {
        let was = rests.at[says.name]
        run(says, stop.at) { [weak self] in self?.rested(says, stop, was) }
    }
    private func rested(_ says: Dragged, _ stop: Dragged.Stop?, _ was: Double?) {
        rests.at[says.name] = at(says.name)
        guard let stop, !stop.press.isNull, stop.at != was else { return }
        // Where that is refused, or reaches nobody, it goes back.
        Task { [weak self, stage] in
            guard await !stage.press(stop.press).value, let self, grips[says.name] != nil, let was else { return }
            run(says, was) { [weak self] in self?.rests.at[says.name] = was }
        }
    }

    // ---- on its way ------------------------------------------------------------------------------
    /// As a spring that does not swing, from as fast as it was: a third of a second.
    private func run(_ says: Dragged, _ to: Double, _ speed: Double = 0, _ over: @escaping () -> Void) {
        let from = at(says.name)
        guard !still, abs(to - from) * unit(says.name) >= 0.5 else { runs[says.name] = nil; put(says.name, to); return over() }
        runs[says.name] = Run(from: from, to: to, speed: speed, begun: frames.now, over: over)
        frames.begin()
    }
    private func unit(_ name: String) -> Double { grips[name]?.unit() ?? 1 }
    /// Where all of them are at that time, in milliseconds. Whether any is still on its way.
    func step(_ now: Double) -> Bool {
        for (name, one) in runs {
            let time = max(0, now - one.begun), off = one.from - one.to, left = (off + (one.speed + Self.stiff * off) * time) * exp(-Self.stiff * time)
            // (Thrown hard it would go beyond where it is to be: there it stops.)
            let done = abs(left) * unit(name) < 0.3 || left * off < 0
            if done { runs[name] = nil }
            put(name, done ? one.to : one.to + left)
            if done { one.over() }
        }
        return !runs.isEmpty
    }
}

/// Goes along with numbers on the screen. This is asked again on each frame while a finger is down, and nothing that is in it.
struct Following: ViewModifier {
    let block: Block, style: Style, within: Within, around: Around

    @ViewBuilder func body(content: Content) -> some View {
        let motion = around.stage.motion, sights = within.scroll == nil ? [] : block.follow.filter { $0.name == Motion.sight && (!motion.still || $0.word == .opacity) }, now = now(but: sights)
        if let axis = within.scroll, !sights.isEmpty { content.modifier(InSight(block: block, turned: now.turned, opacity: now.opacity, lines: sights, axis: axis)) }
        else { content.modifier(Seen(block: block, opacity: now.opacity)).modifier(now.turned) }
    }
    private func now(but sights: [Follower]) -> (turned: Turned, opacity: Double?) {
        var turned = Turned(x: style.move.width, y: style.move.height), opacity: Double?
        for line in block.follow where !sights.contains(line) {
            let now = around.stage.motion.now(line)
            if line.word == .opacity { opacity = now } else { turned.take(line, now) }
        }
        return (turned, opacity)
    }
}

/// How much is in sight of one that is so long, where `past` of it is scrolled away and there is so much room: 0 while all of it is, or all
/// that there is room for, up to 1 as it comes in, and down to -1 as it goes on the other side.
func inSight(past: Double, long: Double, room: Double) -> Double {
    let part = min(long, room)
    guard part > 0 else { return 0 }
    return past + room < part ? min(1, (part - past - room) / part) : max(-1, min(0, (long - part - past) / part))
}

/// Goes along with how much of it is in sight. SwiftUI asks for that where it draws, for those that are drawn: nothing is laid out for it,
/// and no view is asked for again. What it goes along with besides is moved with it.
private struct InSight: ViewModifier {
    let block: Block, turned: Turned, opacity: Double?, lines: [Follower], axis: Axis
    /// Nobody sees it, and so it is neither pressed nor heard.
    @State private var gone = false

    func body(content: Content) -> some View {
        let faint = lines.first { $0.word == .opacity }, fades = faint != nil || opacity != nil
        content
            .when(fades) { $0.compositingGroup() }
            .visualEffect { [turned, opacity, lines, axis] view, place in
                let now = Self.now(place, axis)
                var turned = turned, opacity = opacity ?? 1
                for line in lines { if line.word == .opacity { opacity = line.along(now) } else { turned.take(line, line.along(now)) } }
                return view.scaleEffect(turned.scale).rotationEffect(.degrees(turned.rotate))
                    .offset(x: turned.x + turned.shareX * place.size.width, y: turned.y + turned.shareY * place.size.height).opacity(opacity)
            }
            .when(faint?.to.contains(0) == true) { $0.onGeometryChange(for: Bool.self) { [axis] place in faint.map { $0.along(Self.now(place, axis)) <= 0 } ?? false } action: { gone = $0 } }
            .when(fades) { [gone = gone || (opacity ?? 1) <= 0] in $0.allowsHitTesting(!gone).hushed(block.isMute || gone) }
    }
    nonisolated private static func now(_ place: GeometryProxy, _ axis: Axis) -> Double {
        guard let seen = place.bounds(of: .scrollView(axis: axis)) else { return 0 }
        return axis == .horizontal ? inSight(past: seen.minX, long: place.size.width, room: seen.width) : inSight(past: seen.minY, long: place.size.height, room: seen.height)
    }
}

/// How much of it is seen. All of it together: what is behind another in it does not shine through that. What nobody sees is neither
/// pressed nor heard. (Said once more of what is not heard anyway: SwiftUI has it heard, without a word, where only this is said not to hide it.)
struct Seen: ViewModifier {
    let block: Block, opacity: Double?
    @ViewBuilder func body(content: Content) -> some View {
        if let opacity { content.compositingGroup().opacity(opacity).allowsHitTesting(opacity > 0).hushed(block.isMute || opacity <= 0) } else { content }
    }
}

/// Around its middle: first how large, then how turned, then where it is moved to.
private struct Turned: GeometryEffect {
    var x = 0.0, y = 0.0, shareX = 0.0, shareY = 0.0, scale = 1.0, rotate = 0.0

    /// What a word is now, of those that move it.
    mutating func take(_ line: Follower, _ now: Double) {
        switch line.word {
        case .translateX: (x, shareX) = line.share ? (0, now) : (now, 0)
        case .translateY: (y, shareY) = line.share ? (0, now) : (now, 0)
        case .scale: scale = now
        case .rotate: rotate = now
        case .opacity: break
        }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        return ProjectionTransform(CGAffineTransform(translationX: middle.x + x + shareX * size.width, y: middle.y + y + shareY * size.height)
            .rotated(by: rotate * .pi / 180).scaledBy(x: scale, y: scale).translatedBy(x: -middle.x, y: -middle.y))
    }
}

extension Block {
    /// What there is to do for whoever does not drag: the stops that have a label.
    var offers: [(says: Dragged, stop: Dragged.Stop)] { drag.flatMap { says in says.stops.filter { !$0.label.isEmpty }.map { (says: says, stop: $0) } } }
}
/// That is told to VoiceOver. Where nothing is done at any of many, as along a chart, one goes from each to the next.
struct Stops: ViewModifier {
    let block: Block, stage: Stage

    func body(content: Content) -> some View {
        let all = block.offers
        if all.count > 2, all.allSatisfy(\.stop.press.isNull), let says = all.first?.says {
            let now = says.nearest(stage.motion.rests.at[says.name] ?? 0), stops = all.map(\.stop)
            content.accessibilityElement(children: .ignore).accessibilityLabel(block.label).accessibilityValue(now?.label ?? "").accessibilityAdjustableAction { way in
                guard let at = stops.firstIndex(where: { $0 == now }), stops.indices.contains(at + (way == .increment ? 1 : -1)) else { return }
                stage.motion.goes(says, to: stops[at + (way == .increment ? 1 : -1)])
            }
        } else {
            content.accessibilityActions { ForEach(all.indices, id: \.self) { at in Button(all[at].stop.label) { stage.motion.goes(all[at].says, to: all[at].stop) } } }
        }
    }
}
