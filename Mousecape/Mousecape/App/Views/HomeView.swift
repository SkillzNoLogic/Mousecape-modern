import SwiftUI

/// The first thing people see: every cape as a card that can be applied in one click.
struct HomeView: View {
    @Environment(LibraryStore.self) private var store
    let search: String
    private let helper = BackgroundHelper.shared

    private let columns = [GridItem(.adaptive(minimum: 230, maximum: 340), spacing: 16)]

    private var capes: [CapeModel] { store.capes.filter { $0.matches(search) } }

    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 4) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if store.capes.isEmpty {
                        ContentUnavailableView("No Capes Yet", systemImage: "cursorarrow.rays",
                                               description: Text("A cape is a set of cursors. Drop .cape or .ani files here, or make your own from any image."))
                            .frame(maxWidth: .infinity, minHeight: 260)
                    } else if capes.isEmpty {
                        ContentUnavailableView.search(text: search).frame(maxWidth: .infinity, minHeight: 260)
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(capes) { CapeCard(cape: $0) }
                        }
                    }
                }
                .padding(24)
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Home")
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }

    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Your Capes").font(.largeTitle.bold())
                if let applied = store.appliedCape {
                    Text("Using \(applied.name)").foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("Using the macOS cursors").foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if store.appliedCape != nil {
                Button("Restore Defaults", systemImage: "arrow.counterclockwise") { store.restoreDefaults() }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
                    .help("Restore the macOS cursors")
            }
            Button(helper.showsMenuBar ? "Hide from Menu Bar" : "Show in Menu Bar", systemImage: helper.showsMenuBar ? "menubar.arrow.up.rectangle" : "menubar.rectangle") {
                helper.setMenuBar(!helper.showsMenuBar)
                store.notifyHelper()
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.circle)
            .tint(helper.showsMenuBar ? .accentColor : nil)
            .help(helper.showsMenuBar ? "Remove the menu bar button" : "Switch capes from the menu bar")
            Menu("Export", systemImage: "square.and.arrow.up") {
                ForEach(store.capes) { cape in
                    Button(cape.name) { store.export(cape) }
                }
                Divider()
                Button("All Capes…") { store.exportAll() }
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(store.capes.isEmpty)
            .help("Save capes as files")
            Button("Explore", systemImage: "safari") { store.explore() }
                .help("Find new cursors on cursors-4u.com")
            Button("Import", systemImage: "square.and.arrow.down") { store.isImporterPresented = true }
                .help("Import .cape, .ani, .cur or .zip files, or a whole folder")
            Button("New Cape", systemImage: "plus") { store.newCape() }
                .buttonStyle(.glassProminent)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }
}

private struct CapeCard: View {
    @Environment(LibraryStore.self) private var store
    let cape: CapeModel
    @State private var isHovering = false

    private var isApplied: Bool { cape === store.appliedCape }

    var body: some View {
        let tint = cape.palette.first ?? .blue

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                cover
                Spacer(minLength: 0)
                // A taste of the rest of the set
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 8), count: 3), spacing: 8) {
                    ForEach(otherCursors) { SpriteView(cursor: $0, isAnimated: isHovering).frame(width: 30, height: 30) }
                }
                .frame(width: 106)
            }
            .frame(height: 76)

            VStack(alignment: .leading, spacing: 1) {
                Text(cape.name).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(cape.cursors.isEmpty ? "Empty" : "\(cape.cursors.count) cursor\(cape.cursors.count == 1 ? "" : "s")")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if isApplied, !cape.isDirty {
                    Label("In Use", systemImage: "checkmark.circle.fill").fontWeight(.medium).frame(height: 28)
                } else {
                    Button("Apply") { store.apply(cape) }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .disabled(cape.cursors.isEmpty)
                        .accessibilityLabel("Apply \(cape.name)")
                }
                Spacer()
                Menu("More", systemImage: "ellipsis") { CapeActions(cape: cape) }
                    .labelStyle(.iconOnly)
                    .menuIndicator(.hidden)
                    .buttonStyle(.borderless)
                    .fixedSize()
            }
            .controlSize(.large)
        }
        .padding(16)
        .contentShape(.rect(cornerRadius: 26))
        .onTapGesture { store.selectedCapeID = cape.id }
        .glassEffect(.regular.tint(isApplied ? tint.opacity(0.25) : .black.opacity(0.25)).interactive(), in: .rect(cornerRadius: 26))
        .onHover { isHovering = $0 }
        .contextMenu { CapeActions(cape: cape) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open") { store.selectedCapeID = cape.id }
    }

    private var otherCursors: [CursorModel] {
        Array(cape.sortedCursors.filter { $0.hasImage && $0.id != cape.coverCursor?.id }.prefix(6))
    }

    @ViewBuilder private var cover: some View {
        if let cursor = cape.coverCursor {
            SpriteView(cursor: cursor, isAnimated: isHovering).frame(width: 72, height: 72)
        } else {
            Image(systemName: "cursorarrow").font(.system(size: 40)).foregroundStyle(.tertiary).frame(width: 72, height: 72)
        }
    }
}

/// Shared by the cards and the sidebar.
struct CapeActions: View {
    @Environment(LibraryStore.self) private var store
    let cape: CapeModel

    var body: some View {
        Button("Apply", systemImage: "checkmark.circle") { store.apply(cape) }
            .disabled(cape.cursors.isEmpty)
        Button("Edit", systemImage: "slider.horizontal.3") { store.selectedCapeID = cape.id }
        Button("Rename…", systemImage: "pencil") { store.beginRenaming(cape) }
        Divider()
        Button("Export…", systemImage: "square.and.arrow.up") { store.export(cape) }
        Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(cape) }
        Button("Show in Finder", systemImage: "folder") { store.showInFinder(cape) }
        Divider()
        Button("Move to Trash…", systemImage: "trash", role: .destructive) { store.capePendingRemoval = cape }
    }
}

extension CapeModel {
    func matches(_ search: String) -> Bool {
        search.isEmpty || name.localizedStandardContains(search) || author.localizedStandardContains(search)
    }
}
