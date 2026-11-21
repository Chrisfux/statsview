import Foundation
import Darwin
import CoreGraphics
import IOKit
import IOKit.graphics

struct SamplingScope {
    var needsCPU: Bool
    var needsGPU: Bool
    var needsMemory: Bool
    var needsLoadAverage: Bool
    var needsCoreLoads: Bool
    var needsDisplayPower: Bool
    var needsDetailedReadings: Bool
    var needsFan: Bool
    var needsBatteryInfo: Bool
    var temperatureScope: SMCTemperatureScope
    var powerScope: SMCPowerScope

    static let full = SamplingScope(
        needsCPU: true,
        needsGPU: true,
        needsMemory: true,
        needsLoadAverage: true,
        needsCoreLoads: true,
        needsDisplayPower: true,
        needsDetailedReadings: true,
        needsFan: true,
        needsBatteryInfo: true,
        temperatureScope: .full,
        powerScope: .full
    )

    static func bar(for elements: Set<TopBarElement>) -> SamplingScope {
        let wantsPower = elements.contains(.power)
        return SamplingScope(
            needsCPU: elements.contains(.cpu),
            needsGPU: elements.contains(.gpu),
            needsMemory: elements.contains(.ram),
            needsLoadAverage: false,
            needsCoreLoads: false,
            needsDisplayPower: false,
            needsDetailedReadings: false,
            needsFan: elements.contains(.fan),
            needsBatteryInfo: wantsPower,
            temperatureScope: elements.contains(.temperature) ? .cpu : .none,
            powerScope: wantsPower ? .system : .none
        )
    }
}

final class SystemSampler {
    private var previousTicks: [[UInt32]] = []
    private var lastActiveGPUID: UInt64?
    private let pageSize: UInt64
    private let cpuName: String
    private let cpuBaseClock: String?
    private let smcReader: SMCReader?
    private let isAppleSilicon: Bool
    private let performanceCoreCount: Int
    private let efficiencyCoreCount: Int
    private var ioPowerReader: IOReportPowerReader?
    private var ioPowerReaderInitialized = false

    init() {
        var size: vm_size_t = 0
        if host_page_size(mach_host_self(), &size) == KERN_SUCCESS {
            self.pageSize = UInt64(size)
        } else {
            self.pageSize = 4096
        }

        let name = Self.stringSysctl("machdep.cpu.brand_string") ?? ""
        let appleSilicon = name.hasPrefix("Apple")
        self.cpuName = name
        self.cpuBaseClock = Self.cpuFrequency()
        self.smcReader = SMCReader(isAppleSilicon: appleSilicon)
        self.isAppleSilicon = appleSilicon
        self.performanceCoreCount = appleSilicon
            ? (Self.intSysctl("hw.perflevel0.logicalcpu") ?? 0)
            : 0
        self.efficiencyCoreCount = appleSilicon
            ? (Self.intSysctl("hw.perflevel1.logicalcpu") ?? 0)
            : 0
        self.ioPowerReader = nil
    }

    private func ioReportReader() -> IOReportPowerReader? {
        if !ioPowerReaderInitialized {
            ioPowerReaderInitialized = true
            if isAppleSilicon {
                ioPowerReader = IOReportPowerReader()
            }
        }
        return ioPowerReader
    }

