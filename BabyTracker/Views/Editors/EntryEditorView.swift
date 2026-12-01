import SwiftUI
import SwiftData

/// Sheet for creating or editing any kind of entry.
struct EntryEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ActivityPreferencesStore.self) private var preferences

    @AppStorage("volumeUnit") private var volumeUnit: VolumeUnit = .localeDefault
    @AppStorage("measurementSystem") private var system: MeasureSystem = .localeDefault

    @Query(sort: \Entry.start, order: .reverse) private var allEntries: [Entry]

    let child: Child
    private let existing: Entry?
    @State private var draft: EntryDraft
    @State private var confirmingDelete = false

    init(target: EditorTarget, child: Child) {
        self.child = child
        switch target {
        case .new(let kind):
            existing = nil
            _draft = State(initialValue: EntryDraft(kind: kind))
        case .edit(let entry):
            existing = entry
            _draft = State(initialValue: EntryDraft(entry: entry))
        }
    }

    private var childEntries: [Entry] {
        allEntries.filter { $0.child?.uuid == child.uuid && $0.uuid != existing?.uuid }
    }

    private var previousSide: BreastSide? {
        childEntries.first { $0.kind.hasBreastTimer && $0.lastSide != nil }?.lastSide
    }

    private var lastBottleAmount: Double? {
        let bottles = childEntries.filter { $0.kind.hasBottle && ($0.amountML ?? 0) > 0 && $0.milkType != .mixed }
        return (bottles.first { $0.milkType == draft.milkType } ?? bottles.first)?.amountML
    }

    /// Formula brands used before, most recent first.
    private var formulaBrands: [String] {
        var seen = Set<String>()
        return childEntries.compactMap { entry -> String? in
            guard entry.kind.hasBottle, !entry.detail.isEmpty, seen.insert(entry.detail.lowercased()).inserted else { return nil }
            return entry.detail
        }
    }

    /// Custom routine names used before.
    private var customRoutines: [String] {
        var seen = Set<String>()
        return allEntries.compactMap { entry -> String? in
            guard entry.kind == .routine, entry.routine == .other, !entry.detail.isEmpty,
                  seen.insert(entry.detail.lowercased()).inserted else { return nil }
            return entry.detail
        }
    }

    /// Previous titles of the same kind (medications, symptoms, visits), most recent first.
    private var previousTitles: [String] {
        var seen = Set<String>()
        return childEntries.compactMap { entry -> String? in
            guard entry.kind == draft.kind, !entry.title.isEmpty,
                  seen.insert(entry.title.lowercased()).inserted else { return nil }
            return entry.title
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                kindSections
                NotesAndPhotoSections(notes: $draft.notes, photoData: $draft.photoData)
                if let existing, !existing.loggedBy.isEmpty {
                    Section {
                        LabeledContent("Logged By", value: existing.loggedBy)
                    }
                }
                if existing != nil {
                    Section {
                        Button("Delete Entry", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(draft.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!draft.isValid)
                }
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let existing { context.delete(existing) }
                    try? context.save()
                    dismiss()
                }
            }
            .onAppear {
                if existing == nil && draft.kind.hasBottle {
                    let enabled = preferences.prefs.enabledMilkTypes
                    let last = childEntries.first { $0.kind.hasBottle }
                    draft.milkType = last?.milkType.flatMap { enabled.contains($0) ? $0 : nil } ?? enabled[0]
                    if draft.milkType == .formula, let brand = formulaBrands.first { draft.detail = brand }
                }
            }
        }
    }

    @ViewBuilder
    private var kindSections: some View {
        switch draft.kind {
        case .breastfeed:
            BreastfeedSection(draft: $draft, previousSide: previousSide)
        case .combo:
            BreastfeedSection(draft: $draft, previousSide: previousSide)
            bottleSection(showTime: false)
        case .bottle:
            bottleSection(showTime: true)
        case .solids:
            SolidsSection(draft: $draft, child: child)
        case .pump:
            pumpSections
        case .diaper:
            diaperSections
        case .sleep:
            sleepSection
        case .routine:
            routineSection
        case .first:
            titleSection(placeholder: "What happened?", suggestions: Suggestions.firsts)
            Section { DatePicker("Date", selection: $draft.start, displayedComponents: .date) }
        case .milestone:
            titleSection(placeholder: "Milestone", suggestions: Suggestions.milestones)
            Section { DatePicker("Date", selection: $draft.start, displayedComponents: .date) }
        case .weight:
            Section {
                MeasurementField(title: "Weight", value: $draft.value, unitLabel: system.weightLabel,
                                 toDisplay: system.displayWeight(kg:), fromDisplay: system.kg(fromDisplay:))
                DatePicker("Date", selection: $draft.start, displayedComponents: .date)
            }
        case .height, .headSize:
            Section {
                MeasurementField(title: draft.kind.title, value: $draft.value, unitLabel: system.lengthLabel,
                                 toDisplay: system.displayLength(cm:), fromDisplay: system.cm(fromDisplay:))
                DatePicker("Date", selection: $draft.start, displayedComponents: .date)
            }
        case .temperature:
            Section {
                MeasurementField(title: "Temperature", value: $draft.value, unitLabel: system.temperatureLabel,
                                 toDisplay: system.displayTemperature(c:), fromDisplay: system.celsius(fromDisplay:))
                DatePicker("Time", selection: $draft.start)
            }
        case .medical:
            titleSection(placeholder: "Medication", suggestions: previousTitles + Suggestions.medications)
            Section {
                MeasurementField(title: "Dose", value: $draft.value, unitLabel: "",
                                 toDisplay: { $0 }, fromDisplay: { $0 })
                Picker("Unit", selection: $draft.detail) {
                    ForEach(DoseUnit.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                DatePicker("Time", selection: $draft.start)
            }
        case .symptom:
            titleSection(placeholder: "Symptom", suggestions: previousTitles + Suggestions.symptoms)
            Section { DatePicker("Time", selection: $draft.start) }
        case .appointment:
            titleSection(placeholder: "Reason for visit", suggestions: previousTitles + Suggestions.appointments)
            Section {
                TextField("Doctor or clinic (optional)", text: $draft.detail)
                DatePicker("Time", selection: $draft.start)
            }
        case .vaccine:
            titleSection(placeholder: "Vaccine", suggestions: Suggestions.vaccines)
            Section {
                TextField("Dose or notes (e.g. Dose 2)", text: $draft.detail)
                DatePicker("Date", selection: $draft.start, displayedComponents: .date)
            }
        }
    }

    private func bottleSection(showTime: Bool) -> some View {
        Section(draft.kind == .combo ? "Bottle" : "") {
            let milkTypes = preferences.prefs.enabledMilkTypes
            if milkTypes.count > 1 {
                Picker("Milk", selection: $draft.milkType) {
                    ForEach(milkTypes) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if showTime {
                DatePicker("Time", selection: $draft.start)
            }
            if draft.milkType == .mixed {
                MeasurementField(title: "Breast Milk", value: Binding(
                    get: { draft.breastMilkPartML },
                    set: { draft.breastMilkPartML = $0; draft.updateMixedTotal() }
                ), unitLabel: volumeUnit.label,
                   toDisplay: volumeUnit.display(fromML:), fromDisplay: volumeUnit.ml(fromDisplay:))
                MeasurementField(title: "Formula", value: Binding(
                    get: { draft.formulaML },
                    set: { draft.formulaML = $0; draft.updateMixedTotal() }
                ), unitLabel: volumeUnit.label,
                   toDisplay: volumeUnit.display(fromML:), fromDisplay: volumeUnit.ml(fromDisplay:))
                LabeledContent("Total", value: volumeUnit.format(draft.amountML ?? 0))
            } else {
                MeasurementField(title: "Amount", value: $draft.amountML, unitLabel: volumeUnit.label,
                                 toDisplay: volumeUnit.display(fromML:), fromDisplay: volumeUnit.ml(fromDisplay:))
                if draft.amountML == nil, let last = lastBottleAmount {
                    Button("Use last amount: \(volumeUnit.format(last))", systemImage: "arrow.counterclockwise") {
                        draft.amountML = last
                    }
                }
            }
            if draft.milkType != .breastMilk {
                HStack {
                    TextField("Formula brand", text: $draft.detail)
                    if !formulaBrands.isEmpty {
                        Menu {
                            ForEach(formulaBrands, id: \.self) { brand in
                                Button(brand) { draft.detail = brand }
                            }
                        } label: {
                            Image(systemName: "list.bullet.circle").imageScale(.large)
                        }
                        .accessibilityLabel("Previous formula brands")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var pumpSections: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 10) {
                    Text(Fmt.stopwatch(pumpElapsed(at: context.date)))
                        .font(.system(size: 40, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(draft.isPumpTimerRunning ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    Button {
                        draft.togglePumpTimer()
                    } label: {
                        Label(draft.isPumpTimerRunning ? "Stop" : "Start Timer",
                              systemImage: draft.isPumpTimerRunning ? "stop.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
        }
        Section {
            DatePicker("Start", selection: Binding(
                get: { draft.start },
                set: { draft.start = $0; draft.startWasSetManually = true }
            ))
            if !draft.isPumpTimerRunning {
                DatePicker("End", selection: Binding(
                    get: { draft.end ?? draft.start },
                    set: { draft.end = $0 }
                ), in: draft.start...)
            }
        }
        Section {
            Picker("Amount", selection: $draft.pumpTotalOnly) {
                Text("Left & Right").tag(false)
                Text("Total").tag(true)
            }
            .pickerStyle(.segmented)
            if draft.pumpTotalOnly {
                MeasurementField(title: "Total", value: $draft.leftML, unitLabel: volumeUnit.label,
                                 toDisplay: volumeUnit.display(fromML:), fromDisplay: volumeUnit.ml(fromDisplay:))
            } else {
                MeasurementField(title: "Left", value: $draft.leftML, unitLabel: volumeUnit.label,
                                 toDisplay: volumeUnit.display(fromML:), fromDisplay: volumeUnit.ml(fromDisplay:))
                MeasurementField(title: "Right", value: $draft.rightML, unitLabel: volumeUnit.label,
                                 toDisplay: volumeUnit.display(fromML:), fromDisplay: volumeUnit.ml(fromDisplay:))
                LabeledContent("Total", value: volumeUnit.format((draft.leftML ?? 0) + (draft.rightML ?? 0)))
            }
        }
    }

    private func pumpElapsed(at now: Date) -> TimeInterval {
        if let since = draft.activeSince { return now.timeIntervalSince(since) }
        guard let end = draft.end else { return 0 }
        return max(0, end.timeIntervalSince(draft.start))
    }

    @ViewBuilder
    private var diaperSections: some View {
        Section {
            Picker("Type", selection: $draft.diaper) {
                ForEach(DiaperType.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        Section { DatePicker("Time", selection: $draft.start) }
        if draft.diaper == .dirty || draft.diaper == .mixed {
            Section("Color") {
                ChipGrid(items: DiaperColor.allCases.map { ChipItem(id: $0.rawValue, title: $0.title, swatch: $0.swatch) },
                         selection: $draft.diaperColors)
            }
            Section("Texture") {
                ChipGrid(items: DiaperTexture.allCases.map { ChipItem(id: $0.rawValue, title: $0.title) },
                         selection: $draft.diaperTextures)
            }
        }
        Section("Other") {
            ChipGrid(items: DiaperFlag.allCases.map { ChipItem(id: $0.rawValue, title: $0.title) },
                     selection: $draft.diaperFlags)
            if !draft.detail.isEmpty {
                TextField("Details", text: $draft.detail)
            }
        }
    }

    private var sleepSection: some View {
        Section {
            DatePicker("Fell Asleep", selection: $draft.start)
            Toggle("Still Sleeping", isOn: Binding(
                get: { draft.end == nil },
                set: { draft.end = $0 ? nil : max(draft.start, Date.now) }
            ))
            if let end = draft.end {
                DatePicker("Woke Up", selection: Binding(get: { end }, set: { draft.end = $0 }), in: draft.start...)
                LabeledContent("Duration", value: Fmt.duration(end.timeIntervalSince(draft.start)))
            }
        } footer: {
            if draft.end != nil && !draft.isValid {
                Text("Wake time must be after the start time.")
            }
        }
    }

    private var routineSection: some View {
        Group {
            Section {
                Picker("Routine", selection: $draft.routine) {
                    ForEach(RoutineType.allCases) { type in
                        Label(type == .other ? "Custom" : type.title, systemImage: type.systemImage).tag(type)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            if draft.routine == .other {
                Section("Custom Routine") {
                    TextField("Name", text: $draft.detail)
                    ForEach(customRoutines, id: \.self) { name in
                        Button {
                            draft.detail = name
                        } label: {
                            HStack {
                                Text(name).foregroundStyle(.primary)
                                Spacer()
                                if draft.detail == name { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                    }
                }
            }
            Section { DatePicker("Time", selection: $draft.start) }
        }
    }

    private func titleSection(placeholder: String, suggestions: [String]) -> some View {
        Section {
            HStack {
                TextField(placeholder, text: $draft.title)
                Menu {
                    ForEach(Self.uniqued(suggestions), id: \.self) { s in
                        Button(s) { draft.title = s }
                    }
                } label: {
                    Image(systemName: "list.bullet.circle")
                        .imageScale(.large)
                }
                .accessibilityLabel("Suggestions")
            }
        }
    }

    private static func uniqued(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0.lowercased()).inserted }
    }

    private func save() {
        let entry: Entry
        if let existing {
            entry = existing
        } else {
            entry = Entry(kind: draft.kind, start: draft.start)
            context.insert(entry)
            entry.assign(to: child)
            entry.loggedBy = CurrentCaregiver.name(in: context)
        }
        draft.apply(to: entry)

        if !draft.foods.isEmpty, let foods = try? context.fetch(FetchDescriptor<Food>()) {
            let names = Set(draft.foods.map { $0.lowercased() })
            for food in foods where names.contains(food.name.lowercased()) {
                if (food.lastUsedAt ?? .distantPast) < draft.start {
                    food.lastUsedAt = draft.start
                    food.modifiedAt = .now
                }
            }
        }
        try? context.save()
        dismiss()
    }
}

struct ChipItem: Identifiable {
    let id: String
    let title: String
    var swatch: Color? = nil
}

/// Tap-to-toggle chips for multi-select options.
struct ChipGrid: View {
    let items: [ChipItem]
    @Binding var selection: Set<String>

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(items) { item in
                let isOn = selection.contains(item.id)
                Button {
                    if isOn { selection.remove(item.id) } else { selection.insert(item.id) }
                } label: {
                    HStack(spacing: 6) {
                        if let swatch = item.swatch {
                            Circle().fill(swatch).frame(width: 12, height: 12)
                                .overlay(Circle().stroke(Color.secondary.opacity(0.4), lineWidth: 0.5))
                        }
                        Text(item.title).font(.subheadline)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(isOn ? Color.accentColor.opacity(0.18) : Color(uiColor: .tertiarySystemFill), in: Capsule())
                    .overlay(Capsule().stroke(isOn ? Color.accentColor : Color.clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Breastfeeding

struct BreastfeedSection: View {
    @Binding var draft: EntryDraft
    let previousSide: BreastSide?

    var body: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 12) {
                    sideColumn(.left, now: context.date)
                    sideColumn(.right, now: context.date)
                }
                .padding(.vertical, 8)
            }
        } footer: {
            if let previousSide {
                Text("Last feed ended on the \(previousSide.title.lowercased()) side.")
            }
        }

        Section {
            DatePicker("Start Time", selection: Binding(
                get: { draft.start },
                set: { draft.start = $0; draft.startWasSetManually = true }
            ))
            TimelineView(.periodic(from: .now, by: 1)) { context in
                LabeledContent("Total Time", value: Fmt.duration(draft.totalBreastSeconds(at: context.date), showSeconds: true))
            }
            DisclosureGroup("Adjust Durations") {
                minuteStepper(.left)
                minuteStepper(.right)
            }
        }
    }

    private func sideColumn(_ side: BreastSide, now: Date) -> some View {
        let isActive = draft.activeSide == side
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(side.title).font(.subheadline.weight(.semibold))
                if previousSide == side {
                    Text("LAST")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(.tint)
                }
            }
            Text(Fmt.stopwatch(draft.seconds(side, at: now)))
                .font(.system(size: 34, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            if isActive {
                Button { draft.toggle(side) } label: {
                    Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button { draft.toggle(side) } label: {
                    Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func minuteStepper(_ side: BreastSide) -> some View {
        let minutes = Int((side == .left ? draft.leftSeconds : draft.rightSeconds) / 60)
        return Stepper("\(side.title): \(minutes) min", value: Binding(
            get: { minutes },
            set: { newValue in
                draft.pause()
                let seconds = Double(max(0, newValue)) * 60
                if side == .left { draft.leftSeconds = seconds } else { draft.rightSeconds = seconds }
                if draft.lastSide == nil { draft.lastSide = side }
            }
        ), in: 0...180)
    }
}

// MARK: - Solids

struct SolidsSection: View {
    @Binding var draft: EntryDraft
    let child: Child

    @Query private var foods: [Food]
    @Query(sort: \Entry.start, order: .reverse) private var allEntries: [Entry]

    private var eatenBefore: Set<String> {
        FoodHistory.eatenBefore(by: child, in: allEntries, before: draft.start)
    }

    var body: some View {
        Section {
            Picker("Meal", selection: $draft.meal) {
                ForEach(MealType.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        Section {
            DatePicker("Time", selection: $draft.start)
        }
        Section {
            ForEach(draft.foods, id: \.self) { name in
                let group = foods.first { $0.name == name }?.group ?? .other
                FoodLabel(name: name, group: group, eatenBefore: eatenBefore.contains(name))
            }
            .onDelete { draft.foods.remove(atOffsets: $0) }
            NavigationLink {
                FoodPickerView(selected: $draft.foods, eatenBefore: eatenBefore)
            } label: {
                Label(draft.foods.isEmpty ? "Choose Foods" : "Add or Remove Foods", systemImage: "plus.circle")
            }
        } header: {
            Text("Foods")
        } footer: {
            if !draft.foods.isEmpty && draft.foods.contains(where: { !eatenBefore.contains($0) }) {
                Text("Foods marked New are a first for \(child.name).")
            }
        }
    }
}

enum FoodHistory {
    /// Food names this child has had in solids or combo entries logged before `date`.
    static func eatenBefore(by child: Child, in entries: [Entry], before date: Date) -> Set<String> {
        var names = Set<String>()
        for entry in entries where entry.kind == .solids
            && entry.child?.uuid == child.uuid
            && entry.start < date {
            names.formUnion(entry.foods)
        }
        return names
    }
}

struct FoodLabel: View {
    let name: String
    let group: FoodGroup
    let eatenBefore: Bool

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(systemImage: group.systemImage, color: group.color, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                Text(group.title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if eatenBefore {
                Label("Eaten before", systemImage: "checkmark.seal.fill")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.green)
                    .accessibilityLabel("Eaten before")
            } else {
                Text("New")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.15), in: Capsule())
                    .foregroundStyle(.orange)
            }
        }
    }
}
