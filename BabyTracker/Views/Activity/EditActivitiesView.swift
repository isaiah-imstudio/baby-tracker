import SwiftUI

/// Turn activity sections and feeding types on or off, and drag to reorder.
struct EditActivitiesView: View {
    @Environment(ActivityPreferencesStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ActivityPreferences()
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(draft.order) { category in
                        Toggle(isOn: Binding(
                            get: { draft.isEnabled(category) },
                            set: { draft.set(category, enabled: $0) }
                        )) {
                            Label {
                                Text(category.title)
                            } icon: {
                                CategoryIcon(systemImage: category.systemImage, color: category.color, size: 28)
                            }
                        }
                    }
                    .onMove { draft.order.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("Sections")
                } footer: {
                    Text("Drag to change the order on the Activity tab.")
                }

                Section("Feeding Types") {
                    kindToggle(.breastfeed)
                    kindToggle(.bottle)
                    if draft.isEnabled(.bottle) {
                        ForEach(MilkType.allCases) { milk in
                            Toggle(isOn: Binding(
                                get: { draft.isEnabled(milk) },
                                set: { draft.set(milk, enabled: $0) }
                            )) {
                                Text(milk.title).padding(.leading, 20)
                            }
                        }
                    }
                    kindToggle(.solids)
                    kindToggle(.combo)
                }

                Section("Growth") {
                    ForEach(ActivityCategory.growth.kinds) { kindToggle($0) }
                }
                Section("Health") {
                    ForEach(ActivityCategory.health.kinds) { kindToggle($0) }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit Activities")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.prefs = draft
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard !loaded else { return }
                draft = store.prefs
                draft.order = draft.normalizedOrder
                loaded = true
            }
        }
    }

    private func kindToggle(_ kind: EntryKind) -> some View {
        Toggle(kind.title, isOn: Binding(
            get: { draft.isEnabled(kind) },
            set: { draft.set(kind, enabled: $0) }
        ))
    }
}
