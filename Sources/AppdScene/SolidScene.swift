#if canImport(UIKit)
import Appd
import AppdBlocks
import SwiftUI

/// A view in three dimensions, for the name `scene` or any other: `pieces: ["scene": SolidScene.self]`. What it is told is in
/// `starters/pieces/scene.schema.json`: boxes, spheres, cylinders, outlines pulled up, lines, and blocks that stand on a place.
///
/// One finger that begins sideways turns it, and one that begins up or down scrolls the page; two come closer. What has a `key` can be
/// pressed, and is a button for VoiceOver. It is drawn when something changed, and not otherwise. Where there is no Metal the `fallback` is drawn.
public struct SolidScene: PieceView {
    private let piece: Piece
    @State private var seen = Seen()
    @Environment(\.accessibilityReduceMotion) private var still

    public init(_ piece: Piece) { self.piece = piece }

    public var body: some View {
        let labels = piece.says["view"]["labels"]
        AsTallAsWide {
            ZStack(alignment: .bottomTrailing) {
                Canvas(seen: seen, piece: piece, still: still)
                ForEach(Self.blocks(piece.says), id: \.id) { one in Standing(places: seen.places, id: one.id) { piece.draw(one.said).fixedSize() } }
                HStack(spacing: 4) {
                    ForEach(Way.all.filter { !labels[$0.name].text.isEmpty }, id: \.name) { way in
                        Button { seen.view.goes(turn: way.turn, tilt: way.tilt, near: way.near, now: false) } label: {
                            Image(systemName: way.icon).font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44).foregroundStyle(piece.color(.string("ink"))).background(piece.color(.string("paper")).opacity(0.86), in: Circle())
                        }.buttonStyle(.plain).accessibilityLabel(labels[way.name].text)
                    }
                }.padding(8).zIndex(1)
            }
            .clipped()
        }
        // (The name its component gives it is that of the whole, and not of everything in it.)
        .accessibilityElement(children: .contain)
    }

    /// Each thing itself, or what is said to be there where nobody knows its kind.
    fileprivate static func things(_ says: JSON) -> [JSON?] {
        says["things"].list.map { said in sequence(first: said) { $0["fallback"].isNull ? nil : $0["fallback"] }.prefix(9).first { SceneView.kinds.contains(where: $0.has) } }
    }
    /// The blocks that stand somewhere, and which of the things they are.
    fileprivate static func blocks(_ says: JSON) -> [(id: String, at: Int, said: JSON)] {
        things(says).enumerated().compactMap { n, thing in thing.flatMap { $0.has("block") ? ($0.has("key") ? $0["key"].text : "#\(n)", n, $0["block"]) : nil } }
    }
}

private struct Way {
    let name: String, icon: String, turn: Double, tilt: Double, near: Double
    static let all = [Way(name: "left", icon: "chevron.left", turn: 20, tilt: 0, near: 1), Way(name: "right", icon: "chevron.right", turn: -20, tilt: 0, near: 1), Way(name: "up", icon: "chevron.up", turn: 0, tilt: 12, near: 1),
                      Way(name: "down", icon: "chevron.down", turn: 0, tilt: -12, near: 1), Way(name: "closer", icon: "plus", turn: 0, tilt: 0, near: 1.4), Way(name: "further", icon: "minus", turn: 0, tilt: 0, near: 1 / 1.4)]
}

/// A block on its place: upright, equally large from wherever one looks, and over those that are further away.
private struct Standing<Content: View>: View {
    let places: Seen.Places, id: String
    @ViewBuilder let content: Content
    var body: some View {
        let place = places.all[id]
        OnFoot(at: place?.at ?? .zero) { content }.opacity(place?.seen ?? 0).zIndex(place.map { 1 / (1 + $0.deep) } ?? 0)
    }
}
private struct OnFoot: Layout {
    let at: CGPoint
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), anchor: .bottom, proposal: .unspecified) }
    }
}

/// What stays while its component says something else: the view, and where the blocks stand on the screen now. Only they are placed anew while somebody turns it.
@MainActor private final class Seen {
    struct Place: Equatable { let at: CGPoint, deep: Double, seen: Double }
    struct Button { let key: String, label: String, chosen: Bool, at: CGPoint }
    @Observable final class Places { var all: [String: Place] = [:] }

