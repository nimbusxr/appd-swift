#if os(iOS)
import AVFoundation
import UIKit

/// What the camera at the back sees, and what it reads there, as a view of UIKit's like any other: for whatever draws an app's screens and places a view
/// in them. (In SwiftUI that is `CameraScanner`.) It has no word of blocks or components in it, and asks nobody whether it may: who shows it has asked.
/// Nothing in it can be pressed or heard.
///
/// `found` is told each code once, and the same one again after another was read or it was out of sight for two seconds. What is set may be set at any
/// time and in any order, `begins` may come again after `ends`, and all of it is on the main thread.
@objc(AppdCameraView) public final class CameraView: UIView, AVCaptureMetadataOutputObjectsDelegate {
    /// Which kinds of code it reads, by the names that the web's Barcode Detection API has for them. All it can, where nobody says.
    @objc public var formats: [String]? { didSet { if formats != oldValue { reads() } } }
    @objc public var found: (String) -> Void = { _ in }
    private var session: AVCaptureSession?, output: AVCaptureMetadataOutput?
    private var level: (of: AVCaptureDevice.RotationCoordinator, watch: NSKeyValueObservation)?
    private var last = "", seen = Date.distantPast
    /// One after the other: what is switched off is off before it is switched on again.
    private static let aside = DispatchQueue(label: "appd.camera", qos: .userInitiated)
    private static let kinds: [String: AVMetadataObject.ObjectType] = [
        "aztec": .aztec, "codabar": .codabar, "code_39": .code39, "code_93": .code93, "code_128": .code128, "data_matrix": .dataMatrix, "ean_8": .ean8, "ean_13": .ean13, "itf": .itf14,
        "pdf417": .pdf417, "qr_code": .qr, "upc_a": .ean13, "upc_e": .upce,
    ]

    public override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    private var picture: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    /// Asks whether the camera may be used, if nobody was asked yet, and answers on the main thread: no, where there is none. The app says in its Info.plist
    /// what the camera is for (`NSCameraUsageDescription`).
    @objc public static func ask(_ answer: @escaping (Bool) -> Void) {
        guard AVCaptureDevice.default(for: .video) != nil else { return DispatchQueue.main.async { answer(false) } }
        AVCaptureDevice.requestAccess(for: .video) { may in DispatchQueue.main.async { answer(may) } }
    }

    /// Switches the camera on, until `ends`. `cannot`: there is none, or it does not start.
    @objc public func begins(_ cannot: @escaping () -> Void) {
        ends()
        let session = AVCaptureSession(), output = AVCaptureMetadataOutput()
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return cannot() }
        session.addInput(input)
        guard session.canAddOutput(output) else { return cannot() }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        (picture.session, picture.videoGravity) = (session, .resizeAspectFill)
        (self.session, self.output, last, seen) = (session, output, "", .distantPast)
        reads()
        levels(device)
        Self.aside.async { session.startRunning() }
    }
    /// Switches it off.
    @objc public func ends() {
        guard let session else { return }
        output?.setMetadataObjectsDelegate(nil, queue: nil)
        (self.session, output, picture.session, level) = (nil, nil, nil, nil)
        Self.aside.async { session.stopRunning() }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if let device = level?.of.device { levels(device) }
    }
    /// The picture is the right way up however the device is held, from the start and whenever it is turned. How far the picture is turned for
    /// that, the system knows only while the view is in a window, and says 0 until then, which is no angle to go by.
    private func levels(_ device: AVCaptureDevice) {
        let level = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: picture)
        self.level = (level, level.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] level, _ in
            MainActor.assumeIsolated {
                guard let self, self.window != nil, let shown = self.picture.connection else { return }
                let angle = level.videoRotationAngleForHorizonLevelPreview
                if shown.isVideoRotationAngleSupported(angle) { shown.videoRotationAngle = angle }
            }
        })
    }

    private func reads() {
        guard let output else { return }
        let asked = formats.map { Set($0.compactMap { Self.kinds[$0] }) } ?? []
        output.metadataObjectTypes = output.availableMetadataObjectTypes.filter((asked.isEmpty ? Set(Self.kinds.values) : asked).contains)
    }
    public func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard session != nil, let read = objects.first as? AVMetadataMachineReadableCodeObject, var code = read.stringValue else { return }
        // An American number is a European one with a 0 before it, and that is what this device reads.
        if read.type == .ean13, code.hasPrefix("0"), let formats, formats.contains("upc_a"), !formats.contains("ean_13") { code.removeFirst() }
        let again = code == last && Date.now.timeIntervalSince(seen) < 2
        (last, seen) = (code, .now)
        if !again { found(code) }
    }
}
#endif
