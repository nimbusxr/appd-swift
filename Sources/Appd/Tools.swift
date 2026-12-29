import Foundation

// An application's tools (ADR 61), for the assistant of the device: what they are, and using one.
// What they are is the application's to say, when it is asked: a team that adds a tool adds it here
// too, with no release of any app. They are used as the person signed in here, through appd: it
// checks the input and asks the tool's route, as it does for any assistant.

/// The shell this app last opened, and the session it keeps for it.
public enum Tools {
    struct Shell { let base: String; let kind: String; let session: String }

    static func shell() throws -> Shell {
        guard let address = UserDefaults.standard.string(forKey: "address"), let slash = address.lastIndex(of: "/") else {
            throw Refused.nothingOpen
        }
        return Shell(base: String(address[...slash]), kind: String(address[address.index(after: slash)...]), session: Sessions.of(address, in: safe(Sessions.name), beside: .standard))
    }

    static func ask(_ method: String, _ path: String, body: Data? = nil) async throws -> (status: Int, answer: JSON, text: String) {
        let shell = try shell()
        guard let url = URL(string: shell.base + path) else { throw Refused.nothingOpen }
        var request = Node.request(for: url)
        (request.cachePolicy, request.timeoutInterval, request.httpMethod) = (.reloadIgnoringLocalCacheData, 15, method)
        if !shell.session.isEmpty { request.setValue("Bearer \(shell.session)", forHTTPHeaderField: "authorization") }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            // Asked again (an assistant may), it is the same change.
            request.setValue("tool-\(UUID().uuidString)", forHTTPHeaderField: "idempotency-key")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, JSON(data: data), String(decoding: data, as: UTF8.self))
    }

    /// The tools of what this app last opened, as it lists them.
    public static func list() async throws -> (kind: String, answer: JSON, text: String) {
        let kind = try shell().kind
        let said = try await ask("GET", "tools/\(kind)")
        guard said.status == 200 else { throw Refused.said(said.answer.at("error.message").text) }
        return (kind, said.answer, said.text)
    }

    /// Uses one of them, with its input, as whoever is signed in here. What it answers, as JSON.
    public static func use(_ tool: String, input: String, of kind: String) async throws -> String {
        let said = try await ask("POST", "_tools/\(kind)/\(tool)", body: Data(input.utf8))
        guard (200..<300).contains(said.status) else { throw Refused.said(said.answer.at("error.message").text) }
        return said.text
    }

    /// Why not: no screen was opened yet, or what the application said ("" when it said nothing).
    public enum Refused: Error { case nothingOpen, said(String) }
}
