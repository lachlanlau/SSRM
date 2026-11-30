# SSRM — project snapshot

Generated from `/Users/lachlan/Documents/swift/SSRM`. Included extensions: .swift.

## Project structure

```
SSRM/
├── SSRM/
│   ├── AppIcon.icon/
│   │   ├── Assets/
│   │   │   ├── SSRM 2.svg
│   │   │   ├── SSRM.svg
│   │   │   └── SSRM3.svg
│   │   └── icon.json
│   ├── Assets.xcassets/
│   ├── ContentView.swift
│   ├── Credits.rtf
│   ├── RecentlyDeleted.swift
│   ├── ReferenceEditor.swift
│   ├── ReferenceModel.swift
│   ├── SidebarMaterial.swift
│   ├── Super_Simple_Reference_ManagerApp.swift
│   ├── TitlebarControls.swift
│   └── WindowWidthMonitor.swift
└── Super Simple Reference Manager.xcodeproj/
```

## File summary

| File | Lines | Approx tokens |
|---|---:|---:|
| `SSRM/Super_Simple_Reference_ManagerApp.swift` | 198 | 1,772 |
| `SSRM/ReferenceModel.swift` | 1409 | 11,854 |
| `SSRM/ContentView.swift` | 919 | 8,089 |
| `SSRM/RecentlyDeleted.swift` | 224 | 1,910 |
| `SSRM/ReferenceEditor.swift` | 266 | 2,248 |
| `SSRM/SidebarMaterial.swift` | 25 | 144 |
| `SSRM/TitlebarControls.swift` | 273 | 2,305 |
| `SSRM/WindowWidthMonitor.swift` | 115 | 900 |
| **8 files** | **3,429** | **~29,222** |

## Source

### `SSRM/Super_Simple_Reference_ManagerApp.swift`

```swift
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
            .disabled(actions?.canCreateReference != true)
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
        TitlebarMetrics.sidebarMinimumWidth + detailMinimumWidth + inspectorMinimumWidth
    }

    static var minimumWindowSize: CGSize {
        CGSize(width: minimumWindowWidth, height: minimumWindowHeight)
    }

    // comfort threshold, well above the hard floor: below this the table is squeezed
    // between both panels, so only one side panel stays open
    static let comfortableDetailWidth: CGFloat = 520

    static var bothPanelsMinimumWidth: CGFloat {
        TitlebarMetrics.sidebarMinimumWidth + comfortableDetailWidth + inspectorMinimumWidth
    }
}
```

### `SSRM/ReferenceModel.swift`

