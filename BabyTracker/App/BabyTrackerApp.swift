import SwiftUI
import SwiftData

@main
struct BabyTrackerApp: App {
    @State private var activityPreferences = ActivityPreferencesStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(activityPreferences)
        }
        .modelContainer(for: [Child.self, Caregiver.self, Entry.self, Food.self])
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView {
            ActivityView()
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle.portrait") }
            HistoryView()
                .tabItem { Label("History", systemImage: "calendar") }
            AccountView()
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .task { seedIfNeeded() }
    }

    /// Adds the built-in food list and a "Me" caregiver on first launch.
    /// Data syncs through iCloud, so this runs once per device and the food
    /// picker hides duplicate names that another device may have seeded.
    private func seedIfNeeded() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "didSeedFoods") {
            let existing = Set(((try? context.fetch(FetchDescriptor<Food>())) ?? []).map(\.name))
            for (name, group) in Food.defaults where !existing.contains(name) {
                context.insert(Food(name: name, group: group))
            }
            defaults.set(true, forKey: "didSeedFoods")
        }
        if (defaults.string(forKey: CurrentCaregiver.storageKey) ?? "").isEmpty {
            let me = Caregiver(name: "Me", relationship: "Parent", isCurrentUser: true)
            context.insert(me)
            defaults.set(me.uuid.uuidString, forKey: CurrentCaregiver.storageKey)
        }
    }
}
