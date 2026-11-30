import SwiftUI
import AppKit

// which pane owns keyboard focus (drives delete routing and selection colour)
enum LibraryPane: Hashable {
    case sidebar
    case detail
}

struct ContentView: View {
    @State private var store = LibraryStore()

    // layout state manager (tracks sidebar and inspector shown/hidden)
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var isInspectorPresented = false

    // drives the titlebar accessory without touching AppKit during layout
    @State private var titlebarModel = TitlebarControlsModel()

    // width source for the panel policy, kept out of the view's body dependencies
    @State private var widthMonitor = WindowWidthMonitor()

    // selection state
    @State private var sidebarSelection: Set<SidebarItem> = []
    @State private var selectedReferenceIDs: Set<UUID> = []
    @State private var expandedFolderIDs: Set<UUID> = []

    // recently deleted lives outside the List's selection model, so it needs its own
    // shown/hidden flag and its own row selection
    @State private var isShowingRecentlyDeleted = false
    @State private var selectedDeletedIDs: Set<UUID> = []

    @FocusState private var focusedPane: LibraryPane?

    // rename state manager (which sidebar row is editable, plus its draft text)
    @State private var renamingItem: SidebarItem?
    @State private var draftName = ""

    // deletion state manager (what the confirmation dialog will act on)
    @State private var pendingDeletion: Set<SidebarItem> = []
    @State private var isConfirmingDeletion = false
    
    // force click to rename (event monitor plus the row geometry it resolves against)
    @State private var forceClickMonitor = ForceClickMonitor()
    @State private var rowHitRegistry = SidebarRowHitRegistry()

    // true while the press that opened the rename field is still held: its mouse up
    // reclaims first responder for the list, so the field must not treat that as
    // the user clicking away
    @State private var isRenamePressActive = false

    // disclosure guard (expansion as it was at mouse down, plus folders whose
    // expansion is pinned while a rename runs)
    @State private var expansionAtPressStart: Set<UUID> = []
    @State private var pinnedFolderIDs: Set<UUID> = []

    // owned here so the toolbar and the table agree on row order
    @State private var sortOrder = [
        KeyPathComparator(\ReferenceRecord.sortAuthor, order: .forward),
        KeyPathComparator(\ReferenceRecord.sortYear, order: .forward),
        KeyPathComparator(\ReferenceRecord.sortTitle, order: .forward)
    ]

