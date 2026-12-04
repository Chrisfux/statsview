import Foundation
import Combine
import AppKit

final class SystemMonitor: ObservableObject {
    static let intervalOptions: [Double] = [0.5, 1, 2, 3, 5, 10]

    @Published private(set) var snapshot = SystemSnapshot.empty
    @Published var topBarElements: Set<TopBarElement> {
        didSet {
            UserDefaults.standard.set(
                topBarElements.map(\.rawValue).sorted(),
                forKey: Keys.topBarElements
            )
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
        static let topBarElements = "topBarElements"
        static let interval = "updateInterval"
    }

    private let sampler = SystemSampler()
    private let batteryTracker = BatteryDrainTracker()
    private var timer: Timer?
    private var panelVisible = false
    private var isPaused = false
    private var systemSleeping = false
    private var started = false
    private var workspaceObservers: [NSObjectProtocol] = []

    init() {
        let defaults = UserDefaults.standard

        let defaultElements = Set(TopBarElement.allCases)
        if let stored = defaults.array(forKey: Keys.topBarElements) as? [String] {
            let elements = Set(stored.compactMap(TopBarElement.init(rawValue:)))
            topBarElements = elements.isEmpty ? defaultElements : elements
        } else {
            topBarElements = defaultElements
        }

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

    func setTopBarElement(_ element: TopBarElement, enabled: Bool) {
        var next = topBarElements
        if enabled {
            next.insert(element)
        } else {
            guard next.count > 1 else { return }
            next.remove(element)
        }
        guard next != topBarElements else { return }
        topBarElements = next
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
        let fan = snapshot.fanPercent.map(Format.percent) ?? "–"
        let power = snapshot.systemPower.map(Format.wattsCompact) ?? "–"

        var metrics: [MenuBarMetric] = []

        if topBarElements.contains(.cpu) {
            metrics.append(MenuBarMetric(label: "CPU", value: cpu))
        }
        if topBarElements.contains(.gpu) {
            metrics.append(MenuBarMetric(label: "GPU", value: gpu))
        }
        if topBarElements.contains(.ram) {
            metrics.append(MenuBarMetric(label: "RAM", value: ram))
        }
        if topBarElements.contains(.fan) {
            metrics.append(
                MenuBarMetric(
                    symbolName: "fanblades.fill",
                    value: fan,
                    accessibilityLabel: "Lüftergeschwindigkeit",
                    group: .thermal
                )
            )
        }
        if topBarElements.contains(.temperature) {
            metrics.append(
                MenuBarMetric(
                    symbolName: "thermometer.medium",
                    value: cpuTemperature,
                    accessibilityLabel: "Temperatur",
                    group: .thermal
                )
            )
        }
        if topBarElements.contains(.power) {
            metrics.append(
                MenuBarMetric(
                    symbolName: "bolt.fill",
                    value: power,
                    accessibilityLabel: "Leistung",
                    group: .power
                )
            )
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
        }

        return metrics
    }

    static func intervalLabel(_ value: Double) -> String {
        value == floor(value)
            ? "\(Int(value)) s"
            : "\(Format.decimal(value, places: 1)) s"
    }

    private var samplingScope: SamplingScope {
        panelVisible ? .full : .bar(for: topBarElements)
    }

    private func sampleNow() {
        // While asleep there must be no sensor reads at all.
        guard !isPaused else { return }

        var next = sampler.sample(scope: samplingScope)
        let drain = batteryTracker.update(
            percent: next.batteryPercent,
            externalConnected: next.isExternalPowerConnected,
            now: next.timestamp
        )
        next.batteryPercent = drain.percent
        next.batteryPercentAverage = drain.averageDuration
        next.batteryPercentLast = drain.lastDuration
        next.batteryPercentSamples = drain.sampleCount
        snapshot = next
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

        func observe(_ name: NSNotification.Name, _ handler: @escaping () -> Void) {
            workspaceObservers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { _ in
                    handler()
                }
            )
        }

        observe(NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.pauseSampling()
        }

        observe(NSWorkspace.willSleepNotification) { [weak self] in
            guard let self else { return }
            // Pause the measurement clock; sleep time must not count.
            self.systemSleeping = true
            self.batteryTracker.pause(at: Date())
            self.pauseSampling()
        }

        observe(NSWorkspace.screensDidWakeNotification) { [weak self] in
            guard let self, !self.systemSleeping else { return }
            self.resumeSampling()
        }

        observe(NSWorkspace.didWakeNotification) { [weak self] in
            guard let self else { return }
            // Continue the paused measurement without counting sleep time.
            self.systemSleeping = false
            self.batteryTracker.resume(at: Date())
            self.resumeSampling()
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
