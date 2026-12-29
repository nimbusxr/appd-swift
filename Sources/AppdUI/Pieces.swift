import Appd
import AppdBlocks
import AppdPieces
import SwiftUI

/// One piece of a screen, drawn with this device's controls: the app's own way, if it has one.
/// A piece nobody here knows is left out.
struct PieceView: View {
    let piece: JSON
    let panel: Panel
    @Environment(AppdApp.self) private var app
    @Environment(Over.self) private var over
    @Environment(\.openPlace) private var open
    @Environment(\.here) private var here
    @Environment(\.accent) private var accent
    @Environment(\.wide) private var wide
    @Environment(\.design) private var design

    /// What `body` draws, by name.
    static let names: Set<String> = ["text", "notice", "banner", "cards", "gallery", "bullets", "items", "lines", "choice", "field", "action", "links", "link", "table", "tag", "steps", "code", "scan", "present", "slip", "follow", "by", "empty"]

    private var own: AnyView? {
        guard case .object(let said) = piece, let name = said.keys.first(where: { design.components[$0] != nil }), let draw = design.components[name] else { return nil }
        return draw(Drawn(it: piece[name], piece: piece, panel: panel))
    }

    var body: some View {
        if let own { own }
        else if piece.has("blocks") { Drawing(blocks: piece["blocks"], panel: panel) }
        else if piece.has("text") { words }
        else if piece.has("notice") { notice }
        else if piece.has("banner") { Banner(banner: piece["banner"]) }
        else if piece.has("cards") { Cards(Drawn(it: piece["cards"], piece: piece, panel: panel)) }
        else if piece.has("gallery") { Gallery(pictures: piece["gallery"]["pictures"].list, media: app.shell.media) }
        else if piece.has("bullets") { bullets }
        else if piece.has("items") { Items(items: piece["items"].list, panel: panel) }
        else if piece.has("lines") { lines }
        else if piece.has("choice") { Choice(choice: piece["choice"], panel: panel) }
        else if piece.has("field") { Field(field: piece["field"], panel: panel) }
        else if piece.has("action") { ActionButton(said: piece["action"], panel: panel, fallback: panel.slot == "side" ? "primary wide" : "primary") }
        else if piece.has("links") { links }
        else if piece.has("link") { link }
        else if piece.has("table") { Table(table: piece["table"], panel: panel) }
        else if piece.has("tag") { Tag(text: piece["tag"]["text"].text, tone: piece["tag"]["tone"].text) }
        else if piece.has("steps") { steps }
        else if piece.has("code") { Code(code: piece["code"]) }
        else if piece.has("scan") { scan }
        else if piece.has("present") { Present(offer: piece["present"], panel: panel) }
        else if piece.has("slip") { Slip(slip: piece["slip"], panel: panel) }
        else if piece.has("follow") {
            Label { Text(piece["follow"]["says"].text).font(.footnote) } icon: { Image(systemName: "location.fill").foregroundStyle(Look.way) }
                .foregroundStyle(Look.soft).frame(maxWidth: .infinity, alignment: .leading)
        }
        else if piece.has("by") { By(whose: piece["by"].text) }
        else if piece.has("empty") { empty }
    }

    @ViewBuilder
    private var words: some View {
        let text = piece["text"].text
        if panel.slot == "announce" {
            Text(text).font(.footnote).foregroundStyle(Look.paper).multilineTextAlignment(.center)
        } else {
            switch piece["tone"].text {
            case "quiet": Text(text).font(.subheadline).foregroundStyle(Look.soft)
            case "strong": Text(text).font(.body.weight(.semibold))
            case "title": Text(text).font(.system(size: wide ? 34 : 27, weight: .bold)).tracking(-0.8).accessibilityAddTraits(.isHeader)
            case "eyebrow": Text(text.uppercased()).font(.caption.weight(.semibold)).tracking(1.1).foregroundStyle(Look.soft).accessibilityLabel(text)
            default: Text(text).font(.body)
            }
        }
    }

