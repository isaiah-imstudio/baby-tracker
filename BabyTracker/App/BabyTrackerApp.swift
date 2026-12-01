import SwiftUI
import SwiftData
import CloudKit

@main
struct BabyTrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var activityPreferences = ActivityPreferencesStore()
    @State private var familySync: FamilySync

    private let modelContainer: ModelContainer

    init() {
        let schema = Schema([Child.self, Caregiver.self, Entry.self, Food.self])
        // CloudKit sync is handled by FamilySync, not SwiftData's built-in mirroring,
        // because the built-in mirroring can't share data with other people.
        // Counts launches that didn't survive their first seconds. After one, sync
        // stays off for that launch; after two, the data store is set aside too.
        let unfinished = LaunchGuard.begin()
        modelContainer = Self.openStore(schema: schema, setAside: unfinished >= 2)
        let sync = FamilySync(modelContainer: modelContainer)
        FamilySync.shared = sync
        _familySync = State(initialValue: sync)
    }

    /// Opens the data store. If a store left by an earlier build can't be migrated,
    /// it's set aside (not deleted) and a fresh store is created, so the app never
    /// gets stuck crashing at launch.
    private static func openStore(schema: Schema, setAside: Bool) -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        if !setAside {
            do {
                return try ModelContainer(for: schema, configurations: configuration)
            } catch {
                print("Couldn't open the data store, setting it aside: \(error)")
            }
        }

        let fileManager = FileManager.default
        let path = configuration.url.path
        let stamp = Int(Date().timeIntervalSince1970)
        for suffix in ["", "-shm", "-wal"] where fileManager.fileExists(atPath: path + suffix) {
            try? fileManager.moveItem(atPath: path + suffix, toPath: "\(path).unreadable-\(stamp)\(suffix)")
        }
        let defaults = UserDefaults.standard
        for key in ["didSeedFoods", "activityPreferences", "selectedChildID", "family.historyToken", "family.engineState", "family.didInitialUpload"] {
            defaults.removeObject(forKey: key)
        }

        if let container = try? ModelContainer(for: schema, configurations: configuration) {
            return container
        }
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try! ModelContainer(for: schema, configurations: memory)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(activityPreferences)
                .environment(familySync)
        }
        .modelContainer(modelContainer)
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(FamilySync.self) private var familySync

    var body: some View {
        TabView {
            ActivityView()
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle.portrait") }
            HistoryView()
                .tabItem { Label("History", systemImage: "calendar") }
            AccountView()
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .task {
            seedFoodsIfNeeded()
            if LaunchGuard.lastLaunchCrashed {
                familySync.pauseAfterCrash()
            } else {
                familySync.start()
            }
            try? await Task.sleep(for: .seconds(10))
            LaunchGuard.finish()
        }
        .alert(
            invitationTitle,
            isPresented: Binding(
                get: { familySync.pendingInvitation != nil },
                set: { if !$0 { familySync.pendingInvitation = nil } }
            )
        ) {
            Button("Join") { Task { await familySync.acceptPendingInvitation() } }
            Button("Cancel", role: .cancel) { familySync.pendingInvitation = nil }
        } message: {
            Text("You'll see and log the same entries as everyone else in the family. Anything already on this phone is replaced with the family's data.")
        }
    }

    private var invitationTitle: String {
        guard let metadata = familySync.pendingInvitation else { return "Join Family?" }
        if let components = metadata.ownerIdentity.nameComponents {
            let name = PersonNameComponentsFormatter.localizedString(from: components, style: .short)
            if !name.isEmpty { return "Join \(name)'s Family?" }
        }
        return "Join Family?"
    }

    /// Adds the built-in food list once per device. Built-in foods stay local;
    /// only custom foods sync.
    private func seedFoodsIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "didSeedFoods") else { return }
        let existing = Set(((try? context.fetch(FetchDescriptor<Food>())) ?? []).map { $0.name.lowercased() })
        for (name, group) in Food.defaults where !existing.contains(name.lowercased()) {
            context.insert(Food(name: name, group: group))
        }
        try? context.save()
        defaults.set(true, forKey: "didSeedFoods")
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Receives taps on caregiver invitation links.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            deliver(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        deliver(cloudKitShareMetadata)
    }

    private func deliver(_ metadata: CKShare.Metadata) {
        Task { @MainActor in
            // The app may still be launching; wait briefly for FamilySync.
            for _ in 0..<20 where FamilySync.shared == nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            FamilySync.shared?.receiveInvitation(metadata)
        }
    }
}

/// Remembers whether recent launches crashed early, so the app can skip the
/// risky parts of startup instead of crashing over and over.
enum LaunchGuard {
    private static let key = "launch.unfinishedCount"
    private(set) static var lastLaunchCrashed = false

    /// Returns how many launches in a row didn't finish starting up.
    static func begin() -> Int {
        let defaults = UserDefaults.standard
        let unfinished = defaults.integer(forKey: key)
        lastLaunchCrashed = unfinished >= 1
        defaults.set(unfinished + 1, forKey: key)
        return unfinished
    }

    static func finish() {
        UserDefaults.standard.set(0, forKey: key)
    }
}
