import SwiftUI
import SwiftData

struct AccountView: View {
    @Query(sort: \Child.createdAt) private var children: [Child]
    @Query(sort: \Caregiver.createdAt) private var caregivers: [Caregiver]
    @AppStorage("volumeUnit") private var volumeUnit: VolumeUnit = .localeDefault
    @AppStorage("measurementSystem") private var system: MeasureSystem = .localeDefault
    @AppStorage(CurrentCaregiver.storageKey) private var currentCaregiverID = ""

    private var me: Caregiver? { caregivers.first { $0.uuid.uuidString == currentCaregiverID } }

    var body: some View {
        NavigationStack {
            List {
                if let me {
                    Section {
                        NavigationLink {
                            CaregiverEditorView(caregiver: me)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "person.crop.circle.fill")
                                    .font(.system(size: 44))
                                    .foregroundStyle(.tint)
                                VStack(alignment: .leading) {
                                    Text(me.name).font(.headline)
                                    Text("Your Profile").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section {
                    NavigationLink {
                        FamilyView()
                    } label: {
                        LabeledContent {
                            Text(familySummary)
                        } label: {
                            Label("Family", systemImage: "person.3.fill")
                        }
                    }
                }

                Section("Units") {
                    Picker("Volume", selection: $volumeUnit) {
                        ForEach(VolumeUnit.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Weight & Length", selection: $system) {
                        ForEach(MeasureSystem.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section {
                    Label("Synced with iCloud", systemImage: "icloud")
                    NavigationLink {
                        NaraImportView()
                    } label: {
                        Label("Import from Nara Baby", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Entries sync to your other devices through iCloud. Sharing with other caregivers' iCloud accounts is coming next.")
                }

                Section {
                    LabeledContent("Version", value: appVersion)
                }
            }
            .navigationTitle("Account")
        }
    }

    private var familySummary: String {
        let c = children.count, g = caregivers.count
        return "\(c) \(c == 1 ? "child" : "children"), \(g) \(g == 1 ? "caregiver" : "caregivers")"
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

struct FamilyView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Child.createdAt) private var children: [Child]
    @Query(sort: \Caregiver.createdAt) private var caregivers: [Caregiver]
    @State private var showingAddChild = false
    @State private var showingAddCaregiver = false
    @State private var childToDelete: Child?
    @AppStorage(CurrentCaregiver.storageKey) private var currentCaregiverID = ""

    var body: some View {
        List {
            Section("Children") {
                ForEach(children) { child in
                    NavigationLink {
                        ChildEditorView(child: child)
                    } label: {
                        HStack(spacing: 12) {
                            ChildAvatar(child: child, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(child.name)
                                Text("Age \(child.ageDescription())")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { childToDelete = child }
                    }
                }
                Button("Add Child", systemImage: "plus") { showingAddChild = true }
            }

            Section {
                ForEach(caregivers) { caregiver in
                    NavigationLink {
                        CaregiverEditorView(caregiver: caregiver)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(caregiver.name)
                            if caregiver.uuid.uuidString == currentCaregiverID {
                                Text("Your Profile").font(.subheadline).foregroundStyle(.secondary)
                            } else if !caregiver.relationship.isEmpty {
                                Text(caregiver.relationship).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions {
                        if caregiver.uuid.uuidString != currentCaregiverID {
                            Button("Delete", role: .destructive) { context.delete(caregiver) }
                        }
                    }
                }
                Button("Add Caregiver", systemImage: "plus") { showingAddCaregiver = true }
            } header: {
                Text("Caregivers")
            } footer: {
                Text("Caregivers are listed for reference for now. Logging from their own phones will come with iCloud sharing.")
            }
        }
        .navigationTitle("Family")
        .sheet(isPresented: $showingAddChild) {
            NavigationStack { ChildEditorView(child: nil) }
        }
        .sheet(isPresented: $showingAddCaregiver) {
            NavigationStack { CaregiverEditorView(caregiver: nil) }
        }
        .confirmationDialog(
            "Delete \(childToDelete?.name ?? "child")?",
            isPresented: Binding(get: { childToDelete != nil }, set: { if !$0 { childToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Child and All Entries", role: .destructive) {
                if let childToDelete { context.delete(childToDelete) }
                childToDelete = nil
            }
        } message: {
            Text("This permanently removes every entry logged for this child.")
        }
    }
}
