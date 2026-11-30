import SwiftUI
import SwiftData

struct HistoryFilter: Equatable {
    var categories: Set<ActivityCategory> = Set(ActivityCategory.allCases)
    var notesOnly = false
    var photosOnly = false

    var activeCount: Int {
        (categories.count == ActivityCategory.allCases.count ? 0 : 1) + (notesOnly ? 1 : 0) + (photosOnly ? 1 : 0)
    }

    func matches(_ entry: Entry) -> Bool {
        categories.contains(entry.category)
            && (!notesOnly || entry.hasNotes)
            && (!photosOnly || entry.hasPhoto)
    }
}

/// Week-at-a-glance: seven day columns on a 24-hour axis.
struct HistoryView: View {
    @Query(sort: \Child.createdAt) private var children: [Child]
    @Query(sort: \Entry.start) private var allEntries: [Entry]
    @AppStorage(SelectedChild.storageKey) private var selectedChildID = ""
    @AppStorage("volumeUnit") private var volumeUnit: VolumeUnit = .localeDefault
    @AppStorage("measurementSystem") private var system: MeasureSystem = .localeDefault

    /// The last (right-most) day shown. The grid shows the six days before it too.
    @State private var lastDay = Calendar.current.startOfDay(for: .now)
    @State private var filter = HistoryFilter()
    @State private var showingFilters = false
    @State private var editorTarget: EditorTarget?

    private var child: Child? { SelectedChild.resolve(children, id: selectedChildID) }

    private var days: [Date] {
        (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: lastDay) }
    }

    private var childEntries: [Entry] {
        guard let child else { return [] }
        return allEntries.filter { $0.child?.uuid == child.uuid && filter.matches($0) }
    }

    private var weekEntries: [Entry] {
        guard let first = days.first,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: lastDay) else { return [] }
        let now = Date.now
        return childEntries.filter { entry in
            let interval = entry.interval(at: now) ?? DateInterval(start: entry.start, duration: 0)
            return interval.end >= first && interval.start < end
        }
    }

    private var isShowingCurrentWeek: Bool {
        Calendar.current.isDateInToday(lastDay)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let child {
                    VStack(spacing: 0) {
                        WeekHeader(days: days, onPrevious: { shiftWeek(-7) }, onNext: { shiftWeek(7) },
                                   canGoForward: !isShowingCurrentWeek)
                        Divider()
                        CategoryLegend(categories: ActivityCategory.allCases.filter { filter.categories.contains($0) })
                        Divider()
                        WeekTimelineView(days: days, entries: weekEntries) { entry in
                            editorTarget = .edit(entry)
                        }
                    }
                    .navigationTitle(child.name)
                    .sheet(item: $editorTarget) { target in
                        EntryEditorView(target: target, child: child)
                    }
                } else {
                    ContentUnavailableView("No History Yet", systemImage: "calendar",
                                           description: Text("Add a child on the Activity tab to get started."))
                        .navigationTitle("History")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ChildSwitcher(children: children, selectedID: $selectedChildID)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !isShowingCurrentWeek {
                        Button("Today") { lastDay = Calendar.current.startOfDay(for: .now) }
                    }
                    Button {
                        showingFilters = true
                    } label: {
                        Label("Filters", systemImage: filter.activeCount > 0
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                    }
                    if let child {
                        Menu {
                            ShareLink(item: export(child: child, entries: weekEntries, label: "week"),
                                      preview: SharePreview("\(child.name) – this week")) {
                                Label("Share This Week", systemImage: "calendar")
                            }
                            ShareLink(item: export(child: child, entries: childEntries, label: "all"),
                                      preview: SharePreview("\(child.name) – all history")) {
                                Label("Share All History", systemImage: "tray.full")
                            }
                        } label: {
                            Label("Share History", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingFilters) {
                HistoryFilterView(filter: $filter)
            }
        }
    }

    private func shiftWeek(_ days: Int) {
        guard let newDay = Calendar.current.date(byAdding: .day, value: days, to: lastDay) else { return }
        let today = Calendar.current.startOfDay(for: .now)
        withAnimation { lastDay = min(newDay, today) }
    }

    private func export(child: Child, entries: [Entry], label: String) -> HistoryExport {
        HistoryExport.make(childName: child.name, entries: entries, label: label, volume: volumeUnit, system: system)
    }
}

struct WeekHeader: View {
    let days: [Date]
    let onPrevious: () -> Void
    let onNext: () -> Void
    let canGoForward: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPrevious) {
                Image(systemName: "chevron.left").frame(width: WeekTimelineView.axisWidth, height: 44)
            }
            .accessibilityLabel("Previous week")
            ForEach(days, id: \.self) { day in
                let isToday = Calendar.current.isDateInToday(day)
                VStack(spacing: 2) {
                    Text(day, format: .dateTime.weekday(.abbreviated))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(day, format: .dateTime.day())
                        .font(.callout.weight(isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? .white : .primary)
                        .frame(width: 30, height: 30)
                        .background(isToday ? Color.accentColor : Color.clear, in: Circle())
                }
                .frame(maxWidth: .infinity)
            }
            Button(action: onNext) {
                Image(systemName: "chevron.right").frame(width: 28, height: 44)
            }
            .disabled(!canGoForward)
            .accessibilityLabel("Next week")
        }
        .padding(.vertical, 6)
        .overlay(alignment: .topLeading) {
            if let first = days.first {
                Text(first, format: .dateTime.month(.abbreviated))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 8)
            }
        }
    }
}

struct CategoryLegend: View {
    let categories: [ActivityCategory]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(categories) { category in
                    HStack(spacing: 5) {
                        Circle().fill(category.color).frame(width: 8, height: 8)
                        Text(category.title).font(.caption)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }
}
