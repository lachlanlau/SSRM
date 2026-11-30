import SwiftUI
import AppKit

@main
struct SidebarInspectorApp: App {
    var body: some Scene {
        WindowGroup {
            // no min-size frame here: a minimum inside the hierarchy cannot be
            // satisfied when tiling hands the window a fixed frame. The floor goes
            // on the NSWindow, where AppKit clamps the tile instead of looping
            ContentView()
        }
        .defaultSize(width: 1180, height: 720)
        .commands {
            LibraryCommands()
        }
    }
}

// MARK: - Menu commands

struct LibraryCommands: Commands {
    @FocusedValue(\.libraryActions) private var actions

    var body: some Commands {
        // replacing .newItem drops File > New Window, so Command-N is free for the
        // app's own New Reference
        CommandGroup(replacing: .newItem) {
            Button("New Reference") {
                actions?.newReference()
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(actions?.canCreateReference != true)

            Button("New List") {
                actions?.newList()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(actions == nil)

            Button("New Folder") {
                actions?.newFolder()
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(actions == nil)
        }

        // app-owned pasteboard group, so one item owns each shortcut. Every item
        // stays enabled and decides at click time whether to act on references or
        // forward to the responder chain: a disabled item still swallows its key
        // equivalent and beeps instead of letting the shortcut through.
        // replacing this group also drops Paste and Match Style, which is what was
        // claiming Command-Shift-V
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") {
                route(\.cut, fallback: #selector(NSText.cut(_:)))
            }
            .keyboardShortcut("x", modifiers: .command)

            Button("Copy") {
                route(\.copy, fallback: #selector(NSText.copy(_:)))
            }
            .keyboardShortcut("c", modifiers: .command)

            Button("Paste") {
                route(\.paste, fallback: #selector(NSText.paste(_:)))
            }
            .keyboardShortcut("v", modifiers: .command)

            Divider()

            Button("Select All") {
                route(\.selectAll, fallback: #selector(NSText.selectAll(_:)))
            }
            .keyboardShortcut("a", modifiers: .command)
        }

        CommandGroup(after: .sidebar) {
            Button("Show Reference Editor") {
                actions?.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            // gated on a focused window only, matching the toolbar button
            .disabled(actions == nil)
        }
    }

    // with no library window focused there is nothing to route to, so the original
    // selector goes down the chain and other windows keep native editing
    private func route(
        _ action: KeyPath<LibraryCommandActions, () -> Void>,
        fallback selector: Selector
    ) {
        if let actions {
            actions[keyPath: action]()
        } else {
            ResponderCommands.forward(selector)
        }
    }
}

// menu bar lives outside the view, so the view publishes its actions here.
// deliberately not Equatable: the closures capture view state, and skipping an
// update would leave the menu calling into a stale capture
struct LibraryCommandActions {
    var canCreateReference: Bool
    var newReference: () -> Void
    var newList: () -> Void
    var newFolder: () -> Void
    // pasteboard routers: each decides between the table and the responder chain
    var cut: () -> Void
    var copy: () -> Void
    var paste: () -> Void
    var selectAll: () -> Void
    var toggleInspector: () -> Void
}

struct LibraryCommandActionsKey: FocusedValueKey {
    typealias Value = LibraryCommandActions
}

extension FocusedValues {
    var libraryActions: LibraryCommandActions? {
        get { self[LibraryCommandActionsKey.self] }
        set { self[LibraryCommandActionsKey.self] = newValue }
    }
}

// MARK: - Responder chain bridge

// menu actions always run on the main thread, so the isolation is asserted rather
// than hopped: a hop would run the action after the menu event has been consumed
enum ResponderCommands {
    // to: nil sends down the responder chain, so a focused text view handles the
    // command natively and nothing has to be reimplemented for text editing
    static func forward(_ selector: Selector) {
        MainActor.assumeIsolated {
            NSApp.sendAction(selector, to: nil, from: nil)
        }
    }

    // a field editor is an NSTextView, so this is true whenever a text field or
    // text editor holds the keyboard
    static var isEditingText: Bool {
        MainActor.assumeIsolated {
            guard let responder = NSApp.keyWindow?.firstResponder else { return false }

            if responder is NSTextView { return true }
            return responder is NSTextField
        }
    }
}

// MARK: - Layout metrics

// sidebar floor, derived from what the titlebar region above it has to hold: the
// traffic lights plus the three toolbar buttons. Below this SwiftUI folds New List
// and New Folder into an overflow menu
enum SidebarMetrics {
    static let minimumWidth: CGFloat = 240
    static var idealWidth: CGFloat { minimumWidth + 24 }
    static let maximumWidth: CGFloat = 360
}

enum LayoutMetrics {
    static let minimumWindowHeight: CGFloat = 420
    static let inspectorMinimumWidth: CGFloat = 260

    // per-column floors, held here so the window budget and the table cannot drift
    static let authorColumnMinimum: CGFloat = 110
    static let yearColumnMinimum: CGFloat = 50
    static let titleColumnMinimum: CGFloat = 120
    static let websiteColumnMinimum: CGFloat = 110
    static let urlColumnMinimum: CGFloat = 120
    // entry-order column, deliberately kept out of the window budget below
    static let addedColumnMinimum: CGFloat = 54
    // separators, selection inset and scroller gutter
    static let tableChromeWidth: CGFloat = 36

    // hard floor for the detail pane: only the columns that must stay readable.
    // Website and URL scroll into view, so they are left out of the window budget
    static var detailMinimumWidth: CGFloat {
        authorColumnMinimum
            + yearColumnMinimum
            + titleColumnMinimum
            + tableChromeWidth
    }

    // every column that can be open at once has to fit, including the inspector.
    // Excluding it let tiling hand the split view a width smaller than the sum of
    // its own column minimums, which is the unsatisfiable state that crashes
    static var minimumWindowWidth: CGFloat {
        SidebarMetrics.minimumWidth + detailMinimumWidth + inspectorMinimumWidth
    }

    static var minimumWindowSize: CGSize {
        CGSize(width: minimumWindowWidth, height: minimumWindowHeight)
    }

    // comfort threshold, well above the hard floor: below this the table is squeezed
    // between both panels, so only one side panel stays open
    static let comfortableDetailWidth: CGFloat = 520

    static var bothPanelsMinimumWidth: CGFloat {
        SidebarMetrics.minimumWidth + comfortableDetailWidth + inspectorMinimumWidth
    }
}
