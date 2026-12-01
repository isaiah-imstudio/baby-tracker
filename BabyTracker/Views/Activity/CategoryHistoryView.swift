import SwiftUI
import SwiftData

/// Every entry of the given kinds for one child, grouped by day.
struct CategoryHistoryView: View {
    let title: String
    let kinds: Set<EntryKind>
    let child: Child

    @Environment(\.modelContext) private var context
    @Query(sort: \Entry.start, order: .reverse) private var allEntries: [Entry]
    @State private var editorTarget: EditorTarget?

    private var entries: [Entry] {
        allEntries.filter { $0.child?.uuid == child.uuid && kinds.contains($0.kind) }
    }

    private var days: [(day: Date, entries: [Entry])] {
        let grouped = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.start) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }

    private var sortedKinds: [EntryKind] {
        EntryKind.allCases.filter { kinds.contains($0) }
    }

    var body: some View {
        List {
            ForEach(days, id: \.day) { group in
                Section(dayTitle(group.day)) {
                    ForEach(group.entries) { entry in
                        EntryRow(entry: entry) { editorTarget = .edit(entry) }
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(group.entries[index]) }
                    }
                }
            }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView("No Entries", systemImage: "tray", description: Text("Entries you log will appear here."))
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if sortedKinds.count == 1, let kind = sortedKinds.first {
                    Button("Add", systemImage: "plus") { editorTarget = .new(kind) }
                } else {
                    Menu {
                        ForEach(sortedKinds) { kind in
                            Button { editorTarget = .new(kind) } label: { Label(kind.title, icon: kind.systemImage) }
                        }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
        }
        .sheet(item: $editorTarget) { target in
            EntryEditorView(target: target, child: child)
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().year())
    }
}
