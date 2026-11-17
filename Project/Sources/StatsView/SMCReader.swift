import Foundation
import IOKit

struct SMCTemperatureSample {
    var cpu: Double?
    var cpuMax: Double?
    var cpuDie: Double?
    var gpu: Double?
    var gpuDie: Double?
    var gpuHotspot: Double?
    var system: Double?
    var ambient: Double?
    var battery: Double?
    var heatsink: Double?

    static let empty = SMCTemperatureSample()
}

struct SMCPowerSample {
    var cpu: Double?
    var gpu: Double?
    var system: Double?
    var display: Double?

    static let empty = SMCPowerSample()
}

enum SMCTemperatureScope {
    case none
    case cpu
    case system
    case full
}

enum SMCPowerScope {
    case none
    case system
    case full
}

final class SMCReader {
    private typealias SMCBytes = (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    )

    private struct SMCVersion {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct SMCLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct SMCKeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
        var padding: (UInt8, UInt8, UInt8) = (0, 0, 0)
    }

    private struct SMCKeyData {
        var key: UInt32 = 0
        var vers = SMCVersion()
        var pLimitData = SMCLimitData()
        var keyInfo = SMCKeyInfo()
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: SMCBytes = (
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0
        )
    }

    private enum Role {
        case cpuProximity
        case cpuCore
        case cpuDie
        case gpu
        case gpuDie
        case gpuHotspot
        case system
        case ambient
        case battery
        case heatsink
        case other
    }

    private enum PowerRole {
        case system
        case cpu
        case gpu
        case display
    }

    private struct Sensor {
        let key: UInt32
        let name: String
        let type: String
        let size: UInt32
        let role: Role
    }

    private struct PowerSensor {
        let key: UInt32
        let name: String
        let type: String
        let size: UInt32
        let role: PowerRole
    }

    private let isAppleSilicon: Bool
    private var connection: io_connect_t = 0
    private var isOpen = false
    private var sensors: [Sensor] = []
    private var powerSensors: [PowerSensor] = []

    private static let gpuTfKeys: Set<String> = [
        "Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A"
    ]

    init?(isAppleSilicon: Bool) {
        self.isAppleSilicon = isAppleSilicon

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("AppleSMC"),
            &iterator
        ) == KERN_SUCCESS else {
            return nil
        }

        let service = IOIteratorNext(iterator)
        IOObjectRelease(iterator)
        guard service != 0 else { return nil }

        let result = IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
        guard result == KERN_SUCCESS else { return nil }

        isOpen = true
        discoverSensors()

