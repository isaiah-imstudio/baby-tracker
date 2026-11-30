import SwiftUI

/// Vertical 24-hour grid with one column per day. Timed entries (sleep, feeds
/// with a timer, pumping) are drawn as tall blocks; everything else as a thin bar.
struct WeekTimelineView: View {
    static let axisWidth: CGFloat = 40
    static let hourHeight: CGFloat = 36

    let days: [Date]
    let entries: [Entry]
    let onSelect: (Entry) -> Void

    private var totalHeight: CGFloat { Self.hourHeight * 24 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    HStack(alignment: .top, spacing: 0) {
                        hourAxis
                        ForEach(days, id: \.self) { day in
                            DayColumn(day: day, entries: entries, now: context.date,
                                      totalHeight: totalHeight, onSelect: onSelect)
                                .frame(maxWidth: .infinity)
                        }
                        Color.clear.frame(width: 28)
                    }
                    .frame(height: totalHeight)
                    .background(alignment: .topLeading) { gridLines }
                    .padding(.vertical, 8)
                }
            }
            .onAppear {
                let hour = Calendar.current.component(.hour, from: .now)
                proxy.scrollTo(max(0, hour - 6), anchor: .top)
            }
        }
    }

    private var hourAxis: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(hourLabel(hour))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: Self.axisWidth, height: Self.hourHeight, alignment: .top)
                    .offset(y: -6)
                    .id(hour)
            }
        }
    }

    private var gridLines: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(hour % 6 == 0 ? Color.secondary.opacity(0.35) : Color.secondary.opacity(0.15))
                        .frame(height: 0.5)
                    Spacer(minLength: 0)
                }
                .frame(height: Self.hourHeight)
            }
        }
        .padding(.leading, Self.axisWidth)
    }

    private func hourLabel(_ hour: Int) -> String {
        guard hour % 3 == 0 else { return "" }
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour())
    }
}

private struct DayColumn: View {
    let day: Date
    let entries: [Entry]
    let now: Date
    let totalHeight: CGFloat
    let onSelect: (Entry) -> Void

    private struct Block: Identifiable {
        let entry: Entry
        let y: CGFloat
        let height: CGFloat
        let isTimed: Bool
        var id: String { entry.uuid.uuidString }
    }

    private var blocks: [Block] {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: day)
        guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        let daySeconds = dayEnd.timeIntervalSince(dayStart)

        var result: [Block] = []
        for entry in entries {
            let interval = entry.interval(at: now)
            let start = interval?.start ?? entry.start
            let end = interval?.end ?? entry.start
            guard end >= dayStart, start < dayEnd else { continue }
            let clippedStart = max(start, dayStart)
            let clippedEnd = min(end, dayEnd)
            let y = CGFloat(clippedStart.timeIntervalSince(dayStart) / daySeconds) * totalHeight
            let height = CGFloat(clippedEnd.timeIntervalSince(clippedStart) / daySeconds) * totalHeight
            result.append(Block(entry: entry, y: y, height: max(height, 5), isTimed: interval != nil))
        }
        // Draw long blocks first so short events stay visible on top.
        return result.sorted { $0.height > $1.height }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if Calendar.current.isDateInToday(day) {
                Color.accentColor.opacity(0.06)
                nowLine
            }
            ForEach(blocks) { block in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(block.entry.category.color.opacity(block.isTimed ? 0.75 : 1))
                    .frame(height: block.height)
                    .padding(.horizontal, block.isTimed ? 3 : 5)
                    .offset(y: block.y)
                    .onTapGesture { onSelect(block.entry) }
                    .accessibilityElement()
                    .accessibilityLabel("\(block.entry.headline()), \(block.entry.timeLabel)")
                    .accessibilityAddTraits(.isButton)
            }
        }
        .frame(height: totalHeight, alignment: .top)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var nowLine: some View {
        let dayStart = Calendar.current.startOfDay(for: day)
        let fraction = now.timeIntervalSince(dayStart) / 86_400
        return Rectangle()
            .fill(Color.red)
            .frame(height: 1.5)
            .offset(y: CGFloat(fraction) * totalHeight)
    }
}
