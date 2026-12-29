import Foundation
import LocalAuthentication
import os

/// Whether whoever holds this device is its owner: Face ID, Touch ID or its passcode.
///
/// What a person shows with it is as good as their word at a counter, so a phone left
/// unlocked on a table is not enough to show it.
public enum Owner {
    /// What came of asking.
    public enum Answer: Sendable {
        case yes, no
        /// This device has no passcode, and so no way to tell.
        case noLock
        /// This app has no way to ask.
        case none
    }

    /// Asks them. `reason` is what the device tells them it asks for. For `AppdApp.owner`.
    ///
    /// On an iPhone with Face ID the app's Info.plist has to say why it wants to know a face (`NSFaceIDUsageDescription`). Without
    /// that nobody is asked, for iOS may end an app that asks all the same, and the answer is `none`.
    @MainActor public static func ask(_ reason: String) async -> Answer {
        let context = LAContext()
        // (Which of the two the device has is known once somebody asked whether it can be used.)
        let known = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        if let lacks = lacks(face: context.biometryType == .faceID, words: Bundle.main.object(forInfoDictionaryKey: "NSFaceIDUsageDescription") as? String) {
            Logger(subsystem: "appd", category: "owner").error("\(lacks, privacy: .public)")
            #if DEBUG
            lacked = lacks
            #endif
            return .none
        }
        #if targetEnvironment(simulator)
        // A simulator has no owner, unless somebody enrolled a face for it.
        if !known { return .yes }
        #endif
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return .noLock }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true ? .yes : .no
    }

    /// What the notice says where it could not ask, while the app is still being built.
    @MainActor private(set) static var lacked = ""
    /// What this app lacks to ask on such a device: for whoever builds it.
    static func lacks(face: Bool, words: String?) -> String? {
        guard face, (words ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return "This app's Info.plist lacks NSFaceIDUsageDescription, so it cannot ask for the owner."
    }
}
