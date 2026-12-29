import Appd
import SwiftUI

// The part of CSS that a component may use, with the meaning it has there.

/// A colour as it was said: "#1b3a4b", with how much of it is seen ("#1b3a4b80"), a word of the theme, or one of these for
/// light and one for dark, "light-dark(#f6f3ec, #23211c)".
struct Tint: Equatable {
    private enum One: Equatable { case color(Shade), word(String) }
    private let light: One, dark: One

    init?(_ said: JSON) {
        guard case .string(let text) = said, !text.isEmpty else { return nil }
        if text.hasPrefix("light-dark("), text.hasSuffix(")") {
            let both = text.dropFirst(11).dropLast().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard both.count == 2, let light = Self.one(both[0]), let dark = Self.one(both[1]) else { return nil }
            (self.light, self.dark) = (light, dark)
        } else {
            guard let one = Self.one(text) else { return nil }
            (light, dark) = (one, one)
        }
    }

    /// Nothing is painted where nobody knows the word.
    @MainActor func color(_ around: Around) -> Color {
        switch around.dark ? dark : light {
        case .color(let shade): shade.color
        case .word(let word): around.theme.color(word, dark: around.dark) ?? .clear
        }
    }
    /// The colour itself, for a theme, whose words do not go by other words.
    func plain(dark: Bool) -> Shade? { if case .color(let shade) = dark ? self.dark : light { shade } else { nil } }

    private static func one(_ text: String) -> One? {
        guard text.hasPrefix("#") else { return text == "transparent" ? .color(Shade(all: 0)) : text.allSatisfy(\.isLetter) ? .word(text) : nil }
        var digits = String(text.dropFirst())
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        if digits.count == 6 { digits += "ff" }
        return digits.count == 8 ? UInt32(digits, radix: 16).map { .color(Shade(all: $0)) } : nil
    }
}

/// 0xrrggbbaa.
struct Shade: Equatable {
    let all: UInt32

    private func part(_ at: UInt32) -> Double { Double((all >> at) & 0xff) / 255 }
    var color: Color { Color(.sRGB, red: part(24), green: part(16), blue: part(8), opacity: part(0)) }
    /// Black or white, whichever is read better on it: WCAG's contrast is the same for both at this lightness.
    var readable: Shade {
        let light = [part(24), part(16), part(8)].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return Shade(all: 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2] > 0.179 ? 0x000000ff : 0xffffffff)
    }
}

/// The application's words for colours and for letters: `{ "ink": "#111111", "paper": "light-dark(#ffffff, #141412)",
/// "textStyle": { "title": { "fontFamily": "serif", "fontSize": 26 } } }`. What it does not say is as it always is.
public struct Theme: Equatable {
    private let colors: [String: Tint]
    let letters: [String: Style]

    /// `said`: what a shell's configuration says under `theme`; `accent`: what it says beside that.
    public init(_ said: JSON = .null, accent: String = "") {
        var all: [String: JSON] = [
            "ink": .string("light-dark(#111111, #f4f3f0)"), "soft": .string("light-dark(#6a6a6a, #a3a09a)"), "paper": .string("light-dark(#ffffff, #141412)"),
            "line": .string("light-dark(#e8e6e3, #34322d)"), "accent": .string("light-dark(#1d4ed8, #7ea2ff)"), "danger": .string("light-dark(#c6362c, #ff8a80)"),
        ]
        if !accent.isEmpty { all["accent"] = .string(accent) }
        if case .object(let own) = said { all.merge(own) { $1 } }
        colors = all.compactMapValues(Tint.init)
        // The system's own sizes, at the usual setting. As heavy as everywhere.
        let own: [String: (size: Double, weight: Double)] = ["largeTitle": (34, 700), "title": (28, 700), "headline": (17, 600), "body": (17, 400), "caption": (12, 400)]
        var letters = own.mapValues { ["fontSize": JSON.number($0.size), "fontWeight": .number($0.weight)] }
        if case .object(let words) = said["textStyle"] { for (word, style) in words { if case .object(let style) = style { letters[word, default: [:]].merge(style) { $1 } } } }
        self.letters = letters.mapValues { Style(.object($0)) }
    }
    /// The colour it has for a word, none where it has none. `onAccent` is for letters on the accent, and follows from it where the application says nothing.
    public func color(_ word: String, dark: Bool) -> Color? {
        (colors[word]?.plain(dark: dark) ?? (word == "onAccent" ? colors["accent"]?.plain(dark: dark)?.readable : nil))?.color
    }
}

