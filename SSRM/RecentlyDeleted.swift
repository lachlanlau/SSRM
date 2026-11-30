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
        .contextMenu {
            Button("Clear Recently Deleted", role: .destructive) {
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
        // mirrors the reference table: a drag selection is not a tap, so the pane is
        // claimed from the selection change that lands on mouse up
        .onChange(of: selectedIDs) { _, newSelection in
            if !newSelection.isEmpty {
                focusedPane.wrappedValue = .detail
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
        .contextMenu(forSelectionType: DeletedReference.ID.self) { ids in
            if !ids.isEmpty {
                let isPlural = ids.count > 1

                Button(isPlural ? "Restore References" : "Restore Reference") {
                    restore(ids)
                }

                Divider()

                Button("Delete Permanently", role: .destructive) {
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
