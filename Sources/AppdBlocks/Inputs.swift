import Appd
import SwiftUI

/// Something to type, or a day to choose. Its label is heard; who wants it seen puts it over it.
struct Typed: View {
    let block: Block, letters: Letters, around: Around
    @FocusState private var typing: Bool
    /// As it is typed: "3." is no number yet, and must stay there all the same.
    @State private var text = ""

    var body: some View {
        let name = block.name ?? "", kind = block.it["kind"].text, entries = around.stage.entries, value = entries.value(name)
        Group { if kind == "date" { day } else { field(kind) } }
            .font(letters.font(around)).foregroundStyle(letters.color.color(around)).tint(around.accent)
            .accessibilityLabel(block.label)
            .accessibilityHint(around.stage.refusal(name) ?? "")
            .focused($typing)
            .onSubmit { around.stage.press(block.press) }
            .onChange(of: typing) { _, now in if now { entries.typing.name = name } else if entries.typing.name == name { entries.typing.name = nil } }
            .onChange(of: value, initial: true) { _, now in if Self.read(text, kind, was: now) != now { text = now.text } }
            .onChange(of: text) { _, now in
                let was = entries.value(name), now = Self.read(now, kind, was: was)
                if now != was { entries.put(name, now, typed: true, in: around.stage.panel) }
            }
    }
    @ViewBuilder private func field(_ kind: String) -> some View {
        let empty = Text(block.it["placeholder"].text), hidden = kind == "password" || kind == "pin", asTyped = hidden || kind == "email" || kind == "digits"
        Group {
            if hidden { SecureField(text: $text, prompt: empty) { EmptyView() } }
            else { TextField(text: $text, prompt: empty, axis: kind == "long" ? .vertical : .horizontal) { EmptyView() } }
        }
        .textFieldStyle(.plain).multilineTextAlignment(letters.alignment)
        .submitLabel(kind == "long" ? .return : .done)
        #if os(iOS)
        .keyboardType(kind == "email" ? .emailAddress : kind == "number" ? .decimalPad : kind == "pin" || kind == "digits" ? .numberPad : .default)
        // What a password manager goes by. A PIN is none that this device should keep: whoever comes next may be somebody else.
        .textContentType(kind == "email" ? .username : kind == "password" ? .password : kind == "pin" ? .oneTimeCode : nil)
        .textInputAutocapitalization(asTyped ? .never : .sentences)
        .autocorrectionDisabled(asTyped)
        #endif
    }
    private var day: some View {
        DatePicker(selection: Binding { (try? Date(text, strategy: Self.day)) ?? .now } set: { text = $0.formatted(Self.day) }, displayedComponents: .date) { EmptyView() }.labelsHidden()
    }
    private static let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()

    /// What it has once this stands in it (the cases: sdk/schemas/typed.json). A number is one as soon as it can be read as one, "3." too, and a comma is a point; but "1,000" is a
    /// thousand to one person and one to another. That, a word and nothing at all stay as they were typed. (A field that has nothing and stands empty was emptied by nobody: a press did it.)
    static func read(_ text: String, _ kind: String, was: JSON) -> JSON {
        if text.isEmpty, was.isNull { return .null }
        let said = text.trimmingCharacters(in: .whitespaces)
        guard kind == "number", said.range(of: number, options: .regularExpression) != nil, let it = Double(said.replacing(",", with: ".")) else { return .string(text) }
        return .number(it)
    }
    private static let number = "^(?![-+]?[1-9][0-9]{0,2},[0-9]{3}$)[-+]?([0-9]+([.,][0-9]*)?|[.,][0-9]+)$"
}

/// A switch, a slider, or one of several.
struct Chosen: View {
    let block: Block, around: Around

    var body: some View {
        let it = block.it, now = around.stage.entries.value(block.name ?? "")
        Group {
            switch block.kind {
            case .toggle: Toggle(isOn: Binding { now.isTrue } set: { choose(.bool($0)) }) { EmptyView() }
            case .slider:
                let least = it["min"].number ?? 0, most = max(it["max"].number ?? 100, least + 0.001)
                Slider(value: Binding { min(max(now.number ?? least, least), most) } set: { choose(.number($0)) }, in: least...most, step: it["step"].number ?? ((most - least) / 100)) { EmptyView() }
            default:
                Picker(selection: Binding { now } set: { choose($0) }) { ForEach(it["options"].list, id: \.self) { Text(verbatim: $0["label"].text).tag($0["value"]) } } label: { EmptyView() }
                    .pickerStyle(.menu)
            }
        }
        .labelsHidden().tint(around.accent).accessibilityLabel(block.label)
    }
    private func choose(_ value: JSON) {
        around.stage.entries.put(block.name ?? "", value, in: around.stage.panel)
        around.stage.press(block.press)
    }
}