    private var notice: some View {
        let tone = Look.tone(piece["notice"]["tone"].text.isEmpty ? "info" : piece["notice"]["tone"].text)
        return Text(piece["notice"]["text"].text)
            .font(.subheadline.weight(.medium)).foregroundStyle(tone.words)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone.ground, in: RoundedRectangle(cornerRadius: 12))
    }

    private var bullets: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(piece["bullets"].list.enumerated()), id: \.offset) { _, fact in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Circle().fill(Look.faint).frame(width: 4.5, height: 4.5).offset(y: -3)
                    Text(fact.text).font(.subheadline)
                }
            }
        }
    }

    private var lines: some View {
        VStack(spacing: 9) {
            ForEach(Array(piece["lines"].list.enumerated()), id: \.offset) { _, line in
                let sum = line["strong"].isTrue, less = line["value"].text.hasPrefix("-")
                if sum { Divider().overlay(Look.line) }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(line["label"].text)
                    if !line["note"].text.isEmpty { Text(line["note"].text).font(.caption).foregroundStyle(Look.soft) }
                    By(whose: line["by"].text)
                    Spacer(minLength: 8)
                    Text(line["value"].text).monospacedDigit().foregroundStyle(less ? Look.good : Look.ink)
                }
                .font(sum ? .body.weight(.bold) : .subheadline)
            }
        }
    }

    /// Places to go, side by side: the departments under the brand.
    private var links: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                ForEach(Array(piece["links"].list.enumerated()), id: \.offset) { _, link in
                    let here = link["to"].place == here
                    Button { open(link["to"].place) } label: {
                        Text(link["label"].text).font(.subheadline.weight(here ? .semibold : .regular))
                            .foregroundStyle(here ? Look.ink : Look.soft)
                            .padding(.bottom, 9)
                            .overlay(alignment: .bottom) { Rectangle().fill(here ? Look.ink : .clear).frame(height: 2) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(here ? [.isLink, .isSelected] : .isLink)
                }
            }
            .padding(.horizontal, wide ? 24 : 16)
        }
    }

    @ViewBuilder
    private var link: some View {
        let label = piece["link"]["label"].text, to = piece["link"]["to"].place
        if piece["link"]["style"].text == "button" {
            Button { open(to) } label: { Text(label).frame(maxWidth: .infinity) }
                .buttonStyle(Pressable(style: "primary wide", accent: accent))
                .accessibilityAddTraits(.isLink)
        } else if panel.slot == "announce" {
            Button(label) { open(to) }.font(.footnote.weight(.medium)).foregroundStyle(Look.paper).underline()
                .accessibilityAddTraits(.isLink)
        } else {
            Button { open(to) } label: {
                HStack(spacing: 5) { Text(label); Image(systemName: "arrow.right").font(.footnote.weight(.semibold)) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label).accessibilityAddTraits(.isLink)
        }
    }

    private var steps: some View {
        let all = piece["steps"].list
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.offset) { at, step in
                let state = step["state"].text
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Circle().fill(state == "done" ? Look.good : Look.paper)
                            .overlay(Circle().strokeBorder(state == "next" || state.isEmpty ? Look.line : Look.good, lineWidth: 2))
                            .frame(width: 14, height: 14).padding(.top, 4)
                        if at < all.count - 1 { Rectangle().fill(state == "done" ? Look.good : Look.line).frame(width: 2).frame(maxHeight: .infinity) }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(step["label"].text).font(.subheadline.weight(.semibold))
                        if !step["note"].text.isEmpty { Text(step["note"].text).font(.footnote).foregroundStyle(Look.soft) }
                    }
                    .foregroundStyle(state == "next" ? Look.faint : Look.ink)
                    .padding(.bottom, at < all.count - 1 ? 20 : 0)
                }
                // The line between two steps is as long as what is said of the first, however tall
                // what stands beside them is.
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var scan: some View {
        Button { over.scanning = Scan(scan: piece["scan"], panel: panel) } label: {
            HStack(spacing: 9) { Image(systemName: "barcode.viewfinder"); Text(piece["scan"]["label"].text) }.frame(maxWidth: .infinity)
        }
        .buttonStyle(Pressable(style: "\(piece["scan"]["style"].text.isEmpty ? "primary" : piece["scan"]["style"].text) wide", accent: accent))
        .accessibilityLabel(piece["scan"]["label"].text)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Icon(piece["empty"]["icon"].text.isEmpty ? "box" : piece["empty"]["icon"].text)
                .font(.system(size: 30, weight: .light)).foregroundStyle(Look.faint)
            Text(piece["empty"]["title"].text).font(.headline)
            if !piece["empty"]["text"].text.isEmpty { Text(piece["empty"]["text"].text).font(.subheadline).foregroundStyle(Look.soft).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 34)
    }
}

// ---- pictures -----------------------------------------------------------------------------------

