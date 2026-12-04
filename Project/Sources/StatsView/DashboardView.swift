import SwiftUI
import AppKit

struct DashboardView: View {
    @ObservedObject var monitor: SystemMonitor
    private let onLayoutChange: (() -> Void)?
    @State private var showSettings: Bool
    @State private var settingsAlert: SettingsAlert?

    init(
        monitor: SystemMonitor,
        showSettings: Bool = false,
        onLayoutChange: (() -> Void)? = nil
    ) {
        self.monitor = monitor
        self.onLayoutChange = onLayoutChange
        _showSettings = State(initialValue: showSettings)
    }

    private var snapshot: SystemSnapshot { monitor.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if showSettings {
                settingsContent
            } else {
                detailedContent
            }
        }
        .padding(16)
        .frame(width: 340)
        .onChange(of: showSettings) { _, _ in
            DispatchQueue.main.async {
                onLayoutChange?()
            }
        }
        .alert(item: $settingsAlert) { alert in
            switch alert {
            case .confirmUninstall:
                return Alert(
                    title: Text("StatsView deinstallieren?"),
                    message: Text(
                        "Alle Einstellungen und der Autostart-Eintrag werden gelöscht. " +
                        "Die App wird in den Papierkorb gelegt."
                    ),
                    primaryButton: .destructive(Text("Deinstallieren")) {
                        performUninstall()
                    },
                    secondaryButton: .cancel(Text("Abbrechen"))
                )
            case .error(let message):
                return Alert(
                    title: Text("Deinstallation fehlgeschlagen"),
                    message: Text(message),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if showSettings {
                Button {
                    showSettings = false
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Zurück")

                Text("Einstellungen")
                    .font(.system(size: 16, weight: .semibold))

                Spacer()
            } else {
                Text("StatsView")
                    .font(.system(size: 16, weight: .semibold))

                Spacer()

                if snapshot.isReady {
                    Text(snapshot.timestamp, format: .dateTime.hour().minute().second())
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Einstellungen")
            }
        }
    }

    // MARK: - Detailed

    private var detailedContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                MetricCard(
                    title: "CPU",
                    value: snapshot.isReady ? snapshot.cpuTotal : nil,
                    color: .blue,
                    detail: snapshot.cpuBaseClock.map { "\($0) Basis" } ?? coreSummary
                )
                MetricCard(
                    title: "GPU",
                    value: snapshot.isReady ? snapshot.gpu?.utilization : nil,
                    color: .purple,
                    detail: snapshot.gpu?.name
                )
            }

            memoryCard

            if !snapshot.temperatures.isEmpty {
                temperatureGrid
            }

            if snapshot.isReady && !snapshot.cores.isEmpty {
                coreGrid
            }

            detailsSection
        }
    }