    // MARK: - Body

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
        } detail: {
            detail
        }
        // peer of the other columns, so the titlebar inset is recomputed with them
        .inspector(isPresented: $isInspectorPresented) {
            inspector
        }
        // title and toolbar live on the window, so switching between folder and list
        // selection never empties the titlebar
        .navigationTitle(windowTitle)
        .navigationSubtitle(windowSubtitle)
        .toolbar { primaryToolbar }
        .background { backgroundLayer }
        // publishes the actions the menu bar drives
        .focusedSceneValue(\.libraryActions, commandActions)
        .task { bootstrap() }
        .onChange(of: columnVisibility) { _, visibility in
            titlebarModel.isSidebarVisible = visibility != .detailOnly
        }
        .onChange(of: sidebarSelection) { _, selection in
            // picking a folder or list leaves the bin; clearing the selection is how
            // the bin is opened, so an empty set must not close it again
            if !selection.isEmpty {
                isShowingRecentlyDeleted = false
            }
        }
        .onChange(of: activeListID) { _, _ in
            selectedReferenceIDs = []
        }
        .onChange(of: store.library) { _, _ in
            store.save()
        }
    }

    // MARK: - Sidebar (folders and lists)

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $sidebarSelection) {
                ForEach(store.library.folders) { folder in
                    DisclosureGroup(isExpanded: expansionBinding(for: folder.id)) {
                        ForEach(folder.lists) { list in
                            sidebarRow(
                                for: .list(list.id),
                                name: list.name,
                                systemImage: "list.bullet"
                            )
                        }
                    } label: {
                        sidebarRow(
                            for: .folder(folder.id),
                            name: folder.name,
                            systemImage: "folder.fill"
                        )
                    }
                }
            }
            // native sidebar material: AppKit draws it before content appears, so row
            // shapes and vibrancy are correct from the first frame
            .listStyle(.sidebar)

            // sibling rather than a safe-area inset: the list is clipped above the
            // footer, so nothing scrolls behind it and it needs no material of its own
            RecentlyDeletedFooter(
                count: store.library.recentlyDeleted.count,
                isSelected: isShowingRecentlyDeleted,
                select: showRecentlyDeleted,
                empty: store.emptyRecentlyDeleted
            )
        }
        .onAppear {
            // the closures read state through the property wrappers' storage, which
            // outlives any single body pass, so a one-time assignment stays current
            forceClickMonitor.onForceClick = { screenPoint, window in
                // a force click during a rename does nothing
                guard renamingItem == nil else { return }
                guard let item = rowHitRegistry.item(at: screenPoint, in: window) else {
                    return
                }

                // an unselected row is selected first, so the rename always acts on
                // the row the pointer is over
                if sidebarSelection != [item] {
                    sidebarSelection = [item]
                }

                focusedPane = .sidebar
                beginRename(item)
            }

            forceClickMonitor.onPressEnded = {
                // this monitor runs before the event reaches the responder chain, so
                // the field is only told the press is over; it decides when to arm
                // from its own focus, once that has settled
                guard isRenamePressActive else { return }
                isRenamePressActive = false
            }

            // flip to true to print stage, transition and pressure for every event
            forceClickMonitor.isLoggingEnabled = false
            forceClickMonitor.start()
        }
        .onDisappear {
            forceClickMonitor.stop()
        }
        .onDeleteCommand {
            guard renamingItem == nil else { return }
            requestDeletion(of: sidebarSelection)
        }
        .onChange(of: sidebarSelection) { _, selection in
            if let renamingItem, selection != [renamingItem] {
                commitRename()
            }
        }
        .confirmationDialog(
            "Delete \(store.describe(sidebarItems: pendingDeletion))?",
            isPresented: $isConfirmingDeletion
        ) {
            Button("Delete", role: .destructive) {
                store.delete(sidebarItems: pendingDeletion)
                sidebarSelection.subtract(pendingDeletion)
                pendingDeletion = []
                focusedPane = .sidebar
            }

            Button("Cancel", role: .cancel) {
                pendingDeletion = []
                focusedPane = .sidebar
            }
        } message: {
            Text(deletionWarning)
        }
    }

    private func sidebarRow(
        for item: SidebarItem,
        name: String,
        systemImage: String
    ) -> some View {
        // one Label in both states: the icon keeps the sidebar's own sizing, and a
        // DisclosureGroup label is never handed a different view to host
        Label {
            if renamingItem == item {
                RenameField(
                    text: $draftName,
                    isPressActive: isRenamePressActive,
                    commit: commitRename
                )
            } else {
                Text(name)
                    // full-width hit area so clicks land anywhere on the row
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .tag(item)
        // geometry source for force click, so the row under the pointer is resolved
        // from live frames instead of tracked hover state
        .background {
            SidebarRowProbe(item: item, registry: rowHitRegistry)
                .allowsHitTesting(false)
        }
        // runs alongside the List's own hit testing, so it reclaims the pane on every
        // click without breaking shift ranges or command toggles
        .simultaneousGesture(
            TapGesture().onEnded {
                handleSidebarClick(on: item)
            }
        )
        .contextMenu {
            sidebarMenu(for: item)
        }
    }

    @ViewBuilder
    private func sidebarMenu(for item: SidebarItem) -> some View {
        let targets = actionTargets(for: item)

        if targets.count > 1 {
            Button("Delete \(store.describe(sidebarItems: targets))", role: .destructive) {
                requestDeletion(of: targets)
            }
        } else {
            Button("Rename") {
                beginRename(item)
            }

            Divider()

            switch item {
            case .folder(let id):
                Button("New List") {
                    expandedFolderIDs.insert(id)
                    sidebarSelection = [.list(store.addList(to: id))]
                }

                Divider()

                Button("Delete Folder", role: .destructive) {
                    requestDeletion(of: [item])
                }

            case .list(let id):
                Button("New Reference") {
                    sidebarSelection = [.list(id)]
                    selectedReferenceIDs = [store.addReference(to: id)]
                }

                Divider()

                Button("Duplicate List") {
                    duplicateList(id)
                }

                Divider()

                Button("Delete List", role: .destructive) {
                    requestDeletion(of: [item])
                }
            }
        }
    }

    // MARK: - Detail (reference table)

    private var detail: some View {
        Group {
            // checked first: opening the bin clears the sidebar selection, so no
            // list can be active at the same time
            if isShowingRecentlyDeleted {
                RecentlyDeletedView(
                    store: store,
                    selectedIDs: $selectedDeletedIDs,
                    focusedPane: $focusedPane
                )
            } else if let activeList {
                table(for: activeList)
            } else if selectedListIDs.count > 1 {
                ContentUnavailableView(
                    "Multiple Lists Selected",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Select a single list to view its references.")
                )
            } else {
                ContentUnavailableView(
                    "Choose a Reference List",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Select a list from the sidebar or create a new one.")
                )
            }
        }
        // explicit focus, so rows draw blue here and the delete key reaches the table
        .focused($focusedPane, equals: .detail)
        // clicking an already-selected row produces no selection change, so the pane
        // is claimed from the click itself; this is what restores focus after typing
        // in the editor
        .simultaneousGesture(
            TapGesture().onEnded {
                focusedPane = .detail
            }
        )
        .onChange(of: selectedReferenceIDs) { _, newSelection in
            // selecting a single row opens the editor; the toolbar button governs it
            // from then on, so it is never force-closed here
            if newSelection.count == 1 {
                presentInspector()
            }

            if !newSelection.isEmpty {
                focusedPane = .detail
            }
        }
    }

    private func table(for list: ReferenceList) -> some View {
        Table(
            sortedReferences,
            selection: $selectedReferenceIDs,
            sortOrder: $sortOrder
        ) {
            TableColumn("Author", value: \.sortAuthor) { reference in
                cell {
                    Text(reference.authorDisplay)
                }
            }
            .width(min: LayoutMetrics.authorColumnMinimum, ideal: 240)

            TableColumn("Year", value: \.sortYear) { reference in
                cell {
                    Text(CitationFormatter.yearLabel(for: reference.id, in: list))
                        .monospacedDigit()
                }
            }
            .width(min: LayoutMetrics.yearColumnMinimum, ideal: 75, max: 90)

            TableColumn("Title", value: \.sortTitle) { reference in
                cell {
                    Text(reference.value(for: FieldKey.title))
                        .italic()
                }
            }
            .width(min: LayoutMetrics.titleColumnMinimum, ideal: 420)

            TableColumn("Source", value: \.sortContainer) { reference in
                cell {
                    Text(reference.value(for: FieldKey.container))
                        .foregroundStyle(.secondary)
                }
            }
            .width(min: LayoutMetrics.websiteColumnMinimum, ideal: 200)

            TableColumn("URL", value: \.sortURL) { reference in
                cell {
                    Text(reference.value(for: FieldKey.url))
                        .foregroundStyle(.secondary)
                }
            }
            .width(min: LayoutMetrics.urlColumnMinimum, ideal: 320)

            // entry order: sorting by this restores the order references were added
            TableColumn("Added", value: \.entryIndex) { reference in
                cell {
                    Text("\(reference.entryIndex + 1)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .width(min: LayoutMetrics.addedColumnMinimum, ideal: 70, max: 90)
        }
        .tableColumnHeaders(.visible)
        // no opaque fill of its own, so the scroll view keeps running full height
        // beneath the titlebar
        .scrollContentBackground(.hidden)
        .contextMenu(forSelectionType: ReferenceRecord.ID.self) { referenceIDs in
            if referenceIDs.isEmpty {
                Button("New Reference") {
                    selectedReferenceIDs = [store.addReference(to: list.id)]
                }

                Button("Paste") {
                    pasteReferences()
                }
            } else {
                // wording follows the number of selected rows
                let isPlural = referenceIDs.count > 1

                // whole records, for pasting into another list
                Button("Copy") {
                    copyRecords(referenceIDs, from: list)
                }

                Button("Paste") {
                    pasteReferences()
                }

                Divider()

                // citation text only, matching the editor's buttons
                if hasInTextCitation(in: referenceIDs) {
                    Button(isPlural ? "Copy In-Text Citations" : "Copy In-Text Citation") {
                        copyInTextCitations(referenceIDs, from: list)
                    }
                }

                Button(isPlural ? "Copy References" : "Copy Reference") {
                    copyReferences(referenceIDs, from: list)
                }

                Divider()

                Button(
                    isPlural ? "Delete References" : "Delete Reference",
                    role: .destructive
                ) {
                    deleteReferences(referenceIDs, from: list)
                }
            }
        }
        .onDeleteCommand {
            deleteReferences(selectedReferenceIDs, from: list)
        }
    }

    // uniform cell metrics (one font for every column, content centred in the row)
    private func cell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.body)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Inspector (reference editor)

    private var inspector: some View {
        Group {
            // multi-selection is checked first, so a stale single-row binding can
            // never win over it
            if selectedReferenceIDs.count > 1 {
                ContentUnavailableView(
                    "Multiple References Selected",
                    systemImage: "doc.on.doc",
                    description: Text("Select a single reference to edit its details.")
                )
            } else if let activeList,
                      let referenceID = inspectedReferenceID,
                      let referenceBinding = store.referenceBinding(id: referenceID) {
                ReferenceEditor(
                    reference: referenceBinding,
                    yearLabel: CitationFormatter.yearLabel(for: referenceID, in: activeList)
                )
            } else {
                ContentUnavailableView(
                    "No Reference Selected",
                    systemImage: "doc.text",
                    description: Text("Select a reference to edit its details.")
                )
            }
        }
        // claims the whole column first, otherwise the material only paints the band
        // the content happens to occupy
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .inspectorColumnWidth(
            min: LayoutMetrics.inspectorMinimumWidth,
            ideal: 340,
            max: 520
        )
    }

    // MARK: - Toolbar and titlebar

    @ToolbarContentBuilder
    private var primaryToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                addReference()
            } label: {
                Image(systemName: "plus")
            }
            .help("New Reference")
            .disabled(activeListID == nil)

            Button {
                toggleInspector()
            } label: {
                Image(systemName: "sidebar.trailing")
            }
            .help(isInspectorPresented ? "Hide Reference Editor" : "Show Reference Editor")
            .disabled(activeListID == nil)
        }
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        // sidebar control lives in the window titlebar, anchored after the traffic
        // lights, so it cannot drift with the split divider
        TitlebarControlsAccessory(model: titlebarModel)
            .frame(width: 0, height: 0)

        // window floor lives on the NSWindow, so tiling is clamped by AppKit rather
        // than by a constraint inside the hierarchy
        WindowConfigurator(minimumSize: LayoutMetrics.minimumWindowSize)
            .frame(width: 0, height: 0)

        WindowWidthReader(monitor: widthMonitor)
            .frame(width: 0, height: 0)
    }

    private var commandActions: LibraryCommandActions {
        LibraryCommandActions(
            canCreateReference: activeListID != nil,
            newReference: addReference,
            newList: addList,
            newFolder: addFolder,
            cut: routeCut,
            copy: routeCopy,
            paste: routePaste,
            selectAll: routeSelectAll,
            toggleInspector: toggleInspector
        )
    }

    // MARK: - Derived state

    private var selectedListIDs: [UUID] {
        sidebarSelection.compactMap { item in
            if case .list(let id) = item { return id }
            return nil
        }
    }

    // the table only opens for exactly one selected list
    private var activeListID: UUID? {
        selectedListIDs.count == 1 ? selectedListIDs.first : nil
    }

    private var activeList: ReferenceList? {
        store.list(id: activeListID)
    }
    
    // new lists land in the folder the sidebar is pointing at: a single selected
    // folder, otherwise the folder holding the selected list
    private var targetFolderID: UUID? {
        let selectedFolderIDs = sidebarSelection.compactMap { item -> UUID? in
            if case .folder(let id) = item { return id }
            return nil
        }

        if selectedFolderIDs.count == 1 {
            return selectedFolderIDs[0]
        }

        if let activeListID, let folderID = store.folderID(containing: activeListID) {
            return folderID
        }

        return store.library.folders.first?.id
    }

    private var sortedReferences: [ReferenceRecord] {
        activeList?.sortedReferences(using: sortOrder) ?? []
    }

    // editor applies to a single selected reference
    private var inspectedReferenceID: UUID? {
        selectedReferenceIDs.count == 1 ? selectedReferenceIDs.first : nil
    }

    private var windowTitle: String {
        if isShowingRecentlyDeleted { return "Recently Deleted" }
        return activeList?.name ?? "Reference Lists"
    }

    // tracks the active list's reference count, not the row selection, so it stays
    // put while the selection changes
    private var windowSubtitle: String {
        if isShowingRecentlyDeleted {
            let count = store.library.recentlyDeleted.count
            return "\(count) reference\(count == 1 ? "" : "s")"
        }

        guard let activeList else { return "" }

        let count = activeList.references.count
        return "\(count) reference\(count == 1 ? "" : "s")"
    }

    // warning text matches what is actually being deleted, so a list-only delete
    // never mentions folders
    private var deletionWarning: String {
        let listCount = pendingDeletion.filter {
            if case .list = $0 { return true }
            return false
        }.count

        let folderCount = pendingDeletion.count - listCount

        if folderCount > 0 {
            return "Deleting a folder also deletes every list inside it. This cannot be undone."
        }

        return listCount == 1
            ? "Deleting this list also deletes every reference inside it. This cannot be undone."
            : "Deleting these lists also deletes every reference inside them. This cannot be undone."
    }

    private func expansionBinding(for folderID: UUID) -> Binding<Bool> {
        Binding(
            get: { expandedFolderIDs.contains(folderID) },
            set: { isExpanded in
                if isExpanded {
                    expandedFolderIDs.insert(folderID)
                } else {
                    expandedFolderIDs.remove(folderID)
                }
            }
        )
    }

    // MARK: - Actions

    private func bootstrap() {
        titlebarModel.toggleSidebar = toggleSidebar
        titlebarModel.newList = addList
        titlebarModel.newFolder = addFolder
        titlebarModel.isSidebarVisible = columnVisibility != .detailOnly

        // fires one turn after a resize, so panel state is never written while
        // AppKit is laying the window out
        widthMonitor.onWidthChange = { width in
            relaxPanels(for: width)
        }

        store.purgeExpiredDeletedReferences()

        // open on the first list so the table is not empty on launch
        if sidebarSelection.isEmpty, let firstFolder = store.library.folders.first {
            expandedFolderIDs.insert(firstFolder.id)

            if let firstList = firstFolder.lists.first {
                sidebarSelection = [.list(firstList.id)]
            }
        }

        focusedPane = .sidebar
    }

    // split view has no built-in transition for this binding, so the caller supplies
    // the curve
    private func toggleSidebar() {
        withAnimation(.snappy(duration: 0.25)) {
            if columnVisibility == .detailOnly {
                // closes the inspector first when the window cannot hold both
                if !allowsBothPanels {
                    isInspectorPresented = false
                }

                columnVisibility = .all
            } else {
                columnVisibility = .detailOnly
            }
        }
    }

    // the inspector's presentation modifier animates itself; a transaction here would
    // only override its curve
    private func toggleInspector() {
        if isInspectorPresented {
            isInspectorPresented = false
        } else {
            presentInspector()
        }
    }

    // narrow windows show one side panel at a time, so the split view is never asked
    // to fit both against a width that cannot hold them comfortably
    private var allowsBothPanels: Bool {
        widthMonitor.contentWidth >= LayoutMetrics.bothPanelsMinimumWidth
    }

    // collapses the sidebar first, so the editor opens into real space rather than
    // squeezing the table
    private func presentInspector() {
        if !allowsBothPanels, columnVisibility != .detailOnly {
            withAnimation(.snappy(duration: 0.25)) {
                columnVisibility = .detailOnly
            }
        }

        isInspectorPresented = true
    }

    // resize path: closes only, never reopens, so a tile or fullscreen transition
    // cannot oscillate against what the user last chose
    private func relaxPanels(for width: CGFloat) {
        guard width > 0, width < LayoutMetrics.bothPanelsMinimumWidth else { return }
        guard isInspectorPresented, columnVisibility != .detailOnly else { return }

        // the inspector yields: the sidebar carries the titlebar controls and the
        // list navigation
        isInspectorPresented = false
    }

    private func showRecentlyDeleted() {
        sidebarSelection = []
        selectedReferenceIDs = []
        isShowingRecentlyDeleted = true
        focusedPane = .detail
    }

    private func addReference() {
        guard let activeListID else { return }

        selectedReferenceIDs = [store.addReference(to: activeListID)]
        focusedPane = .detail
    }

    // new lists land in the first folder, creating one if the library is empty
    private func addList() {
        let folderID = targetFolderID ?? store.addFolder()
        expandedFolderIDs.insert(folderID)

        let listID = store.addList(to: folderID)
        sidebarSelection = [.list(listID)]
        focusedPane = .sidebar
    }

    private func addFolder() {
        let folderID = store.addFolder()
        expandedFolderIDs.insert(folderID)
        sidebarSelection = [.folder(folderID)]
        focusedPane = .sidebar
    }

    private func duplicateList(_ listID: UUID) {
        guard let newListID = store.duplicateList(id: listID) else { return }

        // selects the copy, so it is immediately renameable
        sidebarSelection = [.list(newListID)]
        focusedPane = .sidebar
    }

    private func deleteReferences(_ referenceIDs: Set<UUID>, from list: ReferenceList) {
        guard !referenceIDs.isEmpty else { return }

        // selection clears first, so the editor releases the record before it moves
        selectedReferenceIDs.subtract(referenceIDs)
        store.deleteReferences(referenceIDs, from: list.id)
        focusedPane = .detail
    }

    private func copyReferences(_ referenceIDs: Set<UUID>, from list: ReferenceList) {
        // copy follows the current on-screen sort order
        let groups = sortedReferences
            .filter { referenceIDs.contains($0.id) }
            .map { CitationFormatter.segments(for: $0, in: list) }

        Clipboard.copy(citationGroups: groups)
    }

    // whole records, in the current on-screen sort order, so a multi-row selection
    // pastes in the order it was displayed
    private func copyRecords(_ referenceIDs: Set<UUID>, from list: ReferenceList) {
        let records = sortedReferences.filter { referenceIDs.contains($0.id) }
        guard !records.isEmpty else { return }

        let groups = records.map { CitationFormatter.segments(for: $0, in: list) }
        Clipboard.copy(references: records, citationGroups: groups)
    }

    private func copySelectedReferences() {
        guard let activeList else { return }
        copyRecords(selectedReferenceIDs, from: activeList)
    }

    private func pasteReferences() {
        guard let activeListID else { return }

        // pasteboard is read at the moment of the action, so the menu item never
        // depends on a stale snapshot of its contents
        let records = Clipboard.pastedReferences()
        guard !records.isEmpty else { return }

        let pastedIDs = store.addReferences(records, to: activeListID)
        guard !pastedIDs.isEmpty else { return }

        selectedReferenceIDs = Set(pastedIDs)
        focusedPane = .detail
    }

    private func copyInTextCitations(_ referenceIDs: Set<UUID>, from list: ReferenceList) {
        let text = sortedReferences
            .filter { referenceIDs.contains($0.id) }
            // types with no in-text form are skipped, so a mixed selection copies
            // only the citations the style defines
            .filter { ReferenceType.type(id: $0.typeID).providesInTextCitation }
            .map { CitationFormatter.inTextCitation(for: $0, in: list) }
            .joined(separator: "; ")

        guard !text.isEmpty else { return }
        Clipboard.copy(text)
    }

    // true when at least one selected row belongs to a type the style defines an
    // in-text form for; images are cited manually, so a selection of only images
    // hides the menu item
    private func hasInTextCitation(in referenceIDs: Set<UUID>) -> Bool {
        sortedReferences.contains {
            referenceIDs.contains($0.id)
                && ReferenceType.type(id: $0.typeID).providesInTextCitation
        }
    }

    // MARK: Pasteboard routing

    // the table claims the shortcuts only while it holds the keyboard and nothing is
    // being typed into. The AppKit check is the authoritative one: a field editor is
    // an NSTextView, so text fields keep native copy and paste even if the pane flag
    // has not been updated yet
    private var tableOwnsPasteboard: Bool {
        !ResponderCommands.isEditingText
            && focusedPane == .detail
            && !isShowingRecentlyDeleted
            && activeListID != nil
    }

    private func routeCopy() {
        guard tableOwnsPasteboard, !selectedReferenceIDs.isEmpty else {
            ResponderCommands.forward(#selector(NSText.copy(_:)))
            return
        }

        copySelectedReferences()
    }

    private func routeCut() {
        guard tableOwnsPasteboard, !selectedReferenceIDs.isEmpty, let activeList else {
            ResponderCommands.forward(#selector(NSText.cut(_:)))
            return
        }

        let targets = selectedReferenceIDs
        copyRecords(targets, from: activeList)
        deleteReferences(targets, from: activeList)
    }

    private func routePaste() {
        // nothing of ours on the pasteboard means the chain should get a look, eg a
        // table row is selected but the clipboard holds plain text
        guard tableOwnsPasteboard, !Clipboard.pastedReferences().isEmpty else {
            ResponderCommands.forward(#selector(NSText.paste(_:)))
            return
        }

        pasteReferences()
    }

    private func routeSelectAll() {
        guard tableOwnsPasteboard else {
            ResponderCommands.forward(#selector(NSText.selectAll(_:)))
            return
        }

        selectedReferenceIDs = Set(sortedReferences.map(\.id))
    }

    // MARK: Sidebar interaction

    // plain click collapses the selection to the clicked row and reclaims the pane;
    // modifier clicks are left to the List so shift ranges and command toggles keep
    // working
    private func handleSidebarClick(on item: SidebarItem) {
        // a click on the row being renamed must not steal focus from its text field
        guard renamingItem != item else { return }

        focusedPane = .sidebar
        isShowingRecentlyDeleted = false

        let modifiers = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !modifiers.contains(.command), !modifiers.contains(.shift) else { return }

        if sidebarSelection != [item] {
            sidebarSelection = [item]
        }
    }

    // right-clicking inside the selection acts on all of it, otherwise just that row
    private func actionTargets(for item: SidebarItem) -> Set<SidebarItem> {
        sidebarSelection.contains(item) ? sidebarSelection : [item]
    }

    private func requestDeletion(of items: Set<SidebarItem>) {
        guard !items.isEmpty else { return }

        pendingDeletion = items
        isConfirmingDeletion = true
    }

    private func beginRename(_ item: SidebarItem) {
        sidebarSelection = [item]
        draftName = store.name(of: item)
        renamingItem = item

        // a force click leaves the button down, and the mouse up ending it steals
        // first responder; a context menu rename has no press pending
        isRenamePressActive = NSEvent.pressedMouseButtons != 0
    }

    private func commitRename() {
        guard let item = renamingItem else { return }

        store.rename(item, to: draftName)
        renamingItem = nil
        draftName = ""
        isRenamePressActive = false

        // returns focus from the text field to the list, so delete works again
        focusedPane = .sidebar
    }
}

// inline editable row title, focused as soon as it appears
struct RenameField: View {
    @Binding var text: String

    // true while the press that opened this field is still held
    let isPressActive: Bool
    let commit: () -> Void

    @FocusState private var isFocused: Bool

    // commit-on-focus-loss arms only after the field has held focus uninterrupted
    // once the press is over. the event monitor sees the mouse up before the list
    // does, so arming from that event alone races the first responder steal
    @State private var isArmed = false
    @State private var armGeneration = 0

    var body: some View {
        // plain rather than bordered: a rounded-border field is taller than the
        // label it replaces, and that height change reloads the row, which is what
        // drops the disclosure group's expansion for a frame
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 4))
            .frame(maxWidth: .infinity, alignment: .leading)
            // Return and Escape both finish the edit
            .onSubmit(commit)
            .onExitCommand(perform: commit)
            .onAppear { isFocused = true }
            .onChange(of: isPressActive, initial: true) { _, active in
                guard !active else { return }
                scheduleArming()
            }
            .onChange(of: isFocused) { _, focused in
                guard !focused else { return }

                if isArmed {
                    commit()
                    return
                }

                // the list reclaimed first responder as the press ended; take it
                // back and restart the settle, so the steal cannot arm the commit
                isFocused = true
                scheduleArming()
            }
    }

    // generation-stamped, so a steal mid-settle cancels the pending arm rather than
    // letting an earlier one land late
    private func scheduleArming() {
        armGeneration += 1
        let generation = armGeneration

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))

            guard generation == armGeneration, !isPressActive, isFocused else { return }
            isArmed = true
        }
    }
}

#Preview {
    ContentView()
}