        if sensors.isEmpty {
            IOServiceClose(connection)
            isOpen = false
            return nil
        }
    }

    deinit {
        if isOpen {
            IOServiceClose(connection)
        }
    }

    func sampleTemperatures(scope: SMCTemperatureScope = .full) -> SMCTemperatureSample {
        guard isOpen, scope != .none else { return .empty }

        var values: [String: Double] = [:]
        values.reserveCapacity(sensors.count)

        for sensor in sensors {
            guard shouldRead(sensor, scope: scope) else { continue }
            if let value = readValue(sensor), value >= 5, value <= 130 {
                values[sensor.name] = value
            }
        }

        guard !values.isEmpty else { return .empty }

        let cpuCores = sensors
            .filter { $0.role == .cpuCore }
            .compactMap { values[$0.name] }
        let cpuGroup = sensors
            .filter { $0.role == .cpuCore || $0.role == .cpuDie || $0.role == .cpuProximity }
            .compactMap { values[$0.name] }

        let cpuProximity = values["TC0P"]
        let cpuDie = values["TC0E"]
            ?? values["TC0D"]
            ?? values["TC0F"]
            ?? values["TCAD"]
            ?? values["TCAC"]
            ?? values["TCBC"]
        let cpu = cpuProximity ?? cpuCores.max() ?? cpuGroup.max()
        let ambient = values["TA0V"]
            ?? values["TA0P"]
            ?? values["Ta0P"]
            ?? values["Ta1P"]
            ?? values["TaLP"]
            ?? values["TaRF"]
        let board = values["Tm0P"]
            ?? values["TM0P"]
            ?? values["TPCD"]
            ?? values["TN0P"]

        switch scope {
        case .none:
            return .empty
        case .cpu:
            return SMCTemperatureSample(
                cpu: cpu,
                cpuMax: cpuCores.max(),
                cpuDie: cpuDie
            )

        case .system:
            let system = board ?? cpu ?? ambient
            return SMCTemperatureSample(
                cpu: cpu,
                system: system,
                ambient: ambient
            )

        case .full:
            let gpuGroup = sensors
                .filter { $0.role == .gpu || $0.role == .gpuDie || $0.role == .gpuHotspot }
                .compactMap { values[$0.name] }
            let heatsinkGroup = sensors
                .filter { $0.role == .heatsink }
                .compactMap { values[$0.name] }

            let gpuSMC = gpuGroup.max()
            let gpuDie = values["TGDD"] ?? values["TG0D"] ?? values["TCGC"]
            let gpuHotspot = values["TGDF"]
            let system = board ?? maxOptional(cpu, gpuSMC)
            let battery = values["TB0T"] ?? values["TB1T"] ?? values["TB2T"]

            return SMCTemperatureSample(
                cpu: cpu,
                cpuMax: cpuCores.max(),
                cpuDie: cpuDie,
                gpu: gpuSMC,
                gpuDie: gpuDie,
                gpuHotspot: gpuHotspot,
                system: system,
                ambient: ambient,
                battery: battery,
                heatsink: heatsinkGroup.max()
            )
        }
    }

    private func shouldRead(_ sensor: Sensor, scope: SMCTemperatureScope) -> Bool {
        switch scope {
        case .none:
            return false
        case .cpu:
            return sensor.role == .cpuProximity
                || sensor.role == .cpuCore
                || sensor.role == .cpuDie
        case .system:
            return sensor.role == .cpuProximity
                || sensor.role == .cpuCore
                || sensor.role == .cpuDie
                || sensor.role == .system
                || sensor.role == .ambient
        case .full:
            return true
        }
    }

    func sampleFanPercent() -> Double? {
        guard isOpen else { return nil }
        guard let actual = readRawValue(key: "F0Ac"),
              let maximum = readRawValue(key: "F0Mx"),
              maximum > 0 else {
            return nil
        }
        return min(max(actual / maximum * 100, 0), 100)
    }

    func samplePower(scope: SMCPowerScope = .full) -> SMCPowerSample {
        guard isOpen, scope != .none else { return .empty }

        var values: [String: Double] = [:]
        values.reserveCapacity(powerSensors.count)

        for sensor in powerSensors {
            if scope == .system,
               sensor.name != "PSTR",
               sensor.name != "PDTR" {
                continue
            }
            if let value = readValue(
                key: sensor.key,
                type: sensor.type,
                size: sensor.size
            ), value.isFinite, value >= 0, value <= 500 {
                values[sensor.name] = value
            }
        }

        guard !values.isEmpty else { return .empty }

        func first(_ keys: [String]) -> Double? {
            for key in keys {
                if let value = values[key], value > 0 {
                    return value
                }
            }
            return nil
        }

        func maximum(_ keys: [String]) -> Double? {
            keys.compactMap { values[$0] }.max()
        }

        let system = first(["PSTR", "PDTR"])
        guard scope == .full else {
            return SMCPowerSample(system: system)
        }

        let cpu = first(["PC0C", "PCPC", "PCPT", "PCTR", "PCAM", "PC0R", "PCPR"])
        let gpu = maximum(["PCPG", "PCGC", "PCGM", "PG0R", "PGTR", "PG0T", "PG1R"])
        let display = first(["PBLC", "PLDC", "PZBL", "PDBR", "PBwo"])

        return SMCPowerSample(cpu: cpu, gpu: gpu, system: system, display: display)
    }

    private func discoverSensors() {
        guard let countValue = readRawValue(key: "#KEY"), countValue > 0 else { return }
        let count = min(Int(countValue), 4000)

        for index in 0..<count {
            var input = SMCKeyData()
            var output = SMCKeyData()
            input.data8 = 8
            input.data32 = UInt32(index)

            guard call(input: &input, output: &output) == KERN_SUCCESS,
                  output.result == 0 else {
                continue
            }

            let name = Self.fourCCString(output.key)
            guard let info = readKeyInfo(output.key) else { continue }

            if name.hasPrefix("T") {
                guard Self.isTemperatureType(info.type) else { continue }
                let role = classify(name)
                guard Self.isRelevantTemperature(name, role: role) else { continue }
                sensors.append(
                    Sensor(
                        key: output.key,
                        name: name,
                        type: info.type,
                        size: info.size,
                        role: role
                    )
                )
            } else if name.hasPrefix("P") {
                guard Self.isPowerType(info.type),
                      let role = Self.classifyPower(name) else {
                    continue
                }
                powerSensors.append(
                    PowerSensor(
                        key: output.key,
                        name: name,
                        type: info.type,
                        size: info.size,
                        role: role
                    )
                )
            }
        }
    }

    private func readRawValue(key: String) -> Double? {
        let code = Self.fourCC(key)
        guard let info = readKeyInfo(code) else { return nil }
        let sensor = Sensor(key: code, name: key, type: info.type, size: info.size, role: .other)
        return readValue(sensor)
    }

    private func readKeyInfo(_ key: UInt32) -> (size: UInt32, type: String)? {
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = key
        input.data8 = 9

        guard call(input: &input, output: &output) == KERN_SUCCESS,
              output.result == 0,
              output.keyInfo.dataSize > 0 else {
            return nil
        }

        return (output.keyInfo.dataSize, Self.fourCCString(output.keyInfo.dataType))
    }

    private func readValue(_ sensor: Sensor) -> Double? {
        readValue(key: sensor.key, type: sensor.type, size: sensor.size)
    }

    private func readValue(key: UInt32, type: String, size: UInt32) -> Double? {
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = key
        input.keyInfo.dataSize = size
        input.data8 = 5

        guard call(input: &input, output: &output) == KERN_SUCCESS,
              output.result == 0 else {
            return nil
        }

        return Self.decode(type: type, bytes: Self.byteArray(output.bytes))
    }

    private func call(input: inout SMCKeyData, output: inout SMCKeyData) -> kern_return_t {
        var outputSize = MemoryLayout<SMCKeyData>.size
        return withUnsafePointer(to: &input) { inputPointer in
            withUnsafeMutablePointer(to: &output) { outputPointer in
                IOConnectCallStructMethod(
                    connection,
                    2,
                    inputPointer,
                    MemoryLayout<SMCKeyData>.size,
                    outputPointer,
                    &outputSize
                )
            }
        }
    }

    private func classify(_ name: String) -> Role {
        if name == "TC0P" { return .cpuProximity }
        if name == "TCGC" { return .gpu }
        if name == "TGDD" || name == "TG0D" { return .gpuDie }
        if name == "TGDF" { return .gpuHotspot }

        if name.hasPrefix("TG") || name.hasPrefix("Tg") {
            return .gpu
        }

        if Self.gpuTfKeys.contains(name) {
            return .gpu
        }

        if name.hasPrefix("TC") {
            if name.range(of: "^TC[0-9]C$", options: .regularExpression) != nil {
                return .cpuCore
            }
            if ["TC0D", "TC0E", "TC0F", "TCAD", "TCAC", "TCBC"].contains(name) {
                return .cpuDie
            }
            return .cpuProximity
        }

        if isAppleSilicon {
            if name.hasPrefix("Tp") || name.hasPrefix("Te") || name.hasPrefix("Tf") {
                return .cpuCore
            }
        } else if name == "Tp0P" {
            return .system
        }

        if name.hasPrefix("TB") { return .battery }
        if name.hasPrefix("Th") { return .heatsink }
        if name.hasPrefix("TA") || name.hasPrefix("Ta") { return .ambient }
        if name.hasPrefix("Tm") || name.hasPrefix("TM")
            || name.hasPrefix("TP") || name.hasPrefix("TN")
            || name.hasPrefix("TW") || name.hasPrefix("TL")
            || name.hasPrefix("TH") || name.hasPrefix("Ts")
            || name.hasPrefix("TT") {
            return .system
        }

        return .other
    }

    private static func classifyPower(_ name: String) -> PowerRole? {
        switch name {
        case "PSTR", "PDTR":
            return .system
        case "PC0C", "PCPC", "PCPT", "PCTR", "PCAM", "PC0R", "PCPR":
            return .cpu
        case "PG0R", "PG1R", "PGTR", "PG0T", "PCPG", "PCGC", "PCGM":
            return .gpu
        case "PBLC", "PLDC", "PZBL", "PDBR", "PBwo":
            return .display
        default:
            return nil
        }
    }

    private static func isRelevantTemperature(_ name: String, role: Role) -> Bool {
        switch role {
        case .cpuProximity, .cpuCore, .cpuDie,
             .gpu, .gpuDie, .gpuHotspot,
             .ambient, .battery, .heatsink:
            return true
        case .system:
            return ["Tm0P", "TM0P", "TPCD", "TN0P"].contains(name)
        case .other:
            return false
        }
    }

    private static func isTemperatureType(_ type: String) -> Bool {
        valueTypes.contains(type)
    }

    private static func isPowerType(_ type: String) -> Bool {
        valueTypes.contains(type)
    }

    private static let valueTypes: Set<String> = [
        "sp78", "sp87", "sp96", "spb4", "spf0",
        "sp5a", "sp69", "spa5", "sp4b", "sp3c", "sp1e",
        "flt ", "ui8 ", "ui16", "ui32", "fpe2"
    ]

    private static func decode(type: String, bytes: [UInt8]) -> Double? {
        guard bytes.count >= 2 else { return nil }
        let raw = UInt16(bytes[0]) << 8 | UInt16(bytes[1])

        switch type {
        case "sp78":
            return Double(raw) / 256.0
        case "sp87":
            return Double(raw) / 128.0
        case "sp96":
            return Double(raw) / 64.0
        case "spb4":
            return Double(raw) / 16.0
        case "spf0":
            return Double(raw)
        case "sp5a":
            return Double(raw) / 1024.0
        case "sp69":
            return Double(raw) / 512.0
        case "spa5":
            return Double(raw) / 32.0
        case "sp4b":
            return Double(raw) / 2048.0
        case "sp3c":
            return Double(raw) / 4096.0
        case "sp1e":
            return Double(raw) / 16384.0
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
            let value = Float(bitPattern: bits)
            return value.isFinite ? Double(value) : nil
        case "ui8 ":
            return Double(bytes[0])
        case "ui16":
            return Double(raw)
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            return Double(
                UInt32(bytes[0]) << 24
                    | UInt32(bytes[1]) << 16
                    | UInt32(bytes[2]) << 8
                    | UInt32(bytes[3])
            )
        case "fpe2":
            return Double((Int(bytes[0]) << 6) + (Int(bytes[1]) >> 2))
        default:
            return nil
        }
    }

    private static func fourCC(_ string: String) -> UInt32 {
        var value: UInt32 = 0
        for byte in string.utf8.prefix(4) {
            value = (value << 8) | UInt32(byte)
        }
        return value
    }

    private static func fourCCString(_ value: UInt32) -> String {
        let bytes = [
            UInt8((value >> 24) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8(value & 0xff)
        ]
        return String(bytes: bytes, encoding: .utf8) ?? "????"
    }

    private static func byteArray(_ tuple: SMCBytes) -> [UInt8] {
        var copy = tuple
        return withUnsafeBytes(of: &copy) { Array($0) }
    }

    private func maxOptional(_ first: Double?, _ second: Double?) -> Double? {
        switch (first, second) {
        case let (first?, second?): return max(first, second)
        case let (first?, nil): return first
        case let (nil, second?): return second
        case (nil, nil): return nil
        }
    }
}
