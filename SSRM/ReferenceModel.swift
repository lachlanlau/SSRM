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
    
    // which folder holds a list, so a new list lands beside the active one
    func folderID(containing listID: UUID) -> UUID? {
        guard let location = listLocation(for: listID) else { return nil }
        return library.folders[location.folderIndex].id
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
