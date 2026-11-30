import SwiftUI

/// Top-level sections shown on the Activity tab.
enum ActivityCategory: String, CaseIterable, Identifiable, Codable {
    case feed, pump, diaper, sleep, routine, firsts, growth, health

    var id: String { rawValue }

    var title: String {
        switch self {
        case .feed: "Feed"
        case .pump: "Pump"
        case .diaper: "Diaper"
        case .sleep: "Sleep"
        case .routine: "Routine"
        case .firsts: "Baby Firsts"
        case .growth: "Growth"
        case .health: "Health"
        }
    }

    var systemImage: String {
        switch self {
        case .feed: "fork.knife"
        case .pump: "drop.fill"
        case .diaper: "humidity.fill"
        case .sleep: "moon.zzz.fill"
        case .routine: "bathtub.fill"
        case .firsts: "star.fill"
        case .growth: "chart.line.uptrend.xyaxis"
        case .health: "cross.case.fill"
        }
    }

    var color: Color {
        switch self {
        case .feed: .orange
        case .pump: .pink
        case .diaper: .brown
        case .sleep: .indigo
        case .routine: .purple
        case .firsts: .teal
        case .growth: .green
        case .health: .red
        }
    }

    var kinds: [EntryKind] {
        EntryKind.allCases.filter { $0.category == self }
    }
}

/// The specific type of a logged entry. Each kind belongs to one category.
enum EntryKind: String, CaseIterable, Identifiable, Codable {
    case breastfeed, bottle, solids, combo
    case pump
    case diaper
    case sleep
    case routine
    case first
    case weight, height, headSize, milestone
    case medical, vaccine

    var id: String { rawValue }

    var category: ActivityCategory {
        switch self {
        case .breastfeed, .bottle, .solids, .combo: .feed
        case .pump: .pump
        case .diaper: .diaper
        case .sleep: .sleep
        case .routine: .routine
        case .first: .firsts
        case .weight, .height, .headSize, .milestone: .growth
        case .medical, .vaccine: .health
        }
    }

    var title: String {
        switch self {
        case .breastfeed: "Breastfeed"
        case .bottle: "Bottle Feed"
        case .solids: "Solids"
        case .combo: "Combo Feed"
        case .pump: "Pump"
        case .diaper: "Diaper"
        case .sleep: "Sleep"
        case .routine: "Routine"
        case .first: "Baby First"
        case .weight: "Weight"
        case .height: "Height"
        case .headSize: "Head Size"
        case .milestone: "Milestone"
        case .medical: "Medical"
        case .vaccine: "Vaccine"
        }
    }

    var systemImage: String {
        switch self {
        case .breastfeed: "heart.circle.fill"
        case .bottle: "waterbottle.fill"
        case .solids: "fork.knife"
        case .combo: "arrow.triangle.merge"
        case .pump: "drop.fill"
        case .diaper: "humidity.fill"
        case .sleep: "moon.zzz.fill"
        case .routine: "bathtub.fill"
        case .first: "star.fill"
        case .weight: "scalemass.fill"
        case .height: "ruler.fill"
        case .headSize: "circle.dashed"
        case .milestone: "flag.fill"
        case .medical: "pills.fill"
        case .vaccine: "syringe.fill"
        }
    }

    /// Kinds that are logged by date only (no meaningful time of day).
    var isDateOnly: Bool {
        switch self {
        case .first, .weight, .height, .headSize, .milestone, .vaccine: true
        default: false
        }
    }

    /// Kinds that carry a breastfeeding timer.
    var hasBreastTimer: Bool { self == .breastfeed || self == .combo }

    /// Kinds that carry a bottle amount.
    var hasBottle: Bool { self == .bottle || self == .combo }
}

enum BreastSide: String, CaseIterable, Identifiable, Codable {
    case left, right
    var id: String { rawValue }
    var title: String { self == .left ? "Left" : "Right" }
    var shortTitle: String { self == .left ? "L" : "R" }
}

enum MilkType: String, CaseIterable, Identifiable, Codable {
    case breastMilk, formula
    var id: String { rawValue }
    var title: String { self == .breastMilk ? "Breast Milk" : "Formula" }
}

enum MealType: String, CaseIterable, Identifiable, Codable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var systemImage: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .dinner: "moon.stars.fill"
        case .snack: "carrot.fill"
        }
    }

    /// A sensible default based on the time of day.
    static func suggested(for date: Date) -> MealType {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<10: return .breakfast
        case 11..<14: return .lunch
        case 17..<20: return .dinner
        default: return .snack
        }
    }
}

enum DiaperType: String, CaseIterable, Identifiable, Codable {
    case wet, dirty, mixed, dry
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wet: "Wet"
        case .dirty: "Dirty"
        case .mixed: "Wet + Dirty"
        case .dry: "Dry"
        }
    }
}

enum RoutineType: String, CaseIterable, Identifiable, Codable {
    case bath, brushTeeth, tummyTime, storyTime, massage, outdoors, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bath: "Bath"
        case .brushTeeth: "Brush Teeth"
        case .tummyTime: "Tummy Time"
        case .storyTime: "Story Time"
        case .massage: "Massage"
        case .outdoors: "Outdoor Time"
        case .other: "Other"
        }
    }
    var systemImage: String {
        switch self {
        case .bath: "bathtub.fill"
        case .brushTeeth: "mouth.fill"
        case .tummyTime: "figure.child"
        case .storyTime: "book.fill"
        case .massage: "hand.raised.fill"
        case .outdoors: "sun.max.fill"
        case .other: "ellipsis.circle.fill"
        }
    }
}

enum FoodGroup: String, CaseIterable, Identifiable, Codable {
    case fruit, vegetable, protein, grain, dairy, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fruit: "Fruit"
        case .vegetable: "Vegetable"
        case .protein: "Protein"
        case .grain: "Grain"
        case .dairy: "Dairy"
        case .other: "Other"
        }
    }
    var systemImage: String {
        switch self {
        case .fruit: "leaf.fill"
        case .vegetable: "carrot.fill"
        case .protein: "fish.fill"
        case .grain: "square.grid.3x3.fill"
        case .dairy: "cup.and.saucer.fill"
        case .other: "fork.knife"
        }
    }
    var color: Color {
        switch self {
        case .fruit: .red
        case .vegetable: .green
        case .protein: .brown
        case .grain: .yellow
        case .dairy: .blue
        case .other: .gray
        }
    }
}

enum Suggestions {
    static let firsts = [
        "Smile", "Laugh", "Rolled over", "Sitting up", "Crawling", "First tooth",
        "First word", "Pulled to stand", "First steps", "Waved bye-bye", "Clapped",
        "Slept through the night", "First haircut",
    ]
    static let milestones = [
        "Holds head up", "Rolls over", "Sits without support", "Crawls",
        "Pulls to stand", "Cruises furniture", "Walks independently",
        "Says mama/dada", "Points at things", "Uses a spoon",
    ]
    static let vaccines = [
        "Hepatitis B", "Rotavirus", "DTaP", "Hib", "Pneumococcal (PCV)", "Polio (IPV)",
        "Influenza", "COVID-19", "RSV", "MMR", "Varicella", "Hepatitis A",
    ]
}
