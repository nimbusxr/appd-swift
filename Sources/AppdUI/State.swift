import Appd
import SwiftUI

// What the views have themselves, and the application does not: where somebody is and how they got there, what is typed,
// and what lies over the screen.

/// Where somebody is, and how they got there. The app has the places; none is where the application was opened.
@MainActor struct Stack {
    let app: AppdApp
    @Binding var places: [Place]

    private var all: [Place] { places.isEmpty ? [app.start] : places }
    var screen: Screen { app.screen(all.last!) }
    var deep: Bool { all.count > 1 }

    /// One of the ways in starts over from there; anything else is a step further, which `back` undoes.
    func open(_ place: Place) {
        let to = app.screen(place)
        if to === screen { Task { await to.refresh() } }
        else if to.place == app.home || app.ways.contains(where: { $0.to == place }) { places = [place] }
        else { places = all + [place] }
    }
    func back() { if deep { places = all.dropLast() } }
}

/// Opens a place, as SwiftUI's `openURL` opens an address. For the pieces that an app draws itself:
///
///   @Environment(\.openPlace) private var open
///   Button(it["title"].text) { open(it["to"].place) }
public struct OpenPlace {
    var go: @MainActor (Place) -> Void = { _ in }
    @MainActor public func callAsFunction(_ place: Place?) { if let place { go(place) } }
}

/// What is typed and chosen in one panel. It is there again when somebody comes back to the screen.
@MainActor @Observable final class Form {
    private(set) var values: [String: String] = [:]
    /// Those that were typed: they are done with once something was done with them. What was chosen stays chosen.
    @ObservationIgnored fileprivate var typed: Set<String> = []

    /// Any button may ask for it, so it is put on the screen as well.
    func type(_ name: String, _ text: String, in panel: Panel) {
        typed.insert(name)
        choose(name, text, in: panel)
    }
    func choose(_ name: String, _ value: String, in panel: Panel) {
        values[name] = value
        panel.put(name, value)
    }
    fileprivate func empty(_ name: String, in panel: Panel) {
        values[name] = nil
        panel.put(name, nil)
    }
}

@MainActor @Observable final class Forms {
    @ObservationIgnored private var all: [String: (form: Form, panel: Panel)] = [:]

    func of(_ panel: Panel) -> Form {
        let form = all[panel.name]?.form ?? Form()
        all[panel.name] = (form, panel)
        return form
    }

    /// Presses a button, with what is typed and chosen for it: what somebody sees there is what is sent, also where it was
    /// typed on another screen that has the same panel. What was typed for something that has now been done (and did not only look) is empty again,
    /// for the next message or question, unless something else has been typed there since. And what the fields say of a
    /// refusal is not said below once more.
    func press(_ action: Action, in panel: Panel, of app: AppdApp) {
        let given = action.asks.compactMap { asked -> (asked: String, form: Form, panel: Panel, name: String, text: String)? in
            // "reader" is in this panel, "desk/reader" in that one.
            let at = asked.split(separator: "/", maxSplits: 1).map(String.init)
            guard let name = at.last, let one = all[at.count == 1 ? panel.name : at[0]], let text = one.form.values[name] else { return nil }
            return (asked, one.form, one.panel, name, text)
        }
        let pressed = action.press(Dictionary(uniqueKeysWithValues: given.map { ($0.asked, $0.text) }))
        Task {
            switch await pressed.value {
            case .done, .kept: if !action.looks { for one in given where one.form.typed.contains(one.name) && one.form.values[one.name] == one.text { one.form.empty(one.name, in: one.panel) } }
            case .refused(let refused): panel.explained(refused, at: Set(panel.pieces.map { $0["field"]["name"].text }))
            case .unreachable: break
            }
        }
    }

    /// Somebody else is here now: what was typed and chosen is not for them to see.
    func somebodyElse() { for (form, panel) in all.values { for name in form.values.keys { form.empty(name, in: panel) } } }
}

/// Something to scan for: what asked (`{ to }`, or `{ method, path, body }`), and the panel it is in.
struct Scan: Identifiable {
    let id = UUID()
    let scan: JSON
    let panel: Panel
}

/// What lies over the screen.
@MainActor @Observable final class Over {
    var scanning: Scan?
    /// The code on the screen for someone else's device to read.
    var showing: Showing?
}

private struct AccentKey: EnvironmentKey { static let defaultValue = Look.ink }
private struct WideKey: EnvironmentKey { static let defaultValue = false }
private struct MadeKey: EnvironmentKey { static let defaultValue = false }
private struct HereKey: EnvironmentKey { static let defaultValue: Place? = nil }
private struct OpenKey: EnvironmentKey { static var defaultValue: OpenPlace { OpenPlace() } }
extension EnvironmentValues {
    /// The shell's own color.
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
    /// Whether there is room for things side by side.
    public internal(set) var wide: Bool {
        get { self[WideKey.self] }
        set { self[WideKey.self] = newValue }
    }
    /// Whether each part is to say whose it is.
    var made: Bool {
        get { self[MadeKey.self] }
        set { self[MadeKey.self] = newValue }
    }
    /// Where somebody is: what leads there is marked.
    var here: Place? {
        get { self[HereKey.self] }
        set { self[HereKey.self] = newValue }
    }
    public internal(set) var openPlace: OpenPlace {
        get { self[OpenKey.self] }
        set { self[OpenKey.self] = newValue }
    }
}