```swift
// ReferenceModel.swift

import SwiftUI
import AppKit
import Observation

// MARK: - Data store

@Observable
final class LibraryStore {
    var library: ReferenceLibrary

    private let storageKey = "ReferenceListsLibrary"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(ReferenceLibrary.self, from: data) {
            library = decoded
        } else {
            library = ReferenceLibrary.sample
        }
    }

    func save() {
        guard let data = try? JSONEncoder().encode(library) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    @discardableResult
    func addFolder() -> UUID {
        let folder = ReferenceFolder(name: "New Folder")
        library.folders.append(folder)
        return folder.id
    }

    @discardableResult
    func addList(to folderID: UUID) -> UUID {
        guard let folderIndex = library.folders.firstIndex(where: { $0.id == folderID }) else {
            return UUID()
        }

        let list = ReferenceList(name: "New List")
        library.folders[folderIndex].lists.append(list)
        return list.id
    }
    
    // deep copy: the list and every reference inside it get fresh identifiers, so
    // the duplicate cannot collide with the original during lookups
    @discardableResult
    func duplicateList(id listID: UUID) -> UUID? {
        guard let location = listLocation(for: listID) else { return nil }

        var copy = library.folders[location.folderIndex].lists[location.listIndex]
        copy.id = UUID()
        copy.name = uniqueListName(basedOn: copy.name, in: location.folderIndex)
        copy.references = copy.references.map { record in
            var duplicate = record
            duplicate.id = UUID()
            // entry order is restamped when the list is read, so the stored value
            // is discarded here
            duplicate.entryIndex = 0
            return duplicate
        }

        // sits directly after the original rather than at the end of the folder
        library.folders[location.folderIndex]
            .lists
            .insert(copy, at: location.listIndex + 1)

        return copy.id
    }

    // "General copy", then "General copy 2" and upward if that name is taken
    private func uniqueListName(basedOn name: String, in folderIndex: Int) -> String {
        let existing = Set(library.folders[folderIndex].lists.map(\.name))
        let base = "\(name) copy"

        guard existing.contains(base) else { return base }

        var suffix = 2

        while existing.contains("\(base) \(suffix)") {
            suffix += 1
        }

        return "\(base) \(suffix)"
    }

    // bulk delete for sidebar multi-selection
    func delete(sidebarItems items: Set<SidebarItem>) {
        var folderIDs: Set<UUID> = []
        var listIDs: Set<UUID> = []

        for item in items {
            switch item {
            case .folder(let id):
                folderIDs.insert(id)
            case .list(let id):
                listIDs.insert(id)
            }
        }

        library.folders.removeAll { folderIDs.contains($0.id) }

        for folderIndex in library.folders.indices {
            library.folders[folderIndex].lists.removeAll { listIDs.contains($0.id) }
        }
    }

    func describe(sidebarItems items: Set<SidebarItem>) -> String {
        let folderCount = items.filter {
            if case .folder = $0 { return true }
            return false
        }.count

        let listCount = items.count - folderCount

        var parts: [String] = []

        if folderCount > 0 {
            parts.append("\(folderCount) folder\(folderCount == 1 ? "" : "s")")
        }

        if listCount > 0 {
            parts.append("\(listCount) list\(listCount == 1 ? "" : "s")")
        }

        return parts.joined(separator: " and ")
    }

    func name(of item: SidebarItem) -> String {
        switch item {
        case .folder(let id):
            return library.folders.first(where: { $0.id == id })?.name ?? ""

        case .list(let id):
            guard let location = listLocation(for: id) else { return "" }
            return library.folders[location.folderIndex].lists[location.listIndex].name
        }
    }

    func rename(_ item: SidebarItem, to newName: String) {
        let trimmed = newName.trimmed
        guard !trimmed.isEmpty else { return }

        switch item {
        case .folder(let id):
            guard let folderIndex = library.folders.firstIndex(where: { $0.id == id }) else {
                return
            }

            library.folders[folderIndex].name = trimmed

        case .list(let id):
            guard let location = listLocation(for: id) else { return }

            library.folders[location.folderIndex]
                .lists[location.listIndex]
                .name = trimmed
        }
    }

    @discardableResult
    func addReference(to listID: UUID) -> UUID {
        guard let location = listLocation(for: listID) else {
            return UUID()
        }

        let record = ReferenceRecord(
            typeID: ReferenceType.webPage.id,
            names: NameGroup(),
            values: [
                FieldKey.accessedDate: ReferenceDateFormatter.storage.string(from: Date())
            ]
        )

        library.folders[location.folderIndex]
            .lists[location.listIndex]
            .references
            .append(record)

        return record.id
    }
    
    // paste target: records arrive with fresh identifiers, so pasting into the list
    // they were copied from cannot collide with the records already there
    @discardableResult
    func addReferences(_ records: [ReferenceRecord], to listID: UUID) -> [UUID] {
        guard !records.isEmpty, let location = listLocation(for: listID) else { return [] }

        let copies = records.map { record in
            var copy = record
            copy.id = UUID()
            // entry order is restamped when the list is read, so the incoming value
            // is discarded here
            copy.entryIndex = 0
            return copy
        }

        library.folders[location.folderIndex]
            .lists[location.listIndex]
            .references
            .append(contentsOf: copies)

        return copies.map(\.id)
    }

    // references move to the bin instead of being dropped; folder and list deletion
    // stays permanent, which is what the confirmation dialog promises
    func deleteReferences(_ referenceIDs: Set<UUID>, from listID: UUID) {
        guard !referenceIDs.isEmpty, let location = listLocation(for: listID) else { return }

        let folder = library.folders[location.folderIndex]
        let list = folder.lists[location.listIndex]
        let removed = list.references.filter { referenceIDs.contains($0.id) }
        guard !removed.isEmpty else { return }

        library.folders[location.folderIndex]
            .lists[location.listIndex]
            .references
            .removeAll { referenceIDs.contains($0.id) }

        let timestamp = Date()

        library.recentlyDeleted.append(
            contentsOf: removed.map { record in
                DeletedReference(
                    record: record,
                    sourceFolderID: folder.id,
                    sourceListID: listID,
                    sourceFolderName: folder.name,
                    sourceListName: list.name,
                    deletedAt: timestamp
                )
            }
        )
    }
    
    // how long a deleted reference stays restorable
    static let deletedRetentionDays = 30

    // true while the source list is still present, so the table can flag entries
    // whose list will be rebuilt by a restore
    func listExists(id listID: UUID) -> Bool {
        listLocation(for: listID) != nil
    }

    @discardableResult
    func restore(deletedIDs: Set<UUID>) -> [UUID] {
        guard !deletedIDs.isEmpty else { return [] }

        // oldest first, so several entries from one list go back in deletion order
        let entries = library.recentlyDeleted
            .filter { deletedIDs.contains($0.id) }
            .sorted { $0.deletedAt < $1.deletedAt }

        var restoredIDs: [UUID] = []

        for entry in entries {
            let location = restoreLocation(for: entry)

            var record = entry.record
            // entry order is restamped when the list is read, so the stored value is
            // discarded here
            record.entryIndex = 0

            library.folders[location.folderIndex]
                .lists[location.listIndex]
                .references
                .append(record)

            restoredIDs.append(record.id)
        }

        let movedIDs = Set(restoredIDs)
        library.recentlyDeleted.removeAll { movedIDs.contains($0.id) }

        return restoredIDs
    }

    // rebuilds whatever is missing, list and folder alike. Original identifiers are
    // reused, so the second entry from one deleted list resolves to the list the
    // first entry just recreated instead of building another copy
    private func restoreLocation(
        for entry: DeletedReference
    ) -> (folderIndex: Int, listIndex: Int) {
        if let existing = listLocation(for: entry.sourceListID) { return existing }

        let folderIndex: Int

        if let index = library.folders.firstIndex(where: { $0.id == entry.sourceFolderID }) {
            folderIndex = index
        } else {
            let name = entry.sourceFolderName.trimmed
            library.folders.append(
                ReferenceFolder(
                    id: entry.sourceFolderID,
                    name: name.isEmpty ? "Restored" : name
                )
            )
            folderIndex = library.folders.count - 1
        }

        let listName = entry.sourceListName.trimmed

        library.folders[folderIndex].lists.append(
            ReferenceList(
                id: entry.sourceListID,
                name: listName.isEmpty ? "Restored List" : listName
            )
        )

        return (folderIndex, library.folders[folderIndex].lists.count - 1)
    }

    func permanentlyDelete(deletedIDs: Set<UUID>) {
        guard !deletedIDs.isEmpty else { return }
        library.recentlyDeleted.removeAll { deletedIDs.contains($0.id) }
    }

    func emptyRecentlyDeleted() {
        guard !library.recentlyDeleted.isEmpty else { return }
        library.recentlyDeleted.removeAll()
    }

    // runs at launch; a no-op leaves the library value unchanged, so it cannot
    // trigger a save on its own
    func purgeExpiredDeletedReferences(asOf date: Date = Date()) {
        let window = TimeInterval(Self.deletedRetentionDays) * 86_400
        let cutoff = date.addingTimeInterval(-window)

        library.recentlyDeleted.removeAll { $0.deletedAt < cutoff }
    }

    func list(id: UUID?) -> ReferenceList? {
        guard let id, let location = listLocation(for: id) else { return nil }

        return library.folders[location.folderIndex].lists[location.listIndex]
    }

    func reference(id referenceID: UUID) -> ReferenceRecord? {
        guard let location = referenceLocation(for: referenceID) else { return nil }

        return library.folders[location.folderIndex]
            .lists[location.listIndex]
            .references[location.referenceIndex]
    }

    // resolves by ID on every access, so a deleted record cannot be indexed
    func referenceBinding(id referenceID: UUID) -> Binding<ReferenceRecord>? {
        guard let lastKnown = reference(id: referenceID) else { return nil }

        return Binding(
            get: { self.reference(id: referenceID) ?? lastKnown },
            set: { self.replace($0) }
        )
    }

    private func replace(_ reference: ReferenceRecord) {
        guard let location = referenceLocation(for: reference.id) else { return }

        library.folders[location.folderIndex]
            .lists[location.listIndex]
            .references[location.referenceIndex] = reference
    }

    private func listLocation(for listID: UUID) -> (folderIndex: Int, listIndex: Int)? {
        for folderIndex in library.folders.indices {
            if let listIndex = library.folders[folderIndex].lists.firstIndex(where: {
                $0.id == listID
            }) {
                return (folderIndex, listIndex)
            }
        }

        return nil
    }

    private func referenceLocation(
        for referenceID: UUID
    ) -> (folderIndex: Int, listIndex: Int, referenceIndex: Int)? {
        for folderIndex in library.folders.indices {
            for listIndex in library.folders[folderIndex].lists.indices {
                if let referenceIndex = library.folders[folderIndex]
                    .lists[listIndex]
                    .references
                    .firstIndex(where: { $0.id == referenceID }) {
                    return (folderIndex, listIndex, referenceIndex)
                }
            }
        }

        return nil
    }
}

// MARK: - Models

// unified sidebar selection (folders and lists share one selection model)
enum SidebarItem: Hashable {
    case folder(UUID)
    case list(UUID)
}

struct ReferenceLibrary: Codable, Equatable {
    var folders: [ReferenceFolder]
    // holding bin for deleted references, purged after the retention window
    var recentlyDeleted: [DeletedReference] = []

    private enum CodingKeys: String, CodingKey {
        case folders
        case recentlyDeleted
    }

    init(folders: [ReferenceFolder], recentlyDeleted: [DeletedReference] = []) {
        self.folders = folders
        self.recentlyDeleted = recentlyDeleted
    }

    // explicit decode: a library saved before the bin existed has no key for it, and
    // synthesised decoding throws on a missing key rather than using the default,
    // which would drop the whole stored library back to the sample
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        folders = try container.decode([ReferenceFolder].self, forKey: .folders)
        // the bin is a cache of removed records, so an unreadable entry is dropped
        // rather than allowed to throw and take the whole library down with it
        recentlyDeleted = (
            try? container.decodeIfPresent([DeletedReference].self, forKey: .recentlyDeleted)
        ) ?? []
    }

    static let sample = ReferenceLibrary(
        folders: [
            ReferenceFolder(
                name: "My References",
                lists: [
                    ReferenceList(name: "General", references: [])
                ]
            )
        ]
    )
}

// a deleted record plus where it came from, so restoring can put it back. the
// folder is recorded as well as the list: a list deleted along with its folder has
// no surviving parent to restore into
struct DeletedReference: Identifiable, Codable, Equatable {
    // the record's own identifier, so the bin and the lists never disagree
    var id: UUID { record.id }

    var record: ReferenceRecord
    var sourceFolderID: UUID
    var sourceListID: UUID
    // names are kept alongside the identifiers, so the column still reads correctly
    // after the source has been renamed, and a recreated list keeps its old name
    var sourceFolderName: String
    var sourceListName: String
    var deletedAt: Date

    // no sibling group to derive an a/b/c suffix from once the record has left its
    // list, so the stored year is shown as typed
    var yearDisplay: String {
        let year = record.value(for: FieldKey.year).trimmed
        return year.isEmpty ? CitationFormatter.noDateLabel : year
    }
}

struct ReferenceFolder: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var lists: [ReferenceList] = []
}

struct ReferenceList: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var references: [ReferenceRecord] = []

    // entry order stamped onto each copy, so a table column can sort by it without
    // the position being persisted on the record
    var stampedReferences: [ReferenceRecord] {
        references.enumerated().map { index, reference in
            var stamped = reference
            stamped.entryIndex = index
            return stamped
        }
    }

    func sortedReferences(
        using sortOrder: [KeyPathComparator<ReferenceRecord>]
    ) -> [ReferenceRecord] {
        stampedReferences.sorted(using: sortOrder)
    }
}

struct ReferenceRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()

    // generic reference-type identifier
    var typeID: String

    // generic name container
    var names: NameGroup

    // generic field-value storage
    var values: [String: String]

    // position in the owning list's array, stamped when the list is read. Left out
    // of CodingKeys because the array order is the source of truth, so decoding an
    // existing library falls back to the default
    var entryIndex: Int = 0

    private enum CodingKeys: String, CodingKey {
        case id
        case typeID
        case names
        case values
    }

    func value(for key: String) -> String {
        values[key, default: ""]
    }

    var authorDisplay: String {
        CitationFormatter.authorsListText(names)
    }

    var sortAuthor: String {
        if names.isOrganisation {
            return names.organisationLeadName.normalizedSortValue
        }

        guard let leading = names.people.first else { return "" }

        // initials break ties between different authors sharing a family name
        return "\(leading.family.normalizedSortValue)\u{1F}\(leading.initials.normalizedSortValue)"
    }

    // undated entries sort after dated ones in either direction
    var sortYear: String {
        let year = value(for: FieldKey.year).trimmed
        return year.isEmpty ? "9999" : year
    }

    var sortTitle: String {
        value(for: FieldKey.title).normalizedSortValue
    }

    var sortContainer: String {
        value(for: FieldKey.container).normalizedSortValue
    }

    var sortURL: String {
        value(for: FieldKey.url).normalizedSortValue
    }
}

// both representations are stored at once, so toggling never discards anything
struct NameGroup: Codable, Equatable {
    var isOrganisation: Bool = false
    var personText: String = ""
    var organisationFullName: String = ""
    var organisationShortName: String = ""
    var isAbbreviated: Bool = false

    var personLines: [String] {
        personText
            .components(separatedBy: .newlines)
            .map(\.trimmed)
            .filter { !$0.isEmpty }
    }

    var people: [PersonName] {
        personLines.map(PersonNameParser.parse)
    }

    // grey placeholder value, generated from the full name
    var autoAbbreviation: String {
        NameGroup.abbreviation(from: organisationFullName)
    }

    // a typed abbreviation overrides the generated one
    var resolvedShortName: String {
        let typed = organisationShortName.trimmed
        return typed.isEmpty ? autoAbbreviation : typed
    }

    // organisation name that leads output, abbreviated or not
    var organisationLeadName: String {
        guard isAbbreviated else { return organisationFullName.trimmed }

        let shortName = resolvedShortName
        return shortName.isEmpty ? organisationFullName.trimmed : shortName
    }

    // every entered line collapses into one organisation name
    mutating func switchToOrganisation() {
        isOrganisation = true

        if organisationFullName.trimmed.isEmpty {
            organisationFullName = personLines.joined(separator: " ")
        }
    }

    // the person lines were never cleared, so they simply reappear
    mutating func switchToPeople() {
        isOrganisation = false

        if personText.trimmed.isEmpty, !organisationFullName.trimmed.isEmpty {
            personText = organisationFullName.trimmed
        }
    }

    // first letter of each significant word, so "World Health Organization" gives WHO
    static func abbreviation(from fullName: String) -> String {
        let skippedWords: Set<String> = [
            "a", "an", "and", "at", "for", "in", "of", "on", "or", "the", "to", "&"
        ]

        return fullName
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "/" })
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty && !skippedWords.contains($0.lowercased()) }
            .compactMap(\.first)
            .map { String($0).uppercased() }
            .joined()
    }
}

struct PersonName: Equatable {
    var given: String = ""
    var family: String = ""

    // no periods or spaces between initials, matching the style rule
    var initials: String {
        given
            .split(whereSeparator: { $0.isWhitespace })
            .map { word in
                word
                    .split(separator: "-")
                    .compactMap(\.first)
                    .map { String($0).uppercased() }
                    .joined(separator: "-")
            }
            .joined()
    }

    // reference list form, eg "Heath N"
    var listedName: String {
        let initialsText = initials

        if family.isEmpty { return initialsText }
        if initialsText.isEmpty { return family }

        return "\(family) \(initialsText)"
    }
}

// reads one-line "Given Family" text into stored name components
enum PersonNameParser {
    // lowercase particles belong to the family name
    private static let particles: Set<String> = [
        "van", "von", "der", "den", "de", "del", "della", "di", "da", "dos", "du",
        "la", "le", "bin", "binte", "ibn", "al", "ter", "ten", "op", "st"
    ]

    static func parse(_ line: String) -> PersonName {
        let trimmedLine = line.trimmed
        guard !trimmedLine.isEmpty else { return PersonName() }

        // explicit "Family, Given" form wins
        if let commaIndex = trimmedLine.firstIndex(of: ",") {
            let family = String(trimmedLine[trimmedLine.startIndex..<commaIndex]).trimmed
            let given = String(trimmedLine[trimmedLine.index(after: commaIndex)...]).trimmed
            return PersonName(given: given, family: family)
        }

        let tokens = trimmedLine
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)

        guard tokens.count > 1 else {
            return PersonName(given: "", family: trimmedLine)
        }

        // walk backwards over particles so "Ludwig van Beethoven" keeps "van Beethoven"
        var familyStart = tokens.count - 1

        while familyStart > 1, particles.contains(tokens[familyStart - 1].lowercased()) {
            familyStart -= 1
        }

        let family = tokens[familyStart...].joined(separator: " ")
        let given = tokens[..<familyStart].joined(separator: " ")

        return PersonName(given: given, family: family)
    }
}

// MARK: - Generic field schema

enum FieldKey {
    static let year = "year"
    static let title = "title"
    // journal name shares the container slot with the website name, so sorting and
    // the table column serve every type
    static let container = "container"
    static let accessedDate = "accessedDate"
    static let url = "url"
    static let volume = "volume"
    static let issue = "issue"
    static let startPage = "startPage"
    static let endPage = "endPage"
    static let doi = "doi"
    // medium descriptor printed in brackets, eg photograph, painting, map
    static let format = "format"
}

struct ReferenceType: Identifiable {
    let id: String
    let name: String
    let fields: [FieldDefinition]
    // formats that cite a corporate author, eg a webpage published by an agency
    var allowsOrganisationAuthor: Bool = true
    // formats with a defined in-text form; images are cited manually, so no
    // generated in-text citation is offered for them
    var providesInTextCitation: Bool = true

    static let webPage = ReferenceType(
        id: "webPage",
        name: "Webpage",
        fields: [
            FieldDefinition(
                key: FieldKey.year,
                label: "Year",
                kind: .singleLine,
                placeholder: "n.d."
            ),
            FieldDefinition(key: FieldKey.title, label: "Title of Webpage", kind: .multiLine),
            FieldDefinition(key: FieldKey.container, label: "Name of Website", kind: .singleLine),
            FieldDefinition(key: FieldKey.accessedDate, label: "Date Accessed", kind: .date),
            FieldDefinition(key: FieldKey.url, label: "URL", kind: .url)
        ]
    )

    static let journalArticle = ReferenceType(
        id: "journalArticle",
        name: "Journal Article",
        fields: [
            FieldDefinition(
                key: FieldKey.year,
                label: "Year",
                kind: .singleLine,
                placeholder: "n.d."
            ),
            FieldDefinition(
                key: FieldKey.title,
                label: "Title of Article",
                kind: .multiLine,
                placeholder: "Title of article: subtitle of article"
            ),
            FieldDefinition(
                key: FieldKey.container,
                label: "Name of Journal",
                kind: .singleLine,
            ),
            FieldDefinition(
                key: FieldKey.volume,
                label: "Volume",
                kind: .singleLine,
            ),
            FieldDefinition(
                key: FieldKey.issue,
                label: "Issue",
                kind: .singleLine,
            ),
            FieldDefinition(
                key: FieldKey.startPage,
                label: "Start Page",
                kind: .singleLine,
            ),
            FieldDefinition(
                key: FieldKey.endPage,
                label: "End Page",
                kind: .singleLine,
            ),
            // plain text, not a URL field: the format prints the bare identifier
            // behind a doi: prefix rather than a resolver link
            FieldDefinition(
                key: FieldKey.doi,
                label: "DOI (no URL or prefix)",
                kind: .singleLine,
            )
        ],
        allowsOrganisationAuthor: false
    )
    
    static let image = ReferenceType(
            id: "image",
            name: "Image or Artwork",
            fields: [
                FieldDefinition(
                    key: FieldKey.year,
                    label: "Year",
                    kind: .singleLine,
                    placeholder: "n.d."
                ),
                FieldDefinition(
                    key: FieldKey.title,
                    label: "Title of Artwork or Image",
                    kind: .multiLine
                ),
                FieldDefinition(
                    key: FieldKey.format,
                    label: "Format (lower case)",
                    kind: .singleLine,
                    placeholder: "photograph/synthetic polymer paint on canvas"
                ),
                FieldDefinition(key: FieldKey.container, label: "Name of Website", kind: .singleLine),
                FieldDefinition(key: FieldKey.accessedDate, label: "Date Accessed", kind: .date),
                FieldDefinition(key: FieldKey.url, label: "URL", kind: .url)
            ],
            // the creator may be a person or an organisation, so both name modes stay
            allowsOrganisationAuthor: true,
            providesInTextCitation: false
    )

    static let generic = ReferenceType(
        id: "generic",
        name: "Generic Reference",
        fields: [
            FieldDefinition(
                key: FieldKey.year,
                label: "Year",
                kind: .singleLine,
                placeholder: "n.d."
            ),
            FieldDefinition(key: FieldKey.title, label: "Title", kind: .multiLine),
            FieldDefinition(key: FieldKey.container, label: "Source", kind: .singleLine),
            FieldDefinition(key: FieldKey.url, label: "URL", kind: .url)
        ]
    )
    //citation types
    static let all = [journalArticle, webPage, image, generic]

    static func type(id: String) -> ReferenceType {
        all.first(where: { $0.id == id }) ?? generic
    }
}

struct FieldDefinition: Identifiable {
    var id: String { key }

    let key: String
    let label: String
    let kind: FieldKind
    var placeholder: String?

    init(key: String, label: String, kind: FieldKind, placeholder: String? = nil) {
        self.key = key
        self.label = label
        self.kind = kind
        self.placeholder = placeholder
    }
}

enum FieldKind {
    case singleLine
    case multiLine
    case date
    case url
}

// MARK: - Citation formatting

// one run of citation text, italic or plain
struct CitationSegment {
    let text: String
    var isItalic: Bool = false
}

enum CitationFormatter {
    // punctuation and italics differ per format, so each type owns its own builder
    static func segments(for reference: ReferenceRecord, yearLabel: String) -> [CitationSegment] {
        switch reference.typeID {
        case ReferenceType.journalArticle.id:
            return journalArticleSegments(for: reference, yearLabel: yearLabel)
        case ReferenceType.image.id:
            return imageSegments(for: reference, yearLabel: yearLabel)
        default:
            return webPageSegments(for: reference, yearLabel: yearLabel)
        }
    }
    
    // resolves the year label from the list, so callers holding a list do not have to
    // compute the a/b/c suffix themselves
    static func segments(
        for reference: ReferenceRecord,
        in list: ReferenceList
    ) -> [CitationSegment] {
        segments(for: reference, yearLabel: yearLabel(for: reference.id, in: list))
    }

    // Author (Year) *Title*, Name of Website website, accessed D Month YYYY. URL
    private static func webPageSegments(
        for reference: ReferenceRecord,
        yearLabel: String
    ) -> [CitationSegment] {
        var segments: [CitationSegment] = []

        let authors = authorsListText(reference.names)
        let year = yearLabel.isEmpty ? "n.d." : yearLabel
        let title = reference.value(for: FieldKey.title).trimmed
        let website = reference.value(for: FieldKey.container).trimmed
        let accessed = reference.value(for: FieldKey.accessedDate).trimmed
        let url = reference.value(for: FieldKey.url).trimmed

        if authors.isEmpty {
            segments.append(CitationSegment(text: "(\(year))"))
        } else {
            segments.append(CitationSegment(text: "\(authors) (\(year))"))
        }

        if !title.isEmpty {
            segments.append(CitationSegment(text: " "))
            segments.append(CitationSegment(text: title, isItalic: true))
        }

        var tail: [String] = []

        if !website.isEmpty {
            tail.append("\(website) website")
        }

        if !accessed.isEmpty {
            tail.append("accessed \(ReferenceDateFormatter.displayText(from: accessed))")
        }

        if !tail.isEmpty {
            // the comma belongs to the italic title; without a title, just space it
            let separator = title.isEmpty ? " " : ", "
            segments.append(CitationSegment(text: separator + tail.joined(separator: ", ")))
        }

        if !url.isEmpty {
            segments.append(CitationSegment(text: ". \(url)"))
        }

        return segments
    }

    // Author (Year) 'Title of article: subtitle', *Name of Journal*,
    // volume(issue):start-end, doi:number.
    private static func journalArticleSegments(
        for reference: ReferenceRecord,
        yearLabel: String
    ) -> [CitationSegment] {
        let authors = authorsListText(reference.names)
        let year = yearLabel.isEmpty ? "n.d." : yearLabel
        let title = titleText(reference.value(for: FieldKey.title))
        let journal = reference.value(for: FieldKey.container).trimmed
        let locator = locatorText(for: reference)
        let doi = doiText(reference.value(for: FieldKey.doi))

        var segments: [CitationSegment] = [
            CitationSegment(text: authors.isEmpty ? "(\(year))" : "\(authors) (\(year))")
        ]

        // upright and single-quoted; the comma that follows sits outside the quote,
        // so it is written with the next component rather than this one
        if !title.isEmpty {
            segments.append(CitationSegment(text: " '\(title)'"))
        }

        // the journal name is the only italic run in this format
        if !journal.isEmpty {
            segments.append(CitationSegment(text: ", "))
            segments.append(CitationSegment(text: journal, isItalic: true))
        }

        if !locator.isEmpty {
            segments.append(CitationSegment(text: ", \(locator)"))
        }

        if !doi.isEmpty {
            segments.append(CitationSegment(text: ", \(doi)"))
        }

        // closes the entry, and stays plain so the italic run cannot swallow it
        segments.append(CitationSegment(text: "."))

        return segments
    }
    
    // Creator (Year) *Title* [format], Name of Website website,
    // accessed D Month YYYY. URL
    private static func imageSegments(
        for reference: ReferenceRecord,
        yearLabel: String
    ) -> [CitationSegment] {
        let authors = authorsListText(reference.names)
        let year = yearLabel.isEmpty ? "n.d." : yearLabel
        let title = titleText(reference.value(for: FieldKey.title))
        let format = formatText(reference.value(for: FieldKey.format))
        let website = reference.value(for: FieldKey.container).trimmed
        let accessed = reference.value(for: FieldKey.accessedDate).trimmed
        let url = reference.value(for: FieldKey.url).trimmed

        var segments: [CitationSegment] = [
            CitationSegment(text: authors.isEmpty ? "(\(year))" : "\(authors) (\(year))")
        ]

        // the title is the only italic run in this format
        if !title.isEmpty {
            segments.append(CitationSegment(text: " "))
            segments.append(CitationSegment(text: title, isItalic: true))
        }

        // its own plain segment, so the italic title cannot absorb the brackets
        if !format.isEmpty {
            segments.append(CitationSegment(text: " [\(format)]"))
        }

        var tail: [String] = []

        if !website.isEmpty {
            tail.append("\(website) website")
        }

        if !accessed.isEmpty {
            tail.append("accessed \(ReferenceDateFormatter.displayText(from: accessed))")
        }

        if !tail.isEmpty {
            // the comma belongs to whichever of title or format came last; with
            // neither present, just space it
            let separator = (title.isEmpty && format.isEmpty) ? " " : ", "
            segments.append(CitationSegment(text: separator + tail.joined(separator: ", ")))
        }

        if !url.isEmpty {
            segments.append(CitationSegment(text: ". \(url)"))
        }

        return segments
    }

    // title fields are multi-line, so line breaks collapse to spaces. A trailing
    // full stop is dropped because every format supplies its own punctuation after
    // the title; question and exclamation marks are part of the title and are kept
    private static func titleText(_ raw: String) -> String {
        let collapsed = raw
            .components(separatedBy: .newlines)
            .map(\.trimmed)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard collapsed.hasSuffix(".") else { return collapsed }
        return String(collapsed.dropLast()).trimmed
    }

    // accepts "photograph" or "[photograph]" and always emits the bare descriptor,
    // since the builder supplies the brackets. Case is left as typed, so an acronym
    // like JPEG is not flattened
    private static func formatText(_ raw: String) -> String {
        var value = raw.trimmed
        guard !value.isEmpty else { return "" }

        if value.hasPrefix("[") {
            value = String(value.dropFirst())
        }

        if value.hasSuffix("]") {
            value = String(value.dropLast())
        }

        return value.trimmed
    }

    // volume(issue):start-end, with every part optional. An issue without a volume
    // keeps its brackets, which is how issue-only journals are cited; pages without
    // either drop the colon so nothing dangles
    private static func locatorText(for reference: ReferenceRecord) -> String {
        let volume = reference.value(for: FieldKey.volume).trimmed
        let issue = reference.value(for: FieldKey.issue).trimmed
        let startPage = reference.value(for: FieldKey.startPage).trimmed
        let endPage = reference.value(for: FieldKey.endPage).trimmed

        var numbering = volume

        if !issue.isEmpty {
            numbering += "(\(issue))"
        }

        let pages: String

        switch (startPage.isEmpty, endPage.isEmpty) {
        case (false, false):
            // a single-page article should not read 686-686
            pages = startPage == endPage ? startPage : "\(startPage)-\(endPage)"
        case (false, true):
            pages = startPage
        case (true, false):
            pages = endPage
        case (true, true):
            pages = ""
        }

        if pages.isEmpty { return numbering }

        return numbering.isEmpty ? pages : "\(numbering):\(pages)"
    }

    // accepts a bare identifier, a doi: prefix or a full resolver URL, and always
    // emits the single "doi:number" form the format asks for
    private static func doiText(_ raw: String) -> String {
        var value = raw.trimmed
        guard !value.isEmpty else { return "" }

        let prefixes = [
            "https://doi.org/",
            "http://doi.org/",
            "https://dx.doi.org/",
            "http://dx.doi.org/",
            "doi.org/",
            "doi:"
        ]

        for prefix in prefixes where value.lowercased().hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count)).trimmed
            break
        }

        // a trailing stop belongs to the sentence, not the identifier
        while value.hasSuffix(".") {
            value = String(value.dropLast())
        }

        guard !value.isEmpty else { return "" }
        return "doi:\(value)"
    }

    static func attributed(_ segments: [CitationSegment]) -> AttributedString {
        var result = AttributedString()

        for segment in segments {
            var run = AttributedString(segment.text)

            if segment.isItalic {
                run.inlinePresentationIntent = .emphasized
            }

            result += run
        }

        return result
    }

    // explicit fonts, so italics survive as RTF on the clipboard
    static func richText(_ segments: [CitationSegment]) -> NSAttributedString {
        let base = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let italic = NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
        let output = NSMutableAttributedString()

        for segment in segments {
            output.append(
                NSAttributedString(
                    string: segment.text,
                    attributes: [.font: segment.isItalic ? italic : base]
                )
            )
        }

        return output
    }

    static func inTextCitation(for reference: ReferenceRecord, in list: ReferenceList) -> String {
        inTextCitation(for: reference, yearLabel: yearLabel(for: reference.id, in: list))
    }

    static func inTextCitation(for reference: ReferenceRecord, yearLabel: String) -> String {
        let year = yearLabel.isEmpty ? "n.d." : yearLabel
        let names = reference.names

        if names.isOrganisation {
            let leadName = names.organisationLeadName
            return "(\(leadName.isEmpty ? "Unknown author" : leadName) \(year))"
        }

        let families = names.people.map(\.family).filter { !$0.isEmpty }
        let authorText: String

        switch families.count {
        case 0:
            authorText = "Unknown author"
        case 1:
            authorText = families[0]
        case 2:
            authorText = "\(families[0]) and \(families[1])"
        default:
            // three or more collapse to the first family name
            authorText = "\(families[0]) et al."
        }

        return "(\(authorText) \(year))"
    }

    // reference list form of the name field
    static func authorsListText(_ names: NameGroup) -> String {
        if names.isOrganisation {
            let fullName = names.organisationFullName.trimmed

            // plain full name unless abbreviation is switched on
            guard names.isAbbreviated else { return fullName }

            let shortName = names.resolvedShortName

            if shortName.isEmpty { return fullName }
            if fullName.isEmpty || shortName.caseInsensitiveCompare(fullName) == .orderedSame {
                return shortName
            }

            return "\(shortName) (\(fullName))"
        }

        let listed = names.people.map(\.listedName).filter { !$0.isEmpty }

        switch listed.count {
        case 0:
            return ""
        case 1:
            return listed[0]
        case 2:
            return "\(listed[0]) and \(listed[1])"
        default:
            let leading = listed.dropLast().joined(separator: ", ")
            return "\(leading) and \(listed[listed.count - 1])"
        }
    }

    // printed in place of a year when the entry has no date
    static let noDateLabel = "n.d."

    // appends a, b, c when one author has several works in the same year, including
    // several undated works. the group keeps the order of list.references, which is
    // append order, so the reference added first gets "a"
    static func yearLabel(for referenceID: UUID, in list: ReferenceList) -> String {
        guard let reference = list.references.first(where: { $0.id == referenceID }) else {
            return ""
        }

        let year = reference.value(for: FieldKey.year).trimmed
        let base = year.isEmpty ? noDateLabel : year

        // an empty year is itself the group key, so undated entries by one author
        // group together exactly as dated ones do.
        // filter preserves array order, so no sort is applied here
        let sameAuthorAndYear = list.references.filter {
            $0.sortAuthor == reference.sortAuthor &&
            $0.value(for: FieldKey.year).trimmed == year
        }

        guard sameAuthorAndYear.count > 1,
              let index = sameAuthorAndYear.firstIndex(where: { $0.id == referenceID }) else {
            return base
        }

        // "n.d." already ends in a full stop, so the letter is spaced off it;
        // a numeric year takes the letter directly, eg 2020a
        let separator = year.isEmpty ? " " : ""
        return "\(base)\(separator)\(alphabeticalSuffix(for: index))"
    }

    private static func alphabeticalSuffix(for index: Int) -> String {
        var value = index
        var result = ""

        repeat {
            let character = UnicodeScalar(97 + (value % 26))!
            result = String(Character(character)) + result
            value = (value / 26) - 1
        } while value >= 0

        return result
    }
}

// MARK: - Date and clipboard helpers

enum ReferenceDateFormatter {
    static let storage: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let display: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()

    static func displayText(from storageValue: String) -> String {
        guard let date = storage.date(from: storageValue) else {
            return storageValue
        }

        return display.string(from: date)
    }
}

enum Clipboard {
    // private type, so only this app reads records back; the same write also carries
    // RTF and plain text for everything else
    static let referenceType = NSPasteboard.PasteboardType("au.ssrm.references")

    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    // citation only: writes RTF and plain text, so the italic title survives a paste
    static func copy(citationGroups groups: [[CitationSegment]]) {
        guard !groups.isEmpty else { return }

        let output = richText(citationGroups: groups)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        write(output, to: pasteboard)
    }

    // records plus citation text in one write, so a single copy serves both pasting
    // into another list and pasting into a document
    static func copy(references: [ReferenceRecord], citationGroups groups: [[CitationSegment]]) {
        guard !references.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        if let data = try? JSONEncoder().encode(references) {
            pasteboard.setData(data, forType: referenceType)
        }

        write(richText(citationGroups: groups), to: pasteboard)
    }

    static func pastedReferences() -> [ReferenceRecord] {
        guard let data = NSPasteboard.general.data(forType: referenceType),
              let decoded = try? JSONDecoder().decode([ReferenceRecord].self, from: data)
        else {
            return []
        }

        return decoded
    }

    private static func richText(citationGroups groups: [[CitationSegment]]) -> NSAttributedString {
        let base = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let output = NSMutableAttributedString()

        for (index, group) in groups.enumerated() {
            if index > 0 {
                output.append(NSAttributedString(string: "\n\n", attributes: [.font: base]))
            }

            output.append(CitationFormatter.richText(group))
        }

        return output
    }

    private static func write(_ output: NSAttributedString, to pasteboard: NSPasteboard) {
        guard output.length > 0 else { return }

        if let rtf = output.rtf(
            from: NSRange(location: 0, length: output.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        ) {
            pasteboard.setData(rtf, forType: .rtf)
        }

        pasteboard.setString(output.string, forType: .string)
    }
}

// MARK: - String helpers

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var normalizedSortValue: String {
        folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: .current
        )
        .trimmed
    }
}
```

