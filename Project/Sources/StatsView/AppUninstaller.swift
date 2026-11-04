import Foundation

enum AppUninstaller {
    static func uninstall() -> String? {
        if let error = LaunchAtLogin.setEnabled(false) {
            return error
        }

        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser
        let bundleID = Bundle.main.bundleIdentifier ?? "com.christianfuchs.StatsView"

        UserDefaults.standard.removePersistentDomain(forName: bundleID)
        UserDefaults.standard.synchronize()

        let removableLocations: [URL] = [
            home.appendingPathComponent("Library/Preferences/\(bundleID).plist"),
            home.appendingPathComponent("Library/Saved Application State/\(bundleID).savedState"),
            home.appendingPathComponent("Library/Caches/\(bundleID)"),
            home.appendingPathComponent("Library/HTTPStorages/\(bundleID)"),
            home.appendingPathComponent("Library/WebKit/\(bundleID)"),
            home.appendingPathComponent("Library/Application Support/\(bundleID)"),
            home.appendingPathComponent("Library/Application Support/StatsView")
        ]

        for location in removableLocations {
            try? fileManager.removeItem(at: location)
        }

        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            return nil
        }

        do {
            try fileManager.trashItem(at: appURL, resultingItemURL: nil)
        } catch {
            return "Die App konnte nicht in den Papierkorb gelegt werden: \(error.localizedDescription)"
        }

        scheduleFinalCleanup(paths: removableLocations.map(\.path))
        return nil
    }

    private static func scheduleFinalCleanup(paths: [String]) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let escapedPaths = paths.map(shellQuote).joined(separator: " ")
        let script = "while kill -0 \(pid) 2>/dev/null; do sleep 0.1; done; " +
            "sleep 0.8; /bin/rm -rf \(escapedPaths)"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        try? process.run()
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
