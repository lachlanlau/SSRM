// TitlebarControls.swift — replace whole file

import SwiftUI
import AppKit
import Observation

// accessory content reads this, so SwiftUI re-renders without AppKit ever being
// touched during a layout pass
@Observable
@MainActor
final class TitlebarControlsModel {
    var isSidebarVisible = true

    var toggleSidebar: () -> Void = {}
    var newList: () -> Void = {}
    var newFolder: () -> Void = {}
}

// shared metrics so the AppKit container and SwiftUI content agree on size
enum TitlebarMetrics {
    static let buttonHeight: CGFloat = 34
    static let toggleWidth: CGFloat = 46
    static let actionButtonWidth: CGFloat = 44
    static let symbolPointSize: CGFloat = 17
    static let pillSpacing: CGFloat = 10
    // fixed gap between the traffic lights and the toggle
    static let horizontalInset: CGFloat = 12
    // initial frame only; AppKit resizes the accessory container itself
    static let containerHeight: CGFloat = 52
    static let trafficLightAllowance: CGFloat = 78

    // the container never resizes; SwiftUI hides the action pill in place, so no
    // AppKit frame or constraint ever changes after installation
    static var contentWidth: CGFloat {
        toggleWidth + pillSpacing + (actionButtonWidth * 2)
    }

    static var containerWidth: CGFloat {
        contentWidth + (horizontalInset * 2)
    }

    // sidebar never narrows past the traffic lights plus all three controls
    static var sidebarMinimumWidth: CGFloat {
        trafficLightAllowance + containerWidth
    }
}

// installs a leading titlebar accessory next to the traffic lights
struct TitlebarControlsAccessory: NSViewRepresentable {
    let model: TitlebarControlsModel

    func makeNSView(context: Context) -> NSView {
        let model = self.model
        let probe = WindowProbeView()

        probe.onWindowChange = { window in
            guard let window else { return }

            // deferred, so the accessory is not added while the window is laying out
            DispatchQueue.main.async {
                install(in: window, model: model)
            }
        }

        return probe
    }

    // nothing to do: the hosted view observes the model directly
    func updateNSView(_ nsView: NSView, context: Context) {}

    @MainActor
    private func install(in window: NSWindow, model: TitlebarControlsModel) {
        guard window.styleMask.contains(.titled) else { return }

        let alreadyInstalled = window.titlebarAccessoryViewControllers.contains {
            $0 is LeadingTitlebarAccessoryViewController
        }

        // idempotent, so repeat callbacks cost nothing
        guard !alreadyInstalled else { return }

        let hosting = NSHostingController(rootView: TitlebarControls(model: model))
        // no intrinsic-size constraints from the hosting controller
        hosting.sizingOptions = []

        window.addTitlebarAccessoryViewController(
            LeadingTitlebarAccessoryViewController(hosting: hosting)
        )
    }
}

final class LeadingTitlebarAccessoryViewController: NSTitlebarAccessoryViewController {
    private let hosting: NSViewController

    init(hosting: NSViewController) {
        self.hosting = hosting
        super.init(nibName: nil, bundle: nil)
        layoutAttribute = .leading
        // AppKit owns the titlebar height in fullscreen; asking for a minimum makes
        // it re-solve the whole window during the transition
        fullScreenMinHeight = 0
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // vertical flexibility only, and deliberately no viewDidLayout override:
    // writing a subview frame from a layout pass re-dirties the window every pass,
    // and any horizontal pin is unsatisfiable while the titlebar is transiently
    // zero-width mid-transition
    override func loadView() {
        let container = NSView(
            frame: NSRect(
                x: 0,
                y: 0,
                width: TitlebarMetrics.containerWidth,
                height: TitlebarMetrics.containerHeight
            )
        )

        container.translatesAutoresizingMaskIntoConstraints = true
        container.autoresizingMask = [.height]
        container.autoresizesSubviews = true

        addChild(hosting)

        hosting.view.translatesAutoresizingMaskIntoConstraints = true
        // fills the container height, so SwiftUI performs the vertical centring and
        // AppKit never needs a layout callback from us
        hosting.view.autoresizingMask = [.height]
        hosting.view.frame = NSRect(
            x: TitlebarMetrics.horizontalInset,
            y: 0,
            width: TitlebarMetrics.contentWidth,
            height: container.bounds.height
        )

        container.addSubview(hosting.view)

        view = container
    }
}

struct TitlebarControls: View {
    let model: TitlebarControlsModel

    private var toggleHelp: String {
        model.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar"
    }

    var body: some View {
        HStack(spacing: TitlebarMetrics.pillSpacing) {
            pill {
                controlButton(
                    symbol: "sidebar.leading",
                    help: toggleHelp,
                    width: TitlebarMetrics.toggleWidth,
                    action: model.toggleSidebar
                )
            }

            if model.isSidebarVisible {
                pill {
                    HStack(spacing: 0) {
                        controlButton(
                            symbol: "plus",
                            help: "New List",
                            width: TitlebarMetrics.actionButtonWidth,
                            action: model.newList
                        )

                        controlButton(
                            symbol: "folder.badge.plus",
                            help: "New Folder",
                            width: TitlebarMetrics.actionButtonWidth,
                            action: model.newFolder
                        )
                    }
                }
                // scales from the leading edge, so the pill grows out of the toggle
                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
            }

            Spacer(minLength: 0)
        }
        .animation(.snappy(duration: 0.2), value: model.isSidebarVisible)
        // flexible overload only: width is pinned through minWidth and maxWidth, so
        // SwiftUI can still centre the row as AppKit changes the titlebar height
        .frame(
            minWidth: TitlebarMetrics.contentWidth,
            maxWidth: TitlebarMetrics.contentWidth,
            maxHeight: .infinity,
            alignment: .leading
        )
    }

    private func pill<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .capsuleGlass()
    }

    private func controlButton(
        symbol: String,
        help: String,
        width: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                // fixed point size, otherwise the accessory inherits a smaller font
                // than real toolbar items
                .font(.system(size: TitlebarMetrics.symbolPointSize, weight: .regular))
                .frame(width: width, height: TitlebarMetrics.buttonHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

// exposed as a method rather than a ViewModifier: ModifiedContent has a stored
// property named `modifier`, which shadows View.modifier(_:) and makes the call
// fail to compile after accessibility or help modifiers
extension View {
    // capsule glass on macOS 26, plain material below it
    @ViewBuilder
    func capsuleGlass() -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.regularMaterial, in: .capsule)
        }
    }
}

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
