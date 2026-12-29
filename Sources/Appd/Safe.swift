import Foundation
import Security

/// Where what is secret is kept: who is signed in, and the key of the app's node.
protocol Safe {
    func read(_ name: String) -> (Data?, OSStatus)
    /// nil takes it away.
    func write(_ secret: Data?, as name: String) -> OSStatus
    /// Takes all of it away.
    func clear() -> OSStatus
}

/// This device's Keychain: no other app reads it, no backup carries it to another device, and it is there once the device has been
/// unlocked since it started.
struct Keychain: Safe {
    let service: String
    private func item(_ name: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name] }

    func read(_ name: String) -> (Data?, OSStatus) {
        var kept: CFTypeRef?
        let asked = SecItemCopyMatching(item(name).merging([kSecReturnData: true]) { $1 } as CFDictionary, &kept)
        return (kept as? Data, asked)
    }
    func write(_ secret: Data?, as name: String) -> OSStatus {
        guard let secret else { return Self.gone(SecItemDelete(item(name) as CFDictionary)) }
        let value: [CFString: Any] = [kSecValueData: secret, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let put = SecItemUpdate(item(name) as CFDictionary, value as CFDictionary)
        return put == errSecItemNotFound ? SecItemAdd(item(name).merging(value) { $1 } as CFDictionary, nil) : put
    }
    func clear() -> OSStatus { Self.gone(SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)) }
    private static func gone(_ status: OSStatus) -> OSStatus { status == errSecItemNotFound ? errSecSuccess : status }
}

/// What stands in for it on a Mac, where only the tests of this run: nobody's own keychain is touched.
final class Pocket: Safe {
    private(set) var all: [String: Data] = [:]
    /// Whether it answers: a phone's does not before it was unlocked once.
    var open = true
    func read(_ name: String) -> (Data?, OSStatus) { open ? (all[name], all[name] == nil ? errSecItemNotFound : errSecSuccess) : (nil, errSecInteractionNotAllowed) }
    func write(_ secret: Data?, as name: String) -> OSStatus { if open { all[name] = secret }; return open ? errSecSuccess : errSecInteractionNotAllowed }
    func clear() -> OSStatus { if open { all = [:] }; return open ? errSecSuccess : errSecInteractionNotAllowed }
}

func safe(_ service: String) -> any Safe {
    #if os(macOS)
    Pocket()
    #else
    Keychain(service: service)
    #endif
}

/// Who is signed in at each shell, by the session it gave them. It is in the safe and nowhere else: the app's settings go into a backup, and from there
/// to another phone.
struct Sessions {
    static let name = "appd-session"
    private let safe: any Safe, defaults: UserDefaults

    /// Earlier versions of this kept a session among the app's settings. It is taken over once, and whoever is signed in stays so. And the
    /// Keychain keeps what is in it when an app is deleted: whoever installs it again is not signed in as whoever had it before. (Where the safe
    /// does not answer all of that is left as it is, and tried when the app is started the next time.)
    init(in safe: any Safe, beside defaults: UserDefaults) {
        (self.safe, self.defaults) = (safe, defaults)
        guard !defaults.bool(forKey: "sessions") else { return }
        let before = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("session:http") }.compactMapValues { $0 as? String }
        guard safe.clear() == errSecSuccess, before.allSatisfy({ safe.write(Data($1.utf8), as: String($0.dropFirst(8))) == errSecSuccess }) else { return }
        for name in before.keys { defaults.removeObject(forKey: name) }
        defaults.set(true, forKey: "sessions")
    }

    /// "" where nobody is.
    static func of(_ shell: String, in safe: any Safe, beside defaults: UserDefaults) -> String {
        safe.read(shell).0.map { String(decoding: $0, as: UTF8.self) } ?? defaults.string(forKey: "session:\(shell)") ?? ""
    }
    subscript(shell: String) -> String {
        get { Self.of(shell, in: safe, beside: defaults) }
        nonmutating set {
            let put = safe.write(newValue.isEmpty ? nil : Data(newValue.utf8), as: shell)
            if put != errSecSuccess { NSLog("appd: whoever is signed in is so until the app is closed, because the Keychain does not keep it: %@", SecCopyErrorMessageString(put, nil) as String? ?? "\(put)") }
            defaults.removeObject(forKey: "session:\(shell)")
        }
    }
}
