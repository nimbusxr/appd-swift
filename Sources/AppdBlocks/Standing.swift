import SwiftUI

/// Where the panels of a page stand, and in them the blocks that their component gave a name (`key`): for a page that keeps in place what somebody reads when
/// more comes above it, or at the top of its list. (A block with no name cannot be told from the others once it stands elsewhere.) Each panel says it with
/// `.stands(as:in:)`, and the page hears it with `.onPreferenceChange(Standing.self)`, of all of them at once.
public struct Standing: PreferenceKey {
    public struct One: Equatable, Sendable {
        /// Which block, or none for the panel itself.
        let mark: Block.Mark?, panel: String, frame: CGRect
        public static func == (a: Self, b: Self) -> Bool { a.mark === b.mark && a.frame == b.frame && a.panel == b.panel }
    }
    public static var defaultValue: [One] { [] }
    public static func reduce(value: inout [One], nextValue: () -> [One]) { value += nextValue() }

    /// The panels, by what each was said to stand as.
    public static func panels(_ all: [One]) -> [String: CGRect] { Dictionary(all.lazy.filter { $0.mark == nil }.map { ($0.panel, $0.frame) }) { $1 } }
    /// By how much further down in its panel that is now which somebody read there, where what is in view began at `edge`. Of the blocks that are still there it is
    /// the first that did not begin above that, or the innermost that went on in view.
    public static func moved(in panel: String, from was: [One], to now: [One], edge: CGFloat) -> CGFloat {
        let there = Dictionary(now.lazy.filter { $0.panel == panel }.map { ($0.mark.map(ObjectIdentifier.init), $0.frame) }) { $1 }
        let before = was.filter { $0.panel == panel && $0.mark != nil && there[ObjectIdentifier($0.mark!)] != nil }
        guard let at = first(of: before.map(\.frame), from: edge), let from = panels(was)[panel], let to = there[nil] else { return 0 }
        return (there[ObjectIdentifier(before[at].mark!)]!.minY - to.minY) - (before[at].frame.minY - from.minY)
    }
    /// Which of these that is.
    static func first(of all: [CGRect], from edge: CGFloat) -> Int? {
        var found: Int?
        while true {
            // (Of two that begin beside each other it is the left one, and of two in the same place the outer one.)
            let next = all.indices.filter { at in
                guard all[at].maxY > edge, all[at].height > 0, at != found else { return false }
                return found.map { all[$0].contains(all[at]) && all[$0] != all[at] } ?? true
            }.min { (all[$0].minY, all[$0].minX, -all[$0].height, -all[$0].width) < (all[$1].minY, all[$1].minX, -all[$1].height, -all[$1].width) }
            guard let next else { return found }
            if all[next].minY >= edge { return next }
            found = next
        }
    }

    /// On which page, by the name of its coordinates, and in which panel.
    struct Place: Equatable { let page: String, panel: String }
}
extension EnvironmentValues { @Entry var standing: Standing.Place? }
extension View {
    /// This is that panel of a page whose coordinates are called so: `.stands(as: panel.id, in: "page")`.
    public func stands(as panel: String, in page: String) -> some View {
        let place = Standing.Place(page: page, panel: panel)
        return environment(\.standing, place).background { Stands(mark: nil, place: place) }
    }
}
private struct Stands: View {
    let mark: Block.Mark?, place: Standing.Place
    var body: some View { GeometryReader { Color.clear.preference(key: Standing.self, value: [.init(mark: mark, panel: place.panel, frame: $0.frame(in: .named(place.page)))]) } }
}
/// A block with a name says where it stands, where a page asked for that.
struct Stood: ViewModifier {
    let mark: Block.Mark
    @Environment(\.standing) private var place
    func body(content: Content) -> some View { content.background { if let place { Stands(mark: mark, place: place) } } }
}
