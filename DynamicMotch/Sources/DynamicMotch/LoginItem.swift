import Foundation
import ServiceManagement

/// Start Dynamic Motch when you log in. Uses the modern login-item API (macOS 13+),
/// so it shows up under System Settings → General → Login Items.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// True when macOS says the login item needs approval in System Settings.
    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            notchLog("Login item \(enabled ? "enabled" : "disabled")")
            return true
        } catch {
            notchLog("Login item change failed: \(error.localizedDescription)")
            return false
        }
    }
}
