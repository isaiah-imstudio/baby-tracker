import Foundation
import CloudKit
import SwiftData
import Observation

/// Syncs the local SwiftData store with a CloudKit zone that can be shared with
/// other caregivers.
///
/// - The person who sets up the family is the *owner*. Data lives in a "Family"
///   zone in their private database, and a zone-wide CKShare invites others.
/// - Anyone who accepts the invitation is a *participant*. They read and write
///   the same zone through their shared database.
/// - Local edits are found through SwiftData history and sent with CKSyncEngine.
///   Changes written by this class use the "sync" author so they aren't echoed back.
@MainActor
@Observable
final class FamilySync {
    static let containerIdentifier = "iCloud.com.imstudio.BabyTracker"
    static let zoneName = "Family"
    static let syncAuthor = "sync"
    /// Set at launch so the scene delegate can hand over share invitations.
    static var shared: FamilySync?

    enum Role: String {
        case owner, participant
    }

    // MARK: Observable state

    private(set) var role: Role
    private(set) var share: CKShare?
    private(set) var accountAvailable = true
    private(set) var lastSync: Date?
    private(set) var lastError: String?
    private(set) var isBusy = false
    /// An invitation the person opened, waiting for them to confirm joining.
    var pendingInvitation: CKShare.Metadata?

    var isSharing: Bool { share != nil }

    /// Everyone on the share except people who declined or were removed.
    var participants: [CKShare.Participant] {
        guard let share else { return [] }
        return share.participants.filter { $0.acceptanceStatus != .removed }
    }

    // MARK: Private state

    @ObservationIgnored let container: CKContainer
    @ObservationIgnored let modelContainer: ModelContainer
    @ObservationIgnored private let syncContext: ModelContext
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private var zoneID: CKRecordZone.ID
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var scanScheduled = false

    private enum Keys {
        static let role = "family.role"
        static let zoneOwner = "family.zoneOwner"
        static let engineState = "family.engineState"
        static let historyToken = "family.historyToken"
        static let didInitialUpload = "family.didInitialUpload"
    }

    private var defaults: UserDefaults { .standard }

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        self.container = CKContainer(identifier: Self.containerIdentifier)
        let context = ModelContext(modelContainer)
        context.author = Self.syncAuthor
        context.autosaveEnabled = false
        self.syncContext = context

