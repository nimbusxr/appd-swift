import AuthenticationServices
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The system's own window at an address outside, over the app. People are signed in there as they are in their browser, and the app sees nothing of what
/// they do. (The SDK for Flutter has this file as well.)
@MainActor final class VisitWindow: NSObject, ASWebAuthenticationPresentationContextProviding {
    private static var shown: VisitWindow?
    private var session: ASWebAuthenticationSession?
    private var over: CheckedContinuation<String?, Never>?

    /// Opens an address, one at a time, and says to which one they came back; nil where they closed it. Where `back` begins with a scheme of the app's own, nothing has to be
    /// registered for it. Where it is a page ("https://library.example/back"), the app's associated domains name that host. The system asks first
    /// whether somebody wants to go there; not where `alone` is true, and then they are signed in nowhere yet.
    static func open(_ url: URL, back: String, alone: Bool = false) async -> String? {
        guard shown == nil, let back = URL(string: back), let scheme = back.scheme else { return nil }
        let window = VisitWindow()
        shown = window
        defer { shown = nil }
        return await withCheckedContinuation { over in
            window.over = over
            window.begins(url, back, scheme, alone)
        }
    }
    private func begins(_ url: URL, _ back: URL, _ scheme: String, _ alone: Bool) {
        let heard: ASWebAuthenticationSession.CompletionHandler = { at, _ in
            let at = at?.absoluteString
            Task { @MainActor in self.ends(at) }
        }
        let now: ASWebAuthenticationSession
        if scheme == "https", let host = back.host(), #available(iOS 17.4, macOS 14.4, *) {
            now = ASWebAuthenticationSession(url: url, callback: .https(host: host, path: back.path()), completionHandler: heard)
        } else { now = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme, completionHandler: heard) }
        now.presentationContextProvider = self
        now.prefersEphemeralWebBrowserSession = alone
        session = now
        if !now.start() { ends(nil) }
    }
    private func ends(_ at: String?) {
        over?.resume(returning: at)
        (over, session) = (nil, nil)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow ?? ASPresentationAnchor()
        #else
        return NSApplication.shared.keyWindow ?? ASPresentationAnchor()
        #endif
    }
}
