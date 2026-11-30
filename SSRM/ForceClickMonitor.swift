import SwiftUI
import AppKit

// force click detector (watches pressure events without consuming clicks)
@MainActor
final class ForceClickMonitor {
    private var token: Any?
    // true from stage 2 until the button is fully released
    private var hasFired = false

    var onForceClick: (() -> Void)?

    func start() {
        guard token == nil else { return }

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .pressure]

        token = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }

                switch event.type {
                case .leftMouseDown:
                    // every press starts clean, so the flag cannot latch if a
                    // stage 0 event goes missing
                    self.hasFired = false

                case .pressure:
                    if event.stage >= 2 {
                        // fire once per press, on the transition into stage 2
                        if !self.hasFired {
                            self.hasFired = true
                            self.onForceClick?()
                        }
                    } else if event.stage == 0 {
                        // only a full release re-arms: some trackpads dip to stage 1
                        // mid-press, which would otherwise fire twice
                        self.hasFired = false
                    }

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
}