        let storedRole = Role(rawValue: UserDefaults.standard.string(forKey: Keys.role) ?? "") ?? .owner
        self.role = storedRole
        let owner = UserDefaults.standard.string(forKey: Keys.zoneOwner) ?? CKCurrentUserDefaultName
        self.zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: storedRole == .owner ? CKCurrentUserDefaultName : owner)
    }

    // MARK: Lifecycle

    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.scheduleScan() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: .CKAccountChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.restart() }
        })
        Task { await restart() }
    }

    var isStarted: Bool { !observers.isEmpty }

    /// Used when the previous launch crashed: sync stays off until the person retries.
    func pauseAfterCrash() {
        lastError = "Sync paused after the app closed unexpectedly. Tap Sync Now to try again."
    }

    private func restart() async {
        do {
            let status = try await container.accountStatus()
            accountAvailable = status == .available
        } catch {
            accountAvailable = false
        }
        guard accountAvailable else {
            engine = nil
            return
        }

        if defaults.string(forKey: Keys.role) == nil {
            await detectExistingParticipation()
        }
        startEngine()
        scanLocalChanges()
        await refreshShare()
        await fetchNow()
    }

    /// A new install for someone who already joined a family on another device.
    private func detectExistingParticipation() async {
        guard let zones = try? await container.sharedCloudDatabase.allRecordZones(),
              let zone = zones.first(where: { $0.zoneID.zoneName == Self.zoneName }) else {
            defaults.set(Role.owner.rawValue, forKey: Keys.role)
            return
        }
        clearLocalData()
        setRole(.participant, zoneID: zone.zoneID)
        defaults.set(true, forKey: Keys.didInitialUpload)
    }

    private func setRole(_ newRole: Role, zoneID newZone: CKRecordZone.ID) {
        role = newRole
        zoneID = newZone
        defaults.set(newRole.rawValue, forKey: Keys.role)
        defaults.set(newZone.ownerName, forKey: Keys.zoneOwner)
    }

    private func startEngine() {
        let database = role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        var configuration = CKSyncEngine.Configuration(
            database: database,
            stateSerialization: loadEngineState(),
            delegate: self
        )
        configuration.automaticallySync = true
        let engine = CKSyncEngine(configuration)
        self.engine = engine

        if role == .owner {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }
        if !defaults.bool(forKey: Keys.didInitialUpload) {
            enqueueAllLocalRecords()
            defaults.set(true, forKey: Keys.didInitialUpload)
        }
    }

    func fetchNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            lastSync = .now
            lastError = nil
        } catch {
            lastError = Self.describe(error)
        }
    }

    // MARK: Sharing

    /// Returns the family share, creating it the first time.
    func prepareShare(title: String) async throws -> CKShare {
        if let share { return share }
        guard role == .owner else { throw SyncError.notOwner }
        isBusy = true
        defer { isBusy = false }

        let database = container.privateCloudDatabase
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        let newShare = CKShare(recordZoneID: zoneID)
        newShare[CKShare.SystemFieldKey.title] = title as CKRecordValue
        newShare.publicPermission = .none
        let result = try await database.modifyRecords(saving: [newShare], deleting: [])
        guard let saved = try result.saveResults[newShare.recordID]?.get() as? CKShare else {
            throw SyncError.shareNotSaved
        }
        share = saved
        ensureOwnCaregiver()
        await fetchNow()
        return saved
    }

    func refreshShare() async {
        let database = role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        do {
            share = try await database.record(for: shareID) as? CKShare
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            share = nil
        } catch {
            // Keep the last known share on transient errors.
        }
        ensureOwnCaregiver()
    }

    /// Called after the share sheet changes the share (people added or removed).
    func shareDidChange() {
        Task { await refreshShare() }
    }

    func shareWasStopped() {
        share = nil
    }

    func report(_ error: Error) {
        lastError = Self.describe(error)
    }

    /// Stores an invitation so the app can ask before replacing local data.
    func receiveInvitation(_ metadata: CKShare.Metadata) {
        if metadata.participantRole == .owner { return }
        if role == .participant && metadata.share.recordID.zoneID == zoneID { return }
        pendingInvitation = metadata
    }

    func acceptPendingInvitation() async {
        guard let metadata = pendingInvitation else { return }
        pendingInvitation = nil
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await container.accept(metadata)
            engine = nil
            clearLocalData()
            resetSyncState()
            setRole(.participant, zoneID: metadata.share.recordID.zoneID)
            defaults.set(true, forKey: Keys.didInitialUpload)
            share = metadata.share
            startEngine()
            ensureOwnCaregiver()
            await fetchNow()
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// Participant: leave the family. Owner: stop sharing with everyone.
    func leaveOrStopSharing() async {
        isBusy = true
        defer { isBusy = false }
        do {
            switch role {
            case .participant:
                _ = try await container.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [zoneID])
                returnToOwnData()
            case .owner:
                if let share {
                    _ = try await container.privateCloudDatabase.modifyRecords(saving: [], deleting: [share.recordID])
                }
                share = nil
            }
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// After leaving or being removed from a family, start over with an empty
    /// local store synced to this person's own private zone.
    private func returnToOwnData() {
        engine = nil
        clearLocalData()
        resetSyncState()
        share = nil
        setRole(.owner, zoneID: CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName))
        startEngine()
        // Detached: this can run inside sync engine callbacks, which mustn't call the engine directly.
        Task.detached { [weak self] in await self?.fetchNow() }
    }

    /// Makes sure this person has a caregiver profile, named from iCloud when possible.
    private func ensureOwnCaregiver() {
        let main = modelContainer.mainContext
        if CurrentCaregiver.current(in: main) != nil { return }
        let identity = role == .owner ? share?.owner.userIdentity : share?.currentUserParticipant?.userIdentity
        guard let components = identity?.nameComponents else { return }
        let name = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
        guard !name.isEmpty else { return }
        let caregiver = Caregiver(name: name, relationship: role == .owner ? "Parent" : "")
        caregiver.cloudUserID = identity?.userRecordID?.recordName ?? ""
        main.insert(caregiver)
        CurrentCaregiver.set(caregiver)
        try? main.save()
    }

    // MARK: Local changes → CloudKit

    private func scheduleScan() {
        guard !scanScheduled else { return }
        scanScheduled = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            scanScheduled = false
            scanLocalChanges()
        }
    }

    /// Reads SwiftData history since the last scan and queues the changes.
    func scanLocalChanges() {
        guard let engine else { return }
        let context = ModelContext(modelContainer)
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        if let token = loadHistoryToken() {
            descriptor.predicate = #Predicate<DefaultHistoryTransaction> { $0.token > token }
        }
        guard let transactions = try? context.fetchHistory(descriptor), !transactions.isEmpty else { return }

        var pending: [CKSyncEngine.PendingRecordZoneChange] = []
        for transaction in transactions where transaction.author != Self.syncAuthor {
            for change in transaction.changes {
                switch change {
                case .insert(let insert):
                    if let id = recordID(for: insert.changedPersistentIdentifier, in: context) {
                        pending.append(.saveRecord(id))
                    }
                case .update(let update):
                    if let id = recordID(for: update.changedPersistentIdentifier, in: context) {
                        pending.append(.saveRecord(id))
                    }
                case .delete(let deletion):
                    if let id = deletedRecordID(deletion) {
                        pending.append(.deleteRecord(id))
                    }
                @unknown default:
                    break
                }
            }
        }
        if let last = transactions.last { saveHistoryToken(last.token) }
        if !pending.isEmpty {
            engine.state.add(pendingRecordZoneChanges: pending)
        }
    }

    private func enqueueAllLocalRecords() {
        guard let engine else { return }
        let context = ModelContext(modelContainer)
        var ids: [CKRecord.ID] = []
        ids += ((try? context.fetch(FetchDescriptor<Child>())) ?? []).map { recordID(.child, $0.uuid) }
        ids += ((try? context.fetch(FetchDescriptor<Caregiver>())) ?? []).map { recordID(.caregiver, $0.uuid) }
        ids += ((try? context.fetch(FetchDescriptor<Food>())) ?? []).filter(\.isCustom).map { recordID(.food, $0.uuid) }
        ids += ((try? context.fetch(FetchDescriptor<Entry>())) ?? []).map { recordID(.entry, $0.uuid) }
        engine.state.add(pendingRecordZoneChanges: ids.map { .saveRecord($0) })

        // Everything up to now is queued; later scans start from here.
        if let latest = try? context.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).last {
            saveHistoryToken(latest.token)
        }
    }

    private func recordID(for identifier: PersistentIdentifier, in context: ModelContext) -> CKRecord.ID? {
        switch identifier.entityName {
        case "Entry":
            let found = try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.persistentModelID == identifier })).first
            return found.map { recordID(.entry, $0.uuid) }
        case "Child":
            let found = try? context.fetch(FetchDescriptor<Child>(predicate: #Predicate { $0.persistentModelID == identifier })).first
            return found.map { recordID(.child, $0.uuid) }
        case "Caregiver":
            let found = try? context.fetch(FetchDescriptor<Caregiver>(predicate: #Predicate { $0.persistentModelID == identifier })).first
            return found.map { recordID(.caregiver, $0.uuid) }
        case "Food":
            let found = try? context.fetch(FetchDescriptor<Food>(predicate: #Predicate { $0.persistentModelID == identifier })).first
            guard let found, found.isCustom else { return nil }
            return recordID(.food, found.uuid)
        default:
            return nil
        }
    }

    private func deletedRecordID(_ deletion: any HistoryDelete) -> CKRecord.ID? {
        if let d = deletion as? DefaultHistoryDelete<Entry>, let uuid = d.tombstone[\.uuid] as? UUID {
            return recordID(.entry, uuid)
        }
        if let d = deletion as? DefaultHistoryDelete<Child>, let uuid = d.tombstone[\.uuid] as? UUID {
            return recordID(.child, uuid)
        }
        if let d = deletion as? DefaultHistoryDelete<Caregiver>, let uuid = d.tombstone[\.uuid] as? UUID {
            return recordID(.caregiver, uuid)
        }
        if let d = deletion as? DefaultHistoryDelete<Food>, let uuid = d.tombstone[\.uuid] as? UUID {
            return recordID(.food, uuid)
        }
        return nil
    }

    // MARK: Record IDs

    func recordID(_ type: SyncRecordType, _ uuid: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: "\(type.rawValue).\(uuid.uuidString)", zoneID: zoneID)
    }

    static func parse(_ id: CKRecord.ID) -> (SyncRecordType, UUID)? {
        let parts = id.recordName.split(separator: ".", maxSplits: 1)
        guard parts.count == 2,
              let type = SyncRecordType(rawValue: String(parts[0])),
              let uuid = UUID(uuidString: String(parts[1])) else { return nil }
        return (type, uuid)
    }

    // MARK: Local data reset

    /// Deletes everything locally without sending deletions to CloudKit.
    private func clearLocalData() {
        try? syncContext.delete(model: Entry.self)
        try? syncContext.delete(model: Child.self)
        try? syncContext.delete(model: Caregiver.self)
        try? syncContext.delete(model: Food.self, where: #Predicate<Food> { $0.isCustom })
        try? syncContext.save()
        CurrentCaregiver.clear()
        // Skip the deletions we just made when scanning history.
        if let latest = try? ModelContext(modelContainer).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).last {
            saveHistoryToken(latest.token)
        }
    }

    private func resetSyncState() {
        defaults.removeObject(forKey: Keys.engineState)
        for entry in (try? syncContext.fetch(FetchDescriptor<Entry>())) ?? [] { entry.ckSystemFields = nil }
        for child in (try? syncContext.fetch(FetchDescriptor<Child>())) ?? [] { child.ckSystemFields = nil }
        for caregiver in (try? syncContext.fetch(FetchDescriptor<Caregiver>())) ?? [] { caregiver.ckSystemFields = nil }
        for food in (try? syncContext.fetch(FetchDescriptor<Food>())) ?? [] { food.ckSystemFields = nil }
        try? syncContext.save()
    }

    // MARK: Persistence of sync state

    private func loadEngineState() -> CKSyncEngine.State.Serialization? {
        guard let data = defaults.data(forKey: Keys.engineState) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveEngineState(_ state: CKSyncEngine.State.Serialization) {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Keys.engineState)
        }
    }

    private func loadHistoryToken() -> DefaultHistoryToken? {
        guard let data = defaults.data(forKey: Keys.historyToken) else { return nil }
        return try? JSONDecoder().decode(DefaultHistoryToken.self, from: data)
    }

    private func saveHistoryToken(_ token: DefaultHistoryToken) {
        if let data = try? JSONEncoder().encode(token) {
            defaults.set(data, forKey: Keys.historyToken)
        }
    }

    static func describe(_ error: Error) -> String {
        if let ck = error as? CKError {
            switch ck.code {
            case .notAuthenticated: return "Sign in to iCloud in Settings to sync."
            case .networkUnavailable, .networkFailure: return "No internet connection. Changes will sync when you're back online."
            case .quotaExceeded: return "iCloud storage is full."
            case .participantMayNeedVerification: return "Open the invitation link again to verify your account."
            default: break
            }
        }
        return error.localizedDescription
    }
}

enum SyncError: LocalizedError {
    case notOwner, shareNotSaved

    var errorDescription: String? {
        switch self {
        case .notOwner: "Only the person who set up the family can invite caregivers."
        case .shareNotSaved: "Couldn't create the invitation. Check your internet connection and try again."
        }
    }
}

enum SyncRecordType: String {
    case child = "Child"
    case entry = "Entry"
    case caregiver = "Caregiver"
    case food = "Food"
}

// MARK: - CKSyncEngineDelegate

extension FamilySync: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            saveEngineState(update.stateSerialization)

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                // The engine that sent this is already running. Calling back into it
                // from here would trap; a later sign-in after a sign-out is handled
                // by the CKAccountChanged observer instead.
                accountAvailable = true
            case .signOut, .switchAccounts:
                // Keep the data on this phone; it uploads again to whichever
                // iCloud account signs in next.
                engine = nil
                accountAvailable = false
                resetSyncState()
                defaults.removeObject(forKey: Keys.role)
                defaults.set(false, forKey: Keys.didInitialUpload)
                share = nil
                role = .owner
                zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
            @unknown default:
                break
            }

        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions where deletion.zoneID == zoneID {
                if role == .participant {
                    lastError = "You're no longer part of this family."
                    returnToOwnData()
                } else {
                    // Our own zone was deleted (e.g. iCloud data reset): upload everything again.
                    defaults.set(false, forKey: Keys.didInitialUpload)
                    syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                    enqueueAllLocalRecords()
                    defaults.set(true, forKey: Keys.didInitialUpload)
                }
            }

        case .fetchedRecordZoneChanges(let changes):
            for modification in changes.modifications {
                RecordMapper.apply(modification.record, in: syncContext)
            }
            for deletion in changes.deletions {
                RecordMapper.deleteLocal(deletion.recordID, in: syncContext)
            }
            RecordMapper.linkOrphanEntries(in: syncContext)
            try? syncContext.save()

        case .sentRecordZoneChanges(let sent):
            for record in sent.savedRecords {
                RecordMapper.storeSystemFields(of: record, in: syncContext)
            }
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            for failure in sent.failedRecordSaves {
                let id = failure.record.recordID
                switch failure.error.code {
                case .serverRecordChanged:
                    guard let server = failure.error.serverRecord else { break }
                    if RecordMapper.localIsNewer(than: server, in: syncContext) {
                        // Keep our edit: adopt the server's change tag and send again.
                        RecordMapper.storeSystemFields(of: server, in: syncContext)
                        retry.append(.saveRecord(id))
                    } else {
                        RecordMapper.apply(server, in: syncContext)
                    }
                case .zoneNotFound:
                    if role == .owner {
                        syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                        retry.append(.saveRecord(id))
                    } else {
                        returnToOwnData()
                    }
                case .unknownItem:
                    RecordMapper.clearSystemFields(for: id, in: syncContext)
                    retry.append(.saveRecord(id))
                case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
                     .notAuthenticated, .operationCancelled, .requestRateLimited:
                    break // CKSyncEngine retries these on its own.
                default:
                    lastError = FamilySync.describe(failure.error)
                }
            }
            try? syncContext.save()
            if !retry.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retry) }
            if sent.failedRecordSaves.isEmpty { lastSync = .now }

        case .didFetchChanges:
            lastSync = .now
            if role == .participant || share != nil { await refreshShare() }

        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }

        var toSave: [CKRecord] = []
        var toDelete: [CKRecord.ID] = []
        var dropped: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in changes.prefix(200) {
            switch change {
            case .saveRecord(let id):
                if let record = RecordMapper.makeRecord(for: id, in: syncContext) {
                    toSave.append(record)
                } else {
                    dropped.append(change) // Deleted locally before it could be sent.
                }
            case .deleteRecord(let id):
                toDelete.append(id)
            @unknown default:
                break
            }
        }
        if !dropped.isEmpty { syncEngine.state.remove(pendingRecordZoneChanges: dropped) }
        guard !toSave.isEmpty || !toDelete.isEmpty else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(recordsToSave: toSave, recordIDsToDelete: toDelete, atomicByZone: false)
    }
}
