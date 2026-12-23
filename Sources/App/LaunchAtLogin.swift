import Foundation
import ServiceManagement

/// Starts type-less when you log in, using macOS's own login-item service (macOS 13+).
/// The switch appears in System Settings › General › Login Items too.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Returns an error message to show, or nil on success.
    @discardableResult
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return "Couldn't change the login item: \(error.localizedDescription). "
                + "Moving type-less to Applications usually fixes this."
        }
    }
}
