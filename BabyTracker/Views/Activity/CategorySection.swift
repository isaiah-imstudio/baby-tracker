import SwiftUI
import SwiftData

/// One activity category on the Activity tab: a header with an add control,
/// a "last entry" summary, and today's entries behind a Show/Hide toggle.
struct CategorySection: View {
    let category: ActivityCategory
    let entries: [Entry]
    let child: Child
    @Binding var isExpanded: Bool
    let open: (EditorTarget) -> Void

    @Environment(\.modelContext) private var context
    @Environment(ActivityPreferencesStore.self) private var preferences
    @AppStorage("volumeUnit") private var volumeUnit: VolumeUnit = .localeDefault
    @AppStorage("measurementSystem") private var system: MeasureSystem = .localeDefault

    private var kinds: [EntryKind] { preferences.prefs.enabledKinds(in: category) }
    private var visibleEntries: [Entry] { entries.filter { kinds.contains($0.kind) } }
    private var runningSleep: Entry? { visibleEntries.first { $0.kind == .sleep && $0.isTimerRunning } }
    private var runningPump: Entry? { visibleEntries.first { $0.kind == .pump && $0.isTimerRunning } }

    private var todayEntries: [Entry] {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        return visibleEntries.filter {
            !$0.isTimerRunning && ($0.start >= startOfToday || ($0.end ?? .distantPast) >= startOfToday)
        }
    }

    var body: some View {
        Section {
            switch category {
            case .growth, .health:
                metricRows
            case .firsts:
                firstsRows
            default:
                timelineRows
            }
        } header: {
            header
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Label(category.title, icon: category.systemImage)
                .font(.headline)
                .foregroundStyle(category.color)
            Spacer()
            addControl
                .font(.title2)
                .labelStyle(.iconOnly)
        }
        .textCase(nil)
    }

