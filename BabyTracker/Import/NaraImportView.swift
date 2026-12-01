import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct NaraImportView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Child.createdAt) private var children: [Child]
    @AppStorage(SelectedChild.storageKey) private var selectedChildID = ""

    @State private var showingFilePicker = false
    @State private var file: NaraFile?
    @State private var errorMessage: String?
    @State private var targetChildID = "new"
    @State private var isWorking = false
    @State private var importResult: NaraImporter.Result?

    var body: some View {
        Form {
            Section {
                Text("In Nara Baby, go to **Account → Family**, tap your child, then **Export Data**. Save the file to Files, then choose it here.")
                Button("Choose Nara Export File", systemImage: "doc.badge.plus") { showingFilePicker = true }
                    .disabled(isWorking)
            } footer: {
                Text("Entries you've already imported are skipped, so you can import a newer export later without duplicates.")
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            if let file {
                Section("In This File") {
                    LabeledContent("Child", value: file.childName ?? "Unknown")
                    if let birthdate = file.birthdate {
                        LabeledContent("Birthdate", value: birthdate.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let range = file.dateRange {
                        LabeledContent("Dates", value: "\(Fmt.shortDate(range.lowerBound)) – \(Fmt.shortDate(range.upperBound))")
                    }
                    ForEach(file.counts) { item in
                        LabeledContent(item.type, value: "\(item.count)")
                    }
                }

                Section("Import Into") {
                    Picker("Child", selection: $targetChildID) {
                        ForEach(children) { child in
                            Text(child.name).tag(child.uuid.uuidString)
                        }
                        Text("New Child: \(file.childName ?? "Baby")").tag("new")
                    }
                }

                Section {
                    Button {
                        runImport(file)
                    } label: {
                        HStack {
                            Text("Import \(file.records.count) Entries")
                            Spacer()
                            if isWorking { ProgressView() }
                        }
                    }
                    .disabled(isWorking)
                }
            }

            if let importResult {
                Section("Import Complete") {
                    LabeledContent("Imported", value: "\(importResult.imported)")
                    if importResult.alreadyImported > 0 {
                        LabeledContent("Already Imported", value: "\(importResult.alreadyImported)")
                    }
                    let skipped = importResult.skippedByType
                        .sorted { $0.key < $1.key }
                        .map { NaraFile.TypeCount(type: $0.key, count: $0.value) }
                    ForEach(skipped) { item in
                        LabeledContent("Skipped \(item.type)", value: "\(item.count)")
                    }
                }
            }
        }
        .navigationTitle("Import from Nara")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showingFilePicker,
                      allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { result in
            load(result)
        }
    }

    private func load(_ result: Result<URL, Error>) {
        importResult = nil
        switch result {
        case .success(let url):
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            do {
                let parsed = try NaraFile.parse(data: try Data(contentsOf: url))
                file = parsed
                errorMessage = nil
                let name = parsed.childName ?? ""
                targetChildID = children.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.uuid.uuidString
                    ?? (children.count == 1 && name.isEmpty ? children[0].uuid.uuidString : "new")
            } catch {
                file = nil
                errorMessage = error.localizedDescription
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func runImport(_ file: NaraFile) {
        isWorking = true
        Task { @MainActor in
            await Task.yield()
            do {
                let child: Child
                if let existing = children.first(where: { $0.uuid.uuidString == targetChildID }) {
                    child = existing
                } else {
                    child = Child(name: file.childName ?? "Baby", birthdate: file.birthdate ?? file.dateRange?.lowerBound ?? .now)
                    child.sex = file.sex
                    child.dueDate = file.dueDate
                    context.insert(child)
                }
                importResult = try NaraImporter.run(file, into: child, context: context)
                selectedChildID = child.uuid.uuidString
                targetChildID = child.uuid.uuidString
                errorMessage = nil
            } catch {
                errorMessage = "Import failed: \(error.localizedDescription)"
            }
            isWorking = false
        }
    }
}
