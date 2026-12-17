import SwiftUI

@main
struct MousecapeApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var store = LibraryStore.shared

    var body: some Scene {
        Window("Mousecape", id: "library") {
            LibraryView()
                .environment(store)
        }
        .defaultSize(width: 1040, height: 680)
        .commands { MousecapeCommands(store: store) }

        Settings {
            SettingsView()
                .environment(store)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        LibraryStore.shared.applyOnLaunch()
        BackgroundHelper.shared.resume()
        FramePlayer.shared().start()
        _ = AppUpdater.shared
    }

    func applicationWillTerminate(_ notification: Notification) {
        FramePlayer.shared().stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        LibraryStore.shared.open(urls)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let store = LibraryStore.shared
        sender.keyWindow?.makeFirstResponder(nil)
        store.saveDrawing()
        let unsaved = store.unsavedCapes
        guard !unsaved.isEmpty else { return .terminateNow }

        let alert = NSAlert()
        alert.messageText = unsaved.count == 1
            ? "Save changes to “\(unsaved[0].name)”?"
            : "Save changes to \(unsaved.count) capes?"
        alert.informativeText = "Your changes will be lost if you don’t save them."
        alert.addButton(withTitle: unsaved.count == 1 ? "Save" : "Save All")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don’t Save").hasDestructiveAction = true

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task {
                let saved = await store.saveAll()
                if !saved { reopenWindow(of: sender) }
                sender.reply(toApplicationShouldTerminate: saved)
            }
            return .terminateLater
        case .alertSecondButtonReturn:
            reopenWindow(of: sender)
            return .terminateCancel
        default:
            return .terminateNow
        }
    }

    /// Closing the window quits the app, so cancelling has to bring the window back.
    private func reopenWindow(of application: NSApplication) {
        application.windows.first { $0.identifier?.rawValue.hasPrefix("library") == true }?.makeKeyAndOrderFront(nil)
    }
}

struct MousecapeCommands: Commands {
    let store: LibraryStore

    var body: some Commands {
        let cape = store.selectedCape

        CommandGroup(after: .appInfo) {
            Button("Check for Updates…", systemImage: "arrow.down.circle") { AppUpdater.shared.check() }
                .disabled(!AppUpdater.shared.canCheck)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Cape", systemImage: "plus") { store.newCape() }
                .keyboardShortcut("n")
            Button("Import…", systemImage: "square.and.arrow.down") { store.isImporterPresented = true }
                .keyboardShortcut("o")
            Button("Capture Current Cursors", systemImage: "camera.viewfinder") { store.captureCurrentCursors() }
            Divider()
            Button("Export…", systemImage: "square.and.arrow.up") { if let cape { store.export(cape) } }
                .keyboardShortcut("e")
                .disabled(cape == nil)
            Button("Export All Capes…", systemImage: "square.and.arrow.up.on.square") { store.exportAll() }
                .disabled(store.capes.isEmpty)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save", systemImage: "square.and.arrow.down.on.square") { if let cape { store.save(cape) } }
                .keyboardShortcut("s")
                .disabled(cape == nil)
            Button("Revert to Saved", systemImage: "arrow.uturn.backward") { if let cape { store.revert(cape) } }
                .disabled(cape?.isDirty != true)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo", systemImage: "arrow.uturn.backward") { store.undo() }
                .keyboardShortcut("z")
            Button("Redo", systemImage: "arrow.uturn.forward") { store.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(before: .sidebar) {
            Button("Home", systemImage: "house") { store.selectedCapeID = nil }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Explore", systemImage: "safari") { store.explore() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Draw", systemImage: "paintbrush.pointed") { store.draw() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Toggle("Show in Menu Bar", isOn: Binding { BackgroundHelper.shared.showsMenuBar } set: {
                BackgroundHelper.shared.setMenuBar($0)
                store.notifyHelper()
            })
            Button(store.isInspectorPresented ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.trailing") {
                store.isInspectorPresented.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
        }
        CommandMenu("Cape") {
            Button("Apply", systemImage: "checkmark.circle") { if let cape { store.apply(cape) } }
                .keyboardShortcut(.return)
                .disabled(cape == nil)
            Button("Restore Default Cursors", systemImage: "arrow.counterclockwise") { store.restoreDefaults() }
                .keyboardShortcut("r")
            Divider()
            Button("Rename…", systemImage: "pencil") { if let cape { store.beginRenaming(cape) } }
                .disabled(cape == nil)
            Button("Duplicate", systemImage: "plus.square.on.square") { if let cape { store.duplicate(cape) } }
                .keyboardShortcut("d")
                .disabled(cape == nil)
            Button("Show in Finder", systemImage: "folder") { if let cape { store.showInFinder(cape) } }
                .disabled(cape == nil)
            Divider()
            Button("Move to Trash…", systemImage: "trash") { store.capePendingRemoval = cape }
                .keyboardShortcut(.delete)
                .disabled(cape == nil)
        }
        CommandGroup(replacing: .help) {
            Link("Mousecape Wiki", destination: URL(string: "https://github.com/alexzielenski/Mousecape/wiki")!)
            Link("Original Mousecape Releases", destination: URL(string: "https://github.com/alexzielenski/Mousecape/releases")!)
        }
    }
}
