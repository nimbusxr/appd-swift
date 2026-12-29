import Appd
import SwiftUI

/// One block as its component said it, and those in it, read once: SwiftUI asks for them many times. It is the same
/// object as before where nothing in it is another, however often a component says it again, and then nothing of it is
/// drawn anew.
@MainActor final class Block: Identifiable {
    enum Kind: Equatable {
        case row, column, layers, grid, scroll, table, text, image, path, input, toggle, slider, choice
        /// It lies over the whole screen, wherever it is said.
        case over
        /// An app's own piece, by its name.
        case piece(String)
        /// A block that was invented after this app was built.
        case unknown
    }

    let id: String
    /// The same for as long as it is there, however often its component says something else of it.
    let mark: Mark
    final class Mark: Sendable {}
    let json: JSON
    let kind: Kind
    /// Its component gave it a name, by which it is known wherever it stands.
    var isKeyed: Bool { !id.hasPrefix("#") && id != "fallback" }
    /// What is said under its name.
    let it: JSON
    let children: [Block]
    /// What is drawn where the app has nothing for it.
    let fallback: Block?
    let states: [(holds: Condition, style: JSON)]
    let show: Condition?
    let press: JSON, hold: JSON
    /// What is done when something happens in a piece, by what the piece calls it.
    let on: [String: JSON]
    /// How long it takes until a change of it is there, in seconds.
    let motion: Double?
    /// What of it goes along with a number on the screen, and how it can be dragged, across and up and down.
    let follow: [Follower], drag: [Dragged]
    /// It stays at the upper edge while the others are scrolled.
    let sticky: Bool
    let label: String, role: String
    /// Nobody who does not see it hears of it.
    var isMute: Bool { role == "none" || (role.isEmpty && label.isEmpty && (kind == .path || kind == .image)) }
    let drawing: Drawing?
    /// What its style may ever say, whatever holds: so nothing becomes another view because it is pressed.
    let words: Set<String>
    /// Which steps it has when it is drawn, for the same reason.
    private(set) var says: Says = []
    struct Says: OptionSet {
        let rawValue: Int
        static let margin = Says(rawValue: 1), zIndex = Says(rawValue: 2), hover = Says(rawValue: 4), touch = Says(rawValue: 8), clip = Says(rawValue: 16), ground = Says(rawValue: 32), border = Says(rawValue: 64)
        static let opacity = Says(rawValue: 128), turned = Says(rawValue: 256), slowly = Says(rawValue: 512), heard = Says(rawValue: 1024), sticks = Says(rawValue: 2048), wide = Says(rawValue: 4096)
        static let paint: Says = [.clip, .ground, .border], motion: Says = [.opacity, .turned, .slowly]
    }
    /// What is typed or chosen in it is called that.
    let name: String?
    /// It says why what is in that input was refused, and is not there as long as nothing is to be said.
    let explains: String?
    /// It says the sentence that somebody said yes to on their own device, and is not there while this one does not know it.
    let agreed: String?
    /// It is a piece, and is told what stands under a name, or a slip.
    let fills: Bool
    /// The inputs that are in it, for whether somebody is typing there.
    let inputs: Set<String>
    /// Whether somebody can do something with it, or in it: they have to get at that by itself.
    let acts: Bool
    /// It is a button, and in it are others, or something to type in.
    var hasOthers: Bool { !press.isNull && name == nil && children.contains(where: \.acts) }
    /// It does something itself, and does not only hold what does.
    var actsItself: Bool { !press.isNull || !hold.isNull || name != nil || !piece.isEmpty || !drag.isEmpty }
    private var styles: [Int: Style] = [:]

    /// One that leads to a screen that is not there says nothing: that is no press.
    nonisolated static func does(_ said: JSON) -> JSON { said["path"].isNull && said["put"].isNull && said["to"].place == nil ? .null : said }

    private static let kinds: [(name: String, kind: Kind)] = [
        ("row", .row), ("column", .column), ("layers", .layers), ("grid", .grid), ("scroll", .scroll), ("table", .table), ("text", .text), ("image", .image), ("path", .path),
        ("input", .input), ("switch", .toggle), ("slider", .slider), ("choice", .choice), ("over", .over),
    ]

