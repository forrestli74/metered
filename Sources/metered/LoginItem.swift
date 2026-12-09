import Foundation
import ServiceManagement

/// Launch at login, via the system's own login item list (System Settings → General → Login Items).
/// The system holds the state, so a change made there shows up here too.
enum LoginItem {
    private static let didAutoRegisterKey = "didAutoRegisterLoginItem"

    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("metered: login item change failed: \(error.localizedDescription)")
        }
        if enabled && needsApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    /// Registers once, on the first launch of an installed copy. Builds run from elsewhere
    /// are skipped so they never become the login item, and switching it off sticks.
    static func registerOnFirstLaunch() {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/"),
              !UserDefaults.standard.bool(forKey: didAutoRegisterKey) else { return }
        setEnabled(true)
        if isEnabled || needsApproval {
            UserDefaults.standard.set(true, forKey: didAutoRegisterKey)
        }
    }
}