/// A picture: its tint at once, the picture over it when it has arrived, in a size that suits
/// the room it has.
public struct Shot: View {
    let picture: JSON
    let media: String
    let ratio: CGFloat?
    let large: Bool

    public init(picture: JSON, media: String, ratio: CGFloat? = nil, large: Bool = false) { self.picture = picture; self.media = media; self.ratio = ratio; self.large = large }

    public var body: some View {
        let tint = picture["tint"].text.isEmpty ? Look.wash : Color(hex: picture["tint"].text)
        let key = picture["key"].text
        Group { if let ratio { Color.clear.aspectRatio(ratio, contentMode: .fit) } else { Color.clear } }
            .overlay {
                if !key.isEmpty, !media.isEmpty, let url = URL(string: "\(media)/\(key)-\(large ? 1280 : 640).webp") {
                    Photo(url, comes: .easeOut(duration: 0.3)) { image in
                        if let image { image.resizable().scaledToFill() }
                    }
                    // A picture that fills its box is larger than it: what is cut off must not
                    // be touched in place of the button beside it.
                    .allowsHitTesting(false)
                }
            }
            .background(tint)
            .clipped()
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(picture["alt"].text)
            .accessibilityAddTraits(.isImage)
            .accessibilityHidden(picture["alt"].text.isEmpty)
    }
}

struct Tag: View {
    let text: String
    let tone: String

    var body: some View {
        let look = Look.tone(tone)
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(look.words)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(look.ground, in: Capsule())
    }
}

/// What is on: a picture with a few words over it, and somewhere to go.
struct Banner: View {
    let banner: JSON
    @Environment(AppdApp.self) private var app
    @Environment(\.openPlace) private var open
    @Environment(\.wide) private var wide
    @Environment(\.room) private var room

    var body: some View {
        let tone = banner["tone"].text, slim = banner["slim"].isTrue, to = banner["to"].place
        let ground: Color = tone == "loud" ? Look.signal : Look.ink
        let size: CGFloat = slim ? 20 : tone == "loud" ? (wide ? 40 : 30) : (wide ? 36 : 27)
        VStack(alignment: .leading, spacing: slim ? 3 : 8) {
            if !banner["eyebrow"].text.isEmpty {
                Text(banner["eyebrow"].text.uppercased()).font(.caption.weight(.semibold)).tracking(1.2).opacity(0.85)
                    .accessibilityLabel(banner["eyebrow"].text)
            }
            Text(banner["title"].text).font(.system(size: size, weight: .bold)).tracking(-0.6)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if !banner["text"].text.isEmpty { Text(banner["text"].text).font(slim ? .footnote : .subheadline).opacity(0.92).fixedSize(horizontal: false, vertical: true) }
            if !banner["cta"].text.isEmpty {
                Button { open(to) } label: {
                    Text(banner["cta"].text).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink)
                        .padding(.horizontal, 16).padding(.vertical, 9).background(Look.paper, in: Capsule())
                }
                .buttonStyle(.plain).padding(.top, 6)
                .accessibilityAddTraits(.isLink)
            }
        }
        .foregroundStyle(.white)
        // On a screen partly open, its words are on the first page: none are over the fold.
        .frame(maxWidth: min(wide ? 520 : .infinity, room?.fold.map { $0.from - 24 - 34 } ?? .infinity), alignment: .leading)
        .padding(slim ? 16 : wide ? 34 : 22)
        .frame(maxWidth: .infinity, minHeight: slim ? 0 : tone == "brand" || tone.isEmpty ? (wide ? 360 : 300) : (wide ? 220 : 190), alignment: slim ? .leading : .bottomLeading)
        .background {
            ZStack {
                ground
                if !banner["picture"].isNull {
                    Shot(picture: banner["picture"], media: app.shell.media, large: true).accessibilityHidden(true)
                    LinearGradient(colors: [ground.opacity(tone == "brand" || tone.isEmpty ? 0.78 : 0.94), ground.opacity(tone == "brand" || tone.isEmpty ? 0.05 : 0.35)], startPoint: wide ? .leading : .bottom, endPoint: wide ? .trailing : .top)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: slim ? 14 : 20))
        .contentShape(Rectangle())
        .onTapGesture { open(to) }
    }
}

