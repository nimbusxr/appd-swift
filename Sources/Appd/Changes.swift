/// What a node keeps, or did by itself, until the origin has decided. It is asked about as long as somebody waits.
@MainActor final class Changes {
    private let node: Node, wire: any Wire, pace: Pace
    /// What whoever is here now did through the node, and what became of each.
    private let theirs: () async -> [JSON]?
    private var open: [String: (action: JSON, decided: Promise<Outcome>)] = [:]
    /// How many of each kind the node had when that was last read: it is read again when that is another number.
    private var seen: JSON?
    private var looking = false

    init(at node: Node, by wire: any Wire, pace: Pace, theirs: @escaping () async -> [JSON]?) { (self.node, self.wire, self.pace, self.theirs) = (node, wire, pace, theirs) }

    /// What became of one, once it is decided.
    func settled(_ id: String, _ action: JSON) async -> Outcome {
        if let one = open[id] { return await one.decided.value }
        let decided = Promise<Outcome>()
        open[id] = (action, decided)
        seen = nil
        if !looking {
            looking = true
            Task { await look() }
        }
        return await decided.value
    }
    /// Somebody else is here now, or nobody: what becomes of them is nobody's here to know. The node sends them all the same.
    func forget() { for id in open.keys { decide(id, .unreachable(said: nil)) } }

    private func look() async {
        while !open.isEmpty {
            // One that is asked about from here on may not be in this list yet.
            let asked = open
            if let now = await node.told(by: wire)?["outbox"], now != seen, let all = await theirs() {
                if open.count == asked.count { seen = now }
                let list = Dictionary(all.map { ($0["id"].text, $0) }, uniquingKeysWith: { $1 })
                for (id, one) in asked {
                    guard let what = list[id] else { decide(id, .unreachable(said: nil)); continue }
                    let state = what["state"].text, status = Int(what["status"].number ?? 0)
                    if state == "pending" || state == "held" { continue }
                    decide(id, .of(one.action, status: state == "refused" ? max(status, 400) : 200, answer: what["answer"]))
                }
            }
            if !open.isEmpty { try? await Task.sleep(for: .seconds(pace.look)) }
        }
        looking = false
    }
    private func decide(_ id: String, _ what: Outcome) { open.removeValue(forKey: id)?.decided.keep(what) }
}
