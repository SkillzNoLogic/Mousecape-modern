import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(LibraryStore.self) private var store
    @AppStorage("MCHandedness") private var handedness = 0
    @AppStorage("MCDoubleAction") private var doubleClickAction = 0
    @AppStorage("MCCursorScale") private var savedScale = 1.0
    @State private var scale = Double(cursorScale())
    @State private var helperStatus = Self.helper.status
    @State private var helperError: String?

    private static let helper = SMAppService.loginItem(identifier: "com.alexzielenski.mousecloakhelper")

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
            }

            Section {
                Toggle("Keep my cape after restarting", isOn: Binding { helperStatus == .enabled } set: { setHelper($0) })
                if helperStatus == .requiresApproval {
                    LabeledContent("Needs your approval") {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let helperError {
                    Text(helperError).font(.callout).foregroundStyle(.red)
                }
            } footer: {
                Text("Runs a small helper in the background that reapplies your cape when you log in or connect a display.")
            }

            Section("Library") {
                Picker("Double-click a cape to", selection: $doubleClickAction) {
                    Text("Apply It").tag(0)
                    Text("Edit It").tag(1)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            helperStatus = Self.helper.status
        }
    }

    private func setScale(_ value: Double) {
        scale = value
        savedScale = value
        _ = setCursorScale(Float(value))
    }

    private func setHelper(_ isEnabled: Bool) {
        helperError = nil
        do {
            if isEnabled { try Self.helper.register() } else { try Self.helper.unregister() }
        } catch {
            helperError = error.localizedDescription
        }
        helperStatus = Self.helper.status
    }
}
