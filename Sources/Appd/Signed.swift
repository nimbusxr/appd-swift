import Foundation
import Observation

// A press that the device signs instead of sending it, for somebody to hand to another device; and what another device handed to this one.
//
//   { "method": "POST", "path": "/returns", "body": …, "sign": { "agrees": "Hand back Emma at the main library", "into": "code" } }
//
// Who signs, and who checks it, is the device's own node: this is what an app does with that. It asks first (`AppdApp.agree`), has the node
// sign, and puts the text on the screen under the name that the component said. How that text gets to the other device is the application's.

/// What this device knows of something that was handed to it.
public struct Handed: Equatable, Sendable {
    /// The sentence that somebody said yes to on their own device. No component is told it.
    public var agrees: String?
    /// This device's own word on what it did for them, once it did it: a text to hand back.
    public var slip: String?

    /// Is this something that one device handed another? It is for the device to read, and no component is sent it.
    public static func isOne(_ text: String) -> Bool { text.drop { $0.isWhitespace }.hasPrefix("APPD1:") }
}

/// What stands on a screen because this device put it there, by its name: what it signed, and what the other one said to it. It can be drawn.
/// Nobody else changes it, and no request takes it along.
@MainActor final class Own {
    private struct One { let id: String, text: String, came: String?, over: Task<Void, Never>? }
    private var all: [String: One] = [:]
    /// Something of it is another.
    var changed: ([String: String]) -> Void = { _ in }

    func has(_ name: String) -> Bool { all[name] != nil }
    /// It was signed: the text stands there until its time is over. `came`: where the answer to it will stand; what stood there is of an earlier one.
    func signed(_ text: String, id: String, for time: Duration, into name: String, came: String?) {
        ends(name)
        if let came { ends(came) }
        all[name] = One(id: id, text: text, came: came, over: Task { [weak self] in
            // (A phone that sleeps does not stop the time.)
            try? await Task.sleep(for: time, clock: .continuous)
            if !Task.isCancelled { self?.ends(name); self?.tell() }
        })
        tell()
    }
    /// The other device said this to it. True: it was signed here.
    func answered(_ id: String, says: String) -> Bool {
        guard let (name, one) = all.first(where: { $1.id == id && $1.over != nil }) else { return false }
        ends(name)
        if let came = one.came { all[came] = One(id: id, text: says, came: nil, over: nil) }
        tell()
        return true
    }
    func came(_ says: String, to id: String, at name: String) {
        guard !has(name) else { return }
        all[name] = One(id: id, text: says, came: nil, over: nil)
        tell()
    }
    func forget() {
        for one in all.values { one.over?.cancel() }
        all = [:]
        tell()
    }
    private func ends(_ name: String) { all.removeValue(forKey: name)?.over?.cancel() }
    private func tell() { changed(all.mapValues(\.text)) }
}

extension AppdApp {
    // ---- what this device signs ---------------------------------------------------------------

    /// Asks whether the person agrees to a sentence. Only a yes is one, and only of whoever is still here.
    private func agrees(_ sentence: String) async -> Bool {
        guard let agree else { tell(.unasked); return false }
        let was = who
        return await agree(sentence) && was == who
    }

