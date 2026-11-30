// ForceClickMonitor.swift

import SwiftUI
import AppKit

// force click detector (watches pressure events without consuming clicks)
@MainActor
final class ForceClickMonitor {
    private var token: Any?
    private var isForceClickActive = false

    var handler: (() -> Void)?

    func start() {
        guard token == nil else { return }

        token = NSEvent.addLocalMonitorForEvents(matching: .pressure) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }

                // fire once per press, on the transition into stage 2
                if event.stage >= 2 {
                    if !self.isForceClickActive {
                        self.isForceClickActive = true
                        self.handler?()
                    }
                } else {
                    self.isForceClickActive = false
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
        isForceClickActive = false
    }
}