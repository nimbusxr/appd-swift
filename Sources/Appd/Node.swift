import Foundation
import os
import Security

/// What starts a node inside this app. Only an app that carries components has one: it links the library, names the product
/// `AppdNode` of this package, and says `AppdApp(node: .linked)`. Any other asks its host each time, and writes nothing about it.
public struct NodeLibrary: Sendable {
    /// Is given what a node has to know, as JSON, and answers with the port it listens on, or with -1.
    let start: @Sendable (UnsafePointer<CChar>) -> Int32

    public init(_ start: @escaping @Sendable (UnsafePointer<CChar>) -> Int32) { self.start = start }
}

/// The node this app carries for an application: the components its composition embeds on a
/// device, a copy of what this device reads, and what was done here while out of reach. The
/// app talks to it exactly as it would talk to the origin; while the origin can be reached
/// it only passes things on.
struct Node {
    /// Where the app sends its requests: the node's own address for the application.
    let base: String
    /// Where the node says how it is doing.
    let status: URL

    /// Whether this app is being developed. In a simulator: nobody has one of those in their pocket,
    /// and an app cannot be shipped as one by mistake.
    static let development: Bool = {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }()

    /// Every app on a phone reaches the address the node listens at. It answers this one only, which
    /// says this with each request: made anew each time the app starts, kept nowhere and told to nobody.
    static let word: String? = random()?.base64EncodedString()

    /// The port to listen on, when something outside the app has to find the node: a script
    /// says it at launch (`-edge-port 8791`) or in the link that opens a shell (`&edge=8791`), or it is
    /// in the Info.plist of an app that was built for one (`AppdEdgePort`).
    /// It counts for the first node the app starts; the listener is one for all of them. The node
    /// answers whoever asks then, so this is for development and does nothing in an app people have.
    static var port: Int? = (UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["edge-port"] ?? Bundle.main.object(forInfoDictionaryKey: "AppdEdgePort") as Any?).flatMap { Int("\($0)") } {
        didSet { if !development { port = nil } }
    }

    /// The file (PEM) of the only authority whose certificates the node believes, where this app says one: `AppdAuthority` in its Info.plist
    /// is the name of a file in it. It is for an operator with certificates of their own. Nothing else on the device has to trust that
    /// authority, so everything at the application's address is asked through the node, and nothing around it.
    static let authority = authority(said: Bundle.main.object(forInfoDictionaryKey: "AppdAuthority"), in: Bundle.main.bundleURL)
    /// (Where there is no such file there is no node either. An app that says an authority never goes on without it.)
    static func authority(said: Any?, in app: URL) -> String? { (said as? String).map { app.appendingPathComponent($0).path } }

    /// Where each application is asked that has a node here: its own address at the origin, and the node's for it.
    private static let asked = OSAllocatedUnfairLock(initialState: [String: String]())
    /// Whatever is at this address, asked through the node where the application there has one and the origin is believed by nobody else.
    static func request(for url: URL, with authority: String? = authority) -> URLRequest {
        let text = url.absoluteString
        guard authority != nil, let (own, node) = asked.withLock({ $0.first { text.hasPrefix($0.key) } }), let through = URL(string: node + text.dropFirst(own.count)) else { return URLRequest(url: url) }
        var request = URLRequest(url: through)
        say(in: &request)
        return request
    }
    static func asks(_ origin: String, _ app: String, at base: String) { asked.withLock { $0["\(origin)/\(app)/"] = "\(base)\(app)/" } }

    /// Starts the node for an application at an origin, or finds the one already started.
    /// nil when it cannot be, or when the app has no `library` for it: it then talks to the origin itself. With
    /// `scopes`, it is a device of the operator's rather than a person's own: it runs what the
    /// composition embeds for those, once the operator has enrolled its key.
    /// `peers`: the operator's other devices this one reaches directly, for when neither reaches the
    /// origin (framework/edge/src/node.rs). `named`: what the operator calls this device, where there
    /// are several (one name for each, as it is enrolled).
    static func start(by library: NodeLibrary?, origin: String, app: String, scopes: String = "", peers: String = "", named: String = "") -> Node? {
        // Named for the application and where it is from: "library-example-com-443".
        let from = origin.split(separator: "/").last.map(String.init) ?? origin
        let name = (named.isEmpty ? "\(app)-\(from)\(scopes.isEmpty ? "" : "-enrolled")" : named).map { $0.isLetter || $0.isNumber || $0 == "-" ? String($0) : "-" }.joined()
        // With scopes it says the operator enrolled it, and is one only if so.
        var config: [String: Any] = ["origin": origin, "app": app, "says": says]
        if !scopes.isEmpty { config["scopes"] = scopes }
        if !peers.isEmpty { config["peers"] = peers }
        if let authority { config["authority"] = authority }
        let node = start(by: library, name, config)
        if let node { asks(origin, app, at: node.base) }
        return node
    }

