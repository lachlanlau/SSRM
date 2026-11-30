import SwiftUI
import AppKit

// force click detector (watches pressure events without consuming clicks)
@MainActor
final class ForceClickMonitor {
    private var token: Any?
    // one force click per press; cleared by the press starting and by it ending
    private var hasFired = false

    // screen point plus originating window, so the caller can hit test a row
    var onForceClick: ((NSPoint, NSWindow?) -> Void)?
    // fires on mouse up, which is the last event of a press
    var onPressEnded: (() -> Void)?

    // stage diagnostics; off by default so release builds stay quiet
    var isLoggingEnabled = false

    func start() {
        guard token == nil else { return }

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .pressure, .leftMouseUp]

        token = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }

                self.log(event)

                switch event.type {
                case .leftMouseDown:
                    // every press starts clean, so a missed mouse up cannot wedge
                    // the latch for the rest of the session
                    self.hasFired = false

                case .pressure:
                    // the release passes back down through stage 1 with full
                    // pressure, so the latch is deliberately not cleared here
                    guard event.stage >= 2, !self.hasFired else { break }

                    self.hasFired = true
                    self.onForceClick?(
                        NSEvent.mouseLocation,
                        event.window ?? NSApp.keyWindow
                    )

                case .leftMouseUp:
                    self.hasFired = false
                    self.onPressEnded?()

                default:
                    break
                }
            }

            // returned unchanged, so the click still reaches the list
            return event
        }
    }

    func stop() {
        if let token {
            NSEvent.removeMonitor(token)
        }

        token = nil
        hasFired = false
    }

    private func log(_ event: NSEvent) {
        guard isLoggingEnabled else { return }

        let name: String

        switch event.type {
        case .leftMouseDown: name = "down"
        case .leftMouseUp: name = "up"
        case .pressure: name = "pressure"
        default: name = "\(event.type.rawValue)"
        }

        if event.type == .pressure {
            print(
                "[force] \(name) stage=\(event.stage)",
                "transition=\(String(format: "%.2f", event.stageTransition))",
                "pressure=\(String(format: "%.2f", event.pressure))",
                "fired=\(hasFired)"
            )
        } else {
            print("[force] \(name) buttons=\(NSEvent.pressedMouseButtons)")
        }
    }
}

// MARK: - Row hit testing

// maps sidebar rows to the AppKit views backing them, so a pressure event can be
// resolved to the row under the pointer. Frames are read on demand rather than
// cached, so scrolling and row resizing cannot stale them
@MainActor
final class SidebarRowHitRegistry {
    private struct WeakView {
        weak var view: NSView?
    }

    private var probes: [SidebarItem: WeakView] = [:]

    func register(_ item: SidebarItem, view: NSView) {
        probes[item] = WeakView(view: view)
    }

    // identity-checked, so a row being rebuilt cannot unregister its replacement
    func unregister(_ item: SidebarItem, view: NSView) {
        guard probes[item]?.view === view else { return }
        probes[item] = nil
    }

    func item(at screenPoint: NSPoint, in window: NSWindow?) -> SidebarItem? {
        var dead: [SidebarItem] = []
        var hit: SidebarItem?

        for (item, box) in probes {
            guard let view = box.view, let viewWindow = view.window else {
                dead.append(item)
                continue
            }

            // a force click in another window must not rename a row in this one
            if let window, viewWindow !== window { continue }

            // visibleRect, not bounds: a row scrolled out of the clip view still has
            // a frame, and testing it would match a point over other content
            let visible = view.visibleRect
            guard !visible.isEmpty else { continue }

            let inWindow = view.convert(visible, to: nil)

            if viewWindow.convertToScreen(inWindow).contains(screenPoint) {
                hit = item
            }
        }

        for item in dead {
            probes[item] = nil
        }

        return hit
    }
}

// invisible per-row probe, registered while it has a window
struct SidebarRowProbe: NSViewRepresentable {
    let item: SidebarItem
    let registry: SidebarRowHitRegistry

    func makeNSView(context: Context) -> NSView {
        let probe = RowProbeView()
        probe.registry = registry
        probe.item = item
        return probe
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let probe = nsView as? RowProbeView, probe.item != item else { return }

        // rows are reused as folders and lists change, so identity is refreshed
        probe.rebind(to: item)
    }
}

final class RowProbeView: NSView {
    var registry: SidebarRowHitRegistry?

    var item: SidebarItem? {
        didSet { refreshRegistration(previous: oldValue) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshRegistration(previous: item)
    }

    func rebind(to newItem: SidebarItem) {
        item = newItem
    }

    // geometry source only; clicks belong to the row content above it
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    private func refreshRegistration(previous: SidebarItem?) {
        guard let registry else { return }

        if let previous {
            registry.unregister(previous, view: self)
        }

        guard let item, window != nil else { return }
        registry.register(item, view: self)
    }
}
