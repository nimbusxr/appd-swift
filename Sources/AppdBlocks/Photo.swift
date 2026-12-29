import Appd
import SwiftUI

/// A picture at an address, as `AsyncImage` draws it: `content` is given it once it has arrived, and nil until then.
public struct Photo<Content: View>: View {
    private let url: URL?, comes: Animation, content: (Image?) -> Content
    @State private var own: (url: URL, image: Image)?

    public init(_ url: URL?, comes: Animation, @ViewBuilder content: @escaping (Image?) -> Content) { (self.url, self.comes, self.content) = (url, comes, content) }

    public var body: some View {
        if let url, Photos.isThroughNode(url) {
            // (In a box: what is given nothing may draw nothing, and nothing never begins to load.)
            ZStack { content(own.flatMap { $0.url == url ? $0.image : nil }) }.task(id: url) {
                guard own?.url != url, let image = await Photos.load(url) else { return }
                withAnimation(comes) { own = (url, Image(decorative: image, scale: 1)) }
            }
        } else { AsyncImage(url: url, transaction: Transaction(animation: comes)) { content($0.image) } }
    }
}