/// Things to choose from. `beside` is what an app says next to a card's button: how many there are, say.
public struct Cards: View {
    private let cards: JSON
    private let panel: Panel
    private let beside: (JSON) -> AnyView?
    @Environment(AppdApp.self) private var app
    @Environment(\.openPlace) private var open
    @Environment(\.wide) private var wide
    @Environment(\.room) private var room
    @Environment(\.accent) private var accent

    public init(_ at: Drawn, beside: @escaping (JSON) -> AnyView? = { _ in nil }) { cards = at.it; panel = at.panel; self.beside = beside }

    public var body: some View {
        let layout = cards["layout"].text
        let least: CGFloat = layout == "tiles" ? (wide ? 260 : 220) : layout == "keys" ? 132 : (wide ? 190 : 150)
        let ratio: CGFloat = layout == "tiles" ? 5 / 4 : layout == "keys" ? 4 / 3 : 4 / 5
        let between: CGFloat = layout == "keys" ? 10 : 14
        let laid = wide ? room?.columns(cards["items"].list.count, least: least, spacing: between, margin: 24) : nil
        // The two pages of a folded screen are not as wide: their pictures are as tall.
        let tall = room?.fold == nil ? nil : laid.map { $0.card / ratio }
        LazyVGrid(columns: laid?.grid ?? [GridItem(.adaptive(minimum: least), spacing: between, alignment: .top)], alignment: .leading, spacing: layout == "keys" ? 10 : 22) {
            ForEach(Array(cards["items"].list.enumerated()), id: \.offset) { _, card in
                VStack(alignment: .leading, spacing: 8) {
                    Shot(picture: card["picture"], media: app.shell.media, ratio: tall == nil ? ratio : nil, large: layout == "tiles")
                        .frame(height: tall)
                        .clipShape(RoundedRectangle(cornerRadius: layout == "keys" ? 9 : 14))
                        .overlay(alignment: .topLeading) {
                            if !card["tag"].text.isEmpty {
                                let loud = card["tagTone"].text == "loud"
                                Text(card["tag"].text).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(loud ? .white : Look.ink)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(loud ? Look.signal : Look.paper, in: Capsule())
                                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1).padding(9)
                            }
                        }
                        .onTapGesture { open(card["to"].place) }
                        .accessibilityHidden(!card["to"].text.isEmpty)
                    VStack(alignment: .leading, spacing: 3) {
                        if card["to"].text.isEmpty {
                            Text(card["title"].text).font(.subheadline.weight(.semibold)).lineLimit(2)
                        } else {
                            Button { open(card["to"].place) } label: {
                                Text(card["title"].text).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(.isLink)
                        }
                        if !card["note"].text.isEmpty { Text(card["note"].text).font(.footnote).foregroundStyle(Look.soft).lineLimit(2) }
                        let more = beside(card)
                        if more != nil || !card["action"].isNull {
                            HStack(alignment: .center, spacing: 8) {
                                if let more { more }
                                Spacer(minLength: 0)
                                if !card["action"].isNull { ActionButton(said: card["action"], panel: panel, fallback: "small primary") }
                            }
                            .padding(.top, 2)
                        }
                    }
                }
            }
        }
    }
}

/// One thing's pictures: one large, the others to pick from.
struct Gallery: View {
    let pictures: [JSON]
    let media: String
    @State private var shown = 0

