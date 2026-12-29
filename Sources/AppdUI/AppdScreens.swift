import Appd
import AppdBlocks
import AppdPieces
import SwiftUI

/// A whole app for one application: its screens, the ways between them and what a person is told, by the address of its shell.
///
///     import AppdUI
///     import SwiftUI
///
///     @main struct Library: App {
///         var body: some Scene {
///             WindowGroup { AppdScreens(at: "https://library.example/library/main/desk") }
///         }
///     }
///
/// It makes the app's object and keeps it. It looks light or dark as the device is set, in the colours the application says. An app
/// that wants more of its own than this takes draws `Page` with an `AppdApp`, or its screens itself with `BlockScreen`.
public struct AppdScreens: View {
    private let address: String?, owner: @MainActor (String) async -> Owner.Answer, agree: @MainActor (String) async -> Bool, visits: Visits, node: NodeLibrary?, design: Design
    @State private var places: [Place] = []

    /// - Parameters:
    ///   - address: Where the application's shell is, as a browser would open it. Left out, it is the application this app opened last,
    ///     and at first a place to type one.
    ///   - pieces: What draws a `piece` that a component places, by its name: `["scanner": CameraScanner.self]`.
    ///   - owner: How the device asks for its owner, where a button wants them. On an iPhone with Face ID the app's Info.plist says why
    ///     (`NSFaceIDUsageDescription`).
    ///   - agree: How a person is asked whether they agree to a sentence, before their device signs something for them. Left out, it is the device's own
    ///     question, with the two answers that are in `words`.
    ///   - visits: How a person gets to an address outside and back, where a button leads to one. Left out, in the system's own window over the app.
    ///   - words: What is said where the application says nothing of its own.
    ///   - icons: The device's own symbols for the pictures that components name: `["shelf": "books.vertical"]`.
    ///   - node: What starts a node in the app, for one that goes on without a connection: `.linked`, of the product `AppdNode`.
    public init(at address: String? = nil, pieces: [String: any AppdBlocks.PieceView.Type] = [:], owner: @escaping @MainActor (String) async -> Owner.Answer = Owner.ask, agree: (@MainActor (String) async -> Bool)? = nil, visits: Visits? = nil,
                words: Words = Words(), icons: [String: String] = [:], node: NodeLibrary? = nil) {
        (self.address, self.owner, self.node) = (address, owner, node)
        self.visits = visits ?? .window()
        self.agree = agree ?? Agree.asks(yes: words.agrees, no: words.notNow)
        design = Design(pieces: ["code": QRCode.self].merging(pieces) { $1 }, icons: icons, words: words)
    }

    public var body: some View { Page(app: app, places: $places, design: design, light: false) }

    /// One for each address, for as long as the app runs, whatever becomes of the view.
    private static var apps: [String: AppdApp] = [:]
    private var app: AppdApp {
        if let app = Self.apps[address ?? ""] { return app }
        let app = AppdApp(at: address, node: node)
        (app.owner, app.agree, app.visits) = (owner, agree, visits)
        Self.apps[address ?? ""] = app
        return app
    }
}
