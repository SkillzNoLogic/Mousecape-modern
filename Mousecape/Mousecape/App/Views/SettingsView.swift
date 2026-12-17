import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Automation", systemImage: "clock.arrow.2.circlepath") { AutomationSettings() }
            Tab("Updates", systemImage: "arrow.down.circle") { UpdateSettings() }
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage("MCHandedness") private var handedness = 0
    @AppStorage("MCDoubleAction") private var doubleClickAction = 0
    @AppStorage("MCCursorScale") private var savedScale = 1.0
    @AppStorage("MCCursorShadow") private var hasShadow = false
    @AppStorage("MCPlayAllFrames") private var playsAllFrames = true
    @State private var scale = Double(cursorScale())

    var body: some View {
        Form {
            Section("Pointer") {
                LabeledContent("Size") {
                    HStack {
                        // Logarithmic, so everyday sizes aren't squeezed into one end
                        Slider(value: Binding { log2(scale) } set: { scale = exp2($0) }, in: -1...4) { isEditing in
                            if !isEditing { setScale(scale) }
                        }
                        Text("\(scale.formatted(.number.precision(.fractionLength(1))))×")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                        Button("Reset") { setScale(1) }
                            .disabled(abs(scale - 1) < 0.05)
                    }
                }
                Picker("Hand", selection: $handedness) {
                    Text("Left").tag(1)
                    Text("Right").tag(0)
                }
                .pickerStyle(.segmented)
                .onChange(of: handedness) { store.reapply() }
                Toggle("Shadow", isOn: $hasShadow)
                    .onChange(of: hasShadow) { store.reapply() }
            }
            Section {
                Picker("Animation Frames", selection: $playsAllFrames) {
                    Text("Up to 24").tag(false)
                    Text("Up to 512").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: playsAllFrames) { store.reapply() }
            } header: {
                Text("Animation")
            } footer: {
                Text("24 uses no extra power, because macOS plays it by itself. 512 plays every frame of long animations while Mousecape is open, or all the time with Run in the background turned on. Capes keep all of their frames either way.")
            }
            Section("Library") {
                Picker("Double-click a cape to", selection: $doubleClickAction) {
                    Text("Apply It").tag(0)
                    Text("Edit It").tag(1)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setScale(_ value: Double) {
        scale = value
        savedScale = value
        _ = setCursorScale(Float(value))
    }
}

/// Everything here is done by the login item, so it works while the app is closed. Turning an option on starts it.
private struct AutomationSettings: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage("MCGuardCursors") private var guardsCursors = false
    @AppStorage("MCFollowAppearance") private var followsAppearance = false
    @AppStorage("MCLightCape") private var lightCape = ""
    @AppStorage("MCDarkCape") private var darkCape = ""
    private let helper = BackgroundHelper.shared

    var body: some View {
        Form {
            Section {
                Toggle("Run in the background", isOn: Binding { helper.isRunning } set: { helper.setRunning($0) })
                if helper.needsApproval {
                    LabeledContent("Allow it to start at login") {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let error = helper.error { Text(error).font(.callout).foregroundStyle(.red) }
            } footer: {
                Text("Reapplies your cape when you log in or connect a display. The options below need it and turn it on.")
            }

            Section {
                Toggle("Show in menu bar", isOn: Binding { helper.showsMenuBar } set: {
                    helper.setMenuBar($0)
                    store.notifyHelper()
                })
                Toggle("Put my cape back if the pointer resets", isOn: option($guardsCursors))
            } footer: {
                if helper.showsMenuBar { Text("If your menu bar is full, macOS keeps the button behind the « arrows.") }
            }

            Section {
                Toggle("Switch with Light and Dark Mode", isOn: option($followsAppearance))
                if followsAppearance, helper.isRunning {
                    capePicker("Light", selection: $lightCape)
                    capePicker("Dark", selection: $darkCape)
                }
            } footer: {
                if followsAppearance, helper.isRunning { Text("Applying a cape yourself also changes the choice for the current mode.") }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in helper.refresh() }
    }

    /// Reads as off while the helper isn't running, since nothing would happen.
    private func option(_ setting: Binding<Bool>) -> Binding<Bool> {
        Binding { setting.wrappedValue && helper.isRunning } set: { isOn in
            setting.wrappedValue = isOn
            if isOn { helper.startIfNeeded() }
            store.notifyHelper()
        }
    }

    private func capePicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("Same as Other").tag("")
            Divider()
            ForEach(store.capes.filter { !$0.cursors.isEmpty }) { Text($0.name).tag($0.identifier) }
        }
        .onChange(of: selection.wrappedValue) { store.notifyHelper() }
    }
}

private struct UpdateSettings: View {
    private let updater = AppUpdater.shared

    var body: some View {
        @Bindable var updater = updater
        Form {
            Section {
                Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
                Toggle("Download and install them automatically", isOn: $updater.installsAutomatically)
                    .disabled(!updater.checksAutomatically)
                LabeledContent("Version \(updater.version)") {
                    Button("Check Now") { updater.check() }.disabled(!updater.canCheck)
                }
            } footer: {
                Text("Updates come from this version’s own GitHub releases and are checked against its signing key.")
            }
        }
        .formStyle(.grouped)
    }
}
