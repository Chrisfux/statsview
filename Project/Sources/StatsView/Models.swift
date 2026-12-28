import Foundation

enum TopBarElement: String, CaseIterable, Identifiable, Hashable {
    case cpu
    case gpu
    case ram
    case fan
    case temperature
    case power

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .ram: return "RAM"
        case .fan: return L10n.string("element.fan")
        case .temperature: return L10n.string("element.temperature")
        case .power: return L10n.string("element.power")
        }
    }

    var group: MenuBarMetricGroup {
        switch self {
        case .cpu, .gpu, .ram: return .usage
        case .fan, .temperature: return .thermal
        case .power: return .power
        }
    }

    static let defaultOrder: [TopBarElement] = [
        .cpu, .gpu, .ram, .fan, .temperature, .power
    ]
}

struct CoreLoad: Identifiable {
    let id: Int
    let name: String
    let usage: Double
}

enum MemoryPressure: Equatable {
    case normal
    case warning
    case critical
    case unknown

    var title: String {
        switch self {
        case .normal: return L10n.string("pressure.normal")
        case .warning: return L10n.string("pressure.warning")
        case .critical: return L10n.string("pressure.critical")
        case .unknown: return "–"
        }
    }
}


enum MenuBarMetricGroup: String, CaseIterable, Identifiable, Hashable {
    case usage
    case thermal
    case power

    var id: String { rawValue }

    var title: String {
        switch self {
        case .usage: return L10n.string("group.usage")
        case .thermal: return L10n.string("group.thermal")
        case .power: return L10n.string("group.power")
        }
    }
}

struct MenuBarGroupSection: Identifiable {
    let group: MenuBarMetricGroup
    let elements: [TopBarElement]

    var id: MenuBarMetricGroup { group }
}

enum MenuBarTint: Equatable {
    case normal
    case warning
    case critical
}

struct MenuBarMetric: Equatable {
    let label: String
    let symbolName: String?
    let value: String
    let accessibilityLabel: String
    let group: MenuBarMetricGroup
    let tint: MenuBarTint

    init(
        label: String = "",
        symbolName: String? = nil,
        value: String,
        accessibilityLabel: String? = nil,
        group: MenuBarMetricGroup = .usage,
        tint: MenuBarTint = .normal
    ) {
        self.label = label
        self.symbolName = symbolName
        self.value = value
        self.accessibilityLabel = accessibilityLabel ?? label
        self.group = group
        self.tint = tint
    }
}

struct TemperatureReading: Identifiable {
    let id: String
    let label: String
    let value: Double
}

struct GPUSample {
    let name: String
    let utilization: Double
    let memoryUsed: UInt64?
    let memoryTotal: UInt64?
    let temperature: Double?
    let power: Double?
}

struct SystemSnapshot {
    var cpuTotal: Double = 0
    var cores: [CoreLoad] = []
    var gpu: GPUSample?
    var memoryUsed: UInt64 = 0
    var memoryTotal: UInt64 = 0
    var memoryPressure: MemoryPressure = .unknown
    var load1: Double = 0
    var load5: Double = 0
    var load15: Double = 0
    var cpuName: String = ""
    var cpuBaseClock: String?
    var cpuTemperature: Double?
    var gpuTemperature: Double?
    var systemTemperature: Double?
    var temperatures: [TemperatureReading] = []
    var systemPower: Double?
    var isCharging: Bool = false
    var chargingPower: Double?
    var adapterPower: Double?
    var isExternalPowerConnected: Bool = false
    var batteryPercent: Int?
    var batteryPercentAverage: TimeInterval?
    var batteryPercentLast: TimeInterval?
    var batteryPercentSamples: Int = 0
    var batterySessionDuration: TimeInterval?
    var batterySessionStartPercent: Int?
    var batterySessionConsumedPercent: Int?
    var batterySessionStartDate: Date?
    var batteryDailyConsumedPercent: Int = 0
    var fanPercent: Double?
    var timestamp: Date = .distantPast

    var isReady: Bool { timestamp != .distantPast }

    var memoryFraction: Double {
        guard memoryTotal > 0 else { return 0 }
        return min(max(Double(memoryUsed) / Double(memoryTotal), 0), 1)
    }

    static let empty = SystemSnapshot()
}

enum Format {
    static func percent(_ value: Double) -> String {
        "\(Int(min(max(value, 0), 100).rounded()))%"
    }

    static func decimal(_ value: Double, places: Int = 2) -> String {
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = places
        formatter.maximumFractionDigits = places
        return formatter.string(from: NSNumber(value: value))
            ?? String(format: "%.\(places)f", locale: Locale.current, value)
    }

    static func bytes(_ value: UInt64) -> String {
        let gigabytes = Double(value) / 1_073_741_824
        if gigabytes >= 1 {
            return "\(decimal(gigabytes, places: 1)) GB"
        }
        let megabytes = Double(value) / 1_048_576
        return "\(decimal(megabytes, places: 0)) MB"
    }

    static func temperature(_ value: Double) -> String {
        "\(Int(value.rounded())) °C"
    }

    static func temperatureCompact(_ value: Double) -> String {
        "\(Int(value.rounded()))°C"
    }

    static func watts(_ value: Double) -> String {
        "\(Int(value.rounded())) W"
    }

    static func wattsCompact(_ value: Double) -> String {
        "\(Int(value.rounded()))W"
    }

    static func durationMinutes(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "–" }
        let totalMinutes = Int(seconds / 60)
        if totalMinutes < 1 {
            return L10n.string("duration.lessThanMinute")
        }
        if totalMinutes >= 60 {
            let hours = totalMinutes / 60
            let minutes = totalMinutes % 60
            return minutes > 0
                ? L10n.format("duration.hoursMinutes", hours, minutes)
                : L10n.format("duration.hours", hours)
        }
        return L10n.format("duration.minutes", totalMinutes)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "–" }
        let total = Int(seconds.rounded())
        if total >= 3600 {
            let hours = total / 3600
            let minutes = (total % 3600) / 60
            return minutes > 0
                ? L10n.format("duration.hoursMinutes", hours, minutes)
                : L10n.format("duration.hours", hours)
        }
        if total >= 60 {
            let minutes = total / 60
            let remainingSeconds = total % 60
            return remainingSeconds > 0
                ? L10n.format("duration.minutesSeconds", minutes, remainingSeconds)
                : L10n.format("duration.minutes", minutes)
        }
        return L10n.format("duration.seconds", total)
    }

    static func loadAverage(_ snapshot: SystemSnapshot) -> String {
        "\(decimal(snapshot.load1)) / \(decimal(snapshot.load5)) / \(decimal(snapshot.load15))"
    }
}
