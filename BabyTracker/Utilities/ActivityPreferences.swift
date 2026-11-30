import Foundation
import Observation

/// Which activity sections are shown on the Activity tab, and in what order.
struct ActivityPreferences: Codable, Equatable {
    var order: [ActivityCategory] = ActivityCategory.allCases
    /// Keys of disabled items: "category.<raw>", "kind.<raw>" or "milk.<raw>".
    var disabled: Set<String> = []

    /// Order with any categories added in later app versions appended.
    var normalizedOrder: [ActivityCategory] {
        var result = order.filter { ActivityCategory.allCases.contains($0) }
        for c in ActivityCategory.allCases where !result.contains(c) { result.append(c) }
        return result
    }

    var visibleCategories: [ActivityCategory] {
        normalizedOrder.filter { isEnabled($0) && !enabledKinds(in: $0).isEmpty }
    }

    func isEnabled(_ c: ActivityCategory) -> Bool { !disabled.contains("category." + c.rawValue) }
    func isEnabled(_ k: EntryKind) -> Bool { !disabled.contains("kind." + k.rawValue) }
    func isEnabled(_ m: MilkType) -> Bool { !disabled.contains("milk." + m.rawValue) }

    func enabledKinds(in c: ActivityCategory) -> [EntryKind] {
        c.kinds.filter { isEnabled($0) }
    }

    var enabledMilkTypes: [MilkType] {
        let types = MilkType.allCases.filter { isEnabled($0) }
        return types.isEmpty ? MilkType.allCases : types
    }

    mutating func set(_ c: ActivityCategory, enabled: Bool) { set(key: "category." + c.rawValue, enabled) }
    mutating func set(_ k: EntryKind, enabled: Bool) { set(key: "kind." + k.rawValue, enabled) }
    mutating func set(_ m: MilkType, enabled: Bool) { set(key: "milk." + m.rawValue, enabled) }

    private mutating func set(key: String, _ enabled: Bool) {
        if enabled { disabled.remove(key) } else { disabled.insert(key) }
    }
}

@Observable
final class ActivityPreferencesStore {
    private static let key = "activityPreferences"

    var prefs: ActivityPreferences {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(ActivityPreferences.self, from: data) {
            prefs = decoded
        } else {
            prefs = ActivityPreferences()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
