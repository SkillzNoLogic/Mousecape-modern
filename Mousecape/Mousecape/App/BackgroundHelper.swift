import AppKit
import Observation
import ServiceManagement

/// The small app inside this one that does everything that works while the window is closed.
///
/// It is a login item, but macOS may hold that back until it is approved in System Settings. So it is also started
/// directly: approval only decides whether it comes back after a restart.
@Observable
final class BackgroundHelper {
    static let shared = BackgroundHelper()

    private static let identifier = "com.alexzielenski.mousecloakhelper"
    private static let bundle = Bundle.main.bundleURL.appending(path: "Contents/Library/LoginItems/\(identifier).app")

    @ObservationIgnored private let service = SMAppService.loginItem(identifier: identifier)
    private var status: SMAppService.Status
    private(set) var isRunning = false
    private(set) var error: String?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// Running, but macOS won't start it at login yet.
    var needsApproval: Bool { isRunning && status == .requiresApproval }

    private(set) var wantsMenuBar = UserDefaults.standard.bool(forKey: MCPreferencesMenuBarKey)
    var showsMenuBar: Bool { wantsMenuBar && isRunning }

    private init() {
        status = service.status
        isRunning = !Self.processes.isEmpty
        // The workspace's launch and quit notifications leave out apps without a Dock icon
        observation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private static var processes: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter { !$0.isTerminated }
    }

    func refresh() {
        status = service.status
        isRunning = !Self.processes.isEmpty
    }

    /// Called when the app opens. Replaces a helper left over from before an update, and starts it again if the
    /// system didn't at login.
    func resume() {
        let isWanted = UserDefaults.standard.bool(forKey: "MCRunInBackground") || status == .enabled
        // When it was put in place, not when it was built
        let updated = (try? Self.bundle.appending(path: "Contents/Info.plist").resourceValues(forKeys: [.attributeModificationDateKey]))?.attributeModificationDate
        if let running = Self.processes.first, let launched = running.launchDate, let updated, launched < updated {
            running.terminate()
            Task {
                try? await Task.sleep(for: .seconds(1))
                launch()
            }
        } else if isWanted, Self.processes.isEmpty {
            launch()
        }
    }

    func setRunning(_ isOn: Bool) {
        error = nil
        UserDefaults.standard.set(isOn, forKey: "MCRunInBackground")
        if isOn {
            // Fails when approval is missing, which only affects the next login
            try? service.register()
            if Self.processes.isEmpty { launch() }
        } else {
            try? service.unregister()
            Self.processes.forEach { $0.terminate() }
        }
        refresh()
    }

    private func launch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: Self.bundle, configuration: configuration) { [weak self] _, error in
            let message = error?.localizedDescription
            Task { @MainActor in
                self?.error = message
                self?.refresh()
            }
        }
    }

    func startIfNeeded() {
        refresh()
        if !isRunning { setRunning(true) }
    }

    func setMenuBar(_ isShown: Bool) {
        wantsMenuBar = isShown
        UserDefaults.standard.set(isShown, forKey: MCPreferencesMenuBarKey)
        if isShown { startIfNeeded() }
    }
}
