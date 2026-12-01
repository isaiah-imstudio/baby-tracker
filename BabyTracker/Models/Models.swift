import Foundation
import SwiftData

// Models sync to CloudKit through FamilySync (CKSyncEngine). Each one has:
// - `uuid`, kept after deletion so the deletion can be sent to CloudKit,
// - `modifiedAt`, used to resolve conflicting edits,
// - `ckSystemFields`, the last CloudKit record metadata we saw.

@Model
final class Child {
    @Attribute(.preserveValueOnDeletion) var uuid: UUID = UUID()
    var name: String = ""
    var birthdate: Date = Date.now
    /// Due date, for babies born early. When set, adjusted age is shown too.
    var dueDate: Date?
    var sexRaw: String = ""
    @Attribute(.externalStorage) var photoData: Data?
    var createdAt: Date = Date.now
    var modifiedAt: Date = Date.now
    var ckSystemFields: Data?

    @Relationship(deleteRule: .cascade, inverse: \Entry.child)
    var entries: [Entry]? = []

    init(name: String, birthdate: Date, photoData: Data? = nil) {
        self.name = name
        self.birthdate = birthdate
        self.photoData = photoData
    }

    var sex: Sex {
        get { Sex(rawValue: sexRaw) ?? .unspecified }
        set { sexRaw = newValue.rawValue }
    }

    /// Short age like "10m 1w", "3w 2d" or "2y 4m".
    func ageDescription(at now: Date = .now) -> String {
        Self.ageDescription(birthdate: birthdate, now: now)
    }

    /// Age counted from the due date, for babies born early.
    func adjustedAgeDescription(at now: Date = .now) -> String? {
        guard let dueDate, dueDate > birthdate, dueDate < now else { return nil }
        return Self.ageDescription(birthdate: dueDate, now: now)
    }

    static func ageDescription(birthdate: Date, now: Date = .now) -> String {
        let cal = Calendar.current
        let parts = cal.dateComponents([.year, .month, .day], from: birthdate, to: now)
        let years = parts.year ?? 0, months = parts.month ?? 0, days = max(0, parts.day ?? 0)
        if years >= 2 { return months > 0 ? "\(years)y \(months)m" : "\(years)y" }
        let totalMonths = years * 12 + months
        if totalMonths > 0 {
            let weeks = days / 7
            return weeks > 0 ? "\(totalMonths)m \(weeks)w" : "\(totalMonths)m"
        }
        let weeks = days / 7, rem = days % 7
        if weeks > 0 { return rem > 0 ? "\(weeks)w \(rem)d" : "\(weeks)w" }
        return days == 1 ? "1 day" : "\(days) days"
    }
}

@Model
final class Caregiver {
    @Attribute(.preserveValueOnDeletion) var uuid: UUID = UUID()
    var name: String = ""
    var relationship: String = ""
    var email: String = ""
    /// CloudKit user record name of the person, when known. Links a caregiver
    /// to a share participant so the Family screen can show who has joined.
    var cloudUserID: String = ""
    var createdAt: Date = Date.now
    var modifiedAt: Date = Date.now
    var ckSystemFields: Data?

    init(name: String, relationship: String = "", email: String = "") {
        self.name = name
        self.relationship = relationship
        self.email = email
    }
}

@Model
final class Food {
    @Attribute(.preserveValueOnDeletion) var uuid: UUID = UUID()
    var name: String = ""
    var groupRaw: String = FoodGroup.other.rawValue
    var isCustom: Bool = false
    var lastUsedAt: Date?
    var modifiedAt: Date = Date.now
    var ckSystemFields: Data?

    init(name: String, group: FoodGroup, isCustom: Bool = false) {
        self.name = name
        self.groupRaw = group.rawValue
        self.isCustom = isCustom
    }

    var group: FoodGroup {
        get { FoodGroup(rawValue: groupRaw) ?? .other }
        set { groupRaw = newValue.rawValue }
    }

    static let defaults: [(String, FoodGroup)] = [
        ("Apple", .fruit), ("Avocado", .fruit), ("Banana", .fruit), ("Blueberries", .fruit),
        ("Mango", .fruit), ("Peach", .fruit), ("Pear", .fruit), ("Prunes", .fruit),
        ("Strawberries", .fruit), ("Watermelon", .fruit),
        ("Broccoli", .vegetable), ("Butternut Squash", .vegetable), ("Carrot", .vegetable),
        ("Green Beans", .vegetable), ("Peas", .vegetable), ("Pumpkin", .vegetable),
        ("Radish", .vegetable), ("Spinach", .vegetable), ("Sweet Potato", .vegetable),
        ("Zucchini", .vegetable),
        ("Beans", .protein), ("Beef", .protein), ("Chicken", .protein), ("Egg", .protein),
        ("Fish", .protein), ("Lentils", .protein), ("Tofu", .protein), ("Turkey", .protein),
        ("Cereal", .grain), ("Oatmeal", .grain), ("Pasta", .grain), ("Quinoa", .grain),
        ("Rice", .grain), ("Toast", .grain),
        ("Cheese", .dairy), ("Yogurt", .dairy),
        ("Peanut Butter", .other),
    ]
}