    let places = Places()
    lazy var view = SceneView()
    private(set) var stands: [Double] = []
    private var piece: Piece?, said = JSON.null, told = NSDictionary(), things: [JSON?] = [], ids: [String?] = []

    /// What its component says, and what is chosen now.
    func take(_ piece: Piece, still: Bool) {
        self.piece = piece
        view.pressed = { [weak self] in self?.chooses($0) }; view.cannot = { piece.cannot() }; view.moved = { [weak self] in self?.moves($0) }
        if piece.says != said { said = piece.says; told = said.any as? NSDictionary ?? NSDictionary(); things = SolidScene.things(said); ids = SolidScene.blocks(said).reduce(into: Array(repeating: nil, count: things.count)) { $0[$1.at] = $1.id } }
        view.takes(told, chosen: chosen, still: still) { UIColor(piece.color(.string($0))) }
    }
    private var chosen: String? { let name = said["name"].text, value = name.isEmpty ? .null : piece?.value(name) ?? .null; return value.isNull ? nil : value.text }
    func chooses(_ key: String) { let name = said["name"].text; piece?.happened("pressed", name.isEmpty ? [:] : [name: .string(key)]) }

    private func moves(_ to: [Double]) {
        stands = to
        let all = Dictionary(uniqueKeysWithValues: each.compactMap { n, at, deep, seen in ids[n].map { ($0, Place(at: at, deep: deep, seen: seen)) } })
        if all != places.all { places.all = all }
    }
    private var each: [(Int, CGPoint, Double, Double)] { stride(from: 0, to: stands.count, by: 5).compactMap { i in
        let n = Int(stands[i]); return things.indices.contains(n) ? (n, CGPoint(x: stands[i + 1], y: stands[i + 2]), stands[i + 3], stands[i + 4]) : nil
    } }
    /// What VoiceOver finds in it: each thing that can be pressed and has a name, where it is now.
    var buttons: [Button] {
        each.sorted { $0.0 < $1.0 }.compactMap { n, at, _, _ in
            guard ids[n] == nil, let thing = things[n] else { return nil }
            return Button(key: thing["key"].text, label: thing["label"].text, chosen: thing["key"].text == chosen, at: at)
        }
    }
}

/// The place where it is drawn, and what is heard of it.
private struct Canvas: UIViewRepresentable {
    let seen: Seen, piece: Piece, still: Bool
    func makeUIView(context: Context) -> Glass { Glass(seen) }
    func updateUIView(_ view: Glass, context: Context) { seen.take(piece, still: still) }
}
private final class Glass: UIView {
    private let seen: Seen
    init(_ seen: Seen) {
        self.seen = seen
        super.init(frame: .zero)
        seen.view.frame = bounds; seen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(seen.view)
    }
    required init(coder: NSCoder) { fatalError() }

    // (Kept, because the system does not keep them; and each says where it is now, as the view may have turned since.)
    private var spots: [String: Spot] = [:]
    override var accessibilityElements: [Any]? {
        get {
            let all = seen.buttons.map { button in let one = spots[button.key] ?? Spot(accessibilityContainer: self); (one.glass, one.is) = (self, button); return one }
            spots = Dictionary(all.map { ($0.is!.key, $0) }) { one, _ in one }
            return all
        }
        set {}
    }
    private final class Spot: UIAccessibilityElement {
        weak var glass: Glass?
        var `is`: Seen.Button?
        private var now: Seen.Button? { glass?.seen.buttons.first { $0.key == self.is?.key } }
        override var accessibilityLabel: String? { get { now?.label } set {} }
        override var accessibilityTraits: UIAccessibilityTraits { get { now?.chosen == true ? [.button, .selected] : .button } set {} }
        override var accessibilityFrame: CGRect {
            get { guard let glass, let now else { return .zero }; return UIAccessibility.convertToScreenCoordinates(CGRect(x: now.at.x - 22, y: now.at.y - 22, width: 44, height: 44), in: glass) }
            set {}
        }
        override func accessibilityActivate() -> Bool { guard let glass, let now else { return false }; glass.seen.chooses(now.key); return true }
    }
}
#endif
