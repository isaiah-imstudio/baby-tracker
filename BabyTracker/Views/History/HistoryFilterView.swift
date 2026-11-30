import SwiftUI

struct HistoryFilterView: View {
    @Binding var filter: HistoryFilter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Only Entries with Notes", isOn: $filter.notesOnly)
                    Toggle("Only Entries with Photos", isOn: $filter.photosOnly)
                }
                Section("Activities") {
                    ForEach(ActivityCategory.allCases) { category in
                        Button {
                            if filter.categories.contains(category) {
                                filter.categories.remove(category)
                            } else {
                                filter.categories.insert(category)
                            }
                        } label: {
                            HStack {
                                Label {
                                    Text(category.title).foregroundStyle(.primary)
                                } icon: {
                                    CategoryIcon(systemImage: category.systemImage, color: category.color, size: 28)
                                }
                                Spacer()
                                if filter.categories.contains(category) {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
                if filter.activeCount > 0 {
                    Section {
                        Button("Reset Filters") { filter = HistoryFilter() }
                    }
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
