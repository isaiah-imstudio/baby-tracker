import SwiftUI
import SwiftData

/// Multi-select list of foods, with recent foods first and custom food entry.
/// Foods the child has eaten before are marked with a green seal; new ones say "New".
struct FoodPickerView: View {
    @Binding var selected: [String]
    let eatenBefore: Set<String>

    @Environment(\.modelContext) private var context
    @Query(sort: \Food.name) private var allFoods: [Food]
    @State private var search = ""

    /// One food per name; iCloud sync can bring in duplicates seeded on other devices.
    private var foods: [Food] {
        var seen = Set<String>()
        return allFoods.filter { seen.insert($0.name.lowercased()).inserted }
    }
    @State private var showingAddFood = false

    private var filtered: [Food] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return foods }
        return foods.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var recent: [Food] {
        Array(
            foods.filter { $0.lastUsedAt != nil }
                .sorted { ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast) }
                .prefix(8)
        )
    }

    var body: some View {
        List {
            Section {
                Button("Add Custom Food", systemImage: "plus") { showingAddFood = true }
            }
            if search.isEmpty && !recent.isEmpty {
                Section("Recent") {
                    ForEach(recent) { row($0) }
                }
            }
            ForEach(FoodGroup.allCases) { group in
                let items = filtered.filter { $0.group == group }
                if !items.isEmpty {
                    Section(group.title) {
                        ForEach(items) { food in
                            row(food)
                                .swipeActions {
                                    if food.isCustom {
                                        Button("Delete", role: .destructive) { context.delete(food) }
                                    }
                                }
                        }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Search foods")
        .navigationTitle("Foods")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .status) {
                Label("Eaten before", systemImage: "checkmark.seal.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showingAddFood) {
            AddFoodView(initialName: search) { name in
                if !selected.contains(name) { selected.append(name) }
            }
        }
    }

    private func row(_ food: Food) -> some View {
        let isSelected = selected.contains(food.name)
        return Button {
            if isSelected {
                selected.removeAll { $0 == food.name }
            } else {
                selected.append(food.name)
            }
        } label: {
            HStack(spacing: 12) {
                CategoryIcon(systemImage: food.group.systemImage, color: food.group.color, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(food.name).foregroundStyle(.primary)
                        if eatenBefore.contains(food.name) {
                            Image(systemName: "checkmark.seal.fill")
                                .imageScale(.small)
                                .foregroundStyle(.green)
                                .accessibilityLabel("Eaten before")
                        }
                    }
                    Text(food.group.title).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct AddFoodView: View {
    var initialName = ""
    var onAdd: (String) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var foods: [Food]
    @State private var name = ""
    @State private var group: FoodGroup = .vegetable

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Food name", text: $name)
                Picker("Food Group", selection: $group) {
                    ForEach(FoodGroup.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                }
            }
            .navigationTitle("Add Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let existing = foods.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                            onAdd(existing.name)
                        } else {
                            context.insert(Food(name: trimmed, group: group, isCustom: true))
                            onAdd(trimmed)
                        }
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
            .onAppear { name = initialName }
        }
        .presentationDetents([.medium])
    }
}
