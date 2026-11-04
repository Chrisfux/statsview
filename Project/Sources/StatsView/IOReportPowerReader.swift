import Foundation
import CoreFoundation
import Darwin

struct IOReportPowerSample {
    let cpu: Double
    let gpu: Double
    let total: Double
}

final class IOReportPowerReader {
    private typealias CopyChannelsFn = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias CreateSubscriptionFn = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary?, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> UnsafeMutableRawPointer?
    private typealias CreateSamplesFn = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary?, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias GetStringFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias GetIntegerFn = @convention(c) (CFDictionary, Int32) -> Int64

    private let copyChannels: CopyChannelsFn
    private let createSubscription: CreateSubscriptionFn
    private let createSamples: CreateSamplesFn
    private let getGroup: GetStringFn
    private let getName: GetStringFn
    private let getUnit: GetStringFn
    private let getInteger: GetIntegerFn

    private var subscription: UnsafeMutableRawPointer?
    private var channels: CFMutableDictionary?
    private var previousEnergies: [String: Double] = [:]
    private var previousTime: TimeInterval?

    init?() {
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else {
            return nil
        }

        func load<T>(_ name: String, as type: T.Type) -> T? {
            guard let pointer = dlsym(handle, name) else { return nil }
            return unsafeBitCast(pointer, to: T.self)
        }

        guard let copyChannels = load("IOReportCopyChannelsInGroup", as: CopyChannelsFn.self),
              let createSubscription = load("IOReportCreateSubscription", as: CreateSubscriptionFn.self),
              let createSamples = load("IOReportCreateSamples", as: CreateSamplesFn.self),
              let getGroup = load("IOReportChannelGetGroup", as: GetStringFn.self),
              let getName = load("IOReportChannelGetChannelName", as: GetStringFn.self),
              let getUnit = load("IOReportChannelGetUnitLabel", as: GetStringFn.self),
              let getInteger = load("IOReportSimpleGetIntegerValue", as: GetIntegerFn.self) else {
            return nil
        }

        self.copyChannels = copyChannels
        self.createSubscription = createSubscription
        self.createSamples = createSamples
        self.getGroup = getGroup
        self.getName = getName
        self.getUnit = getUnit
        self.getInteger = getInteger

        guard let rawChannels = copyChannels("Energy Model" as CFString, nil, 0, 0, 0)?
            .takeRetainedValue(),
              CFDictionaryGetCount(rawChannels) > 0,
              let mutableChannels = CFDictionaryCreateMutableCopy(
                kCFAllocatorDefault,
                0,
                rawChannels
              ) else {
            return nil
        }

        var subscriptionDictionary: Unmanaged<CFMutableDictionary>?
        guard let subscription = createSubscription(
            nil,
            mutableChannels,
            &subscriptionDictionary,
            0,
            nil
        ) else {
            subscriptionDictionary?.release()
            return nil
        }
        subscriptionDictionary?.release()

        self.channels = mutableChannels
        self.subscription = subscription
    }

    func sample() -> IOReportPowerSample? {
        guard let subscription, let channels,
              let sampleReference = createSamples(subscription, channels, nil) else {
            return nil
        }

        let sample = sampleReference.takeRetainedValue()
        guard let dictionary = sample as? [String: Any],
              let channelList = dictionary["IOReportChannels"] as? NSArray else {
            return nil
        }

        let now = ProcessInfo.processInfo.systemUptime
        var energies: [String: Double] = [:]
        let channelsArray = channelList as CFArray
        let channelCount = CFArrayGetCount(channelsArray)

        for index in 0..<channelCount {
            guard let rawItem = CFArrayGetValueAtIndex(channelsArray, index) else {
                continue
            }
            let item = Unmanaged<CFDictionary>
                .fromOpaque(rawItem)
                .takeUnretainedValue()

            guard let group = getGroup(item)?.takeUnretainedValue() as? String,
                  group == "Energy Model",
                  let name = getName(item)?.takeUnretainedValue() as? String,
                  let unit = getUnit(item)?.takeUnretainedValue() as? String else {
                continue
            }

            let raw = getInteger(item, 0)
            guard let joules = Self.joules(raw: raw, unit: unit), joules >= 0 else {
                continue
            }
            energies[name] = joules
        }

        defer {
            previousEnergies = energies
            previousTime = now
        }

        guard let previousTime, !previousEnergies.isEmpty else {
            return nil
        }

        let elapsed = now - previousTime
        guard elapsed > 0.1, elapsed < 10 else {
            return nil
        }

        var cpu = 0.0
        var gpu = 0.0
        var ane = 0.0
        var ram = 0.0
        var pci = 0.0
        var recognized = false

        for (name, energy) in energies {
            guard let previous = previousEnergies[name], energy >= previous else {
                continue
            }
            let power = (energy - previous) / elapsed

            if name.hasSuffix("CPU Energy") {
                cpu += power
                recognized = true
            } else if name.hasSuffix("GPU Energy") {
                gpu += power
                recognized = true
            } else if name.hasPrefix("ANE") {
                ane += power
                recognized = true
            } else if name.hasPrefix("DRAM") {
                ram += power
                recognized = true
            } else if name.hasPrefix("PCI") && name.hasSuffix("Energy") {
                pci += power
                recognized = true
            }
        }

        guard recognized else { return nil }
        return IOReportPowerSample(cpu: cpu, gpu: gpu, total: cpu + gpu + ane + ram + pci)
    }

    private static func joules(raw: Int64, unit: String) -> Double? {
        let value = Double(raw)
        switch unit {
        case "mJ":
            return value / 1e3
        case "uJ":
            return value / 1e6
        case "nJ":
            return value / 1e9
        case "J":
            return value
        default:
            return nil
        }
    }
}