/// One logged activity. A single model covers every kind so History can show
/// everything on one timeline; fields that don't apply to a kind stay nil/empty.
@Model
final class Entry {
    @Attribute(.preserveValueOnDeletion) var uuid: UUID = UUID()
    var kindRaw: String = EntryKind.diaper.rawValue
    var start: Date = Date.now
    /// End of a timed activity. For sleep, nil means the timer is still running.
    var end: Date?
    var notes: String = ""
    @Attribute(.externalStorage) var photoData: Data?
    var createdAt: Date = Date.now
    var modifiedAt: Date = Date.now
    var ckSystemFields: Data?
    /// Name of the caregiver who logged it.
    var loggedBy: String = ""
    /// Source record id for imported entries, so re-importing skips duplicates.
    var importKey: String = ""

    var child: Child?
    /// The child's uuid, kept alongside the relationship for syncing.
    var childID: String = ""

    // Breastfeeding timer (also used for combo feeds)
    var leftSeconds: Double = 0
    var rightSeconds: Double = 0
    var activeSideRaw: String?
    /// When the running timer started (breastfeeding side or pump).
    var activeSince: Date?
    var beginSideRaw: String?
    var lastSideRaw: String?

    // Bottle: amountML is the total; formulaML is the formula part of a mixed bottle.
    var milkTypeRaw: String?
    var amountML: Double?
    var formulaML: Double?

    // Solids
    var mealRaw: String?
    var foods: [String] = []

    // Pump
    var leftML: Double?
    var rightML: Double?

    // Diaper
    var diaperRaw: String?
    var diaperColors: [String] = []
    var diaperTextures: [String] = []
    var diaperFlags: [String] = []

    /// Routine type, first/milestone title, medication/symptom/visit/vaccine name.
    var title: String = ""
    /// Growth (kg or cm), temperature (°C) or medication dose amount.
    var value: Double?
    /// Formula brand, dose unit, routine name, or other free-form detail.
    var detail: String = ""

    init(kind: EntryKind, start: Date = .now) {
        self.kindRaw = kind.rawValue
        self.start = start
    }

    var kind: EntryKind { EntryKind(rawValue: kindRaw) ?? .diaper }
    var category: ActivityCategory { kind.category }

    var activeSide: BreastSide? { activeSideRaw.flatMap(BreastSide.init(rawValue:)) }
    var beginSide: BreastSide? { beginSideRaw.flatMap(BreastSide.init(rawValue:)) }
    var lastSide: BreastSide? { lastSideRaw.flatMap(BreastSide.init(rawValue:)) }
    var milkType: MilkType? { milkTypeRaw.flatMap(MilkType.init(rawValue:)) }
    var meal: MealType? { mealRaw.flatMap(MealType.init(rawValue:)) }
    var diaper: DiaperType? { diaperRaw.flatMap(DiaperType.init(rawValue:)) }
    var routine: RoutineType? { RoutineType(rawValue: title) }

    var hasNotes: Bool { !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var hasPhoto: Bool { photoData != nil }

    var isTimerRunning: Bool {
        switch kind {
        case .breastfeed, .combo: activeSide != nil
        case .sleep: end == nil
        case .pump: activeSince != nil
        default: false
        }
    }

    func seconds(for side: BreastSide, at now: Date) -> Double {
        var total = side == .left ? leftSeconds : rightSeconds
        if activeSide == side, let since = activeSince {
            total += max(0, now.timeIntervalSince(since))
        }
        return total
    }

    func breastSeconds(at now: Date) -> Double {
        seconds(for: .left, at: now) + seconds(for: .right, at: now)
    }

    /// The span this entry covers, or nil for an instantaneous event.
    func interval(at now: Date) -> DateInterval? {
        switch kind {
        case .breastfeed, .combo:
            let total = breastSeconds(at: now)
            return total > 0 ? DateInterval(start: start, duration: total) : nil
        case .sleep:
            let endDate = end ?? now
            return endDate > start ? DateInterval(start: start, end: endDate) : nil
        case .pump:
            let endDate = activeSince != nil ? now : end
            guard let endDate, endDate > start else { return nil }
            return DateInterval(start: start, end: endDate)
        default:
            return nil
        }
    }

    var pumpTotalML: Double? {
        guard leftML != nil || rightML != nil else { return nil }
        return (leftML ?? 0) + (rightML ?? 0)
    }

    var breastMilkML: Double? {
        guard let amountML else { return nil }
        switch milkType {
        case .formula: return nil
        case .mixed: return max(0, amountML - (formulaML ?? 0))
        default: return amountML
        }
    }

    var routineTitle: String {
        if let routine, routine != .other { return routine.title }
        return detail.isEmpty ? "Routine" : detail
    }

    /// Sets the child relationship and the synced child id together.
    func assign(to child: Child?) {
        self.child = child
        self.childID = child?.uuid.uuidString ?? ""
    }
}