    func sample(scope: SamplingScope) -> SystemSnapshot {
        var snapshot = SystemSnapshot()
        if scope.needsCPU {
            let cpu = sampleCPU(includeCores: scope.needsCoreLoads)
            snapshot.cpuTotal = cpu.total
            snapshot.cores = cpu.cores
        }

        let gpu = scope.needsGPU ? sampleGPU() : nil
        snapshot.gpu = gpu

        if scope.needsMemory {
            let memory = sampleMemory()
            snapshot.memoryUsed = memory.used
            snapshot.memoryTotal = memory.total
            snapshot.memoryPressure = memory.pressure
        }

        if scope.needsLoadAverage {
            let load = sampleLoad()
            snapshot.load1 = load.0
            snapshot.load5 = load.1
            snapshot.load15 = load.2
        }

        snapshot.cpuName = cpuName
        snapshot.cpuBaseClock = cpuBaseClock

        if scope.needsBatteryInfo {
            let battery = sampleBatteryPower()
            snapshot.isCharging = battery.isCharging
            snapshot.chargingPower = battery.chargingWatts
            snapshot.adapterPower = battery.adapterWatts
        }
        snapshot.fanPercent = scope.needsFan ? smcReader?.sampleFanPercent() : nil

        let temperatures = smcReader?.sampleTemperatures(scope: scope.temperatureScope) ?? .empty
        snapshot.cpuTemperature = temperatures.cpu
        snapshot.gpuTemperature = gpu?.temperature ?? temperatures.gpu
        snapshot.systemTemperature = temperatures.system
        snapshot.temperatures = scope.needsDetailedReadings
            ? temperatureReadings(temperatures, driverGPUTemperature: gpu?.temperature)
            : []

        let smcPower = smcReader?.samplePower(scope: scope.powerScope) ?? .empty
        let ioPower = scope.needsDetailedReadings ? ioReportReader()?.sample() : nil

        snapshot.systemPower = smcPower.system ?? ioPower?.total
        snapshot.cpuPower = firstPositive([ioPower?.cpu, smcPower.cpu])
            ?? ioPower?.cpu
            ?? smcPower.cpu
        snapshot.gpuPower = firstPositive([gpu?.power, ioPower?.gpu, smcPower.gpu])
            ?? gpu?.power
            ?? ioPower?.gpu
            ?? smcPower.gpu

        if scope.needsDisplayPower {
            if let display = smcPower.display {
                snapshot.displayPower = display
                snapshot.displayPowerEstimated = false
            } else if let estimated = estimatedDisplayPower() {
                snapshot.displayPower = estimated
                snapshot.displayPowerEstimated = true
            }
        }

        snapshot.powerReadings = scope.needsDetailedReadings
            ? powerReadings(for: snapshot)
            : []
        snapshot.timestamp = Date()
        return snapshot
    }

    private func coreName(for index: Int, totalCores: Int) -> String {
        guard efficiencyCoreCount + performanceCoreCount == totalCores,
              efficiencyCoreCount + performanceCoreCount > 0 else {
            return "K\(index + 1)"
        }

        // host_processor_info reports E-cores first, then P-cores.
        if index < efficiencyCoreCount {
            return "E\(index + 1)"
        }
        return "P\(index - efficiencyCoreCount + 1)"
    }

    private func firstPositive(_ values: [Double?]) -> Double? {
        for value in values {
            if let value, value > 0 {
                return value
            }
        }
        return nil
    }

    private func differs(_ value: Double?, from other: Double?) -> Bool {
        guard let value else { return false }
        guard let other else { return true }
        return abs(value - other) >= 0.6
    }

    private func temperatureReadings(
        _ temperatures: SMCTemperatureSample,
        driverGPUTemperature: Double?
    ) -> [TemperatureReading] {
        var readings: [TemperatureReading] = []

        func add(_ id: String, _ label: String, _ value: Double?) {
            guard let value, readings.count < 10 else { return }
            readings.append(TemperatureReading(id: id, label: label, value: value))
        }

        add("cpu", "CPU", temperatures.cpu)
        if differs(temperatures.cpuMax, from: temperatures.cpu) {
            add("cpu-max", "CPU max", temperatures.cpuMax)
        }
        if differs(temperatures.cpuDie, from: temperatures.cpu),
           differs(temperatures.cpuDie, from: temperatures.cpuMax) {
            add("cpu-die", "CPU Die", temperatures.cpuDie)
        }

        let gpu = driverGPUTemperature ?? temperatures.gpu
        add("gpu", "GPU", gpu)
        if differs(temperatures.gpuDie, from: gpu) {
            add("gpu-die", "GPU Die", temperatures.gpuDie)
        }
        if differs(temperatures.gpuHotspot, from: gpu),
           differs(temperatures.gpuHotspot, from: temperatures.gpuDie) {
            add("gpu-hotspot", "GPU Hotspot", temperatures.gpuHotspot)
        }

        add("system", "System", temperatures.system)
        if differs(temperatures.ambient, from: temperatures.system) {
            add("ambient", "Umgebung", temperatures.ambient)
        }
        add("battery", "Akku", temperatures.battery)
        if differs(temperatures.heatsink, from: temperatures.system) {
            add("heatsink", "Kühlkörper", temperatures.heatsink)
        }

        return readings
    }