### `SSRM/ContentView.swift`

```swift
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
        // explicit focus, so rows draw blue here and grey in the table
        .focused($focusedPane, equals: .sidebar)
        // drops the column-owned toggle so only the titlebar one remains
        .toolbar(removing: .sidebarToggle)
        .navigationSplitViewColumnWidth(
            min: TitlebarMetrics.sidebarMinimumWidth,
            ideal: TitlebarMetrics.sidebarMinimumWidth + 24,
            max: 360
        )
        // bottom inset rather than a trailing row: the list keeps its full scroll
        // height, so folders pass behind the bar instead of displacing it
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RecentlyDeletedFooter(
                count: store.library.recentlyDeleted.count,
                isSelected: isShowingRecentlyDeleted,
                select: showRecentlyDeleted,
                empty: store.emptyRecentlyDeleted
            )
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

    @ViewBuilder
    private func sidebarRow(
        for item: SidebarItem,
        name: String,
        systemImage: String
    ) -> some View {
        Group {
            if renamingItem == item {
                RenameField(
                    text: $draftName,
                    systemImage: systemImage,
                    commit: commitRename,
                    cancel: cancelRename
                )
            } else {
                Label(name, systemImage: systemImage)
                    // full-width hit area so clicks land anywhere on the row
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
        }
        .tag(item)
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
        // same vibrancy the sidebar list draws
        .background(SidebarMaterial())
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
        let folderID = store.library.folders.first?.id ?? store.addFolder()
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
    }

    private func commitRename() {
        guard let item = renamingItem else { return }

        store.rename(item, to: draftName)
        renamingItem = nil
        draftName = ""

        // returns focus from the text field to the list, so delete works again
        focusedPane = .sidebar
    }

    private func cancelRename() {
        renamingItem = nil
        draftName = ""
        focusedPane = .sidebar
    }
}

// inline editable sidebar row, focused as soon as it appears
struct RenameField: View {
    @Binding var text: String

    let systemImage: String
    let commit: () -> Void
    let cancel: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)

            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit(commit)
                .onExitCommand(perform: cancel)
                .onAppear { isFocused = true }
                .onChange(of: isFocused) { _, focused in
                    if !focused {
                        commit()
                    }
                }
        }
    }
}

#Preview {
    ContentView()
}
```