    private var temperatureGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Temperaturen")
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 5
            ) {
                ForEach(snapshot.temperatures) { reading in
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(reading.label)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Format.temperature(reading.value))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private var coreSummary: String {
        snapshot.cores.isEmpty ? "–" : "\(snapshot.cores.count) Kerne"
    }

    private var memoryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Arbeitsspeicher")
                    .font(.caption.weight(.medium))
                Spacer()
                Text(memoryText)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Bar(fraction: snapshot.memoryFraction, color: memoryBarColor)
                .accessibilityLabel("Speicherdruck: \(snapshot.memoryPressure.title)")
        }
        .padding(10)
        .background(cardBackground)
    }

    private var memoryText: String {
        guard snapshot.memoryTotal > 0 else { return "–" }
        return "\(Format.bytes(snapshot.memoryUsed)) von \(Format.bytes(snapshot.memoryTotal))"
    }

    private var memoryBarColor: Color {
        switch snapshot.memoryPressure {
        case .normal:
            return .green
        case .warning:
            return .orange
        case .critical:
            return .red
        case .unknown:
            let fraction = snapshot.memoryFraction
            if fraction >= 0.8 {
                return .red
            }
            if fraction >= 0.6 {
                return .orange
            }
            return .green
        }
    }

    private var coreGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 6),
            count: snapshot.cores.count > 16 ? 6 : 4
        )

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionTitle("CPU-Kerne")
                Spacer()
                Text("\(snapshot.cores.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(snapshot.cores) { core in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 2) {
                            Text(core.name)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(Format.percent(core.usage))
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                        }
                        Bar(fraction: core.usage / 100, color: .blue, height: 3)
                    }
                }
            }
        }
    }

    private var detailsSection: some View {
        VStack(spacing: 4) {
            if !snapshot.cpuName.isEmpty {
                detailRow("Prozessor", snapshot.cpuName)
            }
            if let clock = snapshot.cpuBaseClock {
                detailRow("CPU-Takt", "\(clock) (Basis)")
            }
            if snapshot.isReady {
                detailRow("Load Average", Format.loadAverage(snapshot))
            }

            if let gpu = snapshot.gpu {
                if let used = gpu.memoryUsed {
                    detailRow("GPU-Speicher", gpuMemoryText(used: used, total: gpu.memoryTotal))
                }
            }

            if let percent = snapshot.batteryPercent {
                batteryDrainRow(percent: percent)
            }
        }
    }

    private func batteryDrainRow(percent: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            detailRow("Akku (\(percent) %)", batteryDrainText)

            if let last = snapshot.batteryPercentLast {
                Text("zuletzt \(Format.duration(last))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .help(batteryDrainHelp)
    }

    private var batteryDrainText: String {
        guard let average = snapshot.batteryPercentAverage else {
            return snapshot.isExternalPowerConnected ? "am Netzteil" : "wird gemessen…"
        }
        return "Ø \(Format.duration(average)) / 1 %"
    }

    private var batteryDrainHelp: String {
        if snapshot.batteryPercentSamples == 0 {
            return snapshot.isExternalPowerConnected
                ? "Am Netzteil. Die Messung startet ab dem zweiten Prozentpunkt nach dem Abziehen."
                : "Die Messung startet ab dem zweiten Prozentpunkt nach dem Abziehen."
        }
        return "Durchschnittliche Zeit pro verlorenem Prozentpunkt auf Akku "
            + "(\(snapshot.batteryPercentSamples) Messungen). Der erste "
            + "Prozentpunkt nach dem Abziehen wird nicht mitgezählt."
    }

    private func gpuMemoryText(used: UInt64, total: UInt64?) -> String {
        if let total {
            return "\(Format.bytes(used)) von \(Format.bytes(total))"
        }
        return Format.bytes(used)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(0.055))
    }

    // MARK: - Settings

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("Top-Leiste")
                ForEach(TopBarElement.allCases) { element in
                    Toggle(
                        element.title,
                        isOn: Binding(
                            get: { monitor.topBarElements.contains(element) },
                            set: { monitor.setTopBarElement(element, enabled: $0) }
                        )
                    )
                    .font(.caption)
                    .toggleStyle(.switch)
                    .disabled(
                        monitor.topBarElements.count == 1
                            && monitor.topBarElements.contains(element)
                    )
                }
                Text("Das Dropdown zeigt immer die Detailansicht. Mindestens ein Element muss sichtbar bleiben.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("Aktualisierung")
                HStack {
                    Text("Intervall")
                        .font(.caption)
                    Spacer()
                    Picker("", selection: $monitor.interval) {
                        ForEach(SystemMonitor.intervalOptions, id: \.self) { value in
                            Text(SystemMonitor.intervalLabel(value)).tag(value)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 78)
                }
            }

            Toggle(
                "Beim Anmelden öffnen",
                isOn: Binding(
                    get: { monitor.launchAtLogin },
                    set: { monitor.setLaunchAtLogin($0) }
                )
            )
            .font(.caption)
            .toggleStyle(.switch)

            if let error = monitor.loginItemError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack {
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("Beenden", systemImage: "power")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()
            }

            Button(role: .destructive) {
                settingsAlert = .confirmUninstall
            } label: {
                Label("App deinstallieren…", systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text("Entfernt Einstellungen, Autostart-Eintrag und die App (Papierkorb).")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func performUninstall() {
        if let error = AppUninstaller.uninstall() {
            settingsAlert = .error(error)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

private enum SettingsAlert: Identifiable {
    case confirmUninstall
    case error(String)

    var id: String {
        switch self {
        case .confirmUninstall: return "confirmUninstall"
        case .error(let message): return "error-\(message)"
        }
    }
}

private struct MetricCard: View {
    let title: String
    let value: Double?
    let color: Color
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(value.map(Format.percent) ?? "–")
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }

            Bar(fraction: (value ?? 0) / 100, color: color)

            Text(detail ?? " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
    }
}

private struct Bar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(color)
                    .frame(width: clamped > 0 ? max(proxy.size.width * clamped, 2) : 0)
            }
        }
        .frame(height: height)
    }
}
