#if os(iOS)
import Appd
import AppdBlocks
import AVFoundation
import SwiftUI

/// What the camera at the back sees, and what it reads there, for the name `scanner` or any other: `pieces: ["scanner":
/// CameraScanner.self]`. What it is told:
///
///     { "name": "code", "formats": ["ean_13", "qr_code"], "over": { … } }
///
/// What it read stands under `name`, and then `found` happened: once for each code, and again for the same one after another was
/// read or it was out of sight for two seconds. Without `formats` it reads all it can. `over` is a block that lies over the
/// picture. The app's Info.plist says what the camera is for (`NSCameraUsageDescription`).
public struct CameraScanner: PieceView {
    private let piece: Piece
    @State private var may = AVCaptureDevice.authorizationStatus(for: .video) == .authorized

    public init(_ piece: Piece) { self.piece = piece }

    public var body: some View {
        AsTallAsWide {
            ZStack {
                Color.black
                if may {
                    Camera(formats: piece.says["formats"].list.map(\.text), found: { [piece] code in piece.happened("found", [piece.says["name"].text: .string(code)]) }, cannot: { [piece] in piece.cannot() })
                }
                // In a layout of its own, so that it is as large as the picture.
                AsTallAsWide { piece.draw(piece.says["over"]) }
            }
        }
        .task {
            if AVCaptureDevice.default(for: .video) == nil { return piece.cannot() }
            if !may { may = await AVCaptureDevice.requestAccess(for: .video) }
            if !may { piece.cannot() }
        }
    }
}

private struct Camera: UIViewRepresentable {
    let formats: [String], found: (String) -> Void, cannot: () -> Void

    func makeUIView(context: Context) -> CameraView {
        let view = CameraView()
        view.formats = formats
        // (Not while SwiftUI still draws.)
        DispatchQueue.main.async { view.begins(cannot) }
        return view
    }
    func updateUIView(_ view: CameraView, context: Context) { (view.formats, view.found) = (formats, found) }
    static func dismantleUIView(_ view: CameraView, coordinator: ()) { view.ends() }
}
#endif
