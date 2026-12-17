import SwiftUI

/// Sorts several cursor files into one cape, or turns each into its own.
struct MassImportView: View {
    enum Mode: Hashable {
        case oneCape, capeEach
    }

    /// Stands for all slots in the type picker.
    static let everySlot = "all"

    @Environment(LibraryStore.self) private var store
    let pending: LibraryStore.PendingImport

    @State private var mode = Mode.oneCape
    @State private var items: [MassImportItem]
    @State private var sharedSlot: String
    @State private var target: CapeModel.ID?
    @State private var newName: String

    init(pending: LibraryStore.PendingImport, openCape: CapeModel.ID?) {
        self.pending = pending
        // Each type can be used once per cape, so only the first file that suggests it gets it
        var taken: Set<String> = []
        _items = State(initialValue: pending.cursors.map { cursor in
            let slot = cursor.suggestedKind.flatMap { taken.insert($0.id).inserted ? $0.id : nil } ?? ""
            return MassImportItem(cursor: cursor, slot: slot, hotSpot: cursor.hotSpot)
        })
        let suggestions = Set(pending.cursors.map { $0.suggestedKind?.id })
        _sharedSlot = State(initialValue: pending.slot ?? (suggestions.count == 1 ? suggestions.first! : nil) ?? CursorKind.arrowID)
        // Files for one and the same cursor are alternatives, not a set
        _mode = State(initialValue: suggestions.count == 1 || pending.slot != nil ? .capeEach : .oneCape)
        _target = State(initialValue: openCape)
        _newName = State(initialValue: pending.capeName ?? CursorImport.commonName(of: pending.cursors) ?? "Imported Cursors")
    }

    private var chosen: [MassImportItem] {
        items.filter { mode == .capeEach ? $0.isIncluded : !$0.slot.isEmpty }
    }

    private var conflict: String? {
        guard mode == .oneCape else { return nil }
        let uses = Dictionary(grouping: chosen, by: \.slot).filter { $0.value.count > 1 }
        guard let slot = uses.keys.min(by: { CursorKind.sortIndex(of: $0) < CursorKind.sortIndex(of: $1) }) else { return nil }
        return "\(uses[slot]!.count) files are set to \(CursorKind.kind(for: slot).name). Choose a different type for all but one."
    }

    private var canImport: Bool { !chosen.isEmpty && conflict == nil }
    private var destination: ImportDestination { target.map(ImportDestination.cape) ?? .new(name: newName) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Import \(items.count) Cursors").font(.title2.bold())
                Text(mode == .oneCape
                     ? "Each file becomes one cursor type in a single cape."
                     : "Each file becomes its own cape, so you can switch between them.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Picker("Import As", selection: $mode) {
                Text("One Cape").tag(Mode.oneCape)
                Text("A Cape for Each").tag(Mode.capeEach)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack {
                if mode == .oneCape {
                    DestinationPicker(target: $target, newName: $newName)
                } else {
                    Picker("Set Each One As", selection: $sharedSlot) {
                        Text("Every Cursor").tag(Self.everySlot)
                        Divider()
                        KindOptions()
                    }
                    .fixedSize()
                }
                Spacer()
            }

            List($items) { $item in
                MassImportRow(item: $item, mode: mode)
            }
            .scrollContentBackground(.hidden)
            .background(.quinary, in: .rect(cornerRadius: 14))
            .clipShape(.rect(cornerRadius: 14))
            .frame(height: 300)

            if let conflict {
                Label(conflict, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
            }

            HStack {
                if let progress = pending.progress {
                    ProgressView(value: progress).frame(width: 160)
                } else {
                    Text(mode == .oneCape ? "\(chosen.count) of \(items.count) have a type" : "\(chosen.count) of \(items.count) selected")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { store.cancelImport() }
                    .keyboardShortcut(.cancelAction)
                if mode == .oneCape {
                    Button("Import") { run(applying: false) }
                        .disabled(!canImport)
                    Button("Import & Apply") { run(applying: true) }
                        .buttonStyle(.glassProminent)
                        .disabled(!canImport)
                } else {
                    Button("Make \(chosen.count) Cape\(chosen.count == 1 ? "" : "s")") { run(applying: false) }
                        .buttonStyle(.glassProminent)
                        .disabled(!canImport)
                }
            }
            .disabled(pending.progress != nil)
        }
        .padding(24)
        .frame(width: 600)
        .interactiveDismissDisabled(pending.progress != nil)
    }

    private func run(applying: Bool) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        Task {
            switch mode {
            case .oneCape:
                await store.finishImport(chosen, into: destination, applying: applying)
            case .capeEach:
                await store.finishImportAsCapes(chosen, slots: sharedSlot == Self.everySlot ? CursorKind.fillable : [sharedSlot])
            }
        }
    }
}

private struct MassImportRow: View {
    @Binding var item: MassImportItem
    let mode: MassImportView.Mode
    @State private var isPlacing = false

    var body: some View {
        HStack(spacing: 12) {
            if mode == .capeEach {
                Toggle("Include \(item.cursor.name)", isOn: $item.isIncluded).labelsHidden()
            }
            Image(decorative: item.cursor.thumbnail, scale: 1)
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)
                .padding(4)
                .background(.quaternary, in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.cursor.name).lineLimit(1).truncationMode(.middle)
                Text(item.cursor.frameCount > 1 ? "\(item.cursor.frameCount) frames" : "Static").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("\(item.hotSpot.x.formatted()), \(item.hotSpot.y.formatted())", systemImage: "scope") { isPlacing = true }
                .buttonStyle(.borderless)
                .monospacedDigit()
                .help("Choose the spot that clicks")
                .accessibilityLabel("Click point of \(item.cursor.name)")
                .popover(isPresented: $isPlacing, arrowEdge: .trailing) {
                    VStack(spacing: 10) {
                        HotSpotEditor(image: item.cursor.thumbnail, size: item.cursor.size, hotSpot: $item.hotSpot, showsGuides: true)
                            .frame(width: 220, height: 220)
                        Button("Use File’s Point") { item.hotSpot = item.cursor.hotSpot }
                            .disabled(item.hotSpot == item.cursor.hotSpot)
                    }
                    .padding(16)
                }
            if mode == .oneCape {
                Picker("Type for \(item.cursor.name)", selection: $item.slot) {
                    Text("Don’t Import").tag("")
                    Divider()
                    KindOptions()
                }
                .labelsHidden()
                .frame(width: 170)
            }
        }
        .padding(.vertical, 3)
        .opacity(mode == .oneCape ? (item.slot.isEmpty ? 0.5 : 1) : (item.isIncluded ? 1 : 0.5))
    }
}

/// All cursor types by category, for use inside a picker.
struct KindOptions: View {
    var body: some View {
        ForEach(CursorKind.Category.allCases) { category in
            Section(category.rawValue) {
                ForEach(CursorKind.all.filter { $0.category == category }) { Text($0.name).tag($0.id) }
            }
        }
    }
}

/// Chooses between the capes in the library and a new one.
struct DestinationPicker: View {
    @Environment(LibraryStore.self) private var store
    @Binding var target: CapeModel.ID?
    @Binding var newName: String

    var body: some View {
        Picker("Add To", selection: $target) {
            Text("New Cape").tag(CapeModel.ID?.none)
            Divider()
            ForEach(store.capes) { Text($0.name).tag(CapeModel.ID?.some($0.id)) }
        }
        .frame(maxWidth: 240)
        if target == nil {
            TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(maxWidth: 200)
        }
    }
}