    @ViewBuilder
    private var addControl: some View {
        if category == .pump {
            if let running = runningPump {
                Button {
                    running.end = .now
                    running.activeSince = nil
                    running.modifiedAt = .now
                    try? context.save()
                    open(.edit(running))
                } label: {
                    Label("Stop Pump Timer", systemImage: "stop.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(category.color)
            } else {
                Menu {
                    Button("Start Pump Timer", systemImage: "timer") { startTimer(.pump) }
                    Button("Log Pump Session", systemImage: "plus") { open(.new(.pump)) }
                } label: {
                    Label("Add Pump", systemImage: "plus.circle.fill")
                }
            }
        } else if category == .sleep {
            if let running = runningSleep {
                Button {
                    running.end = .now
                    running.modifiedAt = .now
                    try? context.save()
                } label: {
                    Label("Stop Sleep Timer", systemImage: "stop.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(category.color)
            } else {
                Menu {
                    Button("Start Sleep Timer", systemImage: "timer") { startTimer(.sleep) }
                    Button("Log Past Sleep", systemImage: "plus") { open(.new(.sleep)) }
                } label: {
                    Label("Add Sleep", systemImage: "plus.circle.fill")
                }
            }
        } else if kinds.count == 1, let kind = kinds.first {
            Button {
                open(.new(kind))
            } label: {
                Label("Add \(kind.title)", systemImage: "plus.circle.fill")
            }
        } else {
            Menu {
                ForEach(kinds) { kind in
                    Button { open(.new(kind)) } label: { Label(kind.title, icon: kind.systemImage) }
                }
            } label: {
                Label("Add \(category.title)", systemImage: "plus.circle.fill")
            }
        }
    }

    private func startTimer(_ kind: EntryKind) {
        let entry = Entry(kind: kind, start: .now)
        context.insert(entry)
        entry.assign(to: child)
        entry.loggedBy = CurrentCaregiver.name(in: context)
        if kind == .pump { entry.activeSince = entry.start }
        try? context.save()
    }

    // MARK: Feed, pump, diaper, sleep, routine

    @ViewBuilder
    private var timelineRows: some View {
        if let last = visibleEntries.first {
            TimelineView(.periodic(from: .now, by: last.isTimerRunning ? 1 : 30)) { context in
                summaryRow(last: last, now: context.date)
            }
        } else {
            Text("No entries yet")
                .foregroundStyle(.secondary)
        }

        ForEach(visibleEntries.filter(\.isTimerRunning)) { entry in
            EntryRow(entry: entry) { open(.edit(entry)) }
        }

        let today = todayEntries
        if !today.isEmpty {
            Button {
                withAnimation { isExpanded.toggle() }
            } label: {
                HStack {
                    Text(isExpanded ? "Show Less" : "Show Today (\(today.count))")
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)

            if isExpanded {
                ForEach(today) { entry in
                    EntryRow(entry: entry) { open(.edit(entry)) }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(today[index]) }
                    try? context.save()
                }
            }
        }

        if !visibleEntries.isEmpty {
            NavigationLink {
                CategoryHistoryView(title: category.title, kinds: Set(kinds), child: child)
            } label: {
                Text("All \(category.title) Entries")
            }
        }
    }

    private func summaryRow(last: Entry, now: Date) -> some View {
        HStack(spacing: 12) {
            CategoryIcon(systemImage: category.systemImage, color: category.color, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(summaryTitle(last)).font(.headline)
                Text(summarySubtitle(last, now: now))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let value = summaryValue(last, now: now) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(value.text)
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                    if let caption = value.caption {
                        Text(caption).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func summaryTitle(_ last: Entry) -> String {
        switch category {
        case .feed: last.isTimerRunning ? "Feeding now" : "Last feeding"
        case .pump: "Last session"
        case .diaper: "Last change"
        case .sleep: last.isTimerRunning ? "Sleeping" : "Last sleep"
        default: last.headline()
        }
    }

    private func summarySubtitle(_ last: Entry, now: Date) -> String {
        if last.isTimerRunning { return "Started \(Fmt.time(last.start))" }
        if last.kind == .sleep, let end = last.end { return "Woke up \(Fmt.ago(end, now: now).lowercased())" }
        return Fmt.ago(last.start, now: now)
    }

    private func summaryValue(_ last: Entry, now: Date) -> (text: String, caption: String?)? {
        switch category {
        case .feed:
            if let side = visibleEntries.first(where: { $0.kind.hasBreastTimer && $0.lastSide != nil })?.lastSide {
                return (text: side.title, caption: "last side")
            }
            return last.valueText(volume: volumeUnit, system: system).map { (text: $0, caption: String?.none) }
        case .pump:
            return last.valueText(volume: volumeUnit, system: system).map { (text: $0, caption: String?.none) }
        case .diaper:
            return last.diaper.map { (text: $0.title, caption: String?.none) }
        case .sleep:
            guard let interval = last.interval(at: now) else { return nil }
            return (text: Fmt.duration(interval.duration), caption: last.isTimerRunning ? "so far" : "duration")
        default:
            return nil
        }
    }

    // MARK: Growth & health

    @ViewBuilder
    private var metricRows: some View {
        ForEach(kinds) { kind in
            let latest = visibleEntries.first { $0.kind == kind }
            NavigationLink {
                CategoryHistoryView(title: kind.title, kinds: [kind], child: child)
            } label: {
                HStack(spacing: 12) {
                    CategoryIcon(systemImage: kind.systemImage, color: category.color, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                        Text(metricSubtitle(latest))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let value = latest?.valueText(volume: volumeUnit, system: system) {
                        Text(value).monospacedDigit()
                    }
                }
            }
        }
    }

    private func metricSubtitle(_ latest: Entry?) -> String {
        guard let latest else { return "No entries yet" }
        switch latest.kind {
        case .milestone, .medical, .symptom, .appointment, .vaccine:
            return latest.headline() + " · " + Fmt.shortDate(latest.start)
        default:
            return Fmt.shortDate(latest.start)
        }
    }

    // MARK: Baby firsts

    @ViewBuilder
    private var firstsRows: some View {
        if visibleEntries.isEmpty {
            Text("No firsts logged yet")
                .foregroundStyle(.secondary)
        } else {
            ForEach(visibleEntries.prefix(3)) { entry in
                EntryRow(entry: entry) { open(.edit(entry)) }
            }
            NavigationLink("Show All") {
                CategoryHistoryView(title: category.title, kinds: Set(kinds), child: child)
            }
        }
    }
}
