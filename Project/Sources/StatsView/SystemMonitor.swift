import Foundation
import Combine
import AppKit

final class SystemMonitor: ObservableObject {
    static let intervalOptions: [Double] = [0.5, 1, 2, 3, 5, 10]

    @Published private(set) var snapshot = SystemSnapshot.empty
    @Published var level: DetailLevel {
        didSet {
            UserDefaults.standard.set(level.rawValue, forKey: Keys.level)
            if !panelVisible {
                sampleNow()
            }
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
    private var panelVisible = false
    private var isPaused = false
    private var started = false
    private var workspaceObservers: [NSObjectProtocol] = []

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
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
    }

    func start() {
        guard !started else { return }
        started = true
        installWorkspaceObservers()
        sampleNow()
        scheduleTimer()
    }

    func setPanelVisible(_ visible: Bool, sampleImmediately: Bool = true) {
        guard panelVisible != visible else { return }
        panelVisible = visible
        if sampleImmediately {
            sampleNow()
        }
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

        var metrics: [MenuBarMetric]

        switch level {
        case .minimal:
            metrics = [
                MenuBarMetric(label: "CPU", value: cpu),
                MenuBarMetric(
                    symbolName: "thermometer.medium",
                    value: systemTemperature,
                    accessibilityLabel: "Systemtemperatur",
                    group: .thermal
                ),
                MenuBarMetric(
                    symbolName: "bolt.fill",
                    value: power,
                    accessibilityLabel: "Leistung",
                    group: .power
                )
            ]
        case .standard:
            metrics = [
                MenuBarMetric(label: "CPU", value: cpu),
                MenuBarMetric(label: "GPU", value: gpu),
                MenuBarMetric(
                    symbolName: "thermometer.medium",
                    value: cpuTemperature,
                    accessibilityLabel: "Temperatur",
                    group: .thermal
                ),
                MenuBarMetric(
                    symbolName: "bolt.fill",
                    value: power,
                    accessibilityLabel: "Leistung",
                    group: .power
                )
            ]
        case .detailed:
            metrics = [
                MenuBarMetric(label: "CPU", value: cpu),
                MenuBarMetric(label: "GPU", value: gpu),
                MenuBarMetric(label: "RAM", value: ram)
            ] + fanMetric + [
                MenuBarMetric(
                    symbolName: "thermometer.medium",
                    value: cpuTemperature,
                    accessibilityLabel: "Temperatur",
                    group: .thermal
                ),
                MenuBarMetric(
                    symbolName: "bolt.fill",
                    value: power,
                    accessibilityLabel: "Leistung",
                    group: .power
                )
            ]
        }

        if let adapter = snapshot.adapterPower, adapter > 0.5 {
            metrics.append(
                MenuBarMetric(
                    symbolName: "powerplug.fill",
                    value: Format.wattsCompact(adapter),
                    accessibilityLabel: "Netzteil-Eingangsleistung",
                    group: .power
                )
            )
        }

        return metrics
    }

    private var fanMetric: [MenuBarMetric] {
        guard let fan = snapshot.fanPercent else { return [] }
        return [
            MenuBarMetric(
                symbolName: "fanblades.fill",
                value: Format.percent(fan),
                accessibilityLabel: "Lüftergeschwindigkeit",
                group: .thermal
            )
        ]
    }

    static func intervalLabel(_ value: Double) -> String {
        value == floor(value)
            ? "\(Int(value)) s"
            : "\(Format.decimal(value, places: 1)) s"
    }

    private var samplingScope: SamplingScope {
        panelVisible ? .full : .bar(for: level)
    }

    private func sampleNow() {
        snapshot = sampler.sample(scope: samplingScope)
    }

    private func scheduleTimer() {
        guard !isPaused else { return }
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
        guard !isPaused else { return }
        scheduleTimer()
    }

    private func installWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter

        let pauseNames: [NSNotification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification
        ]
        let resumeNames: [NSNotification.Name] = [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification
        ]

        for name in pauseNames {
            workspaceObservers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.pauseSampling()
                }
            )
        }

        for name in resumeNames {
            workspaceObservers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.resumeSampling()
                }
            )
        }
    }

    private func pauseSampling() {
        guard started, !isPaused else { return }
        isPaused = true
        timer?.invalidate()
        timer = nil
    }

    private func resumeSampling() {
        guard isPaused else { return }
        isPaused = false
        scheduleTimer()
    }
}
