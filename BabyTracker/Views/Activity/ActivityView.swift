import SwiftUI
import SwiftData

struct ActivityView: View {
    @Environment(ActivityPreferencesStore.self) private var preferences
    @Query(sort: \Child.createdAt) private var children: [Child]
    @Query(sort: \Entry.start, order: .reverse) private var allEntries: [Entry]
    @AppStorage(SelectedChild.storageKey) private var selectedChildID = ""

    @State private var editorTarget: EditorTarget?
    @State private var showingEditActivities = false
    @State private var showingAddChild = false
    @State private var expanded: Set<ActivityCategory> = []

    private var child: Child? { SelectedChild.resolve(children, id: selectedChildID) }

    var body: some View {
        NavigationStack {
            Group {
                if let child {
                    content(for: child)
                } else {
                    ContentUnavailableView {
                        Label("No Children Yet", systemImage: "figure.and.child.holdinghands")
                    } description: {
                        Text("Add your child to start tracking feeds, sleep, diapers and more.")
                    } actions: {
                        Button("Add Child") { showingAddChild = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .navigationTitle("Activity")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ChildSwitcher(children: children, selectedID: $selectedChildID)
                }
            }
            .sheet(item: $editorTarget) { target in
                if let child {
                    EntryEditorView(target: target, child: child)
                }
            }
            .sheet(isPresented: $showingEditActivities) {
                EditActivitiesView()
            }
            .sheet(isPresented: $showingAddChild) {
                NavigationStack { ChildEditorView(child: nil) }
            }
        }
    }

    private func content(for child: Child) -> some View {
        let entries = allEntries.filter { $0.child?.uuid == child.uuid }
        return List {
            Section {
                HStack(spacing: 14) {
                    ChildAvatar(child: child, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                            .font(.headline)
                        Text("Age \(child.ageDescription())")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let adjusted = child.adjustedAgeDescription() {
                            Text("Adjusted \(adjusted)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            ForEach(preferences.prefs.visibleCategories) { category in
                CategorySection(
                    category: category,
                    entries: entries.filter { $0.category == category },
                    child: child,
                    isExpanded: Binding(
                        get: { expanded.contains(category) },
                        set: { if $0 { expanded.insert(category) } else { expanded.remove(category) } }
                    ),
                    open: { editorTarget = $0 }
                )
            }

            Section {
                Button("Edit Activities", systemImage: "slider.horizontal.3") {
                    showingEditActivities = true
                }
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(child.name)
    }
}