    /// `was`: what was in its place before.
    static func of(_ json: JSON, id: String, was: Block?) -> Block {
        if let was, was.id == id, was.json == json { return was }
        return Block(json, id: id, was: was?.id == id ? was : nil)
    }
    static func all(_ list: [JSON], was: [Block]) -> [Block] {
        let before = Dictionary(was.map { ($0.id, $0) }) { $1 }
        var taken: Set<String> = []
        return list.enumerated().map { at, one in
            let key = one["key"].text, id = key.isEmpty || taken.contains(key) ? "#\(at)" : key
            taken.insert(id)
            return .of(one, id: id, was: before[id])
        }
    }

    private init(_ json: JSON, id: String, was: Block?) {
        (self.id, self.json, mark) = (id, json, was?.mark ?? Mark())
        if let known = Self.kinds.first(where: { !json[$0.name].isNull }) { (kind, it) = (known.kind, json[known.name]) }
        else if !json["piece"].isNull { (kind, it) = (.piece(json["piece"]["name"].text), json["piece"]["says"]) }
        else { (kind, it) = (.unknown, .null) }
        children = Self.all(it[kind == .table ? "rows" : "children"].list, was: was?.children ?? [])
        fallback = json["fallback"].isNull ? nil : .of(json["fallback"], id: "fallback", was: was?.fallback)
        states = Self.states(json)
        show = json["show"].isNull ? nil : Condition(json["show"])
        (press, hold) = (Self.does(json["press"]), Self.does(json["hold"]))
        if case .piece = kind, case .object(let all) = json["on"] { on = all.compactMapValues { let press = Self.does($0); return press.isNull ? nil : press } } else { on = [:] }
        (follow, drag, sticky) = (json["follow"].isNull ? [] : Follower.all(json["follow"]), json["drag"].isNull ? [] : Dragged.all(json["drag"]), json["sticky"].isTrue)
        motion = json["transition"].number.map { $0 / 1000 }
        // What a button is called stands beside the block, or with what it does.
        label = [json["label"], press["name"], press["label"]].map(\.text).first { !$0.isEmpty } ?? ""
        role = json["role"].text
        drawing = kind != .path ? nil : was?.it == it ? was?.drawing : Drawing(it)
        words = ([json["style"]] + states.map(\.style)).reduce(into: []) { words, style in if case .object(let all) = style { words.formUnion(all.keys) } }
        name = [.input, .toggle, .slider, .choice].contains(kind) ? it["name"].text : nil
        explains = kind == .text && !it["$refusal"].isNull ? it["$refusal"].text : nil
        agreed = kind == .text && !it["$agreed"].isNull ? it["$agreed"].text : nil
        fills = if case .piece = kind, case .object(let all) = it { all.values.contains { !$0["$value"].isNull || !$0["$slip"].isNull } } else { false }
        inputs = children.reduce(Set([name].compactMap { $0 })) { $0.union($1.inputs) }
        let isPiece = if case .piece = kind { true } else { false }
        acts = role != "none" && (!press.isNull || !hold.isNull || name != nil || isPiece || !drag.isEmpty || children.contains(where: \.acts) || fallback?.acts == true)
        for (word, one) in [("margin", Says.margin), ("zIndex", .zIndex), ("overflow", .clip), ("background", .ground), ("gradient", .ground), ("boxShadow", .ground), ("borderWidth", .border), ("opacity", .opacity), ("scale", .turned), ("rotate", .turned), ("translate", .turned)] where has(word) { says.insert(one) }
        if kind == .image || !piece.isEmpty && has("borderRadius") { says.insert(.clip) }
        if motion != nil { says.insert(.slowly) }
        if words.contains("width") { says.insert(.wide) }
        if states.contains(where: { $0.holds.state == .hover }) { says.insert(.hover) }
        if !press.isNull || !hold.isNull { says.insert(.touch) }
        if children.contains(where: \.sticky) { says.insert(.sticks) }
        if !role.isEmpty || !label.isEmpty || kind == .path || kind == .image { says.insert(.heard) }
    }

