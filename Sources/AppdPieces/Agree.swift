import UIKit

/// How an app asks whether somebody agrees to a sentence, before their device signs something for them:
///
///     app.agree = Agree.asks(yes: "I agree", no: "Not now")
///
/// It is the device's own question, in a window above everything that the app shows: what a component draws is always behind it. An answer counts from half
/// a second after it is there, or a finger that was about to press something else would have given it.
public enum Agree {
    @MainActor public static func asks(yes: String, no: String) -> @MainActor (_ sentence: String) async -> Bool {
        { sentence in
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return false }
            let window = UIWindow(windowScene: scene), question = UIAlertController(title: sentence, message: nil, preferredStyle: .alert)
            window.rootViewController = UIViewController()
            window.windowLevel = .alert
            window.makeKeyAndVisible()
            // (The window is there for as long as this waits, and no longer.)
            defer { window.isHidden = true }
            return await withTaskCancellationHandler {
                await withCheckedContinuation { said in
                    let once = Once(said), answers = [UIAlertAction(title: no, style: .cancel) { _ in once.says(false) }, UIAlertAction(title: yes, style: .default) { _ in once.says(true) }]
                    for answer in answers { answer.isEnabled = false; question.addAction(answer) }
                    given[ObjectIdentifier(question)] = once
                    window.rootViewController?.present(question, animated: true)
                    Task { try? await Task.sleep(for: .milliseconds(500)); for answer in answers { answer.isEnabled = true } }
                }
            } onCancel: { Task { @MainActor in given[ObjectIdentifier(question)]?.says(false) } }
        }
    }
    /// The questions that are there: whoever goes on elsewhere has not said yes.
    @MainActor private static var given: [ObjectIdentifier: Once] = [:]

    @MainActor private final class Once {
        private var said: CheckedContinuation<Bool, Never>?
        init(_ said: CheckedContinuation<Bool, Never>) { self.said = said }
        func says(_ yes: Bool) { said?.resume(returning: yes); said = nil; given = given.filter { $0.value !== self } }
    }
}
