import CoreLocation

/// Where the device is, told as it moves.
final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var tell: (@MainActor (Double, Double) -> Void)?

    func start(_ tell: @escaping @MainActor (Double, Double) -> Void) {
        guard self.tell == nil else { return }
        self.tell = tell
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        manager.startUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let at = locations.last?.coordinate, let tell else { return }
        Task { @MainActor in tell(at.latitude, at.longitude) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
