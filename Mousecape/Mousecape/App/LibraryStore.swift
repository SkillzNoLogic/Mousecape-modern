import AppKit
import Observation
import ServiceManagement
import UniformTypeIdentifiers

extension UTType {
    static let cape = UTType("com.alexzielenski.mousecape.cape") ?? UTType(filenameExtension: "cape")!
    static let animatedCursor = UTType("com.microsoft.ani") ?? UTType(filenameExtension: "ani")!
    static let staticCursor = UTType("com.microsoft.cur") ?? UTType(filenameExtension: "cur")!
    static let mightyMouse = UTType(filenameExtension: "MightyMouse") ?? .propertyList
}

extension [UTType] {
    /// Every type registered for these extensions. Another cursor app can claim .cape or .ani files under a type of
    /// its own, and open panels gray out files whose type isn't listed.
    private static func all(_ extensions: String...) -> [UTType] {
        extensions.flatMap { UTType.types(tag: $0, tagClass: .filenameExtension, conformingTo: nil) }
    }

    static var capeFiles: [UTType] { [.cape, .mightyMouse] + all("cape") }
    static var cursorFiles: [UTType] { [.animatedCursor, .staticCursor] + all("ani", "cur") }
}

/// Where imported cursors end up.
enum ImportDestination: Hashable {
    case cape(CapeModel.ID)
    case new(name: String)
}

struct MassImportItem: Identifiable {
    let cursor: CursorImport
    /// Empty for files that are left out.
    var slot: String
    var hotSpot: CGPoint
    var isIncluded = true

    var id: UUID { cursor.id }
}

/// App-wide state: the cape library, the selection and the actions behind menus and buttons.
@Observable
final class LibraryStore {
    static let shared = LibraryStore()

    struct Alert {
        let title: String
        let message: String
    }

    struct PendingImport: Identifiable {
        let id = UUID()
        let cursors: [CursorImport]
        /// The slot the files were dropped on.
        let slot: String?
        let failed: [String]
        /// A better name for a new cape than the file's.
        var capeName: String?
        /// The cape to add to, instead of the open one.
        var cape: CapeModel.ID?
        var progress: Double?
    }

    struct CaptureProgress {
        var current: Int
        var total: Int
    }

    @ObservationIgnored let controller: MCLibraryController
    @ObservationIgnored private var observer: KeyValueObserver?

    private(set) var capes: [CapeModel] = []
    private(set) var appliedCape: CapeModel?
    private(set) var captureProgress: CaptureProgress?

    /// The cape being shown, or nil for the homepage.
    var selectedCapeID: CapeModel.ID? {
        didSet {
            if selectedCapeID != oldValue { selectedSlot = nil }
            page = .home
        }
    }
    enum Page {
        case home, explore, draw
    }

    /// What is shown while no cape is open.
    private(set) var page = Page.home
    /// Created on the first visit, so nothing is loaded from the internet before that.
    @ObservationIgnored private(set) lazy var browser = ExploreBrowser(store: self)

    func explore() {
        selectedCapeID = nil
        page = .explore
    }

    @ObservationIgnored private(set) lazy var editor = CursorEditor()

    func draw() {
        hasOpenedEditor = true
        selectedCapeID = nil
        page = .draw
    }

    private var hasOpenedEditor = false

    func saveDrawing() {
        if hasOpenedEditor { editor.saveDraft() }
    }

    var isDrawing: Bool { selectedCapeID == nil && page == .draw }

    /// Opens a cape's cursor, or the macOS one where the cape has none, in the drawing editor.
    func draw(_ slot: String, in cape: CapeModel) {
        let name = CursorKind.kind(for: slot).name
        let origin = CursorEditor.Origin(cape: cape.id, name: "\(name) in \(cape.name)", slot: slot)
        if let cursor = cape.cursor(for: slot), cursor.hasImage {
            editor.open(Drawing(images: cursor.frames, frameDuration: cursor.frameDuration, hotSpot: cursor.hotSpot, size: cursor.size), origin: origin)
        } else if let drawing = SystemCursor.drawing(of: slot) {
            editor.open(drawing, origin: origin)
        } else {
            editor.open(Drawing(side: 64), origin: origin)
        }
        draw()
    }

