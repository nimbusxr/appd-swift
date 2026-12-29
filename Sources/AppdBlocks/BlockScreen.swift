import Appd
import SwiftUI

/// Draws a whole screen whose panels are made of blocks, with as much room between them and around them as whoever owns the
/// screen says. A panel may go to the edge all the same (`edge`), and one that has nothing to show takes no room.
///
///     ScrollView { BlockScreen(screen, pieces: ["map": AppleMap.self]) }.task { await screen.show() }
///
/// An app that draws other pieces besides goes through `screen.panels` itself, and finds the same in `screen.gap`,
/// `screen.padding` and `panel.edge`.
public struct BlockScreen: View {
    private let screen: Screen, theme: Theme?, pieces: [String: any PieceView.Type]

    /// `theme` and `pieces` as in `Blocks`.
    public init(_ screen: Screen, theme: Theme? = nil, pieces: [String: any PieceView.Type] = [:]) { (self.screen, self.theme, self.pieces) = (screen, theme, pieces) }

    public var body: some View {
        Room(gap: screen.gap ?? 16, padding: screen.padding ?? 16) {
            ForEach(screen.panels) { panel in
                VStack(spacing: 0) {
                    ForEach(Array(panel.pieces.enumerated()), id: \.offset) { if $1.has("blocks") { Blocks($1["blocks"], in: panel, theme: theme, pieces: pieces) } }
                }
                .layoutValue(key: Room.Edge.self, value: panel.edge)
            }
        }
    }
}

/// One below the other, with room between them and around them. What has nothing to show takes none of it.
struct Room: Layout {
    /// It goes to the sides; as the first one to the top as well, and as the last one to the bottom.
    struct Edge: LayoutValueKey { static let defaultValue = false }
    let gap: CGFloat, padding: CGFloat

    private func place(_ views: Subviews, _ width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        var y: CGFloat = 0, last: LayoutSubview?
        let frames = views.map { view in
            let by = view[Edge.self] ? 0 : padding, size = view.sizeThatFits(ProposedViewSize(width: max(0, width - 2 * by), height: nil))
            guard size.height > 0 else { return CGRect(x: by, y: y, width: size.width, height: 0) }
            y += last == nil ? by : gap
            defer { (y, last) = (y + size.height, view) }
            return CGRect(x: by, y: y, width: max(0, width - 2 * by), height: size.height)
        }
        return (frames, y + (last.map { $0[Edge.self] ? 0 : padding } ?? 0))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width: CGFloat
        if let given = proposal.width, given.isFinite { width = given } else {
            let own = subviews.map { (view: LayoutSubview) -> CGFloat in view.sizeThatFits(.unspecified).width + (view[Edge.self] ? 0 : 2 * padding) }
            width = own.max() ?? 0
        }
        return CGSize(width: width, height: place(subviews, width).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for (view, frame) in zip(subviews, place(subviews, bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}
