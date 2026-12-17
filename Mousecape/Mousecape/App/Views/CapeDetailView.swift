import SwiftUI

/// Every cursor macOS has, with what this cape puts in its place.
struct CapeDetailView: View {
    @Environment(LibraryStore.self) private var store
    @Bindable var cape: CapeModel

    private let columns = [GridItem(.adaptive(minimum: 172), spacing: 8)]

    /// Includes slots a cape fills that aren't in the catalog, so nothing in the file is hidden.
    private func slots(in category: CursorKind.Category) -> [CursorKind] {
        let known = CursorKind.all.filter { $0.category == category }
        guard category == .other else { return known }
        return known + cape.sortedCursors.map(\.kind).filter { !CursorKind.isKnown($0.id) }
    }

    private func grid(of slots: [CursorKind]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(slots) { SlotView(cape: cape, kind: $0) }
        }
    }

    var body: some View {
        @Bindable var store = store

        ScrollView {
            // One container lets the system draw all of the glass together
            GlassEffectContainer(spacing: 4) {
                VStack(alignment: .leading, spacing: 18) {
                    CapeHeader(cape: cape)

                    HStack {
                        Picker("Show", selection: $store.isSimple) {
                            Text("Simple").tag(true)
                            Text("All Cursors").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        .help("Simple edits cursors that look alike together")
                        Spacer()
                        if cape.hasAnimation {
                            Toggle("Play Animations", isOn: $cape.playsAnimation)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .help("Turn off to use only the first frame of animated cursors")
                        }
                    }

                    if store.isSimple {
                        grid(of: CursorKind.simple)
                    } else {
                        ForEach(CursorKind.Category.allCases) { category in
                            let slots = slots(in: category)
                            let filled = slots.count { cape.cursor(for: $0.id) != nil }
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(category.rawValue).font(.headline)
                                    Text("\(filled) of \(slots.count) set")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .combine)
                                grid(of: slots)
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    // Clicking empty space goes back to the cape's own details
                    Color.clear.contentShape(.rect).onTapGesture { store.selectedSlot = nil }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            if cape.isDirty { UnsavedChangesBar(cape: cape).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.snappy, value: cape.isDirty)
        .onDeleteCommand { if let slot = store.selectedSlot { cape.clear(store.slots(for: slot)) } }
        .navigationTitle(cape.name)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarSpacer(.flexible)
            ToolbarItem {
                Button("Export", systemImage: "square.and.arrow.up") { store.export(cape) }
                    .help("Save this cape as a file")
            }
            ToolbarItem {
                Button("Inspector", systemImage: "sidebar.trailing") { store.isInspectorPresented.toggle() }
                    .help("Show or hide details")
            }
        }
        .inspector(isPresented: $store.isInspectorPresented) {
            Group {
                if let cursor = store.selectedCursor {
                    CursorInspector(cape: cape, cursor: cursor).id(cursor.id)
                } else if let slot = store.selectedSlot {
                    EmptySlotInspector(kind: .kind(for: slot))
                } else {
                    CapeInspector(cape: cape)
                }
            }
            .inspectorColumnWidth(min: 270, ideal: 300, max: 380)
        }
    }
}

private struct CapeHeader: View {
    @Environment(LibraryStore.self) private var store
    let cape: CapeModel

    private var isApplied: Bool { cape === store.appliedCape }

    private var summary: String {
        let count = cape.cursors.count
        return [cape.author.isEmpty ? nil : "by \(cape.author)",
                "\(count) cursor\(count == 1 ? "" : "s") set",
                cape.isHighResolution ? "Retina" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 22) {
            Group {
                if let cover = cape.coverCursor {
                    SpriteView(cursor: cover).padding(16)
                } else {
                    Image(systemName: "cursorarrow").font(.system(size: 38)).foregroundStyle(.tertiary)
                }
            }
            .frame(width: 88, height: 88)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(cape.name)
                        .font(.title.bold())
                        .lineLimit(1)
                    Button("Rename", systemImage: "pencil") { store.beginRenaming(cape) }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .buttonStyle(.borderless)
                        .help("Rename this cape")
                }
                Text(summary).foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    if isApplied, !cape.isDirty {
                        Label("In Use", systemImage: "checkmark.circle.fill").fontWeight(.medium)
                        Button("Restore Defaults") { store.restoreDefaults() }
                            .buttonStyle(.bordered)
                            .help("Go back to the standard macOS cursors")
                    } else {
                        Button(cape.isDirty ? "Save & Apply" : "Apply") { store.apply(cape) }
                            .buttonStyle(.borderedProminent)
                            .disabled(cape.cursors.isEmpty)
                            .help("Use these cursors across your Mac")
                    }
                }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassEffect(.regular.tint(.black.opacity(0.25)), in: .rect(cornerRadius: 30))
        .padding(.top, 8)
    }
}

private struct UnsavedChangesBar: View {
    @Environment(LibraryStore.self) private var store
    let cape: CapeModel

    var body: some View {
        HStack(spacing: 10) {
            Text("Unsaved changes").padding(.leading, 8)
            Button("Revert") { store.revert(cape) }
                .buttonStyle(.borderless)
            Button("Save") { store.save(cape) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
        }
        .padding(8)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 14)
    }
}

/// One cursor type: its name beside what it looks like now.
private struct SlotView: View {
    @Environment(LibraryStore.self) private var store
    let cape: CapeModel
    let kind: CursorKind
    @State private var isTargeted = false
    @State private var isHovering = false

    private var isSelected: Bool { store.selectedSlot == kind.id }

    var body: some View {
        let cursor = cape.cursor(for: kind.id)

        Button { store.edit(kind.id) } label: {
            HStack(spacing: 10) {
                Group {
                    if let cursor, cursor.hasImage {
                        // Still until pointed at, so the overview stays calm
                        SpriteView(cursor: cursor, isAnimated: isHovering)
                    } else {
                        SystemCursorView(identifier: kind.id).opacity(0.45)
                    }
                }
                .frame(width: 30, height: 30)
                .padding(5)
                .background(.quaternary.opacity(cursor == nil ? 0.4 : 1), in: .rect(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.name)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(cursor == nil ? .secondary : .primary)
                    Text(status(of: cursor))
                        .font(.caption)
                        .foregroundStyle(cursor == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary.opacity(0.75)))
                }
                Spacer(minLength: 0)
            }
            .padding(5)
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(.tint, lineWidth: isSelected || isTargeted ? 2 : 0)
            }
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .glassEffect(glass(isFilled: cursor != nil), in: .rect(cornerRadius: 18))
        .onHover { isHovering = $0 }
        .pointerPreview(of: cursor)
        .help(cursor == nil ? "Drop an image or .ani file here, or click to choose one." : "Your pointer shows how this looks. Click to edit.")
        .accessibilityLabel("\(kind.name), \(status(of: cursor))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .dropDestination(for: URL.self) { urls, _ in
            store.open(urls, slot: kind.id)
            return true
        } isTargeted: { isTargeted = $0 }
        .contextMenu {
            Button("Edit", systemImage: "slider.horizontal.3") { store.edit(kind.id) }
            if cursor != nil {
                Button("Use macOS Default", systemImage: "arrow.counterclockwise") { cape.clear(store.slots(for: kind.id)) }
            }
        }
    }

    /// Filled slots stand out in the cape's color; the rest stay nearly transparent.
    private func glass(isFilled: Bool) -> Glass {
        if isSelected { return .regular.tint(.accentColor.opacity(0.35)).interactive() }
        return isFilled ? .regular.tint((cape.palette.first ?? .blue).opacity(0.22)).interactive() : .clear.tint(.black.opacity(0.35)).interactive()
    }

    private func status(of cursor: CursorModel?) -> String {
        guard let cursor else { return "macOS default" }
        guard cursor.hasImage else { return "Needs an image" }
        return cursor.frameCount > 1 ? "Custom, animated" : "Custom"
    }
}
