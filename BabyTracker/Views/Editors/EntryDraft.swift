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
    var beginSide: BreastSide?
    var lastSide: BreastSide?

    var milkType: MilkType = .formula
    var amountML: Double?
    /// Only used for mixed bottles; the rest of amountML is breast milk.
    var formulaML: Double?
    var breastMilkPartML: Double?

    var meal: MealType = .snack
    var foods: [String] = []

    var leftML: Double?
    var rightML: Double?
    var pumpTotalOnly = false

    var diaper: DiaperType = .wet
    var diaperColors: Set<String> = []
    var diaperTextures: Set<String> = []
    var diaperFlags: Set<String> = []

    var routine: RoutineType = .bath
    var title = ""
    var value: Double?
    var detail = ""

    init(kind: EntryKind) {
        self.kind = kind
        self.meal = MealType.suggested(for: .now)
        switch kind {
        case .sleep:
            // "Log past sleep": default to a one-hour nap that just ended.
            start = Date.now.addingTimeInterval(-3600)
            end = .now
        case .pump:
            start = Date.now.addingTimeInterval(-20 * 60)
            end = .now
        case .medical:
            detail = DoseUnit.ml.rawValue
        default:
            break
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
        beginSide = entry.beginSide
        lastSide = entry.lastSide
        milkType = entry.milkType ?? .formula
        amountML = entry.amountML
        formulaML = entry.formulaML
        if milkType == .mixed {
            breastMilkPartML = entry.breastMilkML
        }
        meal = entry.meal ?? .snack
        foods = entry.foods
        leftML = entry.leftML
        rightML = entry.rightML
        pumpTotalOnly = entry.kind == .pump && entry.leftML != nil && entry.rightML == nil
        diaper = entry.diaper ?? .wet
        diaperColors = Set(entry.diaperColors)
        diaperTextures = Set(entry.diaperTextures)
        diaperFlags = Set(entry.diaperFlags)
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
        if beginSide == nil { beginSide = side }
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

    var isBreastTimerRunning: Bool { activeSide != nil }

    // MARK: Pump timer

    var isPumpTimerRunning: Bool { kind == .pump && activeSince != nil }

    mutating func togglePumpTimer(now: Date = .now) {
        if let since = activeSince {
            end = now
            if !startWasSetManually { start = since }
            activeSince = nil
        } else {
            start = now
            startWasSetManually = false
            end = nil
            activeSince = now
        }
    }

    // MARK: Bottle

    /// Keeps amountML/formulaML consistent when the parts of a mixed bottle change.
    mutating func updateMixedTotal() {
        let total = (breastMilkPartML ?? 0) + (formulaML ?? 0)
        amountML = total > 0 ? total : nil
    }

    // MARK: Validation

    var isValid: Bool {
        switch kind {
        case .breastfeed: return isBreastTimerRunning || leftSeconds + rightSeconds > 0
        case .combo: return isBreastTimerRunning || leftSeconds + rightSeconds > 0 || (amountML ?? 0) > 0
        case .bottle: return (amountML ?? 0) > 0
        case .solids: return !foods.isEmpty
        case .pump: return isPumpTimerRunning || (leftML ?? 0) + (rightML ?? 0) > 0 || end != nil
        case .weight, .height, .headSize, .temperature: return (value ?? 0) > 0
        case .first, .milestone, .vaccine, .medical, .symptom, .appointment:
            return !title.trimmingCharacters(in: .whitespaces).isEmpty
        case .routine: return routine != .other || !detail.trimmingCharacters(in: .whitespaces).isEmpty
        case .sleep: return end.map { $0 > start } ?? true
        case .diaper: return true
        }
    }

    // MARK: Save

    func apply(to entry: Entry) {
        entry.kindRaw = kind.rawValue
        entry.start = start
        entry.notes = notes
        entry.photoData = photoData
        entry.modifiedAt = .now

        // Clear fields that don't belong to this kind, then set the ones that do.
        entry.leftSeconds = 0; entry.rightSeconds = 0
        entry.activeSideRaw = nil; entry.activeSince = nil
        entry.beginSideRaw = nil; entry.lastSideRaw = nil
        entry.milkTypeRaw = nil; entry.amountML = nil; entry.formulaML = nil
        entry.mealRaw = nil; entry.foods = []
        entry.leftML = nil; entry.rightML = nil
        entry.diaperRaw = nil; entry.diaperColors = []; entry.diaperTextures = []; entry.diaperFlags = []
        entry.title = ""; entry.value = nil; entry.detail = ""
        entry.end = nil

        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        let trimmedDetail = detail.trimmingCharacters(in: .whitespaces)

        if kind.hasBreastTimer {
            entry.leftSeconds = leftSeconds
            entry.rightSeconds = rightSeconds
            entry.activeSideRaw = activeSide?.rawValue
            entry.activeSince = activeSince
            entry.beginSideRaw = beginSide?.rawValue
            entry.lastSideRaw = lastSide?.rawValue
            if !isBreastTimerRunning {
                entry.end = start.addingTimeInterval(leftSeconds + rightSeconds)
            }
        }
        if kind.hasBottle {
            entry.milkTypeRaw = milkType.rawValue
            entry.amountML = amountML
            entry.formulaML = milkType == .mixed ? formulaML : nil
            entry.detail = milkType == .breastMilk ? "" : trimmedDetail
        }

        switch kind {
        case .solids:
            entry.mealRaw = meal.rawValue
            entry.foods = foods
        case .pump:
            entry.activeSince = activeSince
            entry.end = activeSince == nil ? end : nil
            entry.leftML = leftML
            entry.rightML = pumpTotalOnly ? nil : rightML
        case .diaper:
            entry.diaperRaw = diaper.rawValue
            let isDirty = diaper == .dirty || diaper == .mixed
            entry.diaperColors = isDirty ? DiaperColor.allCases.map(\.rawValue).filter { diaperColors.contains($0) } : []
            entry.diaperTextures = isDirty ? DiaperTexture.allCases.map(\.rawValue).filter { diaperTextures.contains($0) } : []
            entry.diaperFlags = DiaperFlag.allCases.map(\.rawValue).filter { diaperFlags.contains($0) }
            entry.detail = trimmedDetail
        case .sleep:
            entry.end = end
        case .routine:
            entry.title = routine.rawValue
            entry.detail = routine == .other ? trimmedDetail : ""
        case .first, .milestone, .symptom:
            entry.title = trimmedTitle
        case .weight, .height, .headSize, .temperature:
            entry.value = value
        case .medical:
            entry.title = trimmedTitle
            entry.value = value
            entry.detail = value == nil ? "" : trimmedDetail
        case .appointment, .vaccine:
            entry.title = trimmedTitle
            entry.detail = trimmedDetail
        case .breastfeed, .bottle, .combo:
            break
        }
    }
}