    private func powerReadings(for snapshot: SystemSnapshot) -> [PowerReading] {
        var readings: [PowerReading] = []
        if let cpu = snapshot.cpuPower {
            readings.append(PowerReading(id: "cpu", label: "CPU", value: cpu, estimated: false))
        }
        if let gpu = snapshot.gpuPower {
            readings.append(PowerReading(id: "gpu", label: "GPU", value: gpu, estimated: false))
        }
        if let display = snapshot.displayPower {
            readings.append(
                PowerReading(
                    id: "display",
                    label: "Bildschirm",
                    value: display,
                    estimated: snapshot.displayPowerEstimated
                )
            )
        }
        if let system = snapshot.systemPower {
            readings.append(PowerReading(id: "system", label: "System", value: system, estimated: false))
        }
        if let charging = snapshot.chargingPower {
            readings.append(PowerReading(id: "charging", label: "Laden", value: charging, estimated: false))
        }
        return readings
    }

    private func sampleBatteryPower() -> (
        isCharging: Bool,
        chargingWatts: Double?,
        adapterWatts: Double?
    ) {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSmartBattery")
        )
        guard service != 0 else { return (false, nil, nil) }
        defer { IOObjectRelease(service) }

        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(
                service,
                key as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue()
        }

        func number(_ key: String) -> NSNumber? {
            property(key) as? NSNumber
        }

        let externalConnected = number("ExternalConnected")?.boolValue ?? false
        guard externalConnected else {
            return (false, nil, nil)
        }

        let telemetry = property("PowerTelemetryData") as? [String: Any]
        func telemetryNumber(_ key: String) -> NSNumber? {
            telemetry?[key] as? NSNumber
        }

        let adapterWatts: Double?
        if let milliwatts = telemetryNumber("SystemPowerIn")?.doubleValue {
            adapterWatts = milliwatts / 1_000.0
        } else if let microvolts = telemetryNumber("SystemVoltageIn")?.doubleValue,
                  let milliamps = telemetryNumber("SystemCurrentIn")?.doubleValue {
            adapterWatts = microvolts * milliamps / 1_000_000.0
        } else {
            adapterWatts = nil
        }

        let isCharging = number("IsCharging")?.boolValue ?? false
        guard isCharging else {
            return (false, nil, adapterWatts)
        }

        guard let voltage = number("Voltage")?.doubleValue,
              voltage > 0,
              let current = number("InstantAmperage")?.doubleValue
                ?? number("Amperage")?.doubleValue else {
            return (true, nil, adapterWatts)
        }