    /// Many below each other: only those that are in sight are drawn.
    func isLong(_ style: Style) -> Bool { children.count > 40 && (kind == .grid || style.justifyContent == "start" && style.alignItems == "stretch") }

    /// The name of the piece that it is, if it is one.
    var piece: String { if case .piece(let name) = kind { name } else { "" } }

    /// Whether it ever says something of that: "margin" is "marginLeft" too.
    func has(_ word: String) -> Bool { words.contains { $0.hasPrefix(word) } }

    /// Whoever hears the screen comes to it, and not only to what is in it. (What scrolls counts as one: what is in it goes along with it.)
    var isNamed: Bool {
        switch kind { case .row, .column, .layers, .grid, .table, .over, .unknown: says.contains(.heard) || says.contains(.touch); default: true }
    }

    /// Whether that one is in it, however deep.
    func holds(_ other: Block) -> Bool { children.contains { $0 === other || $0.holds(other) } }

    /// Whether that one is it, or in it, however deep.
    func has(_ mark: Mark) -> Bool { self.mark === mark || children.contains { $0.has(mark) } || fallback?.has(mark) == true }

    /// How it looks while something is so. What is pressed looks pressed at once, also where its component says nothing of that: it is fainter until there is
    /// an answer. (Not where each press counts: nobody waits for the last one there.)
    private static func states(_ json: JSON) -> [(holds: Condition, style: JSON)] {
        let all = json["states"].list.map { (holds: Condition($0), style: $0["style"]) }, press = json["press"]
        let sends = !press["path"].isNull && !press["each"].isTrue && json["style"]["opacity"].number == nil && !all.contains { $0.holds.state == .sending }
        return sends ? [sent] + all : all
    }
    private static let sent = (holds: Condition(JSON.object(["state": .string("sending")])), style: JSON.object(["opacity": .number(0.6)]))
    /// Its style while these of its states hold, one bit for each. Later ones win. `known`: those of all blocks, for many say the same.
    func style(_ holding: Int, _ known: inout [JSON: Style]) -> Style {
        if let mine = styles[holding] { return mine }
        var all: [String: JSON] = [:]
        if case .object(let style) = json["style"] { all = style }
        for (at, one) in states.enumerated() where holding & (1 << at) != 0 { if case .object(let style) = one.style { all.merge(style) { $1 } } }
        let said = JSON.object(all), style = known[said] ?? Style(said)
        (styles[holding], known[said]) = (style, style)
        return style
    }
}

/// What must be so for something to be there, or to look as it says: how a block is doing, what a value on the screen is,
/// how much room the panel has. Where several are said, all of them.
struct Condition: Equatable {
    enum State: String { case pressed, hover, focused, disabled, sending, refused, away }
    /// What a value on the screen must be: all that is said of these. Compared with nothing, it is not so.
    struct Value: Hashable {
        var equals: JSON?, atLeast: Double?, below: Double?
        func holds(_ value: JSON) -> Bool {
            if let equals, value != equals { return false }
            if let atLeast, (value.number ?? -.infinity) < atLeast { return false }
            if let below, (value.number ?? .infinity) >= below { return false }
            return self != Value()
        }
    }
    var state: State?, name: String?, value = Value(), minWidth: Double?, maxWidth: Double?
    /// It says something that this app does not know, or nothing: it never holds.
    var unknown = false

    init(_ said: JSON) {
        guard case .object(let all) = said else { unknown = true; return }
        for (word, value) in all where !value.isNull && word != "style" {
            switch word {
            case "state": state = State(rawValue: value.text); unknown = unknown || state == nil
            case "$value": name = value.text
            case "equals": self.value.equals = value
            case "atLeast": self.value.atLeast = value.number
            case "below": self.value.below = value.number
            case "minWidth": minWidth = value.number
            case "maxWidth": maxWidth = value.number
            default: unknown = true
            }
        }
        if state == nil, name == nil, minWidth == nil, maxWidth == nil { unknown = true }
    }
}
