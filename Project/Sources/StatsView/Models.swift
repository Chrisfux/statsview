import Foundation

enum DetailLevel: Int, CaseIterable, Identifiable {
    case minimal = 0
    case standard = 1
    case detailed = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .minimal: return "Minimal"
        case .standard: return "Standard"
        case .detailed: return "Detailliert"
        }
    }

    var shortTitle: String {
        switch self {
        case .minimal: return "Minimal"
        case .standard: return "Standard"
        case .detailed: return "Detail"
        }
    }

    var summary: String {
        switch self {
        case .minimal: return "Nur die Gesamtauslastung"
        case .standard: return "CPU, GPU und Arbeitsspeicher"
        case .detailed: return "Kerne, Takt, Last und Speicher"
        }
    }
}

struct CoreLoad: Identifiable {
    let id: Int
    let usage: Double
}

enum MemoryPressure: Equatable {
    case normal
    case warning
    case critical
    case unknown

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Warnung"
        case .critical: return "Kritisch"
        case .unknown: return "–"
        }
    }
}


enum MenuBarMetricGroup: Equatable {
    case usage
    case thermal
    case power
}

struct MenuBarMetric: Equatable {
    let label: String
    let symbolName: String?
    let value: String
    let accessibilityLabel: String
    let group: MenuBarMetricGroup

    init(
        label: String = "",
        symbolName: String? = nil,
        value: String,
        accessibilityLabel: String? = nil,
        group: MenuBarMetricGroup = .usage
    ) {
        self.label = label
        self.symbolName = symbolName
        self.value = value
        self.accessibilityLabel = accessibilityLabel ?? label
        self.group = group
    }
}

struct TemperatureReading: Identifiable {
    let id: String
    let label: String
    let value: Double
}

struct PowerReading: Identifiable {
    let id: String
    let label: String
    let value: Double
    let estimated: Bool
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
    var cpuPower: Double?
    var gpuPower: Double?
    var displayPower: Double?
    var displayPowerEstimated: Bool = false
    var powerReadings: [PowerReading] = []
    var isCharging: Bool = false
    var chargingPower: Double?
    var adapterPower: Double?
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
        let text = String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), value)
        return text.replacingOccurrences(of: ".", with: ",")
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

    static func loadAverage(_ snapshot: SystemSnapshot) -> String {
        "\(decimal(snapshot.load1)) / \(decimal(snapshot.load5)) / \(decimal(snapshot.load15))"
    }
}