    /// The person is asked, and with their yes this device signs what the button says, in their name. Nothing is sent.
    func sign(_ press: Press, of talk: Talk) async {
        let action = press.action, sign = action["sign"], screen = press.screen
        let agreed = await agrees(sign["agrees"].text)
        guard talk.has(press) else { return }
        var may = agreed
        if agreed, !action["owner"].isNull { may = await isOwner(action["owner"].text); guard talk.has(press) else { return } }
        guard may else {
            talk.over(press)
            return press.end(.refused(.init(why: agreed ? "owner" : "agrees", status: 0)), seen: true)
        }
        let asks = JSON.object(["for": purpose(action, press.body), "agrees": sign["agrees"], "holds": sign["holds"], "records": sign["records"]].filter { !$0.value.isNull })
        let heard = await talk.ask(talk.request("POST", "_present", body: asks))
        guard talk.has(press) else { return }
        talk.over(press)
        guard case .answer(let answer) = heard else {
            guard case .nobody(let said) = heard else { return }
            press.end(.unreachable(said: said))
            return tell(.unreachable, said ?? "")
        }
        let into = sign["into"].text, made = answer.answer
        guard answer.ok else {
            // Why this device cannot, is said where the text would stand.
            let said = made["error"]["message"].text
            press.end(.refused(.init(said: said, why: made["error"]["why"].text.isEmpty ? nil : made["error"]["why"].text, fields: [into: said], status: answer.status)), seen: true)
            return tell(.refused, said)
        }
        screen.signed(press.panel, made, into: into, came: sign["came"].text)
        let outcome = Outcome.of(action, status: answer.status, answer: .object(["id": made["id"], "made": made["made"], "expires": made["expires"]])), there = press.there
        press.end(outcome, seen: true)
        if let said = outcome.said { tell(.done, said) } else if let what = notice?.what, [.refused, .unreachable].contains(what) { told() }
        if there, case .done(let done) = outcome, let go = done.go { onGo?(go) }
    }

    /// What the person agrees to: one request, in the scope that the screen is of.
    func purpose(_ action: JSON, _ body: JSON?) -> JSON {
        let path = action["path"].text
        return .object(["scope": .string(talk?.site.scope ?? ""), "method": action["method"], "path": .string(path.hasPrefix("/") ? path : "/" + path), "body": body ?? .null])
    }

    // ---- what one device hands another ---------------------------------------------------------

    /// Something that another device handed over: this device reads it, checks it, and opens the application's screen for it.
    func read(_ text: String, on screen: Screen) async {
        let talk = talk
        guard let one = await screen.ask("POST", "_read", .object(["code": .string(String(text.drop { $0.isWhitespace }))])) else {
            if talk === self.talk { tell(.unread) }
            return
        }
        guard one.ok else { return tell(.unread, one.said["error"]["message"].text) }
        let id = one.said["shown"]["id"].text
        if !id.isEmpty { if shell.shown.isEmpty { tell(.unread) } else { onGo?(Place("\(shell.shown)/\(id)")) }; return }
        // It answers something that was signed here: whoever holds this device sees that where they had pressed.
        let slip = one.said["slip"], at = all.first { $0.own.answered(slip["consent"].text, says: slip["says"].text) }
        read()
        if let at, !at.shown { onGo?(at.place) }
    }

    /// What this device knows of what was handed to it. Asked for the first time, that is nothing, and whoever draws it is told when it is more.
    func handed(_ id: String, on screen: Screen) -> Handed {
        if hands.known[id] == nil, hands.asking.insert(id).inserted { Task { await asks(id, on: screen) } }
        return hands.known[id] ?? Handed()
    }
    private func asks(_ id: String, on screen: Screen) async {
        // (Only a device that carries the application was handed anything.)
        let was = who
        guard keyed, let one = await screen.ask("GET", "_shown/\(id.inAddress)"), one.ok, was == who else { return }
        let some = { (it: JSON) in it.text.isEmpty ? nil : it.text }, now = Handed(agrees: some(one.said["agrees"]), slip: some(one.said["slip"]["code"]))
        if hands.known[id] != now { hands.known[id] = now }
    }
    /// Something may have been done with these since.
    func again(_ ids: Set<String>, on screen: Screen) { for id in ids { Task { await asks(id, on: screen) } } }
}

/// What was handed to this device, by the id of what was agreed to, for as long as the same person is here.
@MainActor @Observable final class Hands {
    var known: [String: Handed] = [:]
    @ObservationIgnored var asking: Set<String> = []
    func forget() { (known, asking) = ([:], []) }
}