    /// Starts the node for an application that this app does all by itself. `origin`: where its components are. `file`: where the app has them.
    static func start(by library: NodeLibrary, alone app: String, origin: String?, carried file: URL?) -> Node? {
        var config: [String: Any] = ["alone": true, "app": app, "says": says]
        if let origin { config["origin"] = origin }
        if let file { config["bundle"] = file.path }
        if let authority { config["authority"] = authority }
        return start(by: library, app.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined(), config)
    }

    /// What this node calls itself when it asks the origin for what it should hold: this app and its version.
    private static var says: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleDisplayName"] as? String ?? "app") for iOS \(info?["CFBundleShortVersionString"] as? String ?? "")".trimmingCharacters(in: .whitespaces)
    }

    private static func start(by library: NodeLibrary?, _ name: String, _ about: [String: Any]) -> Node? {
        guard let library else { return nil }
        let data = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first.map { folder(in: $0, alone: about["alone"] != nil) }
        var config = about
        config["node"] = name
        if let data { config["data"] = data.path }
        guard let key = key(of: name) else { return nil }
        config["key"] = key
        // What it compiled, so that the next start need not wait for it: in no backup, and the system may empty it.
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first { config["caches"] = caches.appendingPathComponent("edge").path }
        config["remembers"] = true
        config["word"] = word
        if development, let port { config["port"] = port; config["anyone"] = true }
        guard let json = try? JSONSerialization.data(withJSONObject: config), let text = String(data: json, encoding: .utf8) else { return nil }
        let port = text.withCString(library.start)
        guard port > 0, let status = URL(string: "http://127.0.0.1:\(port)/_edge/nodes/\(name)") else { return nil }
        return Node(base: "http://127.0.0.1:\(port)/@\(name)/", status: status)
    }

    /// Where a node has what it holds. It is in no backup: the origin has the records too, and on another phone they would be somebody's in the hands
    /// of an app that nobody has signed in to yet. A node that does everything by itself has the only copy, so that one goes along: whoever gets
    /// a new phone finds there what they had.
    static func folder(in support: URL, alone: Bool) -> URL {
        var folder = support.appendingPathComponent(alone ? "alone" : "edge"), values = URLResourceValues()
        values.isExcludedFromBackup = !alone
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try folder.setResourceValues(values)
        } catch { NSLog("appd: %@ cannot be kept as it should: %@", folder.path, "\(error)") }
        return folder
    }

    /// The secret half of a node's key, which is what the origin knows this device by. It is in this
    /// device's Keychain: no other app reads it, no backup carries it to another device, and it is
    /// there once the device has been unlocked since it started. nil when the Keychain does not
    /// answer: there is no second place for it, so there is no node then.
    private static func key(of node: String) -> String? {
        let safe = safe("appd-node"), (kept, asked) = safe.read(node)
        if let kept { return kept.base64EncodedString() }
        guard asked == errSecItemNotFound, let secret = random() else { return refused(asked) }
        let put = safe.write(secret, as: node)
        return put == errSecSuccess ? secret.base64EncodedString() : refused(put)
    }
    private static func random() -> Data? {
        var bytes = Data(count: 32)
        return bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) } == errSecSuccess ? bytes : nil
    }
    private static func refused(_ status: OSStatus) -> String? {
        NSLog("appd: no node, because the Keychain does not keep its key: %@", SecCopyErrorMessageString(status, nil) as String? ?? "\(status)")
        return nil
    }

    /// What every request to a node carries. It is for the node, and nobody else is sent it.
    static func say(in request: inout URLRequest) { request.setValue(word, forHTTPHeaderField: "x-appd-word") }

    /// The session used here has ended, or is another one now: what this device was given for it is
    /// deleted. (Not on a device the operator enrolled: that is for whoever comes to it next.)
    func leave(by wire: any Wire) async { _ = try? await wire.ask(request("POST", "leave")) }

    /// How the node is doing, as it says it.
    func told(by wire: any Wire) async -> JSON? { try? await wire.ask(request("GET", nil)).0 }

    private func request(_ method: String, _ about: String?) -> URLRequest {
        var request = URLRequest(url: about.map(status.appendingPathComponent) ?? status, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        request.httpMethod = method
        Self.say(in: &request)
        return request
    }
}