    /// Hands the drawing to the import sheet, which asks for the slot, click point and cape.
    func useDrawing() {
        guard !editor.drawing.isEmpty else {
            show("Nothing Drawn Yet", "Draw something first, or start from an existing cursor.")
            return
        }
        guard let cursor = CursorImport(drawing: editor.drawing, name: editor.origin?.name ?? "My Cursor") else { return }
        pendingImport = PendingImport(cursors: [cursor], slot: editor.origin?.slot, failed: [], capeName: "My Cursors", cape: editor.origin?.cape)
    }

    /// Identifier of the selected cursor type, whether or not the cape fills it.
    var selectedSlot: String?
    var isInspectorPresented = false
    var isImporterPresented = false
    var capePendingRemoval: CapeModel?
    var capeBeingRenamed: CapeModel?
    /// Text of the rename dialog.
    var newName = ""
    var alert: Alert?
    /// Cursor files whose slots and hot spots are being confirmed.
    private(set) var pendingImport: PendingImport?

    var selectedCape: CapeModel? { capes.first { $0.id == selectedCapeID } }
    var selectedCursor: CursorModel? { selectedSlot.flatMap { selectedCape?.cursor(for: $0) } }

    private init() {
        let directory = URL.applicationSupportDirectory.appending(path: "Mousecape/capes", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        controller = MCLibraryController(url: directory)
        DistributedNotificationCenter.default().addObserver(forName: .MCAppliedCapeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.refreshAppliedCape() }
        }
        observer = KeyValueObserver(controller, keys: ["capes", "appliedCape"]) { [weak self] _ in self?.reload() }
        reload()
    }

    private func reload() {
        let current = (controller.capes as? Set<MCCursorLibrary>).map(Array.init) ?? []
        let known = Dictionary(uniqueKeysWithValues: capes.map { (ObjectIdentifier($0.library), $0) })
        let updated = current.map { library in
            known[ObjectIdentifier(library)] ?? {
                let cape = CapeModel(library)
                cape.onRename = { [weak self] in self?.sort() }
                return cape
            }()
        }
        let kept = Set(updated.map(\.id))
        capes.filter { !kept.contains($0.id) }.forEach { $0.invalidate() }
        capes = updated
        sort()
        appliedCape = capes.first { $0.library === controller.appliedCape }
        writeIndex()
        if selectedCape == nil { selectedCapeID = nil }
    }

    /// What the helper's menu shows, so it doesn't have to open every cape.
    private func writeIndex() {
        struct Entry: Encodable {
            let identifier: String
            let name: String
            let icon: Data?
        }
        let entries = capes.filter { !$0.cursors.isEmpty }.map { cape in
            let icon = cape.coverCursor?.still.flatMap { Bitmap(side: 36, image: $0, isPixelated: false).png }
            return Entry(identifier: cape.identifier, name: cape.name, icon: icon)
        }
        try? PropertyListEncoder().encode(entries).write(to: .applicationSupportDirectory.appending(path: "Mousecape/Index.plist"), options: .atomic)
    }

    private func sort() {
        capes.sort {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.author < $1.author : order == .orderedAscending
        }
    }

    private func show(_ title: String, _ message: String) {
        alert = Alert(title: title, message: message)
    }

    /// Text fields write to the model when they lose focus. Ends editing, then lets the undo group for
    /// that change close so the cape's change count is final before it is saved.
    private func commitEditing() async {
        NSApp.keyWindow?.makeFirstResponder(nil)
        try? await Task.sleep(for: .milliseconds(50))
    }

    // MARK: Applying

