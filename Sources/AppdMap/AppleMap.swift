import Appd
import AppdBlocks
import MapKit
import SwiftUI

/// A map with blocks on it, for the name `map` or any other: `pieces: ["map": AppleMap.self]`. What it is told:
///
///     { "center": [lon, lat], "zoom": 13, "markers": [ { "at": [lon, lat], "key": "main", "block": { … } } ] }
///
/// A marker is a block. It stands with the middle of its lower edge at its place, as a pin does, or with its own middle
/// (`"anchor": "center"`), and what happens when it is pressed is its own `press`. Where somebody moves the map to, it stays, until
/// its component says another `center` or `zoom`: there, the world is 256 points wide at 0, and twice as wide with each step.
public struct AppleMap: PieceView {
    private let piece: Piece
    @State private var camera = MapCameraPosition.automatic
    @State private var size = CGSize.zero

    public init(_ piece: Piece) { self.piece = piece }

    private struct Seen: Equatable { let center: JSON, zoom: Double, there: Bool }
    private struct Pin: Identifiable { let id: String, at: CLLocationCoordinate2D, said: JSON }

    public var body: some View {
        let seen = Seen(center: piece.says["center"], zoom: piece.says["zoom"].number ?? 13, there: size.width > 0)
        let pins = piece.says["markers"].list.enumerated().compactMap { at, one in
            Self.place(one["at"]).map { Pin(id: one["key"].text.isEmpty ? "#\(at)" : one["key"].text, at: $0, said: one) }
        }
        AsTallAsWide {
            Map(position: $camera) {
                ForEach(pins) { pin in
                    Annotation("", coordinate: pin.at, anchor: pin.said["anchor"].text == "center" ? .center : .bottom) { piece.draw(pin.said["block"]).fixedSize() }
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onChange(of: seen) { was, now in
            guard now.there, let at = Self.place(now.center) else { return }
            withAnimation(was.there ? .default : nil) { camera = .rect(MKMapRect(around: at, zoom: now.zoom, size: size)) }
        }
    }
    /// As GeoJSON has it: how far east, then how far north.
    private static func place(_ said: JSON) -> CLLocationCoordinate2D? {
        guard said.list.count > 1, let east = said.list[0].number, let north = said.list[1].number else { return nil }
        return CLLocationCoordinate2D(latitude: north, longitude: east)
    }
}
