import Appd
import AppdBlocks
import SwiftUI

/// Scanning: the app's `scanner` reads the code, if it has one (`Design.pieces`), and it can always be typed.
struct ScanSheet: View {
    let asked: Scan
    @State private var code = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(\.design) private var design

    var body: some View {
        let scanner = design.pieces["scanner"]
        InSight {
            // The buttons and the field are at the top: the keyboard comes up over the lower half
            // of a sheet, and what it covers cannot be pressed.
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button { dismiss() } label: { Text("Cancel").frame(maxWidth: .infinity) }.buttonStyle(Pressable(style: "plain", accent: accent))
                    Button { use(code) } label: { Text("Use code").frame(maxWidth: .infinity) }.buttonStyle(Pressable(style: "primary", accent: accent))
                }
                Text(asked.scan["label"].text).font(.title3.bold())
                VStack(alignment: .leading, spacing: 5) {
                    Text("Code").font(.footnote.weight(.semibold)).foregroundStyle(Look.soft).accessibilityHidden(true)
                    TextField("", text: $code)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.done).onSubmit { use(code) }
                        .padding(.horizontal, 13).frame(height: 46)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Look.line, lineWidth: 1.2))
                        .accessibilityLabel("Code")
                }
                if scanner != nil { Text("Point the camera at the code, or type it.").font(.subheadline).foregroundStyle(Look.soft) }
            }
            if let scanner {
                Blocks(preview: Self.sees, pieces: ["scanner": scanner, "read": Read.self, "nowhere": Nowhere.self])
                    .environment(\.found, Found(say: use))
            }
        }
        // Full height from the start: a sheet that opens at half height grows when the keyboard
        // comes up, and its buttons move under the finger that was going for them.
        .presentationDetents([.large])
    }

    private static let sees = JSON.array([.object([
        "piece": .object(["name": .string("scanner"), "says": .object([
            "name": .string("code"), "formats": .array(["qr_code", "ean_13", "ean_8", "upc_e", "code_128"].map(JSON.string)),
            "over": .object(["piece": .object(["name": .string("read")])]),
        ])]),
        "style": .object(["aspectRatio": .number(1), "borderRadius": .number(14)]),
        "fallback": .object(["piece": .object(["name": .string("nowhere")]), "style": .object(["aspectRatio": .number(1), "borderRadius": .number(14)])]),
    ])])

    private func use(_ code: String) {
        guard !code.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        dismiss()
        asked.panel.scanned(code, for: asked.scan)
    }
}

/// The whole of a sheet with a square in it, what the camera sees or a code to show: what is above it, the square, and what is below it. All of it
/// is in sight at once, however the sheet is cut and while somebody types. It scrolls only where the letters are so large that there is no room.
struct InSight<Content: View>: View {
    @ViewBuilder let content: Content
    private static var edge: CGFloat { 22 }

    var body: some View {
        GeometryReader { room in
            ScrollView {
                AroundSquare(height: room.size.height - 2 * Self.edge) { content }.padding(Self.edge)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The square, the second of what is here, takes the height that the others leave, or stands beside them where that makes it clearly larger.
private struct AroundSquare: Layout {
    /// As much as there is to see at once.
    let height: CGFloat
    private let gap: CGFloat = 16, narrowest: CGFloat = 250, smallest: CGFloat = 140

    private func high(_ views: Subviews, _ width: CGFloat) -> [CGFloat] { views.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height } }
    /// How large the square is, how wide the others are, and whether it is beside them.
    private func laid(_ views: Subviews, _ width: CGFloat) -> (side: CGFloat, rest: CGFloat, beside: Bool) {
        guard views.count > 1 else { return (0, width, false) }
        let high = high(views, width), others = high.reduce(0, +) - high[1] + gap * CGFloat(views.count - 1)
        let below = min(width, height - others), side = min(width - narrowest - gap, height)
        if side >= smallest / 2, side > max(below, 0) * 1.25 { return (side, width - side - gap, true) }
        return (max(below, min(width, smallest)), width, false)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width, (side, rest, beside) = laid(subviews, width)
        var all = high(subviews, rest)
        if all.count > 1 { if beside { all.remove(at: 1) } else { all[1] = side } }
        return CGSize(width: width, height: max(beside ? side : 0, all.reduce(0, +) + gap * CGFloat(all.count - 1)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (side, rest, beside) = laid(subviews, bounds.width), high = high(subviews, rest)
        var y = bounds.minY
        for (at, view) in subviews.enumerated() {
            if at == 1 {
                view.place(at: beside ? CGPoint(x: bounds.maxX - side, y: bounds.minY) : CGPoint(x: bounds.midX - side / 2, y: y), proposal: ProposedViewSize(width: side, height: side))
                if beside { continue }
            } else { view.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: rest, height: high[at])) }
            y += (at == 1 ? side : high[at]) + gap
        }
    }
}

/// The first that the scanner reads, for the sheet it is in.
private struct Read: AppdBlocks.PieceView {
    let piece: Piece
    @Environment(\.found) private var found

    init(_ piece: Piece) { self.piece = piece }
    var body: some View {
        Color.clear.onChange(of: piece.value("code").text, initial: true) { _, code in if !code.isEmpty { found?.say(code) } }
    }
}

/// Where a scanner would look that cannot be here, as in a simulator. It takes the room that one would.
private struct Nowhere: AppdBlocks.PieceView {
    init(_ piece: Piece) {}
    var body: some View {
        Color.black
            .overlay { Image(systemName: "barcode.viewfinder").font(.system(size: 52, weight: .ultraLight)).foregroundStyle(.white.opacity(0.8)) }
            .overlay(alignment: .center) { Rectangle().fill(Look.signal).frame(height: 1.5).padding(.horizontal, 36) }
            .accessibilityHidden(true)
    }
}

private struct Found { let say: @MainActor (String) -> Void }
private struct FoundKey: EnvironmentKey { static var defaultValue: Found? { nil } }
private extension EnvironmentValues {
    var found: Found? {
        get { self[FoundKey.self] }
        set { self[FoundKey.self] = newValue }
    }
}
