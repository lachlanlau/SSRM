import SwiftUI
import AppKit

// inline editable row title, AppKit-backed on purpose: @FocusState only requests
// first responder, and that request does not land when the force click began
// outside the text area, which leaves a field that cannot be typed in or dismissed
struct RenameField: View {
    @Binding var text: String

    let commit: () -> Void

    // the field editor carries a leading inset a plain Text does not, so the glyph
    // origin is pulled back rather than the content being padded inward
    private static let editorInset: CGFloat = -2

    var body: some View {
        RenameTextField(text: $text, commit: commit)
            // grown outward from the text, so the fill has margin without the
            // glyphs moving
            .background {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .padding(.horizontal, -4)
                    .padding(.vertical, -1)
            }
            .offset(x: Self.editorInset)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RenameTextField: NSViewRepresentable {
    @Binding var text: String

    let commit: () -> Void

    func makeNSView(context: Context) -> RenameTextFieldView {
        let field = RenameTextFieldView(string: text)

        field.delegate = context.coordinator
        field.onCommit = commit
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.allowsEditingTextAttributes = false
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        // the field owns committing, so the cell must not fire an action as well
        field.cell?.sendsActionOnEndEditing = false

        return field
    }

    func updateNSView(_ nsView: RenameTextFieldView, context: Context) {
        // the coordinator and the view outlive any single body pass, so the current
        // binding and closure are refreshed rather than captured once
        context.coordinator.text = $text
        nsView.onCommit = commit

        // only while not editing: writing stringValue mid-edit resets the insertion
        // point to the end of the line
        if nsView.currentEditor() == nil, nsView.stringValue != text {
            nsView.stringValue = text
        }

        // second deterministic attempt, eg the window was not key when the field was
        // placed; a no-op once the field holds the keyboard
        nsView.claimKeyboard()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }

        // refusing makes makeFirstResponder fail, so the row cannot take the
        // keyboard back at all. Racing to reclaim it afterwards is what broke:
        // the steal reads as end editing, which committed the rename on the spot
        func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool {
            (control as? RenameTextFieldView)?.isCommitting ?? true
        }

        // Return and Escape both finish the edit, and both are handled here so they
        // work however the field was reached
        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy selector: Selector
        ) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)),
                 #selector(NSResponder.cancelOperation(_:)):
                (control as? RenameTextFieldView)?.requestCommit()
                return true

            default:
                return false
            }
        }
    }
}

// commands the keyboard instead of requesting it, selects the whole name the way
// Finder does, and decides for itself when the edit is over
final class RenameTextFieldView: NSTextField {
    var onCommit: (() -> Void)?

    // true only once a dismissal has been accepted, which is the single gate the
    // delegate opens to let editing end
    private(set) var isCommitting = false

    private var hasCommitted = false
    private var dismissMonitor: Any?
    private var resignObserver: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard window != nil else {
            // removed from the hierarchy by something other than a commit, so the
            // typed name is not silently discarded
            teardownDismissal()
            requestCommit()
            return
        }

        setUpDismissal()

        // one runloop hop, so the click that placed this field has finished being
        // dispatched before the keyboard is taken
        DispatchQueue.main.async { [weak self] in
            self?.claimKeyboard()
        }
    }

    func claimKeyboard() {
        guard let window, !hasCommitted else { return }

        // already editing, so nothing to claim
        guard window.firstResponder !== currentEditor() else { return }

        window.makeFirstResponder(self)
        selectText(nil)
    }

    // idempotent: Return can be followed by the editor ending, and both land here
    func requestCommit() {
        guard !hasCommitted else { return }

        hasCommitted = true
        // opens the gate before the field editor is asked to finish
        isCommitting = true

        teardownDismissal()
        onCommit?()
    }

    private func setUpDismissal() {
        if dismissMonitor == nil {
            dismissMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self else { return }

                    // a press inside the field moves the caret and selects text, so
                    // only a press elsewhere ends the edit
                    if !self.containsPress(event) {
                        self.requestCommit()
                    }
                }

                return event
            }
        }

        if resignObserver == nil, let window {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.requestCommit()
                }
            }
        }
    }

    private func teardownDismissal() {
        if let dismissMonitor {
            NSEvent.removeMonitor(dismissMonitor)
        }

        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }

        dismissMonitor = nil
        resignObserver = nil
    }

    private func containsPress(_ event: NSEvent) -> Bool {
        // a press in another window is always outside
        guard let window, event.window === window else { return false }

        let point = convert(event.locationInWindow, from: nil)
        return bounds.contains(point)
    }

    deinit {
        if let dismissMonitor {
            NSEvent.removeMonitor(dismissMonitor)
        }

        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
    }
}
