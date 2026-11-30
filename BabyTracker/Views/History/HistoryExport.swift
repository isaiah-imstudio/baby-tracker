import SwiftUI
import UniformTypeIdentifiers

/// CSV export of entries, shared through the system share sheet.
struct HistoryExport: Transferable {
    let filename: String
    let csv: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(export.filename)
            try export.csv.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }

    static func make(childName: String, entries: [Entry], label: String,
                     volume: VolumeUnit, system: MeasureSystem) -> HistoryExport {
        let now = Date.now
        let dateFormat = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        var rows = [["Date", "Start", "End", "Activity", "Type", "Details", "Notes"]]
        for entry in entries.sorted(by: { $0.start < $1.start }) {
            let end = entry.interval(at: now)?.end
            rows.append([
                entry.start.formatted(dateFormat),
                entry.kind.isDateOnly ? "" : Fmt.time(entry.start),
                end.map(Fmt.time) ?? "",
                entry.category.title,
                entry.headline(),
                entry.detailText(now: now, volume: volume, system: system),
                entry.notes,
            ])
        }
        let csv = rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n")
        let safeName = childName.isEmpty ? "Baby" : childName.replacingOccurrences(of: "/", with: "-")
        let stamp = now.formatted(dateFormat)
        return HistoryExport(filename: "\(safeName) history (\(label)) \(stamp).csv", csv: csv)
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