### `SSRM/RecentlyDeleted.swift`

```swift
import SwiftUI

// MARK: - Pinned sidebar footer

// sits in the sidebar's bottom safe-area inset rather than in the List, so folders
// and lists scroll behind it instead of pushing it off screen
struct RecentlyDeletedFooter: View {
    let count: Int
    let isSelected: Bool
    let select: () -> Void
    let empty: () -> Void

    @State private var isConfirmingEmpty = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()

            Button(action: select) {
                HStack(spacing: 6) {
                    Label("Recently Deleted", systemImage: "trash")

                    Spacer(minLength: 4)

                    if count > 0 {
                        Text("\(count)")
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? .primary : .secondary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                // full-width hit area so clicks land anywhere on the row
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .selectedContentBackgroundColor))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        // matches the list's own vibrancy, so scrolled rows are hidden behind the bar
        .background(SidebarMaterial())
        .contextMenu {
            Button("Empty Recently Deleted", role: .destructive) {
                isConfirmingEmpty = true
            }
            .disabled(count == 0)
        }
        .confirmationDialog(
            "Permanently delete \(count) reference\(count == 1 ? "" : "s")?",
            isPresented: $isConfirmingEmpty
        ) {
            Button("Delete Permanently", role: .destructive, action: empty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone.")
        }
    }
}

// MARK: - Deleted references table

struct RecentlyDeletedView: View {
    let store: LibraryStore

    @Binding var selectedIDs: Set<UUID>

    let focusedPane: FocusState<LibraryPane?>.Binding

    @State private var sortOrder = [
        KeyPathComparator(\DeletedReference.deletedAt, order: .reverse)
    ]

    @State private var pendingPurge: Set<UUID> = []
    @State private var isConfirmingPurge = false

    private var entries: [DeletedReference] {
        store.library.recentlyDeleted.sorted(using: sortOrder)
    }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView(
                    "Nothing Recently Deleted",
                    systemImage: "trash",
                    description: Text("Deleted references are kept here for 30 days.")
                )
            } else {
                table
            }
        }
        .confirmationDialog(
            "Permanently delete \(pendingPurge.count) reference\(pendingPurge.count == 1 ? "" : "s")?",
            isPresented: $isConfirmingPurge
        ) {
            Button("Delete Permanently", role: .destructive) {
                selectedIDs.subtract(pendingPurge)
                store.permanentlyDelete(deletedIDs: pendingPurge)
                pendingPurge = []
            }

            Button("Cancel", role: .cancel) {
                pendingPurge = []
            }
        } message: {
            Text("This cannot be undone.")
        }
    }

    private var table: some View {
        Table(entries, selection: $selectedIDs, sortOrder: $sortOrder) {
            TableColumn("Author", value: \.record.sortAuthor) { entry in
                cell {
                    Text(entry.record.authorDisplay)
                }
            }
            .width(min: LayoutMetrics.authorColumnMinimum, ideal: 220)

            // the record no longer belongs to a list, so there is no sibling group to
            // derive an a/b/c suffix from; the raw year is shown instead
            TableColumn("Year", value: \.record.sortYear) { entry in
                cell {
                    Text(entry.yearDisplay)
                        .monospacedDigit()
                }
            }
            .width(min: LayoutMetrics.yearColumnMinimum, ideal: 75, max: 90)

            TableColumn("Title", value: \.record.sortTitle) { entry in
                cell {
                    Text(entry.record.value(for: FieldKey.title))
                        .italic()
                }
            }
            .width(min: LayoutMetrics.titleColumnMinimum, ideal: 360)

            TableColumn("Deleted From", value: \.sourceListName) { entry in
                cell {
                    if store.listExists(id: entry.sourceListID) {
                        Text(entry.sourceListName)
                            .foregroundStyle(.secondary)
                    } else {
                        // restoring rebuilds the list, and its folder if that went too
                        Text("\(entry.sourceListName) (deleted)")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .width(min: LayoutMetrics.websiteColumnMinimum, ideal: 180)

            TableColumn("Deleted", value: \.deletedAt) { entry in
                cell {
                    Text(ReferenceDateFormatter.display.string(from: entry.deletedAt))
                        .foregroundStyle(.secondary)
                }
            }
            .width(min: 120, ideal: 150)
        }
        .tableColumnHeaders(.visible)
        // no opaque fill of its own, so the scroll view keeps running full height
        // beneath the titlebar
        .scrollContentBackground(.hidden)
        .focused(focusedPane, equals: .detail)
        .simultaneousGesture(
            TapGesture().onEnded {
                focusedPane.wrappedValue = .detail
            }
        )
        .contextMenu(forSelectionType: DeletedReference.ID.self) { ids in
            if !ids.isEmpty {
                let isPlural = ids.count > 1

                Button(isPlural ? "Restore References" : "Restore Reference") {
                    restore(ids)
                }

                Divider()

                Button(
                    isPlural ? "Delete Permanently" : "Delete Permanently",
                    role: .destructive
                ) {
                    requestPurge(of: ids)
                }
            }
        }
        .onDeleteCommand {
            requestPurge(of: selectedIDs)
        }
    }

    // uniform cell metrics (one font for every column, content centred in the row)
    private func cell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.body)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func restore(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }

        // selection clears first, so the table releases the rows before they move
        selectedIDs.subtract(ids)
        store.restore(deletedIDs: ids)
        focusedPane.wrappedValue = .detail
    }

    private func requestPurge(of ids: Set<UUID>) {
        guard !ids.isEmpty else { return }

        pendingPurge = ids
        isConfirmingPurge = true
    }
}
```

