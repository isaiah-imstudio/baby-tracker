import Foundation

enum VolumeUnit: String, CaseIterable, Identifiable {
    case ml, oz
    var id: String { rawValue }
    var label: String { self == .ml ? "mL" : "oz" }
    static let mlPerOz = 29.5735

    func display(fromML ml: Double) -> Double { self == .ml ? ml : ml / Self.mlPerOz }
    func ml(fromDisplay value: Double) -> Double { self == .ml ? value : value * Self.mlPerOz }

    func format(_ ml: Double) -> String {
        switch self {
        case .ml: "\(Int(ml.rounded())) mL"
        case .oz: String(format: "%.1f oz", ml / Self.mlPerOz)
        }
    }

    static var localeDefault: VolumeUnit { Locale.current.measurementSystem == .us ? .oz : .ml }
}

enum MeasureSystem: String, CaseIterable, Identifiable {
    case metric, imperial
    var id: String { rawValue }
    var title: String { self == .metric ? "Metric (kg, cm)" : "Imperial (lb, in)" }

    var weightLabel: String { self == .metric ? "kg" : "lb" }
    var lengthLabel: String { self == .metric ? "cm" : "in" }
    var temperatureLabel: String { self == .metric ? "°C" : "°F" }

    func displayWeight(kg: Double) -> Double { self == .metric ? kg : kg * 2.20462 }
    func kg(fromDisplay v: Double) -> Double { self == .metric ? v : v / 2.20462 }
    func displayLength(cm: Double) -> Double { self == .metric ? cm : cm / 2.54 }
    func cm(fromDisplay v: Double) -> Double { self == .metric ? v : v * 2.54 }
    func displayTemperature(c: Double) -> Double { self == .metric ? c : c * 9 / 5 + 32 }
    func celsius(fromDisplay v: Double) -> Double { self == .metric ? v : (v - 32) * 5 / 9 }

    func formatWeight(kg: Double) -> String {
        switch self {
        case .metric:
            return String(format: "%.2f kg", kg)
        case .imperial:
            let totalOz = (kg * 35.274).rounded()
            let lb = Int(totalOz) / 16, oz = Int(totalOz) % 16
            return oz == 0 ? "\(lb) lb" : "\(lb) lb \(oz) oz"
        }
    }

    func formatLength(cm: Double) -> String {
        switch self {
        case .metric: String(format: "%.1f cm", cm)
        case .imperial: Fmt.number(cm / 2.54) + " in"
        }
    }

    func formatTemperature(c: Double) -> String {
        Fmt.number(displayTemperature(c: c), maxFraction: 1) + " " + temperatureLabel
    }

    static var localeDefault: MeasureSystem { Locale.current.measurementSystem == .us ? .imperial : .metric }
}

enum Fmt {
    /// "1h 6m", "54m", or with seconds "15m 41s".
    static func duration(_ seconds: TimeInterval, showSeconds: Bool = false) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        if showSeconds { return m > 0 ? "\(m)m \(s)s" : "\(s)s" }
        return "\(m)m"
    }

    /// Stopwatch style "12:05" or "1:02:05".
    static func stopwatch(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func ago(_ date: Date, now: Date = .now) -> String {
        let s = now.timeIntervalSince(date)
        if s < 60 { return "Just now" }
        if s < 48 * 3600 { return duration(s) + " ago" }
        return "\(Int(s / 86400)) days ago"
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func shortDate(_ date: Date) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        return sameYear
            ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// Time with a day prefix when the date isn't today.
    static func dayAndTime(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return time(date) }
        if cal.isDateInYesterday(date) { return "Yesterday " + time(date) }
        return shortDate(date) + ", " + time(date)
    }

    static func number(_ value: Double, maxFraction: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(0...maxFraction)))
    }
}

extension Entry {
    /// Label for the left side of a row: time, time range, or date.
    var timeLabel: String {
        if kind.isDateOnly { return Fmt.shortDate(start) }
        if kind == .sleep || kind == .pump, let end, !isTimerRunning {
            return Fmt.dayAndTime(start) + " – " + Fmt.time(end)
        }
        return Fmt.dayAndTime(start)
    }