/// How letters look. What a block does not say is as in the block around it, as in CSS.
struct Letters: Equatable {
    var size = 16.0, weight = 400.0, family = "", italic = false, height: Double?, spacing = 0.0, align = "", tabular = false, color = Tint(.string("ink"))!

    /// `textStyle` is what the theme has under that word, and what is said beside it counts more.
    func with(_ style: Style, _ theme: Theme) -> Letters {
        var it = style.textStyle.flatMap { theme.letters[$0] }.map { with($0, theme) } ?? self
        it.size = style.fontSize ?? it.size
        it.weight = style.fontWeight ?? it.weight
        it.family = style.fontFamily ?? it.family
        it.italic = style.italic ?? it.italic
        it.height = style.lineHeight ?? it.height
        it.spacing = style.letterSpacing ?? it.spacing
        it.align = style.textAlign ?? it.align
        it.tabular = style.tabular || it.tabular
        it.color = style.color ?? it.color
        return it
    }

    func font(_ around: Around) -> Font {
        let size = size * around.grow.of(size)
        let design: Font.Design? = switch family { case "serif": .serif; case "mono", "monospace": .monospaced; case "rounded": .rounded; default: nil }
        let font = design != nil || ["", "system", "sans-serif"].contains(family) ? Font.system(size: size, design: design) : Font.custom(family, fixedSize: size)
        let whole = tabular ? font.weight(bold).monospacedDigit() : font.weight(bold)
        return italic ? whole.italic() : whole
    }
    private var bold: Font.Weight {
        switch weight { case ..<150: .ultraLight; case ..<250: .thin; case ..<350: .light; case ..<450: .regular; case ..<550: .medium; case ..<650: .semibold; case ..<750: .bold; case ..<850: .heavy; default: .black }
    }
    var alignment: TextAlignment { align == "center" ? .center : align == "end" ? .trailing : .leading }
}

/// How much larger letters are than at the usual setting. Large ones grow less, as everywhere on the device.
struct Grow: Equatable {
    var text = 1.0, title = 1.0, large = 1.0
    func of(_ size: Double) -> Double { size >= 28 ? large : size >= 20 ? title : text }
}

/// What the device keeps for itself at the upper and the lower edge of the screen: a notch, a bar, the keyboard.
struct Rim: Equatable { var top = 0.0, bottom = 0.0 }

struct Style: Equatable {
    struct Gradient: Equatable { let colors: [Tint], angle: Double }
    struct Shadow: Equatable { let x: Double, y: Double, blur: Double, color: Tint? }

    // The box.
    /// `share`: how much of what it stands in, where that is what its width says, 0.8 for "80%".
    let width: Double?, share: Double?, height: Double?, minWidth: Double?, maxWidth: Double?, minHeight: Double?, maxHeight: Double?
    let flex: Double?, aspectRatio: Double?, margin: EdgeInsets
    private(set) var padding: EdgeInsets
    /// The box of what scrolls: its padding is inside, and moves with what is in it.
    var bare: Style { var bare = self; bare.padding = EdgeInsets(); return bare }
    /// With so much more room inside.
    func within(_ rim: Rim) -> Style { var it = self; it.padding.top += rim.top; it.padding.bottom += rim.bottom; return it }
    /// Whether that is its to take, or that of what is in it: a row that says nothing of itself hands it on.
    @MainActor func takes(_ block: Block) -> Bool {
        ![.row, .column, .layers].contains(block.kind) || padding != EdgeInsets() || background != nil || gradient != nil || borderWidth > 0
    }
    let left: Double?, top: Double?, right: Double?, bottom: Double?
    /// Nothing says how high it is, so it is as high as what is in it, and has nothing to scroll by itself.
    var isAsHighAsItsContent: Bool { height == nil && maxHeight == nil && flex == nil && (top == nil || bottom == nil) }
    let gap: Double, alignItems: String, /** Where it is a row of a table: a cell stands in the middle, as in a browser. */ alignCells: String, justifyContent: String, alignSelf: String?, justifySelf: String?, wraps: Bool
    // How it looks.
    let clips: Bool, background: Tint?, gradient: Gradient?, borderColor: Tint?, borderWidth: Double, radius: Double, shadow: Shadow?, opacity: Double
    let rotate: Double, scale: Double, move: CGSize, zIndex: Double
    // The letters in it, and what a path is filled and drawn with.
    let color: Tint?, fontFamily: String?, fontSize: Double?, fontWeight: Double?, italic: Bool?, lineHeight: Double?, letterSpacing: Double?, textAlign: String?, textStyle: String?, decoration: String?, tabular: Bool
    let fill: Tint?, stroke: Tint?, strokeWidth: Double, cap: CGLineCap

