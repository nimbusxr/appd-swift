// swift-tools-version: 5.9
import PackageDescription

// The appd SDK for iPhone and iPad, and the SwiftUI library on it. Made from sdk/swift and starters/swiftui of github.com/nimbusxr/appd by each
// release: nothing is changed here.
let package = Package(
    name: "appd-swift",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        // What asks for an application's screens and sends what is pressed. It draws nothing.
        .library(name: "Appd", targets: ["Appd"]),
        // For an app that goes on with no connection: appd's edge host, inside the app.
        .library(name: "AppdNode", targets: ["AppdNode"]),
        // Draws what a component made of building blocks.
        .library(name: "AppdBlocks", targets: ["AppdBlocks"]),
        // Pieces that need something of the device, each by itself.
        .library(name: "AppdCamera", targets: ["AppdCamera"]), .library(name: "AppdMap", targets: ["AppdMap"]), .library(name: "AppdScene", targets: ["AppdScene"]),
        // A whole app for one application, and two of its parts for an app that draws the rest itself.
        .library(name: "AppdUI", targets: ["AppdUI"]), .library(name: "AppdPieces", targets: ["AppdPieces"]),
    ],
    targets: [
        .target(name: "Appd"),
        .binaryTarget(name: "AppdEdge", url: "https://github.com/nimbusxr/appd/releases/download/sdk-v0.1.2026122903/AppdEdge.xcframework.zip", checksum: "3b7c504a664d573b55e8a561cb3ed256c44649da5d4bbbd183a8b266b26d3b9f"),
        .target(name: "AppdNode", dependencies: ["Appd", .target(name: "AppdEdge", condition: .when(platforms: [.iOS]))], linkerSettings: [.linkedFramework("Security"), .linkedFramework("SystemConfiguration")]),
        .target(name: "AppdBlocks", dependencies: ["Appd"]),
        .target(name: "AppdCamera", dependencies: ["AppdBlocks"]), .target(name: "AppdMap", dependencies: ["AppdBlocks"]), .target(name: "AppdScene", dependencies: ["AppdBlocks"]),
        .target(name: "AppdPieces", dependencies: ["Appd", "AppdBlocks"]), .target(name: "AppdUI", dependencies: ["Appd", "AppdBlocks", "AppdPieces"]),
    ]
)
