import SwiftUI
import UniformTypeIdentifiers

/// A pass-through format: text fields using it write to the model when editing ends, giving one undo step.
struct CommittedText: ParseableFormatStyle {
    struct Strategy: ParseStrategy {
        func parse(_ value: String) -> String { value }
    }

    var parseStrategy: Strategy { Strategy() }
    func format(_ value: String) -> String { value }
}

struct CapeInspector: View {
    @Bindable var cape: CapeModel

    var body: some View {
        Form {
            Section("Cape") {
                TextField("Name", value: $cape.name, format: CommittedText())
                TextField("Author", value: $cape.author, format: CommittedText())
                TextField("Version", value: $cape.version, format: .number.precision(.fractionLength(0...2)))
            }
            Section {
                TextField("Identifier", value: $cape.identifier, format: CommittedText())
            } footer: {
                Text("Names the cape’s file. Each cape needs its own.")
            }
            Section {
                Text("Select a cursor to change its image, click point or animation.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

struct CursorInspector: View {
    @Environment(LibraryStore.self) private var store
    let cape: CapeModel
    @Bindable var cursor: CursorModel

    var body: some View {
        Form {
            Section {
                Picker("Type", selection: Binding { cursor.identifier } set: { store.move(cursor, to: $0) }) {
                    if !CursorKind.isKnown(cursor.identifier) {
                        Text(cursor.kind.name).tag(cursor.identifier)
                    }
                    ForEach(CursorKind.all.filter { $0.id == cursor.identifier || cape.unusedKinds.contains($0) }) {
                        Text($0.name).tag($0.id)
                    }
                }
            }

            Section {
                if cursor.hasImage {
                    HotSpotEditor(image: cursor.frames.first, size: cursor.size, hotSpot: $cursor.hotSpot)
                        .frame(height: 170)
                    LabeledContent("Click Point") {
                        HStack(spacing: 6) {
                            NumberField("X", value: $cursor.hotSpot.x)
                            NumberField("Y", value: $cursor.hotSpot.y)
                        }
                    }
                }
                ImageDropArea(slot: cursor.identifier, hasImage: cursor.hasImage)
            } header: {
                Text("Image")
            } footer: {
                if cursor.hasImage { Text("Click the image to mark the exact spot that clicks.") }
            }

            if cursor.hasImage {
                Section("Size") {
                    LabeledContent("Points") {
                        HStack(spacing: 6) {
                            NumberField("W", value: $cursor.size.width)
                            NumberField("H", value: $cursor.size.height)
                        }
                    }
                }
                Section("Animation") {
                    Stepper(value: $cursor.frameCount, in: 1...ImportedImages.maximumFrames) {
                        LabeledContent("Frames", value: cursor.frameCount, format: .number)
                    }
                    if cursor.frameCount > 1 {
                        TextField("Seconds per Frame", value: $cursor.frameDuration, format: .number.precision(.fractionLength(0...3)))
                    }
                }
                Section {
                    DisclosureGroup("Resolutions") {
                        HStack(spacing: 8) {
                            ForEach(CursorModel.standardScales, id: \.rawValue) { ResolutionWell(cursor: cursor, scale: $0) }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        Text("Optional. Add sharper versions for Retina displays and enlarged pointers.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button("Use macOS Default", systemImage: "arrow.counterclockwise", role: .destructive) { cape.remove(cursor) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// Shown for a cursor type the cape leaves alone.
struct EmptySlotInspector: View {
    let kind: CursorKind

    var body: some View {
        Form {
            Section(kind.name) {
                HStack(spacing: 12) {
                    SystemCursorView(identifier: kind.id).frame(width: 40, height: 40)
                    Text("This cape keeps the macOS cursor here.").foregroundStyle(.secondary)
                }
            }
            Section("Replace It") {
                ImageDropArea(slot: kind.id, hasImage: false)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

private struct ImageDropArea: View {
    @Environment(LibraryStore.self) private var store
    let slot: String
    let hasImage: Bool
    @State private var isChoosingImage = false
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            if !hasImage {
                Image(systemName: "photo.badge.plus").font(.largeTitle).foregroundStyle(.tint)
            }
            Button(hasImage ? "Replace Image…" : "Choose Image…") { isChoosingImage = true }
                .buttonStyle(.glass)
            Text("or drop an image, .ani, GIF, or several frames")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, hasImage ? 6 : 24)
        .contentShape(.rect)
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.tint, style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                .opacity(isTargeted ? 1 : 0)
        }
        .dropDestination(for: URL.self) { urls, _ in
            store.open(urls, slot: slot)
            return true
        } isTargeted: { isTargeted = $0 }
        .fileImporter(isPresented: $isChoosingImage, allowedContentTypes: [.image, .animatedCursor, .staticCursor],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty { store.open(urls, slot: slot) }
        }
    }
}

struct NumberField: View {
    let title: String
    @Binding var value: CGFloat

    init(_ title: String, value: Binding<CGFloat>) {
        self.title = title
        _value = value
    }

    var body: some View {
        HStack(spacing: 3) {
            Text(title).foregroundStyle(.secondary)
            TextField(title, value: $value, format: FloatingPointFormatStyle<CGFloat>().precision(.fractionLength(0...1)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 48)
        }
    }
}

private struct ResolutionWell: View {
    @Environment(LibraryStore.self) private var store
    let cursor: CursorModel
    let scale: MCCursorScale
    @State private var isTargeted = false

    var body: some View {
        let image = cursor.firstFrame(for: scale)
        let label = "\(scale.rawValue / 100)×"
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary)
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit().padding(6)
                } else {
                    Image(systemName: "plus").foregroundStyle(.tertiary)
                }
                if isTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 2) }
            }
            .frame(width: 50, height: 50)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) image, \(image == nil ? "empty" : "set")")
        .help("Drop a \(label) image here")
        .dropDestination(for: URL.self) { urls, _ in
            store.open(urls, slot: cursor.identifier, scale: scale)
            return true
        } isTargeted: { isTargeted = $0 }
        .contextMenu {
            if image != nil {
                Button("Remove \(label) Image", systemImage: "trash", role: .destructive) { cursor.removeImage(for: scale) }
            }
        }
    }
}
