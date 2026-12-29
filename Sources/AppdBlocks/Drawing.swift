import Appd
import SwiftUI

/// The line of a `path`, as SVG writes it: "M12 2l3.1 6.3 6.9 1z".
final class Drawing: Sendable {
    let path: Path, box: CGRect

    init(_ said: JSON) {
        path = Self.read(said["d"].text)
        let box = said["viewBox"].list.compactMap(\.number)
        self.box = box.count == 4 ? CGRect(x: box[0], y: box[1], width: box[2], height: box[3]) : path.boundingRect
    }

    /// Where something is wrong the line ends, as in SVG: what came before it is drawn.
    private static func read(_ d: String) -> Path {
        var path = Path(), rest = d.unicodeScalars[...], command = Character("M"), before = Character(" ")
        var at = CGPoint.zero, start = CGPoint.zero, bend = CGPoint.zero

        func skip() { while let next = rest.first, next == "," || next.properties.isWhitespace { rest.removeFirst() } }
        func number() -> Double? {
            skip()
            var text = "", dot = false, power = false
            while let next = rest.first {
                switch next {
                case "0"..."9": break
                case "-", "+": if !text.isEmpty, !text.hasSuffix("e") { return Double(text) }
                case ".": if dot || power { return Double(text) } else { dot = true }
                case "e", "E": if power || text.isEmpty { return Double(text) } else { power = true }
                default: return Double(text)
                }
                text += next == "E" ? "e" : String(next)
                rest.removeFirst()
            }
            return Double(text)
        }
        /// 0 or 1, with nothing between it and what comes next: "a5 5 0 013 4".
        func flag() -> Bool? {
            skip()
            guard let next = rest.first, next == "0" || next == "1" else { return nil }
            rest.removeFirst()
            return next == "1"
        }

        while true {
            skip()
            guard let next = rest.first else { return path }
            if next.properties.isAlphabetic { command = Character(next); rest.removeFirst() } else if command == "z" || command == "Z" { return path }
            let near = command.isLowercase, last = Character(before.uppercased())
            func point() -> CGPoint? {
                guard let x = number(), let y = number() else { return nil }
                return near ? CGPoint(x: at.x + x, y: at.y + y) : CGPoint(x: x, y: y)
            }
            /// The bend of the curve before, seen from the other side.
            let mirrored = CGPoint(x: 2 * at.x - bend.x, y: 2 * at.y - bend.y)
            before = command
            switch command.uppercased() {
            case "M":
                guard let to = point() else { return path }
                path.move(to: to)
                (at, start) = (to, to)
                // More points after the first are lines.
                command = near ? "l" : "L"
            case "L":
                guard let to = point() else { return path }
                path.addLine(to: to)
                at = to
            case "H":
                guard let x = number() else { return path }
                at.x = near ? at.x + x : x
                path.addLine(to: at)
            case "V":
                guard let y = number() else { return path }
                at.y = near ? at.y + y : y
                path.addLine(to: at)
            case "C":
                guard let first = point(), let second = point(), let to = point() else { return path }
                path.addCurve(to: to, control1: first, control2: second)
                (at, bend) = (to, second)
            case "S":
                guard let second = point(), let to = point() else { return path }
                path.addCurve(to: to, control1: last == "C" || last == "S" ? mirrored : at, control2: second)
                (at, bend) = (to, second)
            case "Q":
                guard let first = point(), let to = point() else { return path }
                path.addQuadCurve(to: to, control: first)
                (at, bend) = (to, first)
            case "T":
                guard let to = point() else { return path }
                bend = last == "Q" || last == "T" ? mirrored : at
                path.addQuadCurve(to: to, control: bend)
                at = to
            case "A":
                guard let rx = number(), let ry = number(), let turn = number(), let large = flag(), let sweep = flag(), let to = point() else { return path }
                arc(&path, from: at, to: to, radii: CGSize(width: abs(rx), height: abs(ry)), turn: turn * .pi / 180, large: large, sweep: sweep)
                at = to
            case "Z":
                path.closeSubpath()
                at = start
            default: return path
            }
        }
    }

    /// Part of an ellipse from one point to another. SVG 1.1, F.6.5, says how to find its centre.
    private static func arc(_ path: inout Path, from: CGPoint, to: CGPoint, radii: CGSize, turn: Double, large: Bool, sweep: Bool) {
        guard radii.width > 0, radii.height > 0, from != to else { path.addLine(to: to); return }
        let sin = sin(turn), cos = cos(turn), dx = (from.x - to.x) / 2, dy = (from.y - to.y) / 2
        let x = cos * dx + sin * dy, y = cos * dy - sin * dx
        var rx = radii.width, ry = radii.height
        let short = x * x / (rx * rx) + y * y / (ry * ry)
        if short > 1 { rx *= short.squareRoot(); ry *= short.squareRoot() }
        let under = rx * rx * y * y + ry * ry * x * x, over = max(0, rx * rx * ry * ry - under)
        let far = (large == sweep ? -1 : 1) * (over / under).squareRoot(), cx = far * rx * y / ry, cy = -far * ry * x / rx
        // From a circle of 1 around nothing to that ellipse.
        let there = CGAffineTransform(a: rx * cos, b: rx * sin, c: -ry * sin, d: ry * cos, tx: cos * cx - sin * cy + (from.x + to.x) / 2, ty: sin * cx + cos * cy + (from.y + to.y) / 2)
        let first = atan2((y - cy) / ry, (x - cx) / rx)
        var by = atan2((-y - cy) / ry, (-x - cx) / rx) - first
        if sweep, by < 0 { by += 2 * .pi } else if !sweep, by > 0 { by -= 2 * .pi }
        path.addRelativeArc(center: .zero, radius: 1, startAngle: .radians(first), delta: .radians(by), transform: there)
    }

    /// It in this room: whole and in the middle, over all of it, or drawn out to fill it. And how much larger its lines are.
    func fitted(_ fit: String, in room: CGRect) -> (path: Path, scale: Double) {
        guard box.width > 0, box.height > 0 else { return (path, 1) }
        let x = room.width / box.width, y = room.height / box.height, even = fit == "cover" ? max(x, y) : min(x, y)
        let (sx, sy) = fit == "fill" ? (x, y) : (even, even)
        return (path.applying(CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: room.midX - box.midX * sx, ty: room.midY - box.midY * sy)), even)
    }
}

/// What a line encloses, or the line itself; or only the part of it from here to there.
struct Line: Shape {
    let drawing: Drawing, fit: String
    /// How wide the line is. None: what it encloses.
    var width: Double?
    var cap = CGLineCap.butt, from = 0.0, to = 1.0

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(width ?? 0, .init(from, to)) }
        set {
            if width != nil { width = newValue.first }
            (from, to) = (newValue.second.first, newValue.second.second)
        }
    }
    func path(in rect: CGRect) -> Path {
        var (path, scale) = drawing.fitted(fit, in: rect)
        if from > 0 || to < 1 { path = path.trimmedPath(from: max(0, from), to: min(1, to)) }
        guard let width else { return path }
        return path.strokedPath(StrokeStyle(lineWidth: width * scale, lineCap: cap, lineJoin: .miter))
    }
}