    init(_ said: JSON) {
        func number(_ name: String) -> Double? { said[name].number }
        func word(_ name: String) -> String? { if case .string(let word) = said[name] { word } else { nil } }
        /// The narrower word wins: `paddingLeft` over `paddingX` over `padding`.
        func edges(_ name: String) -> EdgeInsets {
            let all = number(name) ?? 0, x = number("\(name)X") ?? all, y = number("\(name)Y") ?? all
            return EdgeInsets(top: number("\(name)Top") ?? y, leading: number("\(name)Left") ?? x, bottom: number("\(name)Bottom") ?? y, trailing: number("\(name)Right") ?? x)
        }
        share = word("width").flatMap { said in Int(said.dropLast()).flatMap { (1...100).contains($0) && said == "\($0)%" ? Double($0) / 100 : nil } }
        (width, height, minWidth, maxWidth, minHeight, maxHeight) = (number("width"), number("height"), number("minWidth"), number("maxWidth"), number("minHeight"), number("maxHeight"))
        (flex, aspectRatio, padding, margin) = (number("flex"), number("aspectRatio"), edges("padding"), edges("margin"))
        (left, top, right, bottom) = (number("left"), number("top"), number("right"), number("bottom"))
        (gap, alignItems, alignCells, justifyContent) = (number("gap") ?? 0, word("alignItems") ?? "stretch", word("alignItems") ?? "center", word("justifyContent") ?? "start")
        (alignSelf, justifySelf, wraps) = (word("alignSelf"), word("justifySelf"), word("flexWrap") == "wrap")
        (clips, background) = (word("overflow") == "hidden", Tint(said["background"]))
        let gradient = said["gradient"], shadow = said["boxShadow"]
        self.gradient = gradient.isNull ? nil : Gradient(colors: gradient["colors"].list.compactMap(Tint.init), angle: gradient["angle"].number ?? 180)
        (borderColor, borderWidth, radius) = (Tint(said["borderColor"]), number("borderWidth") ?? 0, number("borderRadius") ?? 0)
        self.shadow = shadow.isNull ? nil : Shadow(x: shadow["x"].number ?? 0, y: shadow["y"].number ?? 0, blur: shadow["blur"].number ?? 0, color: Tint(shadow["color"]) ?? Tint(.string("#00000033")))
        (opacity, rotate, scale, zIndex) = (number("opacity") ?? 1, number("rotate") ?? 0, number("scale") ?? 1, number("zIndex") ?? 0)
        move = CGSize(width: number("translateX") ?? 0, height: number("translateY") ?? 0)
        (color, fontFamily, fontSize, fontWeight) = (Tint(said["color"]), word("fontFamily"), number("fontSize"), number("fontWeight"))
        (italic, lineHeight, letterSpacing) = (word("fontStyle").map { $0 == "italic" }, number("lineHeight"), number("letterSpacing"))
        (textAlign, textStyle, decoration, tabular) = (word("textAlign"), word("textStyle"), word("textDecoration"), word("fontVariantNumeric") == "tabular-nums")
        (fill, stroke, strokeWidth, cap) = (Tint(said["fill"]), Tint(said["stroke"]), number("strokeWidth") ?? 1, ["round": .round, "square": .square][word("strokeLinecap") ?? ""] ?? .butt)
    }
}
