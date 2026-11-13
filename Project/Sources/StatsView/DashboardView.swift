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
                content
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
                HStack(spacing: 6) {
                    Text("StatsView")
                        .font(.system(size: 16, weight: .semibold))

                    Text(monitor.level.shortTitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.07))
                        )
                        .accessibilityLabel("Aktueller Modus: \(monitor.level.title)")
                }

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

    @ViewBuilder
    private var content: some View {
        switch monitor.level {
        case .minimal:
            minimalContent
        case .standard:
            standardContent
        case .detailed:
            detailedContent
        }
    }

    // MARK: - Minimal

    private var minimalContent: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 12)

                Circle()
                    .trim(from: 0, to: min(max(snapshot.cpuTotal / 100, 0), 1))
                    .stroke(
                        AngularGradient(
                            colors: [.cyan, .blue, .cyan],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                Text(snapshot.isReady ? Format.percent(snapshot.cpuTotal) : "–")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 122, height: 122)

            Text("CPU-Auslastung (gesamt)")
                .font(.subheadline.weight(.medium))

            if !systemSummary.isEmpty {
                Text(systemSummary)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }

    private var systemSummary: String {
        var parts: [String] = []
        if let temperature = snapshot.systemTemperature {
            parts.append(Format.temperature(temperature))
        }
        if let power = snapshot.systemPower {
            parts.append(Format.watts(power))
        }
        guard !parts.isEmpty else { return "" }
        return "System " + parts.joined(separator: " · ")
    }

    // MARK: - Standard

    private var standardContent: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MetricCard(
                    title: "CPU",
                    value: snapshot.isReady ? snapshot.cpuTotal : nil,
                    color: .blue,
                    detail: coreSummary
                )
                MetricCard(
                    title: "GPU",
                    value: snapshot.isReady ? snapshot.gpu?.utilization : nil,
                    color: .purple,
                    detail: snapshot.gpu?.name
                )
            }

            memoryCard

            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("Temperaturen")
                HStack(spacing: 0) {
                    SummaryCell(
                        title: "CPU",
                        value: snapshot.cpuTemperature.map(Format.temperature) ?? "–"
                    )
                    summaryDivider
                    SummaryCell(
                        title: "GPU",
                        value: snapshot.gpuTemperature.map(Format.temperature) ?? "–"
                    )
                    summaryDivider
                    SummaryCell(
                        title: "System",
                        value: snapshot.systemTemperature.map(Format.temperature) ?? "–"
                    )
                }
                .padding(.vertical, 8)
                .background(cardBackground)
            }

            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("Leistung")
                HStack(spacing: 0) {
                    SummaryCell(
                        title: "CPU",
                        value: snapshot.cpuPower.map(Format.watts) ?? "–"
                    )
                    summaryDivider
                    SummaryCell(
                        title: "GPU",
                        value: snapshot.gpuPower.map(Format.watts) ?? "–"
                    )
                }
                .padding(.vertical, 8)
                .background(cardBackground)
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

            if !snapshot.powerReadings.isEmpty {
                powerGrid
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

    private var powerGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Leistung")
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 5
            ) {
                ForEach(snapshot.powerReadings) { reading in
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(reading.estimated ? "\(reading.label) (ca.)" : reading.label)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Format.watts(reading.value))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                    }
                }
            }

            if snapshot.displayPowerEstimated {
                Text("Bildschirmverbrauch (intern) aus der Helligkeit geschätzt.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var coreSummary: String {
        snapshot.cores.isEmpty ? "–" : "\(snapshot.cores.count) Kerne"
    }

    private var memoryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Arbeitsspeicher")
                    .font(.caption.weight(.medium))

                if snapshot.memoryPressure != .unknown {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(memoryBarColor)
                            .frame(width: 6, height: 6)
                        Text(snapshot.memoryPressure.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Speicherdruck: \(snapshot.memoryPressure.title)")
                }

                Spacer(minLength: 4)
                Text(memoryText)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Bar(fraction: snapshot.memoryFraction, color: memoryBarColor)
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
                            Text("K\(core.id + 1)")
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
        }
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

    private var summaryDivider: some View {
        Divider()
            .frame(height: 30)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.primary.opacity(0.055))
    }

    // MARK: - Settings

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("Anzeige")
                Picker("Detailgrad", selection: $monitor.level) {
                    ForEach(DetailLevel.allCases) { level in
                        Text(level.shortTitle).tag(level)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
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

private struct SummaryCell: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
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
