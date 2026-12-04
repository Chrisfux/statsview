import AppKit

if CommandLine.arguments.contains("--dump") {
    let sampler = SystemSampler()
    _ = sampler.sample(scope: .full)
    Thread.sleep(forTimeInterval: 1.0)
    let snapshot = sampler.sample(scope: .full)

    print("CPU gesamt: \(Format.percent(snapshot.cpuTotal))")
    if let gpu = snapshot.gpu {
        print("GPU: \(gpu.name) \(Format.percent(gpu.utilization))")
    } else {
        print("GPU: nicht verfügbar")
    }
    print("Kerne: \(snapshot.cores.map { "\($0.name)=\(Format.percent($0.usage))" }.joined(separator: " "))")
    print("RAM: \(Format.bytes(snapshot.memoryUsed)) von \(Format.bytes(snapshot.memoryTotal))")
    print("Load: \(Format.loadAverage(snapshot))")
    print("Prozessor: \(snapshot.cpuName)")
    if let clock = snapshot.cpuBaseClock {
        print("CPU-Takt (Basis): \(clock)")
    }
    print("Temperaturen: \(snapshot.temperatures.map { "\($0.label)=\(Format.temperature($0.value))" }.joined(separator: ", "))")
    print("Systemleistung: \(snapshot.systemPower.map(Format.watts) ?? "–")")
    if let percent = snapshot.batteryPercent {
        print("Akku: \(percent) %\(snapshot.isExternalPowerConnected ? " (Netzteil)" : "")")
    }
    if let adapter = snapshot.adapterPower {
        print("Netzteil-Eingang: \(Format.watts(adapter))")
    }
    if let fan = snapshot.fanPercent {
        print("Lüfter: \(Format.percent(fan))")
    }
    exit(0)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
