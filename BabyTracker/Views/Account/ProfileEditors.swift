import SwiftUI
import SwiftData
import PhotosUI

/// Add a new child (presented in a sheet) or edit an existing one (pushed).
struct ChildEditorView: View {
    let child: Child?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SelectedChild.storageKey) private var selectedChildID = ""

    @State private var name = ""
    @State private var birthdate = Date.now
    @State private var sex: Sex = .unspecified
    @State private var bornEarly = false
    @State private var dueDate = Date.now
    @State private var photoData: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var loaded = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        VStack(spacing: 6) {
                            avatar
                            Text(photoData == nil ? "Add Photo" : "Change Photo").font(.footnote)
                        }
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
            Section {
                TextField("Name", text: $name)
                    .textContentType(.givenName)
                DatePicker("Birthdate", selection: $birthdate, in: ...Date.now, displayedComponents: .date)
                Picker("Sex", selection: $sex) {
                    ForEach(Sex.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if child != nil {
                    LabeledContent("Age", value: Child.ageDescription(birthdate: birthdate))
                }
            }
            Section {
                Toggle("Born Early", isOn: $bornEarly.animation())
                if bornEarly {
                    DatePicker("Due Date", selection: $dueDate, displayedComponents: .date)
                    if dueDate > birthdate {
                        LabeledContent("Adjusted Age", value: Child.ageDescription(birthdate: dueDate))
                    }
                }
            } footer: {
                if bornEarly {
                    Text("Adjusted age counts from the due date and is shown next to the actual age.")
                }
            }
        }
        .navigationTitle(child == nil ? "Add Child" : "Edit Child")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if child == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(child == nil ? "Add" : "Save") { save() }
                    .disabled(trimmedName.isEmpty)
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    photoData = ImageResizer.jpeg(from: data, maxDimension: 600)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            if let child {
                name = child.name
                birthdate = child.birthdate
                photoData = child.photoData
                sex = child.sex
                if let due = child.dueDate {
                    bornEarly = true
                    dueDate = due
                }
            }
            loaded = true
        }
    }

    @ViewBuilder
    private var avatar: some View {
        if let photoData, let image = UIImage(data: photoData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 88, height: 88)
                .clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 88))
                .foregroundStyle(.secondary)
        }
    }

    private func save() {
        if let child {
            child.name = trimmedName
            child.birthdate = birthdate
            child.photoData = photoData
            child.sex = sex
            child.dueDate = bornEarly ? dueDate : nil
            child.modifiedAt = .now
        } else {
            let newChild = Child(name: trimmedName, birthdate: birthdate, photoData: photoData)
            newChild.sex = sex
            newChild.dueDate = bornEarly ? dueDate : nil
            context.insert(newChild)
            selectedChildID = newChild.uuid.uuidString
        }
        try? context.save()
        dismiss()
    }
}

struct CaregiverEditorView: View {
    let caregiver: Caregiver?
    var makesCurrentUser = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CurrentCaregiver.storageKey) private var currentCaregiverID = ""

    @State private var name = ""
    @State private var relationship = ""
    @State private var loaded = false

    private static let relationships = ["Parent", "Grandparent", "Nanny", "Babysitter", "Relative", "Friend"]
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .textContentType(.name)
                HStack {
                    TextField("Relationship", text: $relationship)
                    Menu {
                        ForEach(Self.relationships, id: \.self) { r in
                            Button(r) { relationship = r }
                        }
                    } label: {
                        Image(systemName: "list.bullet.circle").imageScale(.large)
                    }
                    .accessibilityLabel("Relationship suggestions")
                }
            }
            if let caregiver {
                Section {
                    Button("Delete Caregiver", role: .destructive) {
                        if caregiver.uuid.uuidString == currentCaregiverID { CurrentCaregiver.clear() }
                        context.delete(caregiver)
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(caregiver == nil ? (makesCurrentUser ? "Your Profile" : "Add Caregiver") : (caregiver?.uuid.uuidString == currentCaregiverID ? "Your Profile" : "Edit Caregiver"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if caregiver == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(caregiver == nil ? "Add" : "Save") { save() }
                    .disabled(trimmedName.isEmpty)
            }
        }
        .onAppear {
            guard !loaded else { return }
            if let caregiver {
                name = caregiver.name
                relationship = caregiver.relationship
            }
            loaded = true
        }
    }

    private func save() {
        let relationshipValue = relationship.trimmingCharacters(in: .whitespaces)
        if let caregiver {
            caregiver.name = trimmedName
            caregiver.relationship = relationshipValue
            caregiver.modifiedAt = .now
        } else {
            let newCaregiver = Caregiver(name: trimmedName, relationship: relationshipValue)
            context.insert(newCaregiver)
            if makesCurrentUser { CurrentCaregiver.set(newCaregiver) }
        }
        try? context.save()
        dismiss()
    }
}
