import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(LibraryStore.self) private var store
    @State private var search = ""

    var body: some View {
        @Bindable var store = store

        NavigationSplitView {
            CapeSidebar(search: search)
                .searchable(text: $search, placement: .sidebar, prompt: "Search Capes")
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 340)
        } detail: {
            if let cape = store.selectedCape {
                CapeDetailView(cape: cape)
                    .id(cape.id)
            } else if store.page == .draw {
                EditorView(editor: store.editor)
            } else if store.page == .explore {
                ExploreView(browser: store.browser)
            } else {
                HomeView(search: search)
            }
        }
        .frame(minWidth: 760, minHeight: 460)
        .containerBackground(for: .window) {
            Backdrop(colors: (store.selectedCape ?? store.appliedCape)?.palette ?? [.blue, .purple])
        }
        // The slab is dark whatever the system appearance is
        .preferredColorScheme(.dark)
        .alert("Rename Cape", isPresented: Binding { store.capeBeingRenamed != nil } set: { if !$0 { store.capeBeingRenamed = nil } },
               presenting: store.capeBeingRenamed) { cape in
            TextField("Name", text: $store.newName)
            Button("Rename") { store.rename(cape, to: store.newName) }
            Button("Cancel", role: .cancel) {}
        }
        .dropDestination(for: URL.self) { urls, _ in
            store.open(urls)
            return true
        }
        .fileImporter(isPresented: $store.isImporterPresented,
                      allowedContentTypes: .capeFiles + .cursorFiles + [.zip, .folder],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { store.open(urls) }
        }
        .sheet(isPresented: Binding { store.pendingImport != nil } set: { if !$0 { store.cancelImport() } }) {
            if let pending = store.pendingImport {
                if pending.cursors.count == 1 {
                    CursorImportView(cursorImport: pending.cursors[0], pending: pending).id(pending.id)
                } else {
                    MassImportView(pending: pending, openCape: store.selectedCapeID).id(pending.id)
                }
            }
        }
        .alert(store.alert?.title ?? "", isPresented: Binding { store.alert != nil } set: { if !$0 { store.alert = nil } }) {
            Button("OK") {}
        } message: {
            Text(store.alert?.message ?? "")
        }
        .confirmationDialog("Move “\(store.capePendingRemoval?.name ?? "")” to the Trash?",
                            isPresented: Binding { store.capePendingRemoval != nil } set: { if !$0 { store.capePendingRemoval = nil } },
                            presenting: store.capePendingRemoval) { cape in
            Button("Move to Trash", role: .destructive) { store.remove(cape) }
        } message: { cape in
            Text(cape === store.appliedCape ? "It’s in use, so your default cursors will be restored." : "You can undo this.")
        }
        .sheet(isPresented: Binding { store.captureProgress != nil } set: { _ in }) {
            if let progress = store.captureProgress {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Capturing Cursors").font(.headline)
                    ProgressView(value: Double(progress.current), total: Double(max(progress.total, 1)))
                    Text("Your pointer is hidden until this finishes.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(width: 320)
                .interactiveDismissDisabled()
            }
        }
    }
}

private struct CapeSidebar: View {
    private enum Item: Hashable {
        case home, explore, draw
        case cape(CapeModel.ID)
    }

    @Environment(LibraryStore.self) private var store
    @AppStorage("MCDoubleAction") private var doubleClickAction = 0
    let search: String

    private var selection: Binding<Item?> {
        Binding {
            store.selectedCapeID.map(Item.cape) ?? (store.page == .explore ? .explore : store.page == .draw ? .draw : .home)
        } set: { item in
            // Clicking empty space in the list keeps the current page
            switch item {
            case .cape(let id): store.selectedCapeID = id
            case .home: store.selectedCapeID = nil
            case .explore: store.explore()
            case .draw: store.draw()
            case nil: break
            }
        }
    }

    private func cape(in items: Set<Item>) -> CapeModel? {
        guard case .cape(let id) = items.first else { return nil }
        return store.capes.first { $0.id == id }
    }

    var body: some View {
        List(selection: selection) {
            SidebarTile(title: "Home", symbol: "house.fill").tag(Item.home)
            SidebarTile(title: "Explore", symbol: "safari.fill").tag(Item.explore)
            SidebarTile(title: "Draw", symbol: "paintbrush.pointed.fill").tag(Item.draw)
            Section("Capes") {
                ForEach(store.capes.filter { $0.matches(search) }) { cape in
                    CapeRow(cape: cape, isApplied: cape === store.appliedCape).tag(Item.cape(cape.id))
                }
            }
        }
        .contextMenu(forSelectionType: Item.self) { items in
            if let cape = cape(in: items) { CapeActions(cape: cape) }
        } primaryAction: { items in
            guard let cape = cape(in: items) else { return }
            if doubleClickAction == 0 {
                store.apply(cape)
            } else {
                store.selectedCapeID = cape.id
                store.isInspectorPresented = true
            }
        }
        .onDeleteCommand { store.capePendingRemoval = store.selectedCape }
        .toolbar {
            ToolbarItem {
                Menu("Add Cape", systemImage: "plus") {
                    Button("New Cape", systemImage: "cursorarrow") { store.newCape() }
                    Button("Import…", systemImage: "square.and.arrow.down") { store.isImporterPresented = true }
                    Button("Capture Current Cursors", systemImage: "camera.viewfinder") { store.captureCurrentCursors() }
                }
                .menuIndicator(.hidden)
                .help("Create or import a cape")
            }
        }
    }
}

/// A label with its symbol on a glossy black tile.
private struct SidebarTile: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(LinearGradient(colors: [Color(white: 0.26), Color(white: 0.04)], startPoint: .top, endPoint: .bottom),
                            in: .rect(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                }
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
            Text(title).font(.title3.weight(.medium))
        }
        .padding(.vertical, 3)
    }
}

private struct CapeRow: View {
    let cape: CapeModel
    let isApplied: Bool

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let cover = cape.coverCursor {
                    SpriteView(cursor: cover, isAnimated: false).padding(5)
                } else {
                    Image(systemName: "cursorarrow").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 36, height: 36)
            .background(.quaternary, in: .rect(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 1) {
                Text(cape.name).lineLimit(1)
                if !cape.author.isEmpty {
                    Text(cape.author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if cape.isDirty {
                Circle()
                    .fill(.secondary)
                    .frame(width: 7, height: 7)
                    .help("Unsaved changes")
                    .accessibilityLabel("Unsaved changes")
            }
            if isApplied {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .help("In use")
                    .accessibilityLabel("In use")
            }
        }
        .padding(.vertical, 3)
    }
}
