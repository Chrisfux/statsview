import Foundation
import ServiceManagement

enum LaunchAtLogin {
    private static let label = "com.christianfuchs.StatsView.login"

    private static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        if FileManager.default.fileExists(atPath: launchAgentURL.path) {
            return true
        }
        if #available(macOS 13, *) {
            let status = SMAppService.mainApp.status
            return status == .enabled || status == .requiresApproval
        }
        return false
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> String? {
        if enabled {
            if #available(macOS 13, *) {
                do {
                    try SMAppService.mainApp.register()
                    _ = removeLaunchAgent()
                    return nil
                } catch {
                    return installLaunchAgent()
                }
            }
            return installLaunchAgent()
        }

        if #available(macOS 13, *) {
            try? SMAppService.mainApp.unregister()
        }

        if let error = removeLaunchAgent() {
            return error
        }

        if #available(macOS 13, *) {
            let status = SMAppService.mainApp.status
            if status == .enabled || status == .requiresApproval {
                return "Der Autostart-Eintrag konnte nicht entfernt werden. " +
                    "Bitte unter Systemeinstellungen > Allgemein > Anmeldeobjekte entfernen."
            }
        }

        return nil
    }

    private static func installLaunchAgent() -> String? {
        guard let executable = Bundle.main.executableURL?.path else {
            return "Der App-Pfad konnte nicht ermittelt werden."
        }

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua"
        ]

        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist,
                format: .xml,
                options: 0
            )
            try FileManager.default.createDirectory(
                at: launchAgentURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: launchAgentURL, options: .atomic)
            return nil
        } catch {
            return "Autostart konnte nicht aktiviert werden: \(error.localizedDescription)"
        }
    }

    private static func removeLaunchAgent() -> String? {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: launchAgentURL.path) else {
            return nil
        }

        do {
            try fileManager.removeItem(at: launchAgentURL)
            return nil
        } catch {
            return "Der Autostart-Eintrag konnte nicht entfernt werden: \(error.localizedDescription)"
        }
    }
}
