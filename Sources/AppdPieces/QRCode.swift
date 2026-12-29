import AppdBlocks
import CoreImage
import SwiftUI

/// The piece `code`: it holds up a text as a QR code, for another device's camera (`../../../../sdk/pieces.md`).
///
///     let pieces: [String: any PieceView.Type] = ["code": QRCode.self]
///
/// `text` is what is held up, and `below` a block that stands under it. While there is no text nothing is drawn, neither the one nor the other. A text
/// that is more than a QR code can carry cannot be here: the block's `fallback` is drawn.
public struct QRCode: PieceView {
    let piece: Piece
    public init(_ piece: Piece) { self.piece = piece }

    public var body: some View {
        let text = piece.says["text"].text, rows = Self.rows(of: text, low: true)
        if !rows.isEmpty {
            VStack(spacing: 10) {
                Squares(rows: rows)
                piece.draw(piece.says["below"]).fixedSize(horizontal: false, vertical: true)
            }
        } else if !text.isEmpty { Color.clear.frame(height: 0).onAppear { piece.cannot() } }
    }

    /// The squares of a QR code of some text, row by row: "1" where one is dark. None, where it is more than one can carry. `low`: it is as large as it can
    /// be in its room, and is held up in front of a camera; without it there is more to make up for what is in the way.
    @MainActor public static func rows(of text: String, low: Bool = false) -> [String] {
        if let last, last.text == text, last.low == low { return last.rows }
        let rows = text.isEmpty ? [] : made(of: text, low: low)
        last = (text, low, rows)
        return rows
    }
    /// (A view is drawn again more often than there is another text.)
    @MainActor private static var last: (text: String, low: Bool, rows: [String])?
    private static func made(of text: String, low: Bool) -> [String] {
        guard let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(text.utf8), "inputCorrectionLevel": low ? "L" : "M"]), let image = filter.outputImage else { return [] }
        let n = Int(image.extent.width)
        var grey = [UInt8](repeating: 255, count: n * n)
        CIContext().render(image, toBitmap: &grey, rowBytes: n, bounds: image.extent, format: .L8, colorSpace: nil)
        // Its white edge is left off: who draws it leaves room of its own.
        let dark = { (x: Int, y: Int) in grey[y * n + x] < 128 }
        guard let first = (0..<n).first(where: { dark($0, $0) }) else { return [] }
        return (first..<(n - first)).map { y in String((first..<(n - first)).map { dark($0, y) ? "1" : "0" }) }
    }
}

/// The squares, dark on white whatever the screen is, with the white edge that a camera needs.
private struct Squares: View {
    let rows: [String]

    var body: some View {
        let rows = rows.map(Array.init)
        Canvas { context, size in
            let cell = size.width / CGFloat(rows.count + 8), dark = cell + min(0.4, cell * 0.05)
            for (y, row) in rows.enumerated() {
                for (x, bit) in row.enumerated() where bit == "1" { context.fill(Path(CGRect(x: (CGFloat(x) + 4) * cell, y: (CGFloat(y) + 4) * cell, width: dark, height: dark)), with: .color(.black)) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}
