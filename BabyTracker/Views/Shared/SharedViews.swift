import SwiftUI
import SwiftData
import PhotosUI

/// What the entry editor sheet should show.
enum EditorTarget: Identifiable {
    case new(EntryKind)
    case edit(Entry)

    var id: String {
        switch self {
        case .new(let kind): "new-\(kind.rawValue)"
        case .edit(let entry): entry.uuid.uuidString
        }
    }
}

/// Resolves the currently selected child from the shared app setting.
struct SelectedChild {
    static let storageKey = "selectedChildID"

    static func resolve(_ children: [Child], id: String) -> Child? {
        children.first { $0.uuid.uuidString == id } ?? children.first
    }
}

struct ChildAvatar: View {
    let child: Child
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let data = child.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(String(child.name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.accentColor.gradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// The caregiver profile that belongs to the person using this device.
/// Kept per device because caregiver records sync between people.
enum CurrentCaregiver {
    static let storageKey = "currentCaregiverID"

    static func current(in context: ModelContext) -> Caregiver? {
        guard let id = UUID(uuidString: UserDefaults.standard.string(forKey: storageKey) ?? "") else { return nil }
        var descriptor = FetchDescriptor<Caregiver>(predicate: #Predicate<Caregiver> { $0.uuid == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// The name to record as "logged by" on new entries.
    static func name(in context: ModelContext) -> String {
        current(in: context)?.name ?? ""
    }

    static func set(_ caregiver: Caregiver) {
        UserDefaults.standard.set(caregiver.uuid.uuidString, forKey: storageKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}

/// Toolbar menu for switching between children. Hidden when there is only one.
struct ChildSwitcher: View {
    let children: [Child]
    @Binding var selectedID: String

    var body: some View {
        if children.count > 1 {
            Menu {
                Picker("Child", selection: $selectedID) {
                    ForEach(children) { child in
                        Text(child.name).tag(child.uuid.uuidString)
                    }
                }
            } label: {
                Label("Switch Child", systemImage: "person.2.circle")
            }
        }
    }
}

/// Category-colored icon in a rounded square, like Settings rows.
struct CategoryIcon: View {
    let systemImage: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        Group {
            if Image.isAppIcon(systemImage) {
                Image(systemImage)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.56, height: size * 0.56)
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.5, weight: .semibold))
            }
        }
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A numeric text field that stores a canonical unit but shows a display unit.
struct MeasurementField: View {
    let title: String
    @Binding var value: Double?
    let unitLabel: String
    let toDisplay: (Double) -> Double
    let fromDisplay: (Double) -> Double

    @State private var text = ""

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("Add", text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                Text(unitLabel).foregroundStyle(.secondary)
            }
        }
        .onAppear { syncText() }
        .onChange(of: text) { _, newText in
            let parsed = Double(newText.replacingOccurrences(of: ",", with: "."))
            let newValue = parsed.map(fromDisplay)
            if newValue != value { value = newValue }
        }
        .onChange(of: value) { _, _ in
            // Only rewrite the text when the value changed from outside the field.
            let parsed = Double(text.replacingOccurrences(of: ",", with: ".")).map(fromDisplay)
            if parsed != value { syncText() }
        }
    }

    private func syncText() {
        text = value.map { Fmt.number(toDisplay($0)) } ?? ""
    }
}

/// Notes + optional photo, shared by every entry editor.
struct NotesAndPhotoSections: View {
    @Binding var notes: String
    @Binding var photoData: Data?
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        Section("Notes") {
            TextField("Add a note", text: $notes, axis: .vertical)
                .lineLimit(2...6)
        }
        Section {
            if let data = photoData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label(photoData == nil ? "Add Photo" : "Change Photo", systemImage: "photo.on.rectangle")
            }
            if photoData != nil {
                Button("Remove Photo", systemImage: "trash", role: .destructive) {
                    photoData = nil
                    pickerItem = nil
                }
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    photoData = ImageResizer.jpeg(from: data)
                }
            }
        }
    }
}

enum ImageResizer {
    /// Downscales to at most `maxDimension` points and re-encodes as JPEG.
    static func jpeg(from data: Data, maxDimension: CGFloat = 1600) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

/// A tappable row describing one entry.
struct EntryRow: View {
    let entry: Entry
    var showIcon = true
    var onTap: () -> Void

    @AppStorage("volumeUnit") private var volumeUnit: VolumeUnit = .localeDefault
    @AppStorage("measurementSystem") private var system: MeasureSystem = .localeDefault

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if showIcon {
                    CategoryIcon(systemImage: entry.kind.systemImage, color: entry.category.color, size: 28)
                }
                if entry.isTimerRunning {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        content(now: context.date)
                    }
                } else {
                    content(now: .now)
                }
                Spacer(minLength: 4)
                if entry.hasNotes {
                    Image(systemName: "note.text").foregroundStyle(.secondary).imageScale(.small)
                }
                if entry.hasPhoto {
                    Image(systemName: "photo").foregroundStyle(.secondary).imageScale(.small)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func content(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(entry.timeLabel).monospacedDigit()
                Text(entry.headline()).fontWeight(.semibold)
            }
            let detail = entry.detailText(now: now, volume: volumeUnit, system: system)
            if !detail.isEmpty {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(entry.isTimerRunning ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .lineLimit(3)
            }
        }
    }
}

extension Image {
    /// Icon names that come from the asset catalog instead of SF Symbols.
    static let appIconNames: Set<String> = ["Diaper"]

    static func isAppIcon(_ name: String) -> Bool { appIconNames.contains(name) }

    /// An SF Symbol, or one of the app's own icons by asset name.
    static func icon(_ name: String) -> Image {
        isAppIcon(name) ? Image(name).renderingMode(.template) : Image(systemName: name)
    }
}

extension Label where Title == Text, Icon == Image {
    /// Like `Label(_:systemImage:)`, but also accepts the app's own icons.
    init(_ title: String, icon name: String) {
        self.init { Text(title) } icon: { Image.icon(name) }
    }
}
