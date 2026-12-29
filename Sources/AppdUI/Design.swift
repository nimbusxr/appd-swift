import Appd
import AppdBlocks
import SwiftUI

// A SwiftUI library for the screens of an application on appd. The application's components say
// which screens there are, where, and what is on each; this draws the components they are made of, and
// an app may draw some its own way or add its own:
//
//   import Appd
//   import AppdUI
//
//   @State private var app = AppdApp()
//   @State private var places: [Place] = []
//   var body: some Scene { WindowGroup { Page(app: app, places: $places, design: Design(components: ["chart": { AnyView(Chart($0)) }])) } }

/// What a component of this library is drawn from: what it says, the piece of the panel as it came, and the panel it is in, whose buttons
/// `panel.action(it["lend"])` are. The application itself is in the environment: `@Environment(AppdApp.self)`.
public struct Drawn {
    public let it: JSON
    public let piece: JSON
    public let panel: Panel
}
public typealias Draws = @MainActor (Drawn) -> AnyView

/// How an app draws: components of its own (or this library's, its own way) by the name they are said
/// with, what it draws among building blocks, icons by their names, and its words.
public struct Design {
    public var components: [String: Draws]
    /// What draws a `piece` among building blocks, by its name, as the SDK's `Blocks` takes it: `["scanner": CameraScanner.self]`.
    /// The one of that name reads the codes for this library's own `scan` too: without it, a code is typed.
    public var pieces: [String: any AppdBlocks.PieceView.Type]
    /// The components that are as wide as the screen where it folds; the others stay on one side of it.
    public var spread: Set<String>
    /// The device's own symbol for an icon a component names.
    public var icons: [String: String]
    public var words: Words

    public init(components: [String: Draws] = [:], pieces: [String: any AppdBlocks.PieceView.Type] = [:], spread: Set<String> = [], icons: [String: String] = [:], words: Words = Words()) {
        self.components = components
        self.pieces = pieces
        self.spread = spread.union(["cards", "banner"])
        self.icons = ["home": "house", "user": "person", "box": "shippingbox", "scan": "barcode.viewfinder", "map": "map", "check": "checkmark", "pin": "mappin.and.ellipse"].merging(icons) { $1 }
        self.words = words
    }

    func symbol(_ icon: String) -> String { icons[icon] ?? "square.grid.2x2" }
}

/// What is said to a person where the application says nothing of its own.
public struct Words {
    public var refused: String
    public var kept: String
    public var unreachable: String
    public var waiting: String
    public var read: String
    public var unread: String
    public var notAnAddress: String
    public var unlocked: String
    public var notOwner: String
    public var unasked: String
    public var ready: String
    public var offline: String
    public var offlineWaiting: (Int) -> String
    public var unapplied: (Int) -> String
    public var nothing: String
    public var missing: String
    public var missingMore: String
    public var failed: String
    public var away: String
    public var opening: String
    /// Why the device asks whether it is its owner who shows who they are; the button they pressed.
    public var confirm: (String) -> String
    public var shows: (Int) -> String
    public var signedBy: (String) -> String
    public var answerBack: String
    public var yourCode: String
    public var slip: String
    /// The two answers to whether somebody agrees to what their device is to sign.
    public var agrees: String
    public var notNow: String

    /// Every word is one of these where an app says no other.
    public init(
        refused: String = "That could not be done", kept: String = "Kept on this device. It is sent as soon as there is a connection.",
        unreachable: String = "Could not connect. Try again.", waiting: String = "One moment…", read: String = "Read", unread: String = "That code could not be read",
        notAnAddress: String = "That is not a screen's address", unlocked: String = "Set a passcode on this device first: without one, anyone who picks it up could be you",
        notOwner: String = "Only this device's owner can do that", unasked: String = "This app has no way to ask for that, so nothing was done",
        ready: String = "Works without a connection.", offline: String = "Offline. This device goes on working.",
        offlineWaiting: @escaping (Int) -> String = { "Offline. \($0) \($0 == 1 ? "change" : "changes") will be sent when you are back." },
        unapplied: @escaping (Int) -> String = { "\($0) \($0 == 1 ? "change" : "changes") made offline could not be applied." }, nothing: String = "Nothing is installed on this screen yet",
        missing: String = "Nothing is here", missingMore: String = "No screen is at this address.", failed: String = "This part of the screen is not available right now",
        away: String = "This needs a connection. It will be here when you are back.", opening: String = "One moment…",
        confirm: @escaping (String) -> String = { "Show who you are to \($0.lowercased())" },
        shows: @escaping (Int) -> String = { "It says who you are and that you agree to this, once, for \($0) minutes." }, signedBy: @escaping (String) -> String = { "Signed by \($0)." },
        answerBack: String = "Read their answer", yourCode: String = "Your code", slip: String = "Code", agrees: String = "I agree", notNow: String = "Not now"
    ) {
        (self.refused, self.kept, self.unreachable, self.waiting, self.read, self.unread) = (refused, kept, unreachable, waiting, read, unread)
        (self.notAnAddress, self.unlocked, self.notOwner, self.unasked, self.ready, self.offline) = (notAnAddress, unlocked, notOwner, unasked, ready, offline)
        (self.offlineWaiting, self.unapplied, self.nothing, self.missing, self.missingMore, self.failed) = (offlineWaiting, unapplied, nothing, missing, missingMore, failed)
        (self.away, self.opening, self.confirm, self.shows, self.signedBy, self.answerBack) = (away, opening, confirm, shows, signedBy, answerBack)
        (self.yourCode, self.slip, self.agrees, self.notNow) = (yourCode, slip, agrees, notNow)
    }

    func of(_ notice: Notice) -> String {
        if !notice.said.isEmpty { return notice.said }
        switch notice.what {
        case .done: return ""
        case .refused: return refused
        case .kept: return kept
        case .unreachable: return unreachable
        case .waiting: return waiting
        case .read: return read
        case .unread: return unread
        case .notAnAddress: return notAnAddress
        case .unlocked: return unlocked
        case .notOwner: return notOwner
        case .unasked: return unasked
        }
    }
}

private struct DesignKey: EnvironmentKey { static var defaultValue: Design { Design() } }
extension EnvironmentValues {
    var design: Design {
        get { self[DesignKey.self] }
        set { self[DesignKey.self] = newValue }
    }
}

/// An icon by the name a component gives it.
public struct Icon: View {
    let name: String
    @Environment(\.design) private var design

    public init(_ name: String) { self.name = name }
    public var body: some View { Image(systemName: design.symbol(name)) }
}
