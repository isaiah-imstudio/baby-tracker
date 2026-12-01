import Foundation

/// Editable copy of an Entry so Cancel can discard changes.
struct EntryDraft {
    var kind: EntryKind
    var start: Date = .now
    var end: Date?
    var startWasSetManually = false
    var notes = ""
    var photoData: Data?

    var leftSeconds: Double = 0
    var rightSeconds: Double = 0
    var activeSide: BreastSide?
    var activeSince: Date?
    var lastSide: BreastSide?

    var milkType: MilkType = .formula
    var amountML: Double?

    var meal: MealType = .snack
    var foods: [String] = []

    var leftML: Double?
    var rightML: Double?

    var diaper: DiaperType = .wet
    var routine: RoutineType = .bath
    var title = ""
    var value: Double?
    var detail = ""

    init(kind: EntryKind, defaultMilk: MilkType = .formula) {
        self.kind = kind
        self.milkType = defaultMilk
        self.meal = MealType.suggested(for: .now)
        if kind == .sleep {
            // "Add past sleep": default to a one-hour nap that just ended.
            start = Date.now.addingTimeInterval(-3600)
            end = .now
        }
        if kind.isDateOnly {
            startWasSetManually = true
        }
    }

    init(entry: Entry) {
        kind = entry.kind
        start = entry.start
        end = entry.end
        startWasSetManually = true
        notes = entry.notes
        photoData = entry.photoData
        leftSeconds = entry.leftSeconds
        rightSeconds = entry.rightSeconds
        activeSide = entry.activeSide
        activeSince = entry.activeSince
        lastSide = entry.lastSide
        milkType = entry.milkType ?? .formula
        amountML = entry.amountML
        meal = entry.meal ?? .snack
        foods = entry.foods
        leftML = entry.leftML
        rightML = entry.rightML
        diaper = entry.diaper ?? .wet
        routine = entry.routine ?? .other
        title = entry.title
        value = entry.value
        detail = entry.detail
    }

    // MARK: Breastfeeding timer

    func seconds(_ side: BreastSide, at now: Date) -> Double {
        var total = side == .left ? leftSeconds : rightSeconds
        if activeSide == side, let since = activeSince { total += max(0, now.timeIntervalSince(since)) }
        return total
    }

    func totalBreastSeconds(at now: Date) -> Double {
        seconds(.left, at: now) + seconds(.right, at: now)
    }

    mutating func toggle(_ side: BreastSide, now: Date = .now) {
        if activeSide == side {
            pause(now: now)
            return
        }
        pause(now: now)
        if !startWasSetManually && leftSeconds + rightSeconds == 0 {
            start = now
        }
        activeSide = side
        activeSince = now
        lastSide = side
    }

    mutating func pause(now: Date = .now) {
        guard let side = activeSide, let since = activeSince else { return }
        let elapsed = max(0, now.timeIntervalSince(since))
        if side == .left { leftSeconds += elapsed } else { rightSeconds += elapsed }
        activeSide = nil
        activeSince = nil
    }

    var isTimerRunning: Bool { activeSide != nil }

    // MARK: Validation

    var isValid: Bool {
        switch kind {
        case .breastfeed: return isTimerRunning || leftSeconds + rightSeconds > 0
        case .combo: return isTimerRunning || leftSeconds + rightSeconds > 0 || (amountML ?? 0) > 0
        case .bottle: return (amountML ?? 0) > 0
        case .solids: return !foods.isEmpty
        case .pump: return (leftML ?? 0) + (rightML ?? 0) > 0
        case .weight, .height, .headSize: return (value ?? 0) > 0
        case .first, .milestone, .vaccine: return !title.trimmingCharacters(in: .whitespaces).isEmpty
        case .routine: return routine != .other || !detail.trimmingCharacters(in: .whitespaces).isEmpty
        case .sleep: return end.map { $0 > start } ?? true
        case .diaper, .medical: return true
        }
    }

    // MARK: Save

    func apply(to entry: Entry) {
        entry.kindRaw = kind.rawValue
        entry.start = start
        entry.notes = notes
        entry.photoData = photoData

        // Clear fields that don't belong to this kind, then set the ones that do.
        entry.leftSeconds = 0; entry.rightSeconds = 0
        entry.activeSideRaw = nil; entry.activeSince = nil; entry.lastSideRaw = nil
        entry.milkTypeRaw = nil; entry.amountML = nil
        entry.mealRaw = nil; entry.foods = []
        entry.leftML = nil; entry.rightML = nil
        entry.diaperRaw = nil
        entry.title = ""; entry.value = nil; entry.detail = ""
        entry.end = nil

        if kind.hasBreastTimer {
            entry.leftSeconds = leftSeconds
            entry.rightSeconds = rightSeconds
            entry.activeSideRaw = activeSide?.rawValue
            entry.activeSince = activeSince
            entry.lastSideRaw = lastSide?.rawValue
            if !isTimerRunning {
                entry.end = start.addingTimeInterval(leftSeconds + rightSeconds)
            }
        }
        if kind.hasBottle {
            entry.milkTypeRaw = milkType.rawValue
            entry.amountML = amountML
            entry.detail = detail.trimmingCharacters(in: .whitespaces)
        }

        switch kind {
        case .solids:
            entry.mealRaw = meal.rawValue
            entry.foods = foods
        case .pump:
            entry.leftML = leftML
            entry.rightML = rightML
        case .diaper:
            entry.diaperRaw = diaper.rawValue
            entry.detail = detail.trimmingCharacters(in: .whitespaces)
        case .sleep:
            entry.end = end
        case .routine:
            entry.title = routine.rawValue
            entry.detail = routine == .other ? detail.trimmingCharacters(in: .whitespaces) : ""
        case .first, .milestone:
            entry.title = title.trimmingCharacters(in: .whitespaces)
        case .weight, .height, .headSize:
            entry.value = value
        case .medical, .vaccine:
            entry.title = title.trimmingCharacters(in: .whitespaces)
            entry.detail = detail.trimmingCharacters(in: .whitespaces)
            entry.value = kind == .medical ? value : nil
        case .breastfeed, .bottle, .combo:
            break
        }
    }
}
