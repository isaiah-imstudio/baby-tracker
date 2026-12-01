import Foundation
import SwiftData

// All stored properties have defaults and every relationship is optional so the
// schema stays compatible with CloudKit-backed SwiftData when sync is added.

@Model
final class Child {
    var uuid: UUID = UUID()
    var name: String = ""
    var birthdate: Date = Date.now
    @Attribute(.externalStorage) var photoData: Data?
    var createdAt: Date = Date.now

    @Relationship(deleteRule: .cascade, inverse: \Entry.child)
    var entries: [Entry]? = []

    init(name: String, birthdate: Date, photoData: Data? = nil) {
        self.name = name
        self.birthdate = birthdate
        self.photoData = photoData
    }

    /// Short age like "10m 1w", "3w 2d" or "2y 4m".
    func ageDescription(at now: Date = .now) -> String {
        Self.ageDescription(birthdate: birthdate, now: now)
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
    var uuid: UUID = UUID()
    var name: String = ""
    var relationship: String = ""
    var email: String = ""
    var isCurrentUser: Bool = false
    var createdAt: Date = Date.now

    init(name: String, relationship: String = "", email: String = "", isCurrentUser: Bool = false) {
        self.name = name
        self.relationship = relationship
        self.email = email
        self.isCurrentUser = isCurrentUser
    }
}

@Model
final class Food {
    var name: String = ""
    var groupRaw: String = FoodGroup.other.rawValue
    var isCustom: Bool = false
    var lastUsedAt: Date?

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
    var uuid: UUID = UUID()
    var kindRaw: String = EntryKind.diaper.rawValue
    var start: Date = Date.now
    /// End of a timed activity. For sleep, nil means the timer is still running.
    var end: Date?
    var notes: String = ""
    @Attribute(.externalStorage) var photoData: Data?
    var createdAt: Date = Date.now
    /// Caregiver who logged it (filled in for imported entries).
    var loggedBy: String = ""
    /// Source record id for imported entries, so re-importing skips duplicates.
    var importKey: String = ""

    var child: Child?

    // Breastfeeding timer
    var leftSeconds: Double = 0
    var rightSeconds: Double = 0
    var activeSideRaw: String?
    var activeSince: Date?
    var lastSideRaw: String?

    // Bottle
    var milkTypeRaw: String?
    var amountML: Double?

    // Solids
    var mealRaw: String?
    var foods: [String] = []

    // Pump
    var leftML: Double?
    var rightML: Double?

    // Diaper
    var diaperRaw: String?

    // Routine type, first/milestone/medicine/vaccine name
    var title: String = ""
    /// Growth value (kg or cm) or temperature (°C) for medical entries.
    var value: Double?
    /// Dose or other free-form detail.
    var detail: String = ""

    init(kind: EntryKind, start: Date = .now) {
        self.kindRaw = kind.rawValue
        self.start = start
    }

    var kind: EntryKind { EntryKind(rawValue: kindRaw) ?? .diaper }
    var category: ActivityCategory { kind.category }

    var activeSide: BreastSide? { activeSideRaw.flatMap(BreastSide.init(rawValue:)) }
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
        case .sleep, .pump:
            guard let endDate = end ?? (kind == .sleep ? now : nil), endDate > start else { return nil }
            return DateInterval(start: start, end: endDate)
        default:
            return nil
        }
    }

    var pumpTotalML: Double? {
        guard leftML != nil || rightML != nil else { return nil }
        return (leftML ?? 0) + (rightML ?? 0)
    }

    var routineTitle: String {
        if let routine, routine != .other { return routine.title }
        return detail.isEmpty ? "Routine" : detail
    }
}
