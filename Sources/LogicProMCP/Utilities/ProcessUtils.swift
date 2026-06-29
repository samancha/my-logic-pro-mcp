import Foundation
import AppKit

/// Utilities for finding and interacting with the Logic Pro process.
enum ProcessUtils {
    /// Returns the PID of Logic Pro if running, nil otherwise.
    static func logicProPID() -> pid_t? {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: ServerConfig.logicProBundleID)
        let fallback = NSWorkspace.shared.runningApplications.first { $0.localizedName == "Logic Pro" }
        return (apps.first ?? fallback)?.processIdentifier
    }

    /// Whether Logic Pro is currently running.
    static var isLogicProRunning: Bool {
        logicProPID() != nil
    }

    /// Bring Logic Pro to front (used sparingly — most operations don't need focus).
    static func activateLogicPro() -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: ServerConfig.logicProBundleID)
        let fallback = NSWorkspace.shared.runningApplications.first { $0.localizedName == "Logic Pro" }
        guard let app = apps.first ?? fallback else { return false }
        return app.activate()
    }
}