    var body: some View {
        VStack(spacing: 10) {
            if pictures.indices.contains(shown) {
                Shot(picture: pictures[shown], media: media, ratio: 1, large: true).clipShape(RoundedRectangle(cornerRadius: 20))
            }
            if pictures.count > 1 {
                HStack(spacing: 8) {
                    ForEach(Array(pictures.enumerated()), id: \.offset) { at, picture in
                        Button { shown = at } label: {
                            Shot(picture: picture, media: media, ratio: 1).frame(width: 64).clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(at == shown ? Look.ink : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain).accessibilityLabel("Picture \(at + 1)")
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

/// Things one per row.
struct Items: View {
    let items: [JSON]
    let panel: Panel
    @Environment(AppdApp.self) private var app
    @Environment(\.openPlace) private var open

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { at, item in
                if at > 0 { Divider().overlay(Look.line) }
                HStack(alignment: .top, spacing: 12) {
                    if !item["picture"].isNull {
                        Shot(picture: item["picture"], media: app.shell.media, ratio: 1).frame(width: 76).clipShape(RoundedRectangle(cornerRadius: 12))
                            .onTapGesture { open(item["to"].place) }
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        if item["to"].text.isEmpty {
                            Text(item["title"].text).font(.subheadline.weight(.semibold))
                        } else {
                            Button { open(item["to"].place) } label: {
                                Text(item["title"].text).font(.subheadline.weight(.semibold)).foregroundStyle(Look.ink).multilineTextAlignment(.leading)
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(.isLink)
                        }
                        if !item["note"].text.isEmpty { Text(item["note"].text).font(.footnote).foregroundStyle(Look.soft) }
                        if !item["count"].isNull { count(item) }
                    }
                    .opacity(item["state"].text == "done" ? 0.55 : 1)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 6) {
                        if !item["value"].text.isEmpty { Text(item["value"].text).font(.subheadline.weight(.semibold)).monospacedDigit() }
                        if !item["tag"].text.isEmpty { Tag(text: item["tag"].text, tone: item["tagTone"].text) }
                        if !item["action"].isNull { ActionButton(said: item["action"], panel: panel, fallback: "small plain") }
                        if !item["remove"].isNull {
                            let remove = item["remove"]
                            Button(remove["label"].text.isEmpty ? "Remove" : remove["label"].text) { panel.action(remove).press() }
                                .font(.footnote).foregroundStyle(Look.soft).underline()
                                .accessibilityLabel(remove["name"].text.isEmpty ? "Remove" : remove["name"].text)
                        }
                    }
                }
                .padding(.vertical, 13)
            }
        }
    }

    private func count(_ item: JSON) -> some View {
        let count = item["count"], title = item["title"].text
        return HStack(spacing: 0) {
            Button { panel.action(count["fewer"]).press() } label: { Image(systemName: "minus").frame(width: 34, height: 32) }
                .accessibilityLabel(count["fewer"]["name"].text.isEmpty ? "One fewer \(title)" : count["fewer"]["name"].text)
            Text(count["value"].text).font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 26)
            Button { panel.action(count["more"]).press() } label: { Image(systemName: "plus").frame(width: 34, height: 32) }
                .accessibilityLabel(count["more"]["name"].text.isEmpty ? "One more \(title)" : count["more"]["name"].text)
        }
        .font(.footnote.weight(.semibold)).foregroundStyle(Look.ink)
        .overlay(Capsule().strokeBorder(Look.line))
        .padding(.top, 3)
    }
}

/// One of several.
struct Choice: View {
    let choice: JSON
    let panel: Panel
    @Environment(Form.self) private var form
    @Environment(\.accent) private var accent

    var body: some View {
        let name = choice["name"].text, now = form.values[name], offered = choice["options"].list.map { $0["value"].text }
        VStack(alignment: .leading, spacing: 8) {
            Text(choice["label"].text).font(.footnote.weight(.semibold)).foregroundStyle(Look.soft)
            VStack(spacing: 8) {
                ForEach(Array(choice["options"].list.enumerated()), id: \.offset) { _, option in
                    let picked = option["value"].text == now
                    Button { form.choose(name, option["value"].text, in: panel) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: picked ? "largecircle.fill.circle" : "circle").foregroundStyle(picked ? accent : Look.faint)
                            Text(option["label"].text).foregroundStyle(Look.ink).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text(option["hint"].text).foregroundStyle(Look.soft).monospacedDigit()
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 13).padding(.vertical, 12)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(picked ? accent : Look.line, lineWidth: picked ? 1.6 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // Its name is what it is; what it costs or when it expires is said after it.
                    .accessibilityLabel(option["label"].text)
                    .accessibilityValue(option["hint"].text)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
        }
        // It starts on its first option, and falls back to it when what was chosen is no longer
        // offered, or somebody else is here.
        .onChange(of: now == nil ? [] : offered, initial: true) {
            if let now = offered.first(where: { $0 == form.values[name] }) ?? offered.first { form.choose(name, now, in: panel) }
        }
    }
}

/// Something to type.
struct Field: View {
    let field: JSON
    let panel: Panel
    @Environment(AppdApp.self) private var app
    @Environment(Form.self) private var form
    @Environment(Forms.self) private var forms

    var body: some View {
        let name = field["name"].text, kind = field["kind"].text, label = field["label"].text
        let typed = Binding(get: { form.values[name] ?? "" }, set: { form.type(name, $0, in: panel) })
        let wrong = buttons.lazy.compactMap { panel.action($0).outcome?.fields[name] }.first
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Look.soft).accessibilityHidden(true)
            Group {
                if kind == "password" || kind == "pin" { SecureField("", text: typed) } else { TextField("", text: typed) }
            }
            .keyboardType(kind == "email" ? .emailAddress : kind == "number" || kind == "pin" ? .numberPad : .default)
            // What is hidden iOS takes for a password, and offers to save it. A code for one time it does not.
            .textContentType(kind == "email" ? .username : kind == "password" ? .password : kind == "pin" ? .oneTimeCode : nil)
            .textInputAutocapitalization(kind == "text" ? .words : .never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit { submit() }
            .padding(.horizontal, 13).frame(height: 46)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(wrong == nil ? Look.line : Look.signal, lineWidth: 1.2))
            .accessibilityLabel(label)
            if let wrong { Text(wrong).font(.footnote).foregroundStyle(Look.signal) }
        }
        // It is there again for whoever comes back to the screen, and has to be on the screen again for its buttons.
        .onAppear { if let text = form.values[name] { panel.put(name, text) } }
    }

    private var buttons: [JSON] { panel.pieces.filter { $0.has("action") }.map { $0["action"] } }

    /// Return does what the panel's main button does.
    private func submit() {
        guard let main = buttons.first(where: { !$0["style"].text.contains("plain") }) else { return }
        forms.press(panel.action(main), in: panel, of: app)
    }
}

/// Rows and columns.
struct Table: View {
    let table: JSON
    let panel: Panel

    var body: some View {
        let columns = table["columns"].list.map(\.text)
        let rows = table["rows"].list.map(\.list)
        let numeric = columns.indices.map { column in rows.contains { $0.indices.contains(column) && isNumber($0[column].text) } }
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
            GridRow {
                ForEach(Array(columns.enumerated()), id: \.offset) { at, column in
                    Text(column).font(.caption.weight(.semibold)).foregroundStyle(Look.soft)
                        .gridColumnAlignment(numeric[at] ? .trailing : .leading)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Divider().overlay(Look.line)
                GridRow(alignment: .center) {
                    ForEach(Array(row.enumerated()), id: \.offset) { at, value in
                        if !value["action"].isNull {
                            ActionButton(said: value["action"], panel: panel, fallback: "small plain").gridColumnAlignment(.trailing)
                        } else if !value["tag"].isNull {
                            Tag(text: value["tag"]["text"].text, tone: value["tag"]["tone"].text)
                        } else if at == 0 {
                            // The first column takes the room that is left, so a table is as wide as its panel.
                            Text(value.text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(value.text).font(.subheadline).monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    private func isNumber(_ text: String) -> Bool {
        !text.isEmpty && text.range(of: #"^-?\$?[\d.,]+$"#, options: .regularExpression) != nil
    }
}

/// The squares of a code, as large as its room.
struct Squares: View {
    let rows: [String]
    let name: String

    var body: some View {
        let rows = rows.map(Array.init)
        Canvas { context, size in
            let n = CGFloat(rows.count + 4), cell = size.width / n
            // A hair wider than it is, so no line shows between two dark ones.
            let dark = cell + min(0.4, cell * 0.05)
            for (y, row) in rows.enumerated() {
                for (x, bit) in row.enumerated() where bit == "1" {
                    context.fill(Path(CGRect(x: (CGFloat(x) + 2) * cell, y: (CGFloat(y) + 2) * cell, width: dark, height: dark)), with: .color(.black))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Look.line))
        .accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(.isImage)
    }
}

/// A button to show who this device's person is, for one thing to be done for them; and once
/// it was, the word they were given on it.
struct Present: View {
    let offer: JSON
    let panel: Panel
    @Environment(AppdApp.self) private var app
    @Environment(Over.self) private var over
    @State private var slip: JSON?
    @State private var busy = false
    @Environment(\.accent) private var accent
    @Environment(\.design) private var design

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let slip {
                Text(slip["says"].text)
                    .font(.subheadline.weight(.medium)).foregroundStyle(Look.tone("good").words)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Look.tone("good").ground, in: RoundedRectangle(cornerRadius: 12))
                Text(design.words.signedBy(slip["by"].text)).font(.footnote).foregroundStyle(Look.soft)
            }
            if app.keyed {
                Button {
                    guard !busy else { return }
                    busy = true
                    Task {
                        if let showing = await panel.show(offer, reason: design.words.confirm(offer["label"].text)) { over.showing = showing }
                        busy = false
                    }
                } label: { Text(offer["label"].text).frame(maxWidth: .infinity) }
                    .buttonStyle(Pressable(style: "primary wide", accent: accent))
                    .opacity(busy ? 0.6 : 1)
            }
        }
        .task(id: app.slips) { slip = await panel.slip(for: offer) }
    }
}

/// What a device gives back for that: a code for the person's own device to read.
struct Slip: View {
    let slip: JSON
    let panel: Panel
    @State private var code = ""
    @Environment(\.design) private var design

    var body: some View {
        VStack(spacing: 10) {
            if !code.isEmpty {
                Squares(rows: QRCode.rows(of: code, low: true), name: design.words.slip).frame(maxWidth: 320)
                if !slip["caption"].text.isEmpty { Text(slip["caption"].text).font(.footnote).foregroundStyle(Look.soft).multilineTextAlignment(.center) }
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: slip["id"].text) { code = await panel.slip(shown: slip["id"].text) }
    }
}

/// The code itself, on the whole screen, for the other device's camera; and then the other
/// way round.
struct ShowSheet: View {
    let showing: Showing
    @State private var reading: Scan?
    @Environment(AppdApp.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(\.design) private var design

    var body: some View {
        InSight {
            Text(showing.offer["label"].text).font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
            Squares(rows: QRCode.rows(of: showing.code, low: true), name: design.words.yourCode).frame(maxWidth: 420)
            VStack(spacing: 16) {
                Text(showing.offer["caption"].text).font(.body.weight(.semibold)).multilineTextAlignment(.center)
                Text(design.words.shows(showing.minutes)).font(.footnote).foregroundStyle(Look.soft).multilineTextAlignment(.center)
                // What the page would say under this sheet.
                if let notice = app.notice, notice.refused { Text(design.words.of(notice)).font(.subheadline.weight(.medium)).foregroundStyle(Look.signal).multilineTextAlignment(.center) }
                Button { reading = Scan(scan: .object(["label": .string(design.words.answerBack)]), panel: showing.panel) } label: { Text(design.words.answerBack).frame(maxWidth: .infinity) }
                    .buttonStyle(Pressable(style: "primary wide", accent: accent))
                Button { dismiss() } label: { Text("Close").frame(maxWidth: .infinity) }.buttonStyle(Pressable(style: "plain wide", accent: accent))
            }
        }
        .presentationDetents([.large])
        .sheet(item: $reading) { ScanSheet(asked: $0) }
    }
}

/// A code to show someone: its squares, and the same in letters.
struct Code: View {
    let code: JSON

    var body: some View {
        VStack(spacing: 10) {
            Squares(rows: QRCode.rows(of: code["value"].text), name: "Code \(code["value"].text)").frame(width: 210)
            Text(code["value"].text).font(.system(size: 20, weight: .bold, design: .monospaced)).tracking(2)
            if !code["caption"].text.isEmpty { Text(code["caption"].text).font(.footnote).foregroundStyle(Look.soft).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
    }
}

// ---- buttons ------------------------------------------------------------------------------------

/// How a button looks, by the style its action names: "primary", "plain", with "wide"
/// and "small".
struct Pressable: ButtonStyle {
    let style: String
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        let primary = style.contains("primary"), small = style.contains("small")
        configuration.label
            .font(small ? .footnote.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(primary ? Look.onAccent : Look.ink)
            .padding(.horizontal, small ? 12 : 20)
            .frame(minHeight: small ? 32 : 50)
            .background(primary ? accent : Look.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(primary ? .clear : Look.line, lineWidth: 1.2))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

/// A button: pressing it sends what the component that described it said.
struct ActionButton: View {
    let said: JSON
    let panel: Panel
    let fallback: String
    @Environment(AppdApp.self) private var app
    @Environment(Forms.self) private var forms
    @Environment(\.accent) private var accent

    var body: some View {
        let action = panel.action(said), style = action.style ?? fallback
        Button {
            // Whoever presses a button has finished typing: the keyboard is not left over what
            // the button brings.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            forms.press(action, in: panel, of: app)
        } label: {
            // A button's label is never cut short: what is beside it gives way instead.
            Text(action.label).fixedSize().frame(maxWidth: style.contains("wide") ? .infinity : nil)
        }
        .buttonStyle(Pressable(style: style, accent: accent))
        .opacity(action.sending ? 0.6 : 1)
        .accessibilityLabel(action.name ?? action.label)
    }
}
