import Foundation
import Combine

final class SystemMonitor: ObservableObject {
    static let intervalOptions: [Double] = [0.5, 1, 2, 3, 5, 10]

    @Published private(set) var snapshot = SystemSnapshot.empty
    @Published var level: DetailLevel {
        didSet {
            UserDefaults.standard.set(level.rawValue, forKey: Keys.level)
        }
    }
    @Published var interval: Double {
        didSet {
            UserDefaults.standard.set(interval, forKey: Keys.interval)
            restartTimer()
        }
    }
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var loginItemError: String?

    private enum Keys {
        static let level = "detailLevel"
        static let interval = "updateInterval"
    }

    private let sampler = SystemSampler()
    private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        let storedLevel = defaults.object(forKey: Keys.level) as? Int
        level = DetailLevel(rawValue: storedLevel ?? DetailLevel.standard.rawValue) ?? .standard

        let storedInterval = defaults.double(forKey: Keys.interval)
        interval = Self.intervalOptions.contains(storedInterval) ? storedInterval : 3.0

        launchAtLogin = LaunchAtLogin.isEnabled
        loginItemError = nil
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        sampleNow()
        scheduleTimer()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard enabled != launchAtLogin else { return }
        if let error = LaunchAtLogin.setEnabled(enabled) {
            loginItemError = error
        } else {
            launchAtLogin = enabled
            loginItemError = nil
        }
    }

    var menuBarMetrics: [MenuBarMetric] {
        let ready = snapshot.isReady
        let cpu = ready ? Format.percent(snapshot.cpuTotal) : "–"
        let gpu = ready
            ? (snapshot.gpu.map { Format.percent($0.utilization) } ?? "–")
            : "–"
        let ram = snapshot.memoryTotal > 0
            ? Format.percent(snapshot.memoryFraction * 100)
            : "–"
        let cpuTemperature = snapshot.cpuTemperature.map(Format.temperatureCompact) ?? "–"
        let systemTemperature = snapshot.systemTemperature.map(Format.temperatureCompact) ?? "–"
        let power = snapshot.systemPower.map(Format.wattsCompact) ?? "–"

        switch level {
        case .minimal:
            return [
                MenuBarMetric(label: "CPU", value: cpu),
                MenuBarMetric(
                    symbolName: "thermometer.medium",
                    value: systemTemperature,
                    accessibilityLabel: "Systemtemperatur"
                ),
                MenuBarMetric(
                    symbolName: "bolt.fill",
                    value: power,
                    accessibilityLabel: "Leistung"
                )
            ]
        case .standard:
            return [
                MenuBarMetric(label: "CPU", value: cpu),
                MenuBarMetric(label: "GPU", value: gpu),
                MenuBarMetric(
                    symbolName: "thermometer.medium",
                    value: cpuTemperature,
                    accessibilityLabel: "Temperatur"
                ),
                MenuBarMetric(
                    symbolName: "bolt.fill",
                    value: power,
                    accessibilityLabel: "Leistung"
                )
            ]
        case .detailed:
            return [
                MenuBarMetric(label: "CPU", value: cpu),
                MenuBarMetric(label: "GPU", value: gpu),
                MenuBarMetric(label: "RAM", value: ram),
                MenuBarMetric(
                    symbolName: "thermometer.medium",
                    value: cpuTemperature,
                    accessibilityLabel: "Temperatur"
                ),
                MenuBarMetric(
                    symbolName: "bolt.fill",
                    value: power,
                    accessibilityLabel: "Leistung"
                )
            ]
        }
    }

    static func intervalLabel(_ value: Double) -> String {
        value == floor(value)
            ? "\(Int(value)) s"
            : "\(Format.decimal(value, places: 1)) s"
    }

    private func sampleNow() {
        snapshot = sampler.sample()
    }

    private func scheduleTimer() {
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.sampleNow()
        }
        timer.tolerance = interval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = nil
        scheduleTimer()
    }
}
