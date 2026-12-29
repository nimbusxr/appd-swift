import Appd
import AppdBlocks
import SwiftUI

/// What a component draws itself, in building blocks, among the components this library draws. A `piece` among the blocks is one of
/// this library's again, or one of the app's own.
struct Drawing: View {
    let blocks: JSON
    let panel: Panel
    @Environment(AppdApp.self) private var app
    @Environment(\.design) private var design

    var body: some View {
        let names = PieceView.names.union(design.components.keys)
        Blocks(blocks, in: panel, theme: Look.theme(app.shell), pieces: names.reduce(into: [String: any AppdBlocks.PieceView.Type]()) { $0[$1] = Placed.self }.merging(design.pieces) { $1 })
            .environment(\.panel, panel)
    }
}

private struct Placed: AppdBlocks.PieceView {
    let piece: Piece
    @Environment(\.panel) private var panel

    init(_ piece: Piece) { self.piece = piece }
    var body: some View { if let panel { PieceView(piece: .object([piece.name: piece.says]), panel: panel) } }
}

private struct PanelKey: EnvironmentKey { static var defaultValue: Panel? { nil } }
private extension EnvironmentValues {
    var panel: Panel? {
        get { self[PanelKey.self] }
        set { self[PanelKey.self] = newValue }
    }
}