    func headline() -> String {
        switch kind {
        case .breastfeed: return "Breastfeed"
        case .bottle: return milkType?.longTitle ?? "Bottle"
        case .solids: return meal?.title ?? "Solids"
        case .combo: return "Combo Feed"
        case .pump: return isTimerRunning ? "Pumping" : "Pump"
        case .diaper: return diaper?.title ?? "Diaper"
        case .sleep: return isTimerRunning ? "Sleeping" : "Sleep"
        case .routine: return routineTitle
        case .first, .milestone: return title.isEmpty ? kind.title : title
        case .weight, .height, .headSize, .temperature: return kind.title
        case .medical, .symptom, .appointment, .vaccine: return title.isEmpty ? kind.title : title
        }
    }

    func bottleText(volume: VolumeUnit) -> String? {
        guard let amountML else { return nil }
        if milkType == .mixed, let formulaML {
            let breast = max(0, amountML - formulaML)
            return "\(volume.format(amountML)) (\(volume.format(breast)) breast milk, \(volume.format(formulaML)) formula)"
        }
        return volume.format(amountML)
    }

    var diaperDetailText: String {
        let colors = diaperColors.compactMap { DiaperColor(rawValue: $0)?.title }
        let textures = diaperTextures.compactMap { DiaperTexture(rawValue: $0)?.title }
        let flags = diaperFlags.compactMap { DiaperFlag(rawValue: $0)?.title }
        var parts: [String] = []
        if !colors.isEmpty { parts.append(colors.joined(separator: "/")) }
        if !textures.isEmpty { parts.append(textures.joined(separator: ", ")) }
        parts.append(contentsOf: flags)
        if !detail.isEmpty { parts.append(detail) }
        return parts.joined(separator: " · ")
    }

    var doseText: String? {
        guard let value else { return nil }
        return Fmt.number(value) + (detail.isEmpty ? "" : " " + detail)
    }

    func detailText(now: Date = .now, volume: VolumeUnit, system: MeasureSystem) -> String {
        var parts: [String] = []
        switch kind {
        case .breastfeed, .combo:
            let l = seconds(for: .left, at: now), r = seconds(for: .right, at: now)
            if isTimerRunning {
                parts.append("Timer running · " + Fmt.duration(l + r, showSeconds: true))
            } else {
                parts.append(Fmt.duration(l + r, showSeconds: true))
            }
            if l > 0 && r > 0 {
                parts.append("L \(Fmt.duration(l)), R \(Fmt.duration(r))")
            } else if let side = lastSide {
                parts.append(side.title)
            }
            if kind == .combo, let bottle = bottleText(volume: volume) {
                parts.append((milkType?.title ?? "Bottle") + " " + bottle)
            }
        case .bottle:
            if let bottle = bottleText(volume: volume) { parts.append(bottle) }
            if !detail.isEmpty { parts.append(detail) }
        case .solids:
            if !foods.isEmpty { parts.append(foods.joined(separator: ", ")) }
        case .pump:
            if let interval = interval(at: now) {
                parts.append((isTimerRunning ? "Timer running · " : "") + Fmt.duration(interval.duration, showSeconds: isTimerRunning))
            }
            if let total = pumpTotalML { parts.append(volume.format(total)) }
            if let l = leftML, let r = rightML { parts.append("L \(volume.format(l)), R \(volume.format(r))") }
        case .sleep:
            if let interval = interval(at: now) { parts.append(Fmt.duration(interval.duration)) }
        case .diaper:
            let text = diaperDetailText
            if !text.isEmpty { parts.append(text) }
        case .weight:
            if let value { parts.append(system.formatWeight(kg: value)) }
        case .height, .headSize:
            if let value { parts.append(system.formatLength(cm: value)) }
        case .temperature:
            if let value { parts.append(system.formatTemperature(c: value)) }
        case .medical:
            if let dose = doseText { parts.append(dose) }
        case .appointment, .vaccine:
            if !detail.isEmpty { parts.append(detail) }
        case .routine, .first, .milestone, .symptom:
            break
        }
        return parts.joined(separator: " · ")
    }

    /// Short value for summary rows (e.g. "17 lb 10 oz", "130 mL").
    func valueText(volume: VolumeUnit, system: MeasureSystem) -> String? {
        switch kind {
        case .weight: value.map { system.formatWeight(kg: $0) }
        case .height, .headSize: value.map { system.formatLength(cm: $0) }
        case .temperature: value.map { system.formatTemperature(c: $0) }
        case .bottle: amountML.map { volume.format($0) }
        case .pump: pumpTotalML.map { volume.format($0) }
        case .medical: doseText
        default: nil
        }
    }
}
