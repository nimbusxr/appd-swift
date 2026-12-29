import MapKit

extension MKMapRect {
    /// What is seen in a place of this size. MapKit counts the world as 2 to the power of 28 across, which is what it is wide at 20.
    init(around center: CLLocationCoordinate2D, zoom: Double, size: CGSize) {
        let by = pow(2, 20 - zoom), room = MKMapSize(width: size.width * by, height: size.height * by), middle = MKMapPoint(center)
        self.init(origin: MKMapPoint(x: middle.x - room.width / 2, y: middle.y - room.height / 2), size: room)
    }
}

#if canImport(UIKit)
import UIKit

/// Apple's map, as a view of UIKit's like any other, for whatever draws an app's screens, places a view in them, and draws blocks over it where `moved`
/// says that they stand. (In SwiftUI, whose own map takes what is drawn on it, that is `AppleMap`.) It has no word of components in it. All of it is
/// on the main thread.
@objc(AppdMapView) public final class MapView: UIView, MKMapViewDelegate {
    /// Where each of the places stands now: two numbers for each, in their order, points from the left and from the top. While the map moves that is so
    /// on every frame.
    @objc public var moved: ([Double]) -> Void = { _ in }

    private let map = MKMapView()
    private var middle: CLLocationCoordinate2D?, zoom = 13.0, places: [CLLocationCoordinate2D] = [], wide = CGFloat(0), told: [Double] = []

    @objc public init() { super.init(frame: .zero); map.delegate = self; addSubview(map) }
    required init(coder: NSCoder) { fatalError() }

    /// Every place is two numbers, as GeoJSON has it: how far east, then how far north. The map stays where somebody moved it to, until another
    /// `center` or `zoom` is said: there, the world is 256 points wide at 0, and twice as wide with each step.
    @objc public func takes(center: [Double], zoom: Double, places: [Double]) {
        func place(_ all: ArraySlice<Double>) -> CLLocationCoordinate2D? { all.count < 2 ? nil : CLLocationCoordinate2D(latitude: all[all.startIndex + 1], longitude: all[all.startIndex]) }
        self.places = stride(from: 0, to: places.count - 1, by: 2).compactMap { place(places[$0...]) }
        if let at = place(center[...]), at.latitude != middle?.latitude || at.longitude != middle?.longitude || zoom != self.zoom { (middle, self.zoom) = (at, zoom); goes(animated: wide > 0) }
        tells()
    }
    private func goes(animated: Bool) { if let middle, bounds.width > 0 { map.setVisibleMapRect(MKMapRect(around: middle, zoom: zoom, size: bounds.size), animated: animated) } }
    private func tells() {
        guard wide > 0 else { return }
        let now = places.flatMap { let at = map.convert($0, toPointTo: self); return [Double(at.x), Double(at.y)] }
        if now != told { told = now; moved(now) }
    }

    public override func layoutSubviews() {
        super.layoutSubviews(); map.frame = bounds
        if wide == 0, bounds.width > 0 { goes(animated: false) }
        wide = bounds.width; tells()
    }
    public func mapViewDidChangeVisibleRegion(_ map: MKMapView) { tells() }
}
#endif
