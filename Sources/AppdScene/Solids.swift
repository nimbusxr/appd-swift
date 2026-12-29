import Foundation
import simd

// The solids of a scene, as triangles, and where they stand: numbers only, nothing of a screen. Metres, y is up, and what is
// turned turns right-handed. The same as `starters/web/src/solids.ts`, and `Tests/AppdTests/SolidsTests.swift` asks the same of it.

typealias At = SIMD3<Double>
typealias Flat = SIMD2<Double>

/// Inside a cube that is one metre wide.
enum Mesh: Hashable { case box, sphere, cylinder, outline([Flat]) }

/// Where its middle is, how large it is, how it is turned (degrees), and its colour.
struct Solid: Equatable {
    var mesh: Mesh, at: At, size: At, turn = At.zero, ink = SIMD4<Double>(0, 0, 0, 1)

    /// Its three sides, as long as it is wide, high and deep: turned around z first, then x, and the upright axis last.
    var sides: (At, At, At) {
        let angle = turn * .pi / 180, (s, c) = (At(sin(angle.x), sin(angle.y), sin(angle.z)), At(cos(angle.x), cos(angle.y), cos(angle.z)))
        return (At(c.y * c.z + s.y * s.x * s.z, c.x * s.z, c.y * s.x * s.z - s.y * c.z) * size.x,
                At(s.y * s.x * c.z - c.y * s.z, c.x * c.z, s.y * s.z + c.y * s.x * c.z) * size.y,
                At(s.y * c.x, -s.x, c.y * c.x) * size.z)
    }
    /// On its way from one to the other, which is of the same mesh.
    func toward(_ to: Solid, _ n: Double) -> Solid {
        Solid(mesh: to.mesh, at: at + (to.at - at) * n, size: size + (to.size - size) * n, turn: turn + (to.turn - turn) * n, ink: ink + (to.ink - ink) * n)
    }
}

extension Mesh {
    struct Corner { var at: SIMD3<Float>, up: SIMD3<Float> }
    /// Three for each triangle: for each corner where it is, and which way the surface looks there.
    func corners() -> [Corner] {
        switch self {
        case .box: Self.pulled([Flat(-0.5, -0.5), Flat(0.5, -0.5), Flat(0.5, 0.5), Flat(-0.5, 0.5)])
        case .cylinder: Self.pulled((0..<32).map { Flat(cos(Double($0) * .pi / 16), sin(Double($0) * .pi / 16)) / 2 }, round: true)
        case .outline(let points): Self.pulled(points)
        case .sphere:
            (0..<12).flatMap { i in (0..<24).flatMap { j in [(0, 0), (1, 0), (1, 1), (0, 0), (1, 1), (0, 1)].map { u, v in
                let a = Double(i + u) * .pi / 12, b = Double(j + v) * .pi / 12, p = SIMD3<Float>(Float(sin(a) * cos(b)), Float(cos(a)), Float(sin(a) * sin(b)))
                return Corner(at: p / 2, up: p)
            } } }
        }
    }
    /// An outline pulled up, one metre high. `round`: its side is one surface, without edges.
    private static func pulled(_ outline: [Flat], round: Bool = false) -> [Corner] {
        let points = area(outline) < 0 ? outline.reversed() : outline
        func corner(_ p: Flat, _ y: Double, _ up: At) -> Corner { Corner(at: SIMD3(Float(p.x), Float(y), Float(p.y)), up: SIMD3<Float>(up)) }
        var all: [Corner] = []
        for (i, a) in points.enumerated() {
            let b = points[(i + 1) % points.count], long = max(simd_length(b - a), 1e-12), side = At((b.y - a.y) / long, 0, (a.x - b.x) / long)
            let (from, to) = round ? (At(a.x, 0, a.y), At(b.x, 0, b.y)) : (side, side)
            all += [corner(a, -0.5, from), corner(b, -0.5, to), corner(b, 0.5, to), corner(a, -0.5, from), corner(b, 0.5, to), corner(a, 0.5, from)]
        }
        for up in [1.0, -1] { all += cut(points).map { corner($0, up / 2, At(0, up, 0)) } }
        return all
    }
    private static func across(_ a: Flat, _ b: Flat, _ c: Flat) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
    static func area(_ points: [Flat]) -> Double {
        points.indices.reduce(0) { sum, i in let a = points[i], b = points[(i + 1) % points.count]; return sum + a.x * b.y - b.x * a.y } / 2
    }
    /// An outline without holes, cut into triangles, an ear at a time.
    static func cut(_ outline: [Flat]) -> [Flat] {
        var left = Array(area(outline) < 0 ? outline.reversed() : outline), all: [Flat] = [], i = 0, tried = 0
        while left.count > 2, tried <= left.count {
            let n = left.count, at = i % n, (a, b, c) = (left[(at + n - 1) % n], left[at], left[(at + 1) % n]), turns = across(a, b, c)
            if turns < 0 || turns > 0 && left.contains(where: { $0 != a && $0 != b && $0 != c && across(a, b, $0) > 0 && across(b, c, $0) > 0 && across(c, a, $0) > 0 }) { i += 1; tried += 1; continue }
            if turns > 0 { all += [a, b, c] }
            left.remove(at: at); i = at; tried = 0
        }
        return all
    }
}

