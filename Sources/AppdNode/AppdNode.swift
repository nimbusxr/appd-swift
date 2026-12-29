#if os(iOS)
import Appd
import UIKit

// The edge host as a library (framework/edge/src/ffi.rs), which the app links: it starts a node of the application inside
// this process and says which loopback port it listens on.
@_silgen_name("appd_edge_start")
private func appd_edge_start(_ config: UnsafePointer<CChar>) -> Int32
@_silgen_name("appd_edge_forget")
private func appd_edge_forget()

extension NodeLibrary {
    /// The one this app links (`-lappd_edge`): `AppdApp(node: .linked)`.
    public static let linked = {
        // The system wants memory back: what the node remembers of what components said is made again when somebody looks.
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { _ in appd_edge_forget() }
        return NodeLibrary { appd_edge_start($0) }
    }()
}
#endif