    func applyOnLaunch() {
        if let appliedCape, !appliedCape.cursors.isEmpty { apply(appliedCape) }
    }

    func apply(_ cape: CapeModel) {
        Task { await saveAndApply(cape) }
    }

    private func saveAndApply(_ cape: CapeModel) async {
        await commitEditing()
        guard !cape.cursors.isEmpty else {
            show("This Cape Is Empty", "Add at least one cursor before applying it.")
            return
        }
        if let problem = problem(with: cape) {
            show("“\(cape.name)” Isn’t Ready Yet", problem)
            return
        }
        if cape.isDirty, !write(cape) { return }
        if controller.applyCape(cape.library) {
            rememberForAppearance(cape)
            notifyHelper()
        } else {
            show("“\(cape.name)” Couldn’t Be Applied", "macOS rejected one of its cursors. Your default cursors can be brought back with Restore Default Cursors.")
        }
    }

    private func problem(with cape: CapeModel) -> String? {
        if let cursor = cape.sortedCursors.first(where: { !$0.hasImage }) {
            return "“\(cursor.kind.name)” has no image. Add one or remove the cursor."
        }
        if let cursor = cape.sortedCursors.first(where: { $0.frameCount > ImportedImages.maximumFrames }) {
            return "“\(cursor.kind.name)” has \(cursor.frameCount) frames. The most it can have is \(ImportedImages.maximumFrames)."
        }
        return nil
    }

    func restoreDefaults() {
        controller.restoreCape()
        notifyHelper()
    }

    /// Tells the helper that preferences or the applied cape have changed.
    func notifyHelper() {
        MCSynchronizePreferences()
        DistributedNotificationCenter.default().postNotificationName(.MCSettingsChanged, object: nil, userInfo: nil, deliverImmediately: true)
    }

