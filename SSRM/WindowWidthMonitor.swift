import SwiftUI
import AppKit

// reports the window's content width from AppKit notifications, never from a
// GeometryReader: reading width inside the hierarchy and writing panel state from
// that read puts the write inside the layout pass, which re-dirties the window on
// every frame of a tile or fullscreen animation
@MainActor
final class WindowWidthMonitor {
    // plain stored property, not observable: no view reads it in its body, so a
    // resize invalidates nothing on its own
    private(set) var contentWidth: CGFloat = .greatestFiniteMagnitude

    // called only when the width actually changes, one runloop turn after the resize
    var onWidthChange: ((CGFloat) -> Void)?

    private weak var window: NSWindow?
    private var observers: [Any] = []
    private var isUpdateScheduled = false

    func attach(to window: NSWindow) {
        // idempotent, so repeat probe callbacks cost nothing
        guard self.window !== window else { return }

        detach()
        self.window = window
        contentWidth = window.contentLayoutRect.width

        // tiling and fullscreen both land as plain resizes; the live-resize and
        // fullscreen events are the settle points after an animated run
        let names: [NSNotification.Name] = [
            NSWindow.didResizeNotification,
            NSWindow.didEndLiveResizeNotification,
            NSWindow.didEnterFullScreenNotification,
            NSWindow.didExitFullScreenNotification
        ]

        for name in names {
            let token = NotificationCenter.default.addObserver(
                forName: name,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.scheduleUpdate()
                }
            }

            observers.append(token)
        }
    }

    func detach() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }

        observers = []
        window = nil
    }

    // coalesced to one update per runloop turn: a tile animation fires dozens of
    // resize notifications, and acting on each would schedule a layout pass each time
    private func scheduleUpdate() {
        guard !isUpdateScheduled else { return }
        isUpdateScheduled = true

        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }

                self.isUpdateScheduled = false
                self.publishWidth()
            }
        }
    }

    private func publishWidth() {
        guard let window else { return }

        let width = window.contentLayoutRect.width

        // skip no-op writes, otherwise the callback fires on every vertical resize
        guard abs(width - contentWidth) > 0.5 else { return }

        contentWidth = width
        onWidthChange?(width)
    }
}

// hands the enclosing window to the monitor
struct WindowWidthReader: NSViewRepresentable {
    let monitor: WindowWidthMonitor

    func makeNSView(context: Context) -> NSView {
        let monitor = self.monitor
        let probe = WindowProbeView()

        probe.onWindowChange = { window in
            // deferred, so no observer is installed mid-layout
            DispatchQueue.main.async {
                if let window {
                    monitor.attach(to: window)
                } else {
                    monitor.detach()
                }
            }
        }

        return probe
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
