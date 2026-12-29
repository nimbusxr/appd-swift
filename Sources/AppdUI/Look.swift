import Appd
import AppdBlocks
import SwiftUI

/// The colours everything here is drawn with: the application's own words for them, and where it says nothing, these. Each is one for
/// light and one for dark.
public enum Look {
    public static var ink: Color { Palette.now("ink") }
    public static var soft: Color { Palette.now("soft") }
    public static var faint: Color { Palette.now("faint") }
    public static var line: Color { Palette.now("line") }
    public static var wash: Color { Palette.now("wash") }
    /// What everything stands on, and letters on `ink`.
    public static var paper: Color { Palette.now("paper") }
    public static var signal: Color { Palette.now("signal") }
    public static var good: Color { Palette.now("good") }
    /// Letters on the accent: black or white, whichever is read better there.
    public static var onAccent: Color { Palette.now("onAccent") }
    public static var made: Color { Palette.now("made") }
    public static let way = Color(hex: "#1d6ff2")

    /// By the names building blocks have for them (as this library's stylesheet on the web).
    static func theme(_ shell: Shell? = nil) -> Theme {
        var words: [String: JSON] = [
            "ink": "light-dark(#111111, #f4f3f0)", "soft": "light-dark(#6a6a6a, #a3a09a)", "faint": "light-dark(#9a9a9a, #7f7c76)", "line": "light-dark(#e8e6e3, #34322d)",
            "wash": "light-dark(#f5f4f2, #201f1c)", "paper": "light-dark(#ffffff, #141412)", "signal": "light-dark(#e4002b, #ec2f4b)", "good": "light-dark(#0a7a4b, #4cc38a)",
            "info": "light-dark(#1d4ed8, #7ea2ff)", "accent": "light-dark(#111111, #f4f3f0)", "made": "light-dark(#0b3b8c, #a9c1ff)",
        ].mapValues { .string($0) }
        if let shell, !shell.accent.isEmpty { words["accent"] = .string(shell.accent) }
        if case .object(let own) = shell?.theme { words.merge(own) { $1 } }
        return Theme(.object(words))
    }

    /// The ground and the words of a tone: "good", "warn", "info", "loud".
    public static func tone(_ name: String) -> (ground: Color, words: Color) {
        let dark = Palette.now.dark
        switch name {
        case "good": return (Color(hex: dark ? "#12301f" : "#e7f5ee"), Color(hex: dark ? "#8fe0b4" : "#075e3a"))
        case "warn": return (Color(hex: dark ? "#38260d" : "#fff4e5"), Color(hex: dark ? "#f7c078" : "#8a4b08"))
        case "info": return (Color(hex: dark ? "#1a2542" : "#eef3ff"), Color(hex: dark ? "#a9c1ff" : "#1e3a8a"))
        case "loud": return (signal, .white)
        default: return (wash, ink)
        }
    }
}

/// What the colours go by just now. A view that reads one is drawn again when it is another.
@Observable final class Palette {
    static let now = Palette()
    var theme = Look.theme()
    var dark = false
    func callAsFunction(_ word: String) -> Color { theme.color(word, dark: dark) ?? .clear }
}

public extension Color {
    /// A color as a description writes it: "#d9cdbd".
    init(hex: String) {
        let (r, g, b) = rgb(hex)
        self.init(red: r, green: g, blue: b)
    }
}

public func rgb(_ hex: String) -> (Double, Double, Double) {
    var value: UInt64 = 0
    let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    guard digits.count == 6, Scanner(string: digits).scanHexInt64(&value) else { return (0.85, 0.87, 0.9) }
    return (Double((value >> 16) & 0xff) / 255, Double((value >> 8) & 0xff) / 255, Double(value & 0xff) / 255)
}

/// The application's mark, as it gave it, on its colour; the brand's first letter when it gave none.
struct Mark: View {
    let color: Color
    var brand = ""
    var picture = ""

    var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(color).frame(width: 28, height: 28)
            .overlay {
                if let drawn { Image(uiImage: drawn).resizable() }
                else { Text(brand.prefix(1).uppercased()).font(.system(size: 16, weight: .bold)).foregroundStyle(Look.onAccent) }
            }
            .accessibilityHidden(true)
    }

    private var drawn: UIImage? {
        guard let comma = picture.firstIndex(of: ","), let data = Data(base64Encoded: String(picture[picture.index(after: comma)...])) else { return nil }
        return UIImage(data: data)
    }
}
