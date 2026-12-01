import SwiftUI
import SwiftData
import CloudKit

struct AccountView: View {
    @Environment(FamilySync.self) private var familySync
    @Query(sort: \Child.createdAt) private var children: [Child]
    @Query(sort: \Caregiver.createdAt) private var caregivers: [Caregiver]
    @AppStorage("volumeUnit") private var volumeUnit: VolumeUnit = .localeDefault
    @AppStorage("measurementSystem") private var system: MeasureSystem = .localeDefault
    @AppStorage(CurrentCaregiver.storageKey) private var currentCaregiverID = ""
    @State private var addingProfile = false

    private var me: Caregiver? { caregivers.first { $0.uuid.uuidString == currentCaregiverID } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let me {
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
                    } else {
                        Button("Add Your Name", systemImage: "person.crop.circle.badge.plus") { addingProfile = true }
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

                Section("iCloud") {
                    SyncStatusRow()
                    Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                        if familySync.isStarted {
                            Task { await familySync.fetchNow() }
                        } else {
                            familySync.start()
                        }
                    }
                    .disabled(!familySync.accountAvailable)
                }

                Section("Data") {
                    NavigationLink {
                        NaraImportView()
                    } label: {
                        Label("Import from Nara Baby", systemImage: "square.and.arrow.down")
                    }
                }

                Section {
                    LabeledContent("Version", value: appVersion)
                }
            }
            .navigationTitle("Account")
            .sheet(isPresented: $addingProfile) {
                NavigationStack { CaregiverEditorView(caregiver: nil, makesCurrentUser: true) }
            }
        }
    }

    private var familySummary: String {
        let c = children.count
        let people = familySync.isSharing ? familySync.participants.count : max(caregivers.count, 1)
        return "\(c) \(c == 1 ? "child" : "children"), \(people) \(people == 1 ? "caregiver" : "caregivers")"
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

struct SyncStatusRow: View {
    @Environment(FamilySync.self) private var familySync

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if !familySync.accountAvailable {
                Label("Sign in to iCloud in Settings to sync", systemImage: "icloud.slash")
                    .foregroundStyle(.secondary)
            } else if let error = familySync.lastError {
                Label(error, systemImage: "exclamationmark.icloud")
                    .foregroundStyle(.orange)
            } else if let last = familySync.lastSync {
                Label("Synced \(Fmt.ago(last, now: context.date).lowercased())", systemImage: "checkmark.icloud")
            } else {
                Label("Syncing…", systemImage: "icloud")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct FamilyView: View {
    @Environment(\.modelContext) private var context
    @Environment(FamilySync.self) private var familySync
    @Query(sort: \Child.createdAt) private var children: [Child]
    @Query(sort: \Caregiver.createdAt) private var caregivers: [Caregiver]
    @AppStorage(CurrentCaregiver.storageKey) private var currentCaregiverID = ""
    @State private var showingAddChild = false
    @State private var childToDelete: Child?
    @State private var confirmingLeave = false

    private var shareTitle: String {
        let names = children.map(\.name).filter { !$0.isEmpty }
        return names.isEmpty ? "Baby Tracker" : names.joined(separator: " & ") + " – Baby Tracker"
    }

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

            Section("Caregivers") {
                if familySync.isSharing {
                    ForEach(familySync.participants, id: \.self) { participant in
                        ParticipantRow(participant: participant, caregivers: caregivers)
                    }
                } else {
                    ForEach(caregivers) { caregiver in
                        caregiverRow(caregiver)
                            .swipeActions {
                                Button("Delete", role: .destructive) {
                                    if caregiver.uuid.uuidString == currentCaregiverID { CurrentCaregiver.clear() }
                                    context.delete(caregiver)
                                    try? context.save()
                                }
                            }
                    }
                }

                switch familySync.role {
                case .owner:
                    Button(familySync.isSharing ? "Invite or Remove Caregivers" : "Invite Caregiver",
                           systemImage: "person.badge.plus") {
                        invite()
                    }
                    .disabled(familySync.isBusy || !familySync.accountAvailable)
                case .participant:
                    Button("Leave Family", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmingLeave = true
                    }
                    .disabled(familySync.isBusy)
                }
            }

            if let error = familySync.lastError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle("Family")
        .overlay {
            if familySync.isBusy { ProgressView() }
        }
        .refreshable { await familySync.refreshShare() }
        .sheet(isPresented: $showingAddChild) {
            NavigationStack { ChildEditorView(child: nil) }
        }
        .confirmationDialog(
            "Delete \(childToDelete?.name ?? "child")?",
            isPresented: Binding(get: { childToDelete != nil }, set: { if !$0 { childToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Child and All Entries", role: .destructive) {
                if let childToDelete { context.delete(childToDelete) }
                try? context.save()
                childToDelete = nil
            }
        } message: {
            Text("This permanently removes every entry logged for this child, for everyone in the family.")
        }
        .confirmationDialog("Leave this family?", isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button("Leave Family", role: .destructive) {
                Task { await familySync.leaveOrStopSharing() }
            }
        } message: {
            Text("The family's entries will be removed from this phone. You can rejoin with a new invitation.")
        }
    }

    private func caregiverRow(_ caregiver: Caregiver) -> some View {
        NavigationLink {
            CaregiverEditorView(caregiver: caregiver)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(caregiver.name)
                if caregiver.uuid.uuidString == currentCaregiverID {
                    Text("You").font(.subheadline).foregroundStyle(.secondary)
                } else if !caregiver.relationship.isEmpty {
                    Text(caregiver.relationship).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func invite() {
        Task {
            do {
                let share = try await familySync.prepareShare(title: shareTitle)
                SharingPresenter.present(share: share, sync: familySync, title: shareTitle)
            } catch {
                familySync.report(error)
            }
        }
    }
}

private struct ParticipantRow: View {
    let participant: CKShare.Participant
    let caregivers: [Caregiver]

    private var name: String {
        if let components = participant.userIdentity.nameComponents {
            let formatted = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
            if !formatted.isEmpty { return formatted }
        }
        if let recordName = participant.userIdentity.userRecordID?.recordName,
           let caregiver = caregivers.first(where: { $0.cloudUserID == recordName }) {
            return caregiver.name
        }
        return participant.userIdentity.lookupInfo?.emailAddress
            ?? participant.userIdentity.lookupInfo?.phoneNumber
            ?? "Invited caregiver"
    }

    private var isActive: Bool {
        participant.role == .owner || participant.acceptanceStatus == .accepted
    }

    private var status: String {
        if participant.role == .owner { return "Organizer" }
        switch participant.acceptanceStatus {
        case .accepted: return participant.permission == .readOnly ? "Can view" : "Can view and log"
        case .pending: return "Invitation sent"
        default: return "Invited"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.fill")
                .font(.title2)
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(status).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
