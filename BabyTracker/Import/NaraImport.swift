import Foundation
import SwiftData

// Reads the CSV that Nara Baby exports (Account → Family → child → Export Data)
// and turns each row into this app's Entry records.

enum NaraImportError: LocalizedError {
    case notNaraFile

    var errorDescription: String? {
        switch self {
        case .notNaraFile:
            "This doesn't look like a Nara Baby export. Export it from Nara under Account → Family → your child → Export Data."
        }
    }
}

/// Minimal RFC 4180 CSV reader: quoted fields, doubled quotes, newlines inside quotes.
enum CSVReader {
    static func rows(from text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }

        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < scalars.count && scalars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"":
                    inQuotes = true
                case ",":
                    row.append(String(field))
                    field = String.UnicodeScalarView()
                case "\n":
                    row.append(String(field))
                    rows.append(row)
                    row = []
                    field = String.UnicodeScalarView()
                case "\r":
                    break
                default:
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(String(field))
            rows.append(row)
        }
        return rows
    }
}

struct NaraRecord {
    let values: [String: String]

    subscript(_ key: String) -> String {
        values[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var type: String { self["Type"] }

    func number(_ key: String) -> Double? {
        Double(self[key].replacingOccurrences(of: ",", with: "."))
    }

    func epoch(_ key: String) -> Date? {
        number(key).map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    var start: Date? {
        if let date = epoch("Start Date/time (Epoch)") { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = TimeZone(identifier: self["Time Zone"]) ?? .current
        return formatter.date(from: self["Start Date/time"])
    }

    /// A volume converted to mL, or nil when empty.
    func volumeML(_ valueKey: String, unitKey: String) -> Double? {
        guard let value = number(valueKey) else { return nil }
        switch self[unitKey].uppercased() {
        case "FLOZ", "OZ", "FL OZ": return value * VolumeUnit.mlPerOz
        default: return value
        }
    }
}

struct NaraFile {
    struct TypeCount: Identifiable {
        let type: String
        let count: Int
        var id: String { type }
    }

    let records: [NaraRecord]
    let childName: String?
    let birthdate: Date?
    let caregiverNames: [String]

    var counts: [TypeCount] {
        Dictionary(grouping: records, by: \.type)
            .map { TypeCount(type: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }

    var dateRange: ClosedRange<Date>? {
        let dates = records.compactMap(\.start)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        return first...last
    }

    static func parse(data: Data) throws -> NaraFile {
        let rows = CSVReader.rows(from: String(decoding: data, as: UTF8.self))
        guard let header = rows.first,
              header.contains("Type"),
              header.contains("Start Date/time (Epoch)") || header.contains("Start Date/time")
        else { throw NaraImportError.notNaraFile }

        var records: [NaraRecord] = []
        var profileName: String?
        var birthdate: Date?
        var caregivers: [String] = []

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"

        for row in rows.dropFirst() where row.contains(where: { !$0.isEmpty }) {
            var values: [String: String] = [:]
            for (index, key) in header.enumerated() where index < row.count {
                values[key] = row[index]
            }
            let record = NaraRecord(values: values)
            let who = record["Created By Caregiver"]
            if !who.isEmpty && !caregivers.contains(who) { caregivers.append(who) }

            if record.type == "Profile" {
                if record["[Profile] Type"].isEmpty || record["[Profile] Type"].uppercased() == "CHILD" {
                    profileName = record["Profile Name"]
                    birthdate = dayFormatter.date(from: record["[Profile] Birth Date"])
                }
                continue
            }
            records.append(record)
        }

        if profileName == nil || profileName?.isEmpty == true {
            let names = Dictionary(grouping: records.map { $0["Profile Name"] }.filter { !$0.isEmpty }) { $0 }
            profileName = names.max { $0.value.count < $1.value.count }?.key
        }

        return NaraFile(records: records, childName: profileName, birthdate: birthdate, caregiverNames: caregivers)
    }
}

/// Converts one Nara row into zero or more entries (a mixed bottle becomes two).
enum NaraMapper {
    struct Output {
        var entries: [Entry] = []
        /// Foods seen in solids rows, with their group when Nara tagged one.
        var foods: [(name: String, group: FoodGroup?)] = []
    }

    static func map(_ r: NaraRecord) -> Output {
        var out = Output()
        guard let start = r.start else { return out }
        let key = r["_activityKey"].isEmpty ? "nara-\(r.type)-\(start.timeIntervalSince1970)" : r["_activityKey"]

        func make(_ kind: EntryKind, suffix: String = "") -> Entry {
            let entry = Entry(kind: kind, start: start)
            entry.importKey = "nara:" + key + suffix
            entry.notes = r["Note"]
            entry.loggedBy = r["Created By Caregiver"]
            return entry
        }

        switch r.type {
        case "Breastfeed", "Combo Feed":
            let prefix = r.type == "Breastfeed" ? "[Breastfeed]" : "[Combo Feed]"
            let entry = make(r.type == "Breastfeed" ? .breastfeed : .combo)
            entry.leftSeconds = r.number("\(prefix) Left Duration (Seconds)") ?? 0
            entry.rightSeconds = r.number("\(prefix) Right Duration (Seconds)") ?? 0
            entry.lastSideRaw = (side(r["\(prefix) End Side"]) ?? side(r["\(prefix) Begin Side"]))?.rawValue
            entry.end = start.addingTimeInterval(entry.leftSeconds + entry.rightSeconds)
            if r.type == "Combo Feed" {
                let bottle = bottleParts(r, prefix: prefix)
                let total = bottle.reduce(0.0) { $0 + ($1.ml ?? 0) }
                entry.amountML = total > 0 ? total : nil
                entry.milkTypeRaw = (bottle.count == 1 ? bottle[0].type : .formula).rawValue
                entry.detail = r["\(prefix) Formula Name"]
            }
            out.entries.append(entry)

        case "Bottle Feed":
            let parts = bottleParts(r, prefix: "[Bottle Feed]")
            for part in parts {
                let entry = make(.bottle, suffix: parts.count > 1 ? "#\(part.type.rawValue)" : "")
                entry.milkTypeRaw = part.type.rawValue
                entry.amountML = part.ml
                if part.type == .formula { entry.detail = r["[Bottle Feed] Formula Name"] }
                out.entries.append(entry)
            }

        case "Solid Feed":
            let entry = make(.solids)
            entry.mealRaw = (MealType(rawValue: r["[Solid Feed] Meal"].lowercased()) ?? MealType.suggested(for: start)).rawValue
            for line in r["[Solid Feed] Food"].components(separatedBy: .newlines) {
                let food = parseFood(line)
                guard !food.name.isEmpty else { continue }
                entry.foods.append(food.name)
                out.foods.append(food)
            }
            out.entries.append(entry)

        case "Diaper":
            let entry = make(.diaper)
            let type = r["[Diaper] Type"].lowercased()
            let diaper: DiaperType = type.contains("dirty") && type.contains("wet") ? .mixed
                : type.contains("dirty") ? .dirty
                : type.contains("dry") ? .dry : .wet
            entry.diaperRaw = diaper.rawValue
            entry.detail = [r["[Diaper] Dirty Color"], r["[Diaper] Dirty Texture"], r["[Diaper] Detail"]]
                .filter { !$0.isEmpty }
                .map { $0.lowercased().capitalized }
                .joined(separator: " · ")
            out.entries.append(entry)

        case "Sleep":
            let entry = make(.sleep)
            if let end = r.epoch("[Sleep] End Date/time (Epoch)") {
                entry.end = end
            } else if let seconds = r.number("[Sleep] Duration (Seconds)") {
                entry.end = start.addingTimeInterval(seconds)
            } else if Date.now.timeIntervalSince(start) > 24 * 3600 {
                return out // An old sleep with no end can't be placed on the timeline.
            }
            out.entries.append(entry)

        case "Pump":
            let entry = make(.pump)
            entry.end = r.epoch("[Pump] End Date/time (Epoch)")
                ?? r.number("[Pump] Duration (Seconds)").map { start.addingTimeInterval($0) }
            entry.leftML = r.volumeML("[Pump] Left Volume", unitKey: "[Pump] Left Volume Unit")
            entry.rightML = r.volumeML("[Pump] Right Volume", unitKey: "[Pump] Right Volume Unit")
            if entry.leftML == nil && entry.rightML == nil {
                entry.leftML = r.volumeML("[Pump] Total Volume", unitKey: "[Pump] Total Volume Unit")
            }
            out.entries.append(entry)

        case "Growth":
            if let weight = r.number("[Growth] Weight") {
                let entry = make(.weight, suffix: "#weight")
                switch r["[Growth] Weight Unit"].uppercased() {
                case "LB", "LBS": entry.value = weight * 0.45359237
                case "OZ": entry.value = weight * 0.0283495
                case "G": entry.value = weight / 1000
                default: entry.value = weight
                }
                out.entries.append(entry)
            }
            for (column, kind) in [("[Growth] Height", EntryKind.height), ("[Growth] Head Size", EntryKind.headSize)] {
                guard let length = r.number(column) else { continue }
                let entry = make(kind, suffix: "#\(kind.rawValue)")
                switch r["\(column) Unit"].uppercased() {
                case "IN": entry.value = length * 2.54
                case "MM": entry.value = length / 10
                default: entry.value = length
                }
                out.entries.append(entry)
            }

        case "Milestone":
            let entry = make(.milestone)
            entry.title = firstNonEmpty(r["[Milestone] Milestone"], r["Note"], "Milestone")
            out.entries.append(entry)

        case "Baby First":
            let entry = make(.first)
            entry.title = firstNonEmpty(r["[Baby First] Baby First"], r["[Baby First] Name"], r["Note"], "Baby First")
            out.entries.append(entry)

        case "Routine":
            let entry = make(.routine)
            let name = r["[Routine] Routine"]
            if let match = RoutineType.allCases.first(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) {
                entry.title = match.rawValue
            } else {
                entry.title = RoutineType.other.rawValue
                entry.detail = name.isEmpty ? "Routine" : name
            }
            out.entries.append(entry)

        case "Medical":
            let entry = make(.medical)
            let meds = r["[Medical] Medication"].components(separatedBy: .newlines).filter { !$0.isEmpty }
            let parsed = meds.map(parseMedication)
            entry.title = parsed.map(\.name).joined(separator: ", ")
            entry.detail = parsed.compactMap(\.dose).joined(separator: ", ")
            if entry.title.isEmpty {
                entry.title = firstNonEmpty(r["[Medical] Symptom"], r["[Medical] Appointment"], r["[Medical] Vaccine"],
                                            r["[Medical] Temperature"].isEmpty ? "Medical" : "Temperature")
            }
            if let temp = r.number("[Medical] Temperature") {
                entry.value = r["[Medical] Temperature Unit"].uppercased().hasPrefix("F") ? (temp - 32) * 5 / 9 : temp
            }
            out.entries.append(entry)

        case "Vaccine":
            let entry = make(.vaccine)
            entry.title = firstNonEmpty(r["[Vaccine] Vaccine"], r["Note"], "Vaccine")
            out.entries.append(entry)

        default:
            break // Parent-only and unknown types are skipped and counted.
        }
        return out
    }

    private static func side(_ value: String) -> BreastSide? {
        let upper = value.uppercased()
        if upper.hasPrefix("LEFT") { return .left }
        if upper.hasPrefix("RIGHT") { return .right }
        return nil
    }

    private static func bottleParts(_ r: NaraRecord, prefix: String) -> [(type: MilkType, ml: Double?)] {
        let breast = r.volumeML("\(prefix) Breast Milk Volume", unitKey: "\(prefix) Breast Milk Volume Unit")
        let formula = r.volumeML("\(prefix) Formula Volume", unitKey: "\(prefix) Formula Volume Unit")
        let generic = r.volumeML("\(prefix) Volume", unitKey: "\(prefix) Volume Unit")
        let type = r["\(prefix) Type"].lowercased()

        var parts: [(type: MilkType, ml: Double?)] = []
        if breast != nil || (type.contains("breast") && formula == nil) {
            parts.append((type: .breastMilk, ml: breast ?? generic))
        }
        if formula != nil || (type.contains("formula") && breast == nil && !type.contains("breast")) {
            parts.append((type: .formula, ml: formula ?? (parts.isEmpty ? generic : nil)))
        }
        if parts.isEmpty {
            let guess: MilkType = r["\(prefix) Formula Name"].isEmpty ? .breastMilk : .formula
            parts.append((type: guess, ml: generic))
        }
        return parts
    }

    /// "Udon: foodCategoryKey=GRAIN" → ("Udon", .grain); "Carrot" → ("Carrot", nil)
    private static func parseFood(_ line: String) -> (name: String, group: FoodGroup?) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let range = trimmed.range(of: ": foodCategoryKey=") else { return (trimmed, nil) }
        let name = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let category = trimmed[range.upperBound...].lowercased()
        let group: FoodGroup = switch category {
        case "fruit": .fruit
        case "vegetable": .vegetable
        case "protein": .protein
        case "grain": .grain
        case "dairy": .dairy
        default: .other
        }
        return (name, group)
    }

    /// "Children's Tylenol, 3.75 (ML)" → ("Children's Tylenol", "3.75 mL")
    private static func parseMedication(_ line: String) -> (name: String, dose: String?) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let open = trimmed.lastIndex(of: "("), trimmed.hasSuffix(")"),
              let comma = trimmed[..<open].lastIndex(of: ",") else { return (trimmed, nil) }
        let name = trimmed[..<comma].trimmingCharacters(in: .whitespaces)
        let amount = trimmed[trimmed.index(after: comma)..<open].trimmingCharacters(in: .whitespaces)
        let unit = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]
        let unitText = unit.uppercased() == "ML" ? "mL" : unit.lowercased()
        return (name, amount.isEmpty ? nil : "\(amount) \(unitText)")
    }

    private static func firstNonEmpty(_ values: String...) -> String {
        values.first { !$0.isEmpty } ?? ""
    }
}

@MainActor
enum NaraImporter {
    struct Result {
        var imported = 0
        var alreadyImported = 0
        var skippedByType: [String: Int] = [:]
        var skipped: Int { skippedByType.values.reduce(0, +) }
    }

    static func run(_ file: NaraFile, into child: Child, context: ModelContext) throws -> Result {
        var result = Result()

        let existingKeys = Set(try context.fetch(FetchDescriptor<Entry>()).map(\.importKey).filter { !$0.isEmpty })

        var foodsByName: [String: Food] = [:]
        for food in try context.fetch(FetchDescriptor<Food>()) where foodsByName[food.name.lowercased()] == nil {
            foodsByName[food.name.lowercased()] = food
        }

        let caregiverNames = Set(try context.fetch(FetchDescriptor<Caregiver>()).map { $0.name.lowercased() })
        for name in file.caregiverNames where !caregiverNames.contains(name.lowercased()) {
            context.insert(Caregiver(name: name))
        }

        for record in file.records {
            let output = NaraMapper.map(record)
            if output.entries.isEmpty {
                result.skippedByType[record.type.isEmpty ? "Unknown" : record.type, default: 0] += 1
                continue
            }
            for entry in output.entries {
                if existingKeys.contains(entry.importKey) {
                    result.alreadyImported += 1
                    continue
                }
                context.insert(entry)
                entry.child = child
                result.imported += 1
            }
            for food in output.foods {
                let lower = food.name.lowercased()
                let model: Food
                if let existing = foodsByName[lower] {
                    model = existing
                } else {
                    model = Food(name: food.name, group: food.group ?? .other, isCustom: true)
                    context.insert(model)
                    foodsByName[lower] = model
                }
                if let start = record.start, (model.lastUsedAt ?? .distantPast) < start {
                    model.lastUsedAt = start
                }
            }
        }

        try context.save()
        return result
    }
}
