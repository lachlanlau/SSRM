import SwiftUI
import AppKit

// window floor set on the NSWindow: AppKit clamps a tile against contentMinSize
// instead of fighting a constraint inside the view hierarchy
struct WindowConfigurator: NSViewRepresentable {
    let minimumSize: CGSize

    func makeNSView(context: Context) -> NSView {
        let minimumSize = self.minimumSize
        let probe = WindowProbeView()

        probe.onWindowChange = { window in
            guard let window else { return }

            // deferred, so no window state is written mid-layout
            DispatchQueue.main.async {
                // idempotent, so repeat callbacks schedule nothing
                guard window.contentMinSize != minimumSize else { return }
                window.contentMinSize = minimumSize
            }
        }

        return probe
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

// reports when the SwiftUI hierarchy is attached to a real window
final class WindowProbeView: NSView {
    var onWindowChange: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChange?(window)
    }
}