    /// Applying by hand while capes follow the appearance changes the choice for the current one.
    private func rememberForAppearance(_ cape: CapeModel) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: MCPreferencesFollowAppearanceKey) else { return }
        let isDark = defaults.string(forKey: "AppleInterfaceStyle") == "Dark"
        defaults.set(cape.identifier, forKey: isDark ? MCPreferencesDarkCapeKey : MCPreferencesLightCapeKey)
    }

    /// Re-registers the current cape after a setting that affects how it is drawn has changed.
    func reapply() {
        if let appliedCape { _ = controller.applyCape(appliedCape.library) }
        notifyHelper()
    }

    // MARK: Saving

    func save(_ cape: CapeModel) {
        Task {
            await commitEditing()
            // Saving the cape in use updates the live cursors, unless it is still missing artwork
            if write(cape), cape === appliedCape, problem(with: cape) == nil, !cape.cursors.isEmpty { reapply() }
        }
    }

    @discardableResult
    private func write(_ cape: CapeModel) -> Bool {
        defer {
            writeIndex()
            MCReleaseUnusedMemory()
        }
        if cape.isHighResolution, !cape.library.isHiDPI {
            cape.library.undoManager.disableUndoRegistration()
            cape.library.isHiDPI = true
            cape.library.undoManager.enableUndoRegistration()
        }
        if let error = cape.library.save() as NSError? {
            show("“\(cape.name)” Couldn’t Be Saved", error.localizedFailureReason ?? error.localizedDescription)
            return false
        }
        return true
    }

    func revert(_ cape: CapeModel) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        cape.library.revertToSaved()
    }

    var unsavedCapes: [CapeModel] { capes.filter(\.isDirty) }

    /// Returns false if something couldn't be saved.
    func saveAll() async -> Bool {
        await commitEditing()
        return unsavedCapes.allSatisfy { write($0) }
    }

    // MARK: Library

    func beginRenaming(_ cape: CapeModel) {
        newName = cape.name
        capeBeingRenamed = cape
    }

    /// Saves right away, unless that would also save other edits that are still open.
    func rename(_ cape: CapeModel, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != cape.name else { return }
        let hadEdits = cape.isDirty
        cape.name = name
        Task {
            await commitEditing()
            if !hadEdits { write(cape) }
        }
    }

    func newCape() {
        selectedCapeID = makeCape(named: "New Cape").id
        // Start with the cursor everyone wants to change first
        edit(CursorKind.arrowID)
    }

    private func makeCape(named name: String) -> CapeModel {
        let library = MCCursorLibrary()
        library.name = name
        // The default identifier is made from the time, which repeats when several are made at once
        library.identifier = "local.\(UUID().uuidString)"
        controller.importCape(library)
        return capes.first { $0.library === library }!
    }

    func importCapes(at urls: [URL]) {
        var failed: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let library = url.pathExtension.lowercased() == "mightymouse" ? Self.convertMightyMouse(url) : MCCursorLibrary(contentsOf: url)
            guard let library, library.identifier?.contains("/") == false else {
                failed.append(url.lastPathComponent)
                continue
            }
            controller.importCape(library)
            // On the homepage the new card is already in view
            if selectedCapeID != nil, let cape = capes.first(where: { $0.library === library }) { selectedCapeID = cape.id }
        }
        if !failed.isEmpty {
            show("Some Files Couldn’t Be Imported", "\(failed.formatted(.list(type: .and))) can’t be read as a cape.")
        }
    }

    private static func convertMightyMouse(_ url: URL) -> MCCursorLibrary? {
        guard let contents = NSDictionary(contentsOf: url) as? [AnyHashable: Any] else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        let metadata: [AnyHashable: Any] = [
            "name": name,
            "version": 1.0,
            "author": "Unknown",
            "identifier": "local.import.\(name).\(Date.timeIntervalSinceReferenceDate)",
        ]
        guard let cape = createCapeFromMightyMouse(contents, metadata) else { return nil }
        return MCCursorLibrary(dictionary: cape)
    }

    func duplicate(_ cape: CapeModel) {
        guard let copy = cape.library.copy() as? MCCursorLibrary else { return }
        copy.undoManager.disableUndoRegistration()
        copy.name = "\(cape.name) Copy"
        copy.undoManager.enableUndoRegistration()
        controller.importCape(copy)
        if let model = capes.first(where: { $0.library === copy }) { selectedCapeID = model.id }
    }

    func remove(_ cape: CapeModel) {
        controller.removeCape(cape.library)
    }

    func showInFinder(_ cape: CapeModel) {
        guard let url = cape.library.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Reads every cursor the system currently has registered into a new cape.
    func captureCurrentCursors() {
        guard captureProgress == nil else { return }
        captureProgress = CaptureProgress(current: 0, total: 1)
        let url = FileManager.default.temporaryDirectory.appending(path: "Mousecape Capture \(Date.timeIntervalSinceReferenceDate).cape")
        let path = url.path(percentEncoded: false)
        Task {
            let success = await Self.dump(to: path) { current, total in
                Task { @MainActor in
                    if self.captureProgress != nil { self.captureProgress = CaptureProgress(current: current, total: total) }
                }
            }
            captureProgress = nil
            NSCursor.arrow.set()
            if success {
                importCapes(at: [url])
                try? FileManager.default.removeItem(at: url)
            } else {
                show("Cursors Couldn’t Be Captured", "The current cursors couldn’t be written to a file.")
            }
        }
    }

    @concurrent
    private static func dump(to path: String, progress: @escaping @Sendable (Int, Int) -> Void) async -> Bool {
        dumpCursorsToFile(path) { current, total in
            progress(Int(current), Int(total))
            return true
        }
    }

    // MARK: Cursors

    /// Whether alike cursors are shown and edited as one.
    var isSimple: Bool = UserDefaults.standard.bool(forKey: "MCSimpleSlots") {
        didSet {
            UserDefaults.standard.set(isSimple, forKey: "MCSimpleSlots")
            if isSimple, let slot = selectedSlot { selectedSlot = CursorKind.group(of: slot)[0] }
        }
    }

    /// The slots a change to one of them applies to.
    func slots(for slot: String) -> [String] {
        isSimple ? CursorKind.group(of: slot) : [slot]
    }

    func edit(_ slot: String) {
        selectedSlot = slot
        isInspectorPresented = true
    }

    /// Moves a cursor to another, unused slot and keeps it selected.
    func move(_ cursor: CursorModel, to slot: String) {
        cursor.identifier = slot
        selectedSlot = slot
    }

    /// Routes dropped or chosen files by type. Without a slot, images go to the selected one.
    func open(_ dropped: [URL], slot: String? = nil, scale: MCCursorScale? = nil) {
        let archives = dropped.filter { $0.pathExtension.lowercased() == "zip" }
        for archive in archives { openArchive(archive) }
        var urls: [URL] = []
        for url in dropped where !archives.contains(url) {
            let contents = Self.contents(of: url)
            // A Windows pack says itself which file is which cursor
            if let setup = contents.first(where: { $0.pathExtension.lowercased() == "inf" }), contents != [url] {
                openPack(contents, roles: CursorArchive.roles(in: setup), name: url.lastPathComponent)
            } else {
                urls += contents
            }
        }
        func files(_ extensions: Set<String>) -> [URL] {
            urls.filter { extensions.contains($0.pathExtension.lowercased()) }
        }
        let capes = files(["cape", "mightymouse"]), cursors = files(CursorFile.extensions)
        let images = urls.filter { !capes.contains($0) && !cursors.contains($0) }

        if !capes.isEmpty { importCapes(at: capes) }
        if !cursors.isEmpty { importCursors(at: cursors, slot: slot) }
        if !images.isEmpty {
            if let slot = slot ?? selectedSlot {
                setImages(from: images, slot: slot, scale: scale)
            } else {
                show("Choose a Cursor First", "Open a cape, then drop the image on the cursor you want to change.")
            }
        }
    }

    private func openArchive(_ url: URL) {
        Task {
            do {
                let cape = try await install(url, named: url.deletingPathExtension().lastPathComponent, source: NSUserName())
                if let cape { selectedCapeID = cape.id }
            } catch {
                show("That File Can’t Be Imported", error.localizedDescription)
            }
        }
    }

    private func openPack(_ files: [URL], roles: [String: String], name: String) {
        Task {
            do {
                let cape = try await install(files, roles: roles, named: name, source: NSUserName())
                if let cape { selectedCapeID = cape.id }
            } catch {
                show("That Folder Can’t Be Imported", error.localizedDescription)
            }
        }
    }

    /// Looks inside folders for capes and cursor files; everything else is returned as it is.
    private static func contents(of url: URL) -> [URL] {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
              let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [url] }
        let wanted = CursorFile.extensions.union(["cape", "mightymouse", "inf"])
        return files.compactMap { $0 as? URL }.filter { wanted.contains($0.pathExtension.lowercased()) }
    }

    private func setImages(from urls: [URL], slot: String, scale: MCCursorScale?) {
        guard let cape = selectedCape else { return }
        do {
            let images = try ImportedImages.read(urls)
            for slot in slots(for: slot) {
                try cape.update(slot) { cursor in
                    if let scale { try cursor.setImages(images, for: scale) } else { try cursor.replaceImages(with: images) }
                }
            }
            edit(slot)
        } catch {
            show("That Image Can’t Be Used", error.localizedDescription)
        }
    }

    // MARK: Cursor files

    private func importCursors(at urls: [URL], slot: String?) {
        let (imports, failed) = CursorImport.read(urls)
        if !imports.isEmpty {
            pendingImport = PendingImport(cursors: imports, slot: slot, failed: failed)
        } else {
            show("No Cursors Could Be Imported", "\(failed.formatted(.list(type: .and))) can’t be read as a cursor.")
        }
    }

    /// Turns a downloaded file into a cape. Packs are sorted into their slots without asking; a file with only
    /// a cursor or two opens the import sheet, since its slot isn't clear. Returns the cape if one was made.
    func install(_ file: URL, named name: String, source: String) async throws -> CapeModel? {
        guard file.pathExtension.lowercased() == "zip" else {
            if CursorFile.extensions.contains(file.pathExtension.lowercased()) {
                let (imports, _) = CursorImport.read([file])
                guard !imports.isEmpty else { throw MousecapeError("That cursor file is damaged.") }
                pendingImport = PendingImport(cursors: imports, slot: nil, failed: [], capeName: name)
            } else {
                open([file])
            }
            return nil
        }
        let archive = try CursorArchive(unpacking: file)
        defer { archive.cleanUp() }
        return try await install(archive.files, roles: archive.roles, named: name, source: source)
    }

    private func install(_ files: [URL], roles: [String: String], named name: String, source: String) async throws -> CapeModel? {
        let capes = files.filter { $0.pathExtension.lowercased() == "cape" }
        if !capes.isEmpty { importCapes(at: capes) }
        let (imports, failed) = CursorImport.read(files.filter { CursorFile.extensions.contains($0.pathExtension.lowercased()) }, roles: roles)
        guard !imports.isEmpty else {
            if capes.isEmpty { throw MousecapeError("There are no cursors in that download.") }
            return nil
        }

        var assigned: [String: CursorImport] = [:]
        for cursor in imports {
            if let slot = cursor.suggestedKind?.id, assigned[slot] == nil { assigned[slot] = cursor }
        }
        guard assigned.count > 2 else {
            pendingImport = PendingImport(cursors: imports, slot: nil, failed: failed, capeName: name)
            return nil
        }

        let cape = makeCape(named: name)
        cape.library.author = source
        for (slot, cursor) in assigned {
            let slots = [slot] + CursorKind.variants(of: slot).filter { assigned[$0] == nil }
            try cape.fill(slots, with: try cursor.artwork(), hotSpot: cursor.hotSpot)
            // Keeps the window responsive
            try? await Task.sleep(for: .milliseconds(5))
        }
        try? await Task.sleep(for: .milliseconds(50))
        write(cape)
        return cape
    }

    func cancelImport() {
        pendingImport = nil
    }

    /// Puts one cursor into one or more slots.
    func finishImport(_ cursorImport: CursorImport, slots: [String], hotSpot: CGPoint, destination: ImportDestination, applying: Bool) {
        do {
            let artwork = try Self.artwork(of: cursorImport, slots: slots.count)
            pendingImport = nil
            let cape = self.cape(for: destination)
            try cape.fill(slots, with: artwork, hotSpot: hotSpot)
            selectedCapeID = cape.id
            selectedSlot = slots.count == 1 ? slots[0] : nil
            if applying { apply(cape) } else if case .new = destination { save(cape) }
        } catch {
            pendingImport = nil
            show("That Cursor Can’t Be Imported", error.localizedDescription)
        }
    }

    /// Puts several cursors into one cape, each in its own slot.
    func finishImport(_ items: [MassImportItem], into destination: ImportDestination, applying: Bool) async {
        let cape = self.cape(for: destination)
        let failed = await importEach(items) { item in
            try cape.fill([item.slot], with: try item.cursor.artwork(), hotSpot: item.hotSpot)
        }
        selectedCapeID = cape.id
        pendingImport = nil
        report(failed)
        if applying { apply(cape) } else if case .new = destination { save(cape) }
    }

    /// Makes a cape out of every cursor, all filling the same slots, so they can be switched between.
    func finishImportAsCapes(_ items: [MassImportItem], slots: [String]) async {
        let failed = await importEach(items) { item in
            let artwork = try Self.artwork(of: item.cursor, slots: slots.count)
            let cape = self.makeCape(named: item.cursor.name)
            try cape.fill(slots, with: artwork, hotSpot: item.hotSpot)
            // Lets the undo group close so the change count is final
            try await Task.sleep(for: .milliseconds(20))
            self.write(cape)
        }
        selectedCapeID = nil
        pendingImport = nil
        report(failed)
    }

    /// Returns the names that failed. Pauses between items so the progress bar keeps moving.
    private func importEach(_ items: [MassImportItem], _ body: (MassImportItem) async throws -> Void) async -> [String] {
        var failed = pendingImport?.failed ?? []
        for (index, item) in items.enumerated() {
            pendingImport?.progress = Double(index) / Double(items.count)
            try? await Task.sleep(for: .milliseconds(5))
            do { try await body(item) } catch { failed.append(item.cursor.name) }
        }
        return failed
    }

    private func report(_ failed: [String]) {
        if !failed.isEmpty {
            show("Some Cursors Weren’t Imported", "\(failed.formatted(.list(type: .and))) couldn’t be read.")
        }
    }

    /// Filling every slot repeats the artwork dozens of times, so that keeps to the sizes screens normally use.
    private static func artwork(of cursor: CursorImport, slots: Int) throws -> CursorImport.Artwork {
        try cursor.artwork(upTo: slots > 4 ? .scale200 : .scale1000)
    }

    private func cape(for destination: ImportDestination) -> CapeModel {
        switch destination {
        case .cape(let id): capes.first { $0.id == id } ?? makeCape(named: "Imported Cursors")
        case .new(let name): makeCape(named: name.isEmpty ? "Imported Cursors" : name)
        }
    }

    // MARK: Exporting

    func export(_ cape: CapeModel) {
        Task {
            await commitEditing()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.cape]
            panel.nameFieldStringValue = Self.fileName(for: cape)
            panel.message = "Export “\(cape.name)” to share it or keep a backup."
            panel.prompt = "Export"
            guard await panel.begin() == .OK, let url = panel.url else { return }
            if !cape.library.write(toFile: url.path(percentEncoded: false), atomically: true) {
                show("“\(cape.name)” Couldn’t Be Exported", "The file couldn’t be written there.")
            }
        }
    }

    func exportAll() {
        Task {
            await commitEditing()
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.message = "Choose a folder for your \(capes.count) capes."
            panel.prompt = "Export All"
            guard await panel.begin() == .OK, let folder = panel.url else { return }
            let failed = exportAll(to: folder)
            if !failed.isEmpty { show("Some Capes Weren’t Exported", "\(failed.formatted(.list(type: .and))) couldn’t be written there.") }
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        }
    }

    /// Never replaces a file that is already there. Returns the names that failed.
    func exportAll(to folder: URL) -> [String] {
        capes.filter { cape in
            let base = Self.fileName(for: cape)
            var url = folder.appending(path: "\(base).cape"), number = 2
            while FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                url = folder.appending(path: "\(base) \(number).cape")
                number += 1
            }
            return !cape.library.write(toFile: url.path(percentEncoded: false), atomically: true)
        }.map(\.name)
    }

    private static func fileName(for cape: CapeModel) -> String {
        let name = cape.name.replacing(/[\/:]/, with: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? "Cape" : name
    }

    // MARK: Undo

    /// Text being edited has its own undo; otherwise the open cape comes first, then the library.
    private var undoManagers: [UndoManager] {
        let text = (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager
        return [text, selectedCape?.library.undoManager, controller.undoManager].compactMap { $0 }
    }

    func undo() {
        if isDrawing, !(NSApp.keyWindow?.firstResponder is NSTextView) { return editor.undo() }
        undoManagers.first { $0.canUndo }?.undo()
    }
    func redo() {
        if isDrawing, !(NSApp.keyWindow?.firstResponder is NSTextView) { return editor.redo() }
        undoManagers.first { $0.canRedo }?.redo()
    }
}