### `SSRM/ReferenceEditor.swift`

```swift
// ReferenceEditor.swift

import SwiftUI

struct ReferenceEditor: View {
    @Binding var reference: ReferenceRecord

    let yearLabel: String

    var body: some View {
        Form {
            Section {
                TitledRow(
                    title: "Reference Type",
                ) {
                    Picker("", selection: $reference.typeID) {
                        ForEach(ReferenceType.all) { type in
                            Text(type.name).tag(type.id)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            Section("Authors") {
                // hidden for formats that have no corporate author form
                if referenceType.allowsOrganisationAuthor {
                    Toggle("Organisation name", isOn: organisationModeBinding)
                }

                if usesOrganisationName {
                    TitledRow(title: "Organisation's Name") {
                        TextField("", text: $reference.names.organisationFullName)
                    }

                    Toggle("Abbreviate", isOn: $reference.names.isAbbreviated)

                    if reference.names.isAbbreviated {
                        TitledRow(title: "Abbreviation") {
                            TextField(
                                "",
                                text: $reference.names.organisationShortName,
                                prompt: Text(reference.names.autoAbbreviation)
                            )
                        }
                    }
                } else {
                    TitledRow(
                        title: "Author Names",
                        caption: "Enter authors, use new line for multiple Authors."
                    ) {
                        MultilineTextField(text: $reference.names.personText)
                            .frame(minHeight: 72)
                    }
                }
            }
            Section("Details") {
                ForEach(referenceType.fields) { field in
                    GenericFieldEditor(
                        field: field,
                        value: fieldBinding(for: field.key)
                    )
                }
            }

            Section("Citation Preview") {
                // images have no defined in-text form, so none is offered rather
                // than generating one that would be wrong
                if referenceType.providesInTextCitation {
                    TitledRow(title: "In-Text Citation") {
                        Text(CitationFormatter.inTextCitation(
                            for: reference,
                            yearLabel: yearLabel
                        ))
                        .textSelection(.enabled)
                    }
                }

                TitledRow(title: "Reference list entry") {
                    Text(CitationFormatter.attributed(
                        CitationFormatter.segments(for: reference, yearLabel: yearLabel)
                    ))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    if referenceType.providesInTextCitation {
                        Button("Copy In-Text Citation") {
                            Clipboard.copy(
                                CitationFormatter.inTextCitation(
                                    for: reference,
                                    yearLabel: yearLabel
                                )
                            )
                        }
                    }

                    Button("Copy Reference") {
                        Clipboard.copy(
                            citationGroups: [
                                CitationFormatter.segments(for: reference, yearLabel: yearLabel)
                            ]
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
        // the form paints an opaque background of its own, which would hide the
        // sidebar material behind the column
        .scrollContentBackground(.hidden)
        // hiding the toggle leaves the stored flag untouched, and the citation
        // formatter reads that flag, so the mode is reset rather than just concealed
        .onChange(of: reference.typeID, initial: true) { _, _ in
            normaliseNameMode()
        }
    }

    private var referenceType: ReferenceType {
        ReferenceType.type(id: reference.typeID)
    }
    
    // organisation fields only render when the format allows them and the record is
    // actually in organisation mode
    private var usesOrganisationName: Bool {
        referenceType.allowsOrganisationAuthor && reference.names.isOrganisation
    }

    // non-destructive: switchToPeople keeps the organisation name, so switching back
    // to a format that allows it restores the entry
    private func normaliseNameMode() {
        guard !referenceType.allowsOrganisationAuthor, reference.names.isOrganisation else {
            return
        }

        reference.names.switchToPeople()
    }

    private func fieldBinding(for key: String) -> Binding<String> {
        Binding(
            get: { reference.values[key, default: ""] },
            set: { reference.values[key] = $0 }
        )
    }

    // toggling converts between representations without clearing either one
    private var organisationModeBinding: Binding<Bool> {
        Binding(
            get: { reference.names.isOrganisation },
            set: { useOrganisation in
                if useOrganisation {
                    reference.names.switchToOrganisation()
                } else {
                    reference.names.switchToPeople()
                }
            }
        )
    }
}

struct GenericFieldEditor: View {
    let field: FieldDefinition
    @Binding var value: String

    var body: some View {
        TitledRow(title: field.label) {
            switch field.kind {
            case .singleLine:
                TextField("", text: $value, prompt: promptText)

            case .multiLine:
                MultilineTextField(text: $value, prompt: field.placeholder)
                    .frame(minHeight: 60)

            case .date:
                DatePicker("", selection: dateBinding, displayedComponents: .date)

            case .url:
                TextField("", text: $value, prompt: promptText)
                    .textContentType(.URL)
            }
        }
    }

    private var promptText: Text? {
        guard let placeholder = field.placeholder, !placeholder.isEmpty else { return nil }
        return Text(placeholder)
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: {
                ReferenceDateFormatter.storage.date(from: value) ?? Date()
            },
            set: {
                value = ReferenceDateFormatter.storage.string(from: $0)
            }
        )
    }
}

// text entry that accepts Return as a newline instead of submitting
struct MultilineTextField: View {
    @Binding var text: String
    var prompt: String?

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 6))
            .overlay(alignment: .topLeading) {
                // grey placeholder, hidden as soon as anything is typed
                if let prompt, text.isEmpty {
                    Text(prompt)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(nsColor: .separatorColor))
            }
    }
}

// field title sits above its control, matching the standard inspector layout
struct TitledRow<Content: View>: View {
    let title: String
    var caption: String?

    @ViewBuilder var content: Content

    init(
        title: String,
        caption: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(title):")

            content
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)

            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}
```

### `SSRM/SidebarMaterial.swift`

```swift
//
//  SidebarMaterial.swift
//  Super Simple Reference Manager
//
//  Created by Lachlan Lau on 23/9/2026.
//


// SidebarMaterial.swift

import SwiftUI
import AppKit

// sidebar vibrancy for views that are not inside a sidebar list (inspector column)
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.alphaValue = 0
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
```

### `SSRM/TitlebarControls.swift`

```swift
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
```

### `SSRM/WindowWidthMonitor.swift`

```swift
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
```
