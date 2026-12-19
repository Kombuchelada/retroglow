import ServiceManagement

/// Whether the system starts Retroglow's helper at login. The helper paints the custom color
/// again when the mouse is plugged in, with no window open.
@MainActor
public protocol LoginItem {
    /// Registers or unregisters the helper. Returns what the user should be told, if
    /// anything: a failure, or that macOS is waiting for them to allow it.
    func set(_ enabled: Bool) -> String?
}

/// The helper as a launch agent inside the app, registered with the system's login-items
/// service. This is the way a sandboxed app may, and it shows under Login Items in System
/// Settings, where the user can turn it off.
public struct SystemLoginItem: LoginItem {
    /// The agent's property list in the app's `Contents/Library/LaunchAgents`.
    public static let plistName = "io.github.kombuchelada.retroglow.helper.plist"

    public init() {}

    public func set(_ enabled: Bool) -> String? {
        let service = SMAppService.agent(plistName: Self.plistName)
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
            } else if service.status != .notRegistered {
                try service.unregister()
            }
        } catch {
            let what = enabled ? "set Retroglow to start at login" : "stop Retroglow from starting at login"
            return "Could not \(what): \(error.localizedDescription)"
        }
        if enabled, service.status == .requiresApproval {
            return "To keep the color after a restart, allow Retroglow under Login Items in System Settings > General."
        }
        return nil
    }
}