        let watts = abs(current) * voltage / 1_000_000.0
        return (true, watts > 0.05 ? watts : nil, adapterWatts)
    }

    private func estimatedDisplayPower() -> Double? {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return nil
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displays, &displayCount) == .success else {
            return nil
        }
        guard displays.contains(where: { CGDisplayIsBuiltin($0) != 0 }) else {
            return nil
        }

        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleBacklightDisplay")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var brightness: Float = 0
        guard IODisplayGetFloatParameter(
            service,
            0,
            kIODisplayBrightnessKey as CFString,
            &brightness
        ) == KERN_SUCCESS else {
            return nil
        }

        let normalized = min(max(Double(brightness), 0), 1)
        return 2.0 + 6.5 * normalized
    }

    private func sampleCPU(includeCores: Bool) -> (total: Double, cores: [CoreLoad]) {
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0
        var cpuCount: natural_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfo,
            &cpuInfoCount
        )

        guard result == KERN_SUCCESS, let info = cpuInfo else {
            return (0, [])
        }

        defer {
            let size = vm_size_t(cpuInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let coreCount = Int(cpuCount)
        let stateCount = 4
        var current: [[UInt32]] = []
        current.reserveCapacity(coreCount)

        for core in 0..<coreCount {
            var ticks = [UInt32](repeating: 0, count: stateCount)
            for state in 0..<stateCount {
                ticks[state] = UInt32(bitPattern: info[core * stateCount + state])
            }
            current.append(ticks)
        }

        guard previousTicks.count == coreCount else {
            previousTicks = current
            let cores = includeCores
                ? (0..<coreCount).map {
                    CoreLoad(
                        id: $0,
                        name: coreName(for: $0, totalCores: coreCount),
                        usage: 0
                    )
                }
                : []
            return (0, cores)
        }

        var cores: [CoreLoad] = []
        if includeCores {
            cores.reserveCapacity(coreCount)
        }
        var totalBusy = 0.0
        var totalTicks = 0.0

        for core in 0..<coreCount {
            var busy = 0.0
            var all = 0.0
            for state in 0..<stateCount {
                let delta = current[core][state] &- previousTicks[core][state]
                all += Double(delta)
                if state != 2 {
                    busy += Double(delta)
                }
            }
            if includeCores {
                let usage = all > 0 ? min(100, max(0, busy / all * 100)) : 0
                cores.append(
                    CoreLoad(
                        id: core,
                        name: coreName(for: core, totalCores: coreCount),
                        usage: usage
                    )
                )
            }
            totalBusy += busy
            totalTicks += all
        }

        previousTicks = current
        let total = totalTicks > 0 ? min(100, max(0, totalBusy / totalTicks * 100)) : 0
        return (total, cores)
    }

    private func sampleMemory() -> (used: UInt64, total: UInt64, pressure: MemoryPressure) {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return (0, total, .unknown)
        }

        let internalPages = UInt64(stats.internal_page_count)
        let purgeablePages = UInt64(stats.purgeable_count)
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        let wiredPages = UInt64(stats.wire_count)
        let compressedPages = UInt64(stats.compressor_page_count)
        let used = min((appPages + wiredPages + compressedPages) * pageSize, total)
        return (used, total, Self.memoryPressure())
    }

    private static func memoryPressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(
            "kern.memorystatus_vm_pressure_level",
            &level,
            &size,
            nil,
            0
        ) == 0 else {
            return .unknown
        }

        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return level >= 4 ? .critical : (level >= 2 ? .warning : .normal)
        }
    }

    private func sampleLoad() -> (Double, Double, Double) {
        var values = [Double](repeating: 0, count: 3)
        let count = values.withUnsafeMutableBufferPointer { buffer in
            getloadavg(buffer.baseAddress, 3)
        }
        guard count == 3 else { return (0, 0, 0) }
        return (values[0], values[1], values[2])
    }

    private typealias DisplayServicePortFn = @convention(c) (UInt32) -> io_service_t

    private static let displayServicePort: DisplayServicePortFn? = {
        guard let handle = dlopen(
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
            RTLD_NOW
        ), let symbol = dlsym(handle, "CGDisplayIOServicePort") else {
            return nil
        }
        return unsafeBitCast(symbol, to: DisplayServicePortFn.self)
    }()

    private struct DisplayGPU {
        let model: String
        let isMain: Bool
    }

    private struct RawGPU {
        let id: UInt64
        let sample: GPUSample
    }

    private static func normalizedGPUName(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "(r)", with: "")
            .replacingOccurrences(of: "(tm)", with: "")
            .filter { $0.isLetter || $0.isNumber }
    }

    private func parentModel(of entry: io_registry_entry_t) -> String? {
        var current = entry
        var ownsCurrent = false
        defer {
            if ownsCurrent {
                IOObjectRelease(current)
            }
        }

        for _ in 0..<8 {
            if let value = IORegistryEntryCreateCFProperty(
                current,
                "model" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() {
                if let data = value as? Data,
                   let text = String(data: data, encoding: .utf8) {
                    return text.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                }
                if let text = value as? String {
                    return text
                }
            }

            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(
                current,
                kIOServicePlane,
                &parent
            ) == KERN_SUCCESS else {
                break
            }
            if ownsCurrent {
                IOObjectRelease(current)
            }
            current = parent
            ownsCurrent = true
        }

        return nil
    }

    private func activeDisplayGPUModels() -> [DisplayGPU] {
        guard let displayServicePort = Self.displayServicePort else { return [] }

        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return []
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return []
        }

        var result: [DisplayGPU] = []
        for display in displays {
            let service = displayServicePort(display)
            guard service != 0 else { continue }
            defer { IOObjectRelease(service) }
            guard let model = parentModel(of: service) else { continue }
            result.append(
                DisplayGPU(
                    model: Self.normalizedGPUName(model),
                    isMain: CGDisplayIsMain(display) != 0
                )
            )
        }
        return result
    }

    private func sampleGPU() -> GPUSample? {
        guard let match = IOServiceMatching("IOAccelerator") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var gpus: [RawGPU] = []
        var seen = Set<UInt64>()

        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }

            var registryID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(entry, &registryID)
            if seen.contains(registryID) { continue }
            seen.insert(registryID)

            guard let statistics = IORegistryEntryCreateCFProperty(
                entry,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            let info = acceleratorInfo(entry: entry)
            let utilization = gpuUtilization(statistics)
            let memory = gpuMemory(statistics, vramTotal: info.vramTotal)

            let sample = GPUSample(
                name: info.name,
                utilization: utilization,
                memoryUsed: memory.used,
                memoryTotal: memory.total,
                temperature: number(statistics, "Temperature(C)"),
                power: number(statistics, "Total Power(W)")
            )
            gpus.append(RawGPU(id: registryID, sample: sample))
        }

        guard !gpus.isEmpty else { return nil }

        var chosen: RawGPU?

        let displayGPUs = activeDisplayGPUModels()
        if !displayGPUs.isEmpty {
            let counts = Dictionary(grouping: displayGPUs, by: \.model)
                .mapValues(\.count)
            let maxCount = counts.values.max() ?? 0
            let topModels = Set(
                counts.filter { $0.value == maxCount }.map(\.key)
            )

            let matched = gpus.filter {
                topModels.contains(Self.normalizedGPUName($0.sample.name))
            }

            if matched.count == 1 {
                chosen = matched[0]
            } else if !matched.isEmpty {
                if let busiest = matched.max(by: {
                    $0.sample.utilization < $1.sample.utilization
                }), busiest.sample.utilization > 0 {
                    chosen = busiest
                } else if let mainModel = displayGPUs.first(where: \.isMain)?.model,
                          let mainGPU = matched.first(where: {
                              Self.normalizedGPUName($0.sample.name) == mainModel
                          }) {
                    chosen = mainGPU
                } else {
                    chosen = matched.first
                }
            }
        }

        if chosen == nil {
            if let busiest = gpus.max(by: {
                $0.sample.utilization < $1.sample.utilization
            }), busiest.sample.utilization >= 1 {
                chosen = busiest
            } else if let lastID = lastActiveGPUID,
                      let last = gpus.first(where: { $0.id == lastID }) {
                chosen = last
            } else if let integrated = gpus.first(where: {
                let name = $0.sample.name.lowercased()
                return name.contains("intel") || name.contains("apple")
            }) {
                chosen = integrated
            } else {
                chosen = gpus.first
            }
        }

        guard let chosen else { return nil }
        if chosen.sample.utilization >= 1 {
            lastActiveGPUID = chosen.id
        }
        return chosen.sample
    }

    private func gpuUtilization(_ statistics: [String: Any]) -> Double {
        let device = number(statistics, "Device Utilization %")
        let activity = number(statistics, "GPU Activity(%)")
        let pstate = number(statistics, "Device Utilization % at cur p-state")

        let primary = [device, activity, pstate]
            .compactMap { $0 }
            .filter { $0 > 0 }
            .max()

        if let primary {
            return min(max(primary, 0), 100)
        }

        let unitValues = statistics.keys
            .filter { $0.hasPrefix("Device Unit ") && $0.hasSuffix("Utilization %") }
            .compactMap { number(statistics, $0) }

        let fallback = [device ?? 0, activity ?? 0, pstate ?? 0, unitValues.max() ?? 0].max() ?? 0
        return min(max(fallback, 0), 100)
    }

    private func gpuMemory(_ statistics: [String: Any], vramTotal: UInt64?) -> (used: UInt64?, total: UInt64?) {
        let vidMemory = uint64(statistics, "inUseVidMemoryBytes")
            ?? uint64(statistics, "In use video memory")
        if let vidMemory, vidMemory > 0 {
            return (vidMemory, vramTotal)
        }

        let sysMemory = uint64(statistics, "inUseSysMemoryBytes")
            ?? uint64(statistics, "In use system memory")
        if let sysMemory, sysMemory > 0 {
            return (sysMemory, nil)
        }
        return (nil, nil)
    }

    private struct AcceleratorInfo {
        let name: String
        let vramTotal: UInt64?
    }

    private func acceleratorInfo(entry: io_registry_entry_t) -> AcceleratorInfo {
        var name: String?
        var vramTotal: UInt64?

        var parent: io_registry_entry_t = 0
        if IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS {
            defer { IOObjectRelease(parent) }

            if let value = IORegistryEntryCreateCFProperty(
                parent,
                "model" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() {
                if let data = value as? Data,
                   let text = String(data: data, encoding: .utf8) {
                    name = text.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                } else if let text = value as? String {
                    name = text
                }
            }

            if let totalMB = IORegistryEntryCreateCFProperty(
                parent,
                "VRAM,totalMB" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? NSNumber,
               totalMB.uint64Value > 0 {
                vramTotal = totalMB.uint64Value * 1024 * 1024
            }
        }

        if name == nil || name?.contains("Accelerator") == true {
            var buffer = [CChar](repeating: 0, count: 128)
            _ = buffer.withUnsafeMutableBufferPointer { pointer in
                IOObjectGetClass(entry, pointer.baseAddress)
            }
            let className = String(cString: buffer)
            if cpuName.hasPrefix("Apple") {
                name = cpuName
            } else {
                name = className
            }
        }

        return AcceleratorInfo(name: name ?? "GPU", vramTotal: vramTotal)
    }

    private func number(_ dictionary: [String: Any], _ key: String) -> Double? {
        (dictionary[key] as? NSNumber)?.doubleValue
    }

    private func uint64(_ dictionary: [String: Any], _ key: String) -> UInt64? {
        (dictionary[key] as? NSNumber)?.uint64Value
    }

    private static func cpuFrequency() -> String? {
        for key in ["hw.cpufrequency", "hw.cpufrequency_max"] {
            if let value = uint64Sysctl(key), value > 0 {
                let gigahertz = Double(value) / 1_000_000_000
                return "\(Format.decimal(gigahertz)) GHz"
            }
        }
        return nil
    }

    private static func uint64Sysctl(_ key: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(key, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    private static func intSysctl(_ key: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(key, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func stringSysctl(_ key: String) -> String? {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(key, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}
