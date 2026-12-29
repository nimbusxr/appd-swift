import Appd
import SwiftUI

/// Something the app draws its own way, in a place that a component chose: a camera, a map, a chart from another library. The
/// app says at its start what it has, by name, and from then on every component may use it (`../../../pieces.md`):
///
///     let pieces: [String: any PieceView.Type] = ["scanner": CameraScanner.self, "map": AppleMap.self]
///     BlockScreen(screen, pieces: pieces)
///
/// One of the app's own is a view like any other:
///
///     struct Barcode: PieceView {
///         let piece: Piece
///         init(_ piece: Piece) { self.piece = piece }
///         var body: some View { Bars(of: piece.says["value"].text) }
///     }
public protocol PieceView: View {
    @MainActor init(_ piece: Piece)
}

/// What a piece is given of the component that placed it. How large it is and what is around it is the block's style to say; where
/// that says nothing of its height, the piece has one of its own.
@MainActor public struct Piece {
    /// What its component calls it.
    public let name: String
    let block: Block, letters: Letters, within: Within, around: Around

    /// What its component tells it; what stands under a name there (`{ "$value": "code" }`) is that value. When it is something else, the view is made
    /// again with it, as any view is.
    public var says: JSON { block.fills ? around.stage.told(block.it) : block.it }
    /// What was typed, chosen or read under that name on the panel.
    public func value(_ name: String) -> JSON { around.stage.entries.value(name) }
    /// Changes such a value, as somebody does who chooses: it stays when something was done with it.
    public func put(_ name: String, _ value: JSON) { around.stage.entries.put(name, value, in: around.stage.panel) }
    /// Something happened in it. The values stand under their names as what somebody chose, and then what the component said for
    /// that name (`on`) is done, as when a button is pressed. If it said nothing, nothing more happens. When the piece is not there any
    /// more, nothing happens at all.
    public func happened(_ name: String, _ values: [String: JSON] = [:]) {
        // (What another device handed over is read by this one, whatever the component would have done with it.)
        guard around.stage.has(block), !values.values.contains(where: { around.stage.panel?.takes($0.text) ?? false }) else { return }
        for (name, value) in values { put(name, value) }
        if let press = block.on[name] { around.stage.press(press) }
    }
    /// A colour as a style says it: "#1b3a4b", a word of the application's theme, or one for light and one for dark.
    public func color(_ said: JSON) -> Color { Tint(said)?.color(around) ?? .clear }
    /// It cannot be here: there is no camera, or nobody may use it. The block's `fallback` is drawn in its place.
    public func cannot() { around.stage.gone.pieces.insert(name) }
    /// A block inside it, which works as it does everywhere. It takes the room that is offered, as a frame over a picture does; with
    /// `fixedSize()` it is as large as what is in it, as a pin on a map is.
    public func draw(_ said: JSON) -> some View { Inside(said: said, letters: letters, within: within, around: around) }
}

/// A block that a piece draws inside itself.
private struct Inside: View {
    let said: JSON, letters: Letters, within: Within, around: Around
    @State private var kept = Kept()
    @MainActor final class Kept { var blocks: [Block] = [] }

    var body: some View {
        if !said.isNull {
            var within = within
            let _ = (within.place, within.letters, within.alone) = (.layers("stretch"), letters, nil)
            let _ = kept.blocks = around.stage.take(inside: said, was: kept.blocks)
            Arrange(rule: .layers, style: Style(.null), wide: true, tall: true) { ForEach(kept.blocks) { [within] in BlockView(block: $0, within: within, around: around) } }
        }
    }
}

/// As wide as there is room, and where nothing says how tall, as tall as wide: for a piece that has no size of its own.
public struct AsTallAsWide: Layout {
    public init() {}
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let wide = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 320
        return CGSize(width: wide, height: proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? wide)
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}
