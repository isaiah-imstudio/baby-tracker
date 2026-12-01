import Foundation
import CloudKit
import SwiftData

/// Converts between SwiftData models and CloudKit records.
@MainActor
enum RecordMapper {

    // MARK: Lookup

    static func entry(_ uuid: UUID, in context: ModelContext) -> Entry? {
        var descriptor = FetchDescriptor<Entry>(predicate: #Predicate<Entry> { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func child(_ uuid: UUID, in context: ModelContext) -> Child? {
        var descriptor = FetchDescriptor<Child>(predicate: #Predicate<Child> { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func caregiver(_ uuid: UUID, in context: ModelContext) -> Caregiver? {
        var descriptor = FetchDescriptor<Caregiver>(predicate: #Predicate<Caregiver> { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func food(_ uuid: UUID, in context: ModelContext) -> Food? {
        var descriptor = FetchDescriptor<Food>(predicate: #Predicate<Food> { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: System fields

    static func encodeSystemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    static func decodeRecord(from systemFields: Data?) -> CKRecord? {
        guard let systemFields,
              let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: systemFields) else { return nil }
        unarchiver.requiresSecureCoding = true
        let record = CKRecord(coder: unarchiver)
        unarchiver.finishDecoding()
        return record
    }

    private static func baseRecord(id: CKRecord.ID, type: SyncRecordType, systemFields: Data?) -> CKRecord {
        if let record = decodeRecord(from: systemFields), record.recordID == id {
            return record
        }
        return CKRecord(recordType: type.rawValue, recordID: id)
    }

    static func storeSystemFields(of record: CKRecord, in context: ModelContext) {
        guard case let (type, uuid)? = FamilySync.parse(record.recordID) else { return }
        let data = encodeSystemFields(of: record)
        switch type {
        case .entry: entry(uuid, in: context)?.ckSystemFields = data
        case .child: child(uuid, in: context)?.ckSystemFields = data
        case .caregiver: caregiver(uuid, in: context)?.ckSystemFields = data
        case .food: food(uuid, in: context)?.ckSystemFields = data
        }
    }

    static func clearSystemFields(for id: CKRecord.ID, in context: ModelContext) {
        guard case let (type, uuid)? = FamilySync.parse(id) else { return }
        switch type {
        case .entry: entry(uuid, in: context)?.ckSystemFields = nil
        case .child: child(uuid, in: context)?.ckSystemFields = nil
        case .caregiver: caregiver(uuid, in: context)?.ckSystemFields = nil
        case .food: food(uuid, in: context)?.ckSystemFields = nil
        }
    }

    /// Whether our copy was edited after the server's copy.
    static func localIsNewer(than server: CKRecord, in context: ModelContext) -> Bool {
        guard case let (type, uuid)? = FamilySync.parse(server.recordID) else { return false }
        let serverDate = server["modifiedAt"] as? Date ?? .distantPast
        let localDate: Date? = switch type {
        case .entry: entry(uuid, in: context)?.modifiedAt
        case .child: child(uuid, in: context)?.modifiedAt
        case .caregiver: caregiver(uuid, in: context)?.modifiedAt
        case .food: food(uuid, in: context)?.modifiedAt
        }
        return (localDate ?? .distantPast) > serverDate
    }

    // MARK: Model → record

    static func makeRecord(for id: CKRecord.ID, in context: ModelContext) -> CKRecord? {
        guard case let (type, uuid)? = FamilySync.parse(id) else { return nil }
        switch type {
        case .entry:
            guard let model = entry(uuid, in: context) else { return nil }
            let record = baseRecord(id: id, type: type, systemFields: model.ckSystemFields)
            fill(record, from: model)
            return record
        case .child:
            guard let model = child(uuid, in: context) else { return nil }
            let record = baseRecord(id: id, type: type, systemFields: model.ckSystemFields)
            record["name"] = model.name
            record["birthdate"] = model.birthdate
            record["dueDate"] = model.dueDate
            record["sex"] = model.sexRaw
            record["createdAt"] = model.createdAt
            record["modifiedAt"] = model.modifiedAt
            record["photo"] = asset(for: model.photoData, name: "child-\(uuid.uuidString)")
            return record
        case .caregiver:
            guard let model = caregiver(uuid, in: context) else { return nil }
            let record = baseRecord(id: id, type: type, systemFields: model.ckSystemFields)
            record["name"] = model.name
            record["relationship"] = model.relationship
            record["email"] = model.email
            record["cloudUserID"] = model.cloudUserID
            record["createdAt"] = model.createdAt
            record["modifiedAt"] = model.modifiedAt
            return record
        case .food:
            guard let model = food(uuid, in: context), model.isCustom else { return nil }
            let record = baseRecord(id: id, type: type, systemFields: model.ckSystemFields)
            record["name"] = model.name
            record["group"] = model.groupRaw
            record["lastUsedAt"] = model.lastUsedAt
            record["modifiedAt"] = model.modifiedAt
            return record
        }
    }

    private static func fill(_ record: CKRecord, from e: Entry) {
        record["kind"] = e.kindRaw
        record["start"] = e.start
        record["end"] = e.end
        record["notes"] = e.notes
        record["createdAt"] = e.createdAt
        record["modifiedAt"] = e.modifiedAt
        record["loggedBy"] = e.loggedBy
        record["importKey"] = e.importKey
        record["childID"] = e.child?.uuid.uuidString ?? e.childID
        record["leftSeconds"] = e.leftSeconds
        record["rightSeconds"] = e.rightSeconds
        record["activeSide"] = e.activeSideRaw
        record["activeSince"] = e.activeSince
        record["beginSide"] = e.beginSideRaw
        record["lastSide"] = e.lastSideRaw
        record["milkType"] = e.milkTypeRaw
        record["amountML"] = e.amountML
        record["formulaML"] = e.formulaML
        record["meal"] = e.mealRaw
        record["foods"] = e.foods.isEmpty ? nil : e.foods
        record["leftML"] = e.leftML
        record["rightML"] = e.rightML
        record["diaper"] = e.diaperRaw
        record["diaperColors"] = e.diaperColors.isEmpty ? nil : e.diaperColors
        record["diaperTextures"] = e.diaperTextures.isEmpty ? nil : e.diaperTextures
        record["diaperFlags"] = e.diaperFlags.isEmpty ? nil : e.diaperFlags
        record["title"] = e.title
        record["value"] = e.value
        record["detail"] = e.detail
        record["photo"] = asset(for: e.photoData, name: "entry-\(e.uuid.uuidString)")
    }

    private static func asset(for data: Data?, name: String) -> CKAsset? {
        guard let data else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).jpg")
        do {
            try data.write(to: url, options: .atomic)
            return CKAsset(fileURL: url)
        } catch {
            return nil
        }
    }

    private static func data(from asset: Any?) -> Data? {
        guard let url = (asset as? CKAsset)?.fileURL else { return nil }
        return try? Data(contentsOf: url)
    }

    // MARK: Record → model

    static func apply(_ record: CKRecord, in context: ModelContext) {
        guard case let (type, uuid)? = FamilySync.parse(record.recordID) else { return }
        let systemFields = encodeSystemFields(of: record)

        switch type {
        case .entry:
            let model: Entry
            if let existing = entry(uuid, in: context) {
                model = existing
            } else {
                model = Entry(kind: .diaper)
                model.uuid = uuid
                context.insert(model)
            }
            update(model, from: record)
            model.ckSystemFields = systemFields

        case .child:
            let model: Child
            if let existing = child(uuid, in: context) {
                model = existing
            } else {
                model = Child(name: "", birthdate: .now)
                model.uuid = uuid
                context.insert(model)
            }
            model.name = record["name"] as? String ?? ""
            model.birthdate = record["birthdate"] as? Date ?? model.birthdate
            model.dueDate = record["dueDate"] as? Date
            model.sexRaw = record["sex"] as? String ?? ""
            model.createdAt = record["createdAt"] as? Date ?? model.createdAt
            model.modifiedAt = record["modifiedAt"] as? Date ?? .now
            model.photoData = data(from: record["photo"])
            model.ckSystemFields = systemFields

        case .caregiver:
            let model: Caregiver
            if let existing = caregiver(uuid, in: context) {
                model = existing
            } else {
                model = Caregiver(name: "")
                model.uuid = uuid
                context.insert(model)
            }
            model.name = record["name"] as? String ?? ""
            model.relationship = record["relationship"] as? String ?? ""
            model.email = record["email"] as? String ?? ""
            model.cloudUserID = record["cloudUserID"] as? String ?? ""
            model.createdAt = record["createdAt"] as? Date ?? model.createdAt
            model.modifiedAt = record["modifiedAt"] as? Date ?? .now
            model.ckSystemFields = systemFields

        case .food:
            let name = record["name"] as? String ?? ""
            let model: Food
            if let existing = food(uuid, in: context) {
                model = existing
            } else if let sameName = try? context.fetch(FetchDescriptor<Food>()).first(where: {
                $0.name.caseInsensitiveCompare(name) == .orderedSame
            }) {
                // A built-in food with the same name exists here; keep one.
                model = sameName
                model.uuid = uuid
                model.isCustom = true
            } else {
                model = Food(name: name, group: .other, isCustom: true)
                model.uuid = uuid
                context.insert(model)
            }
            model.name = name
            model.groupRaw = record["group"] as? String ?? FoodGroup.other.rawValue
            model.lastUsedAt = record["lastUsedAt"] as? Date
            model.modifiedAt = record["modifiedAt"] as? Date ?? .now
            model.ckSystemFields = systemFields
        }
    }

    private static func update(_ e: Entry, from r: CKRecord) {
        e.kindRaw = r["kind"] as? String ?? EntryKind.diaper.rawValue
        e.start = r["start"] as? Date ?? e.start
        e.end = r["end"] as? Date
        e.notes = r["notes"] as? String ?? ""
        e.createdAt = r["createdAt"] as? Date ?? e.createdAt
        e.modifiedAt = r["modifiedAt"] as? Date ?? .now
        e.loggedBy = r["loggedBy"] as? String ?? ""
        e.importKey = r["importKey"] as? String ?? ""
        e.childID = r["childID"] as? String ?? ""
        e.leftSeconds = r["leftSeconds"] as? Double ?? 0
        e.rightSeconds = r["rightSeconds"] as? Double ?? 0
        e.activeSideRaw = r["activeSide"] as? String
        e.activeSince = r["activeSince"] as? Date
        e.beginSideRaw = r["beginSide"] as? String
        e.lastSideRaw = r["lastSide"] as? String
        e.milkTypeRaw = r["milkType"] as? String
        e.amountML = r["amountML"] as? Double
        e.formulaML = r["formulaML"] as? Double
        e.mealRaw = r["meal"] as? String
        e.foods = r["foods"] as? [String] ?? []
        e.leftML = r["leftML"] as? Double
        e.rightML = r["rightML"] as? Double
        e.diaperRaw = r["diaper"] as? String
        e.diaperColors = r["diaperColors"] as? [String] ?? []
        e.diaperTextures = r["diaperTextures"] as? [String] ?? []
        e.diaperFlags = r["diaperFlags"] as? [String] ?? []
        e.title = r["title"] as? String ?? ""
        e.value = r["value"] as? Double
        e.detail = r["detail"] as? String ?? ""
        e.photoData = data(from: r["photo"])

        if let childUUID = UUID(uuidString: e.childID) {
            if e.child?.uuid != childUUID, let context = e.modelContext {
                e.child = child(childUUID, in: context)
            }
        } else {
            e.child = nil
        }
    }

    static func deleteLocal(_ id: CKRecord.ID, in context: ModelContext) {
        guard case let (type, uuid)? = FamilySync.parse(id) else { return }
        switch type {
        case .entry: if let m = entry(uuid, in: context) { context.delete(m) }
        case .child: if let m = child(uuid, in: context) { context.delete(m) }
        case .caregiver: if let m = caregiver(uuid, in: context) { context.delete(m) }
        case .food: if let m = food(uuid, in: context) { context.delete(m) }
        }
    }

    /// Entries can arrive before their child; connect them once the child exists.
    static func linkOrphanEntries(in context: ModelContext) {
        let orphans = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate<Entry> { $0.child == nil && $0.childID != "" }))) ?? []
        guard !orphans.isEmpty else { return }
        let children = (try? context.fetch(FetchDescriptor<Child>())) ?? []
        let byID = Dictionary(children.map { ($0.uuid.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in orphans {
            if let child = byID[entry.childID] { entry.child = child }
        }
    }
}
