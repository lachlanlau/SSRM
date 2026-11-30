import SwiftUI
import AppKit

// marks the inspector's own NSSplitViewItem as full height, so the column runs up
// behind the titlebar rather than starting below the toolbar
struct InspectorFullHeightProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> InspectorSplitItemProbe {
        InspectorSplitItemProbe()
    }

    // the item is rebuilt whenever the column is dismissed and presented again, so
    // the flag is re-applied rather than set once; the probe itself no-ops once it
    // has succeeded
    func updateNSView(_ nsView: InspectorSplitItemProbe, context: Context) {
        nsView.scheduleApply()
    }
}

final class InspectorSplitItemProbe: NSView {
    // flip to true to print the resolved item and its behaviour: 1 is sidebar,
    // 3 is inspector, and allowsFullHeightLayout is documented for sidebar items
    static var isLoggingEnabled = false

    private var hasApplied = false
    private var isApplyScheduled = false

    // geometry and lookup only; clicks belong to the inspector content above it
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard window != nil else {
            // a new item is built on re-presentation, so the next attach re-applies
            hasApplied = false
            return
        }

        scheduleApply()
    }

    // deferred, so no split view state is written while AppKit is laying the window
    // out: a write mid-pass re-dirties the window, which is the Update Constraints
    // loop this app already fought during tiling
    func scheduleApply() {
        guard !hasApplied, !isApplyScheduled, window != nil else { return }
        isApplyScheduled = true

        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }

                self.isApplyScheduled = false
                self.apply()
            }
        }
    }

    private func apply() {
        guard !hasApplied, let item = owningSplitViewItem() else { return }

        if Self.isLoggingEnabled {
            print(
                "[inspector] behavior=\(item.behavior.rawValue)",
                "fullHeight=\(item.allowsFullHeightLayout)",
                "controller=\(type(of: item.viewController))"
            )
        }

        hasApplied = true

        // skip no-op writes, otherwise this schedules another layout pass
        guard !item.allowsFullHeightLayout else { return }
        item.allowsFullHeightLayout = true
    }

    // resolved by identity, never by index: the inspector is not reliably the last
    // item of the controller this walk reaches first, and a wrong guess would mark
    // the detail column instead
    private func owningSplitViewItem() -> NSSplitViewItem? {
        var view: NSView? = self

        while let current = view {
            // a view controller inserts itself between its own view and that view's
            // superview, so this identifies the controller owning each level
            if let controller = current.nextResponder as? NSViewController,
               controller.view === current,
               let parent = controller.parent as? NSSplitViewController,
               let item = parent.splitViewItems.first(where: {
                   $0.viewController === controller
               }) {
                return item
            }

            view = current.superview
        }

        return nil
    }
}
