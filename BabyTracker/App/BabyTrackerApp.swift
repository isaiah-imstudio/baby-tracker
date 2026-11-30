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
    private func seedIfNeeded() {
        if (try? context.fetchCount(FetchDescriptor<Food>())) == 0 {
            for (name, group) in Food.defaults {
                context.insert(Food(name: name, group: group))
            }
        }
        if (try? context.fetchCount(FetchDescriptor<Caregiver>())) == 0 {
            context.insert(Caregiver(name: "Me", relationship: "Parent", isCurrentUser: true))
        }
    }
}