extension Solid {
    private static func at(_ said: Said) -> At { let all = said.list.map { $0.number ?? 0 } + [0, 0, 0]; return At(all[0], all[1], all[2]) }

    /// What a thing is made of, or nothing where nobody here knows its kind.
    static func made(_ thing: Said, ink: SIMD4<Double>) -> [Solid]? {
        let middle = at(thing["at"]), turn = thing["rotate"].number.map { At(0, $0, 0) } ?? at(thing["rotate"])
        // (What has no height at all has no side to look at either.)
        func one(_ mesh: Mesh, _ size: At, at: At? = nil, turn turned: At? = nil) -> Solid { Solid(mesh: mesh, at: at ?? middle, size: simd_max(abs(size), At(repeating: 1e-3)), turn: turned ?? turn, ink: ink) }
        if thing.has("box") { return [one(.box, at(thing["box"]["size"]))] }
        if thing.has("sphere") { return [one(.sphere, At(repeating: 2 * (thing["sphere"]["radius"].number ?? 0)))] }
        if thing.has("cylinder") { let wide = 2 * (thing["cylinder"]["radius"].number ?? 0); return [one(.cylinder, At(wide, thing["cylinder"]["height"].number ?? 0, wide))] }
        if thing.has("shape") {
            let points = thing["shape"]["points"].list.map { let p = at($0); return Flat(p.x, p.y) }
            guard points.count > 2 else { return [] }
            let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max), wide = simd_max(high - low, Flat(repeating: 1e-3)), sides = Solid(mesh: .box, at: .zero, size: .one, turn: turn).sides, half = (low + high) / 2
            // (As a mesh it is the same one, wherever it stands and however large it is.)
            let outline = points.map { (($0 - low) / wide - 0.5) * 1e5 }.map { Flat($0.x.rounded(), $0.y.rounded()) / 1e5 }
            return [one(.outline(outline), At(wide.x, thing["shape"]["height"].number ?? 0, wide.y), at: middle + sides.0 * half.x + sides.2 * half.y)]
        }
        if thing.has("line") {
            let points = thing["line"]["points"].list.map(at), wide = thing["line"]["width"].number ?? 0.05, dash = thing["line"]["dash"].number ?? 0
            var all: [Solid] = []
            for (i, from) in points.enumerated() {
                if dash <= 0, i > 0, i < points.count - 1 { all.append(one(.sphere, At(repeating: wide), at: middle + from, turn: .zero)) }
                guard i + 1 < points.count else { break }
                let way = points[i + 1] - from, long = simd_length(way), step = dash > 0 ? max(dash * 1.5, long / 1000) : long
                guard long > 0 else { continue }
                let turn = At(acos(way.y / long), atan2(way.x, way.z), 0) * 180 / .pi
                for begun in stride(from: 0, to: long, by: step) {
                    let part = min(dash > 0 ? dash : long, long - begun)
                    all.append(one(.cylinder, At(wide, part, wide), at: middle + from + way / long * (begun + part / 2), turn: turn))
                }
            }
            return all
        }
        return nil
    }

    /// How far along the way from `eye` it is met first, or never.
    func met(from eye: At, along way: At, _ corners: [Mesh.Corner]) -> Double? {
        let (a, b, c) = sides
        func into(_ v: At) -> At { At(dot(a, v) / dot(a, a), dot(b, v) / dot(b, b), dot(c, v) / dot(c, c)) }
        let o = into(eye - at), d = into(way)
        var first: Double?
        for i in stride(from: 0, to: corners.count, by: 3) {
            let p = At(corners[i].at), ab = At(corners[i + 1].at) - p, ac = At(corners[i + 2].at) - p, ao = o - p, n = cross(d, ac), all = dot(ab, n)
            guard abs(all) > 1e-12 else { continue }
            let q = cross(ao, ab), u = dot(ao, n) / all, v = dot(d, q) / all, t = dot(ac, q) / all
            if u >= 0, v >= 0, u + v <= 1, t > 0, t < first ?? .infinity { first = t }
        }
        return first
    }
}
