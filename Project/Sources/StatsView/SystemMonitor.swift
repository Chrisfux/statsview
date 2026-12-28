import Foundation
import Combine
import AppKit

final class SystemMonitor: ObservableObject {
    static let intervalOptions: [Double] = [0.5, 1, 2, 3, 5, 10]

    @Published private(set) var snapshot = SystemSnapshot.empty
    @Published var topBarElements: [TopBarElement] {
        didSet {
            UserDefaults.standard.set(
                topBarElements.map(\.rawValue),
                forKey: Keys.topBarElements
            )
            if !panelVisible {
                sampleNow()
            }
        }
    }
    @Published private(set) var menuBarGroupOrder: [MenuBarMetricGroup] {
        didSet {
            UserDefaults.standard.set(
                menuBarGroupOrder.map(\.rawValue),
                forKey: Keys.menuBarGroupOrder
            )
        }
    }
    @Published var highlightMenuBarValues: Bool {
        didSet {
            UserDefaults.standard.set(
                highlightMenuBarValues,
                forKey: Keys.highlightMenuBarValues
            )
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
        static let menuBarGroupOrder = "menuBarGroupOrder"
        static let highlightMenuBarValues = "highlightMenuBarValues"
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

        let storedGroupOrder = (defaults.array(forKey: Keys.menuBarGroupOrder) as? [String])?
            .compactMap(MenuBarMetricGroup.init(rawValue:)) ?? []
        let groupOrder = Self.normalizedGroups(storedGroupOrder)
        menuBarGroupOrder = groupOrder

        let storedElements = (defaults.array(forKey: Keys.topBarElements) as? [String])?
            .compactMap(TopBarElement.init(rawValue:)) ?? []
        topBarElements = storedElements.isEmpty
            ? Self.normalized(TopBarElement.defaultOrder, groupOrder: groupOrder)
            : Self.normalized(storedElements, groupOrder: groupOrder)

        highlightMenuBarValues = defaults.object(forKey: Keys.highlightMenuBarValues) as? Bool ?? true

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

    func persistState() {
        batteryTracker.persist(at: Date())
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
            guard !next.contains(element) else { return }
            if let lastIndex = next.lastIndex(where: { $0.group == element.group }) {
                next.insert(element, at: lastIndex + 1)
            } else {
                next.append(element)
            }
        } else {
            guard next.count > 1 else { return }
            next.removeAll { $0 == element }
        }

        next = Self.normalized(next, groupOrder: menuBarGroupOrder)
        guard next != topBarElements else { return }
        topBarElements = next
    }

    var settingsGroups: [MenuBarGroupSection] {
        menuBarGroupOrder.compactMap { group in
            let enabled = topBarElements.filter { $0.group == group }
            let disabled = TopBarElement.allCases.filter {
                $0.group == group && !topBarElements.contains($0)
            }
            let elements = enabled + disabled
            return elements.isEmpty
                ? nil
                : MenuBarGroupSection(group: group, elements: elements)
        }
    }

    func moveTopBarElement(_ element: TopBarElement, by offset: Int) {
        guard let index = topBarElements.firstIndex(of: element) else { return }
        let target = index + offset
        guard topBarElements.indices.contains(target),
              topBarElements[target].group == element.group else {
            return
        }

        var next = topBarElements
        next.swapAt(index, target)
        topBarElements = next
    }

    func canMoveTopBarElement(_ element: TopBarElement, by offset: Int) -> Bool {
        guard let index = topBarElements.firstIndex(of: element) else { return false }
        let target = index + offset
        return topBarElements.indices.contains(target)
            && topBarElements[target].group == element.group
    }

    func moveTopBarGroup(_ group: MenuBarMetricGroup, onto target: MenuBarMetricGroup) {
        guard group != target,
              let sourceIndex = menuBarGroupOrder.firstIndex(of: group),
              let targetIndex = menuBarGroupOrder.firstIndex(of: target) else {
            return
        }

        var order = menuBarGroupOrder
        order.remove(at: sourceIndex)
        guard let newTargetIndex = order.firstIndex(of: target) else { return }

        // Moving down lands after the target, moving up lands before it.
        let insertionIndex = sourceIndex < targetIndex
            ? newTargetIndex + 1
            : newTargetIndex
        order.insert(group, at: insertionIndex)

        menuBarGroupOrder = order
        topBarElements = Self.normalized(topBarElements, groupOrder: order)
    }

    private static func normalizedGroups(
        _ groups: [MenuBarMetricGroup]
    ) -> [MenuBarMetricGroup] {
        var seen = Set<MenuBarMetricGroup>()
        var result = groups.filter { seen.insert($0).inserted }
        for group in MenuBarMetricGroup.allCases where !seen.contains(group) {
            result.append(group)
        }
        return result
    }

    private static func normalized(
        _ elements: [TopBarElement],
        groupOrder: [MenuBarMetricGroup]
    ) -> [TopBarElement] {
        var seen = Set<TopBarElement>()
        let unique = elements.filter { seen.insert($0).inserted }

        // Groups stay contiguous; their order and the order inside each group
        // are both configurable.
        return groupOrder.flatMap { group in
            unique.filter { $0.group == group }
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
        let ramValue = snapshot.memoryTotal > 0 ? snapshot.memoryFraction * 100 : nil
        let cpuTemperature = snapshot.cpuTemperature.map(Format.temperatureCompact) ?? "–"
        let fan = snapshot.fanPercent.map(Format.percent) ?? "–"
        let power = snapshot.systemPower.map(Format.wattsCompact) ?? "–"

        var metrics: [MenuBarMetric] = []

        for element in topBarElements {
            switch element {
            case .cpu:
                metrics.append(
                    MenuBarMetric(
                        label: "CPU",
                        value: ready ? Format.percent(snapshot.cpuTotal) : "–",
                        tint: tint(forPercent: ready ? snapshot.cpuTotal : nil)
                    )
                )
            case .gpu:
                metrics.append(
                    MenuBarMetric(
                        label: "GPU",
                        value: ready
                            ? (snapshot.gpu.map { Format.percent($0.utilization) } ?? "–")
                            : "–",
                        tint: tint(forPercent: ready ? snapshot.gpu?.utilization : nil)
                    )
                )
            case .ram:
                metrics.append(
                    MenuBarMetric(
                        label: "RAM",
                        value: ramValue.map(Format.percent) ?? "–",
                        tint: tint(forPressure: snapshot.memoryTotal > 0
                            ? snapshot.memoryPressure
                            : .unknown)
                    )
                )
            case .fan:
                metrics.append(
                    MenuBarMetric(
                        symbolName: "fanblades.fill",
                        value: fan,
                        accessibilityLabel: L10n.string("accessibility.fanSpeed"),
                        group: .thermal
                    )
                )
            case .temperature:
                metrics.append(
                    MenuBarMetric(
                        symbolName: "thermometer.medium",
                        value: cpuTemperature,
                        accessibilityLabel: L10n.string("accessibility.temperature"),
                        group: .thermal
                    )
                )
            case .power:
                metrics.append(
                    MenuBarMetric(
                        symbolName: "bolt.fill",
                        value: power,
                        accessibilityLabel: L10n.string("accessibility.power"),
                        group: .power
                    )
                )
                if let adapter = snapshot.adapterPower, adapter > 0.5 {
                    metrics.append(
                        MenuBarMetric(
                            symbolName: "powerplug.fill",
                            value: Format.wattsCompact(adapter),
                            accessibilityLabel: L10n.string("accessibility.adapterPower"),
                            group: .power
                        )
                    )
                }
            }
        }

        return metrics
    }

    private func tint(forPercent value: Double?) -> MenuBarTint {
        guard highlightMenuBarValues, let value else { return .normal }
        if value >= 90 { return .critical }
        if value >= 70 { return .warning }
        return .normal
    }

    private func tint(forPressure pressure: MemoryPressure) -> MenuBarTint {
        guard highlightMenuBarValues else { return .normal }
        switch pressure {
        case .normal, .unknown:
            return .normal
        case .warning:
            return .warning
        case .critical:
            return .critical
        }
    }

    static func intervalLabel(_ value: Double) -> String {
        let number = value == floor(value)
            ? "\(Int(value))"
            : Format.decimal(value, places: 1)
        return L10n.format("interval.seconds", number)
    }

    private var samplingScope: SamplingScope {
        panelVisible ? .full : .bar(for: Set(topBarElements))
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
        next.batterySessionDuration = drain.sessionDuration
        next.batterySessionStartPercent = drain.sessionStartPercent
        next.batterySessionConsumedPercent = drain.sessionConsumedPercent
        next.batterySessionStartDate = drain.sessionStartDate
        next.batteryDailyConsumedPercent = drain.dailyDischargedPercent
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

        observe(NSWorkspace.willPowerOffNotification) { [weak self] in
            // Flush active battery time before shutdown/logout.
            self?.batteryTracker.persist(at: Date())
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
