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

            if let percent = snapshot.batteryPercent {
                batterySection(percent: percent)
            }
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
        }
    }

    private func batterySection(percent: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Akku")
                    .font(.caption.weight(.medium))
                Spacer()
                Text("\(percent) %")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            detailRow("Heute verbraucht", "\(snapshot.batteryDailyConsumedPercent) %")
                .help(batteryDailyConsumedHelp)

            if !snapshot.isExternalPowerConnected,
               let duration = snapshot.batterySessionDuration,
               let consumed = snapshot.batterySessionConsumedPercent {
                let consumedText = consumed > 0 ? "−\(consumed) %" : "0 %"
                detailRow(
                    "Seit Abstecken (aktiv)",
                    "\(Format.durationMinutes(duration)) · \(consumedText)"
                )
                .help(batterySessionHelp)
            }

            detailRow("Ø pro 1 %", batteryDrainText)

            detailRow(
                "Zuletzt (1 %)",
                snapshot.batteryPercentLast.map(Format.duration) ?? "–"
            )
            .help(batteryLastHelp)

            if !snapshot.isExternalPowerConnected {
                if let remaining = batteryRemainingTime {
                    detailRow("Restlaufzeit", "ca. \(Format.duration(remaining))")
                }
                if let rate = batteryDrainRate {
                    detailRow("Verbrauch", "Ø \(Format.decimal(rate, places: 1)) %/Std.")
                }
            }
        }
        .padding(10)
        .background(cardBackground)
        .help(batteryDrainHelp)
    }

    private var batteryDrainText: String {
        guard let average = snapshot.batteryPercentAverage else {
            return snapshot.isExternalPowerConnected ? "–" : "wird gemessen…"
        }
        return Format.duration(average)
    }

    private var batteryRemainingTime: TimeInterval? {
        guard let percent = snapshot.batteryPercent,
              let average = snapshot.batteryPercentAverage,
              average > 0 else {
            return nil
        }
        return Double(percent) * average
    }

    private var batteryDrainRate: Double? {
        guard let average = snapshot.batteryPercentAverage, average > 0 else {
            return nil
        }
        return 3600 / average
    }

    private var batteryDrainHelp: String {
        if snapshot.batteryPercentSamples == 0 {
            return snapshot.isExternalPowerConnected
                ? "Am Netzteil. Die Messung startet ab dem zweiten Prozentpunkt nach dem Abziehen."
                : "Die Messung startet ab dem zweiten Prozentpunkt nach dem Abziehen."
        }
        return "Durchschnittliche Zeit pro verlorenem Prozentpunkt auf Akku "
            + "(\(snapshot.batteryPercentSamples) Messungen). Der erste "
            + "Prozentpunkt nach dem Abziehen wird nicht mitgezählt. "
            + "Restlaufzeit und Verbrauch sind Hochrechnungen aus diesem "
            + "Durchschnitt; Schlafzeit zählt nicht mit. Bleibt der Akkustand "
            + "im Schlaf gleich, läuft die bereits gemessene Zeit weiter. Fällt "
            + "er im Schlaf, wird dieser Abschnitt übersprungen und ab dem "
            + "nächsten Prozentpunkt neu gemessen."
    }

    private var batteryLastHelp: String {
        "Zeit, die der zuletzt verlorene Prozentpunkt gehalten wurde. "
            + "Der Wert erscheint, sobald nach dem Abstecken ein vollständiger "
            + "Prozentpunkt gemessen wurde."
    }

    private var batteryDailyConsumedHelp: String {
        "Summe der Prozentpunkte, die heute im Akkubetrieb verloren gegangen sind. "
            + "Ladevorgänge werden nicht gegengerechnet; um Mitternacht beginnt die "
            + "Zählung neu. Der Stand bleibt über einen Neustart hinweg erhalten."
    }

    private var batterySessionHelp: String {
        guard let duration = snapshot.batterySessionDuration,
              let consumed = snapshot.batterySessionConsumedPercent else {
            return "Zeit seit dem Abstecken des Netzteils."
        }

        let hours = duration / 3600
        let rateText: String
        if hours >= 0.01 {
            let rate = Double(consumed) / hours
            rateText = " (Ø \(Format.decimal(rate, places: 1)) %/Std.)"
        } else {
            rateText = ""
        }

        var text = "Nur Zeit, in der das System aktiv war, seit dem Abstecken; "
            + "Schlafphasen und Aus-Zeit zählen nicht. "

        if let start = snapshot.batterySessionStartDate {
            text += "Sitzungsbeginn: "
                + "\(start.formatted(date: .abbreviated, time: .shortened)). "
        }

        text += "\(consumed) Prozentpunkte verbraucht\(rateText). "
            + "Der Wert wird über einen Neustart hinweg fortgeführt."
        return text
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

    private func topBarElementRow(_ element: TopBarElement) -> some View {
        let enabled = monitor.topBarElements.contains(element)

        return HStack(spacing: 8) {
            Text(element.title)
                .font(.system(size: 11))
                .foregroundStyle(enabled ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Toggle(
                "",
                isOn: Binding(
                    get: { monitor.topBarElements.contains(element) },
                    set: { monitor.setTopBarElement(element, enabled: $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .accessibilityLabel(element.title)
            .disabled(
                monitor.topBarElements.count == 1
                    && monitor.topBarElements.contains(element)
            )

            HStack(spacing: 2) {
                moveElementButton(
                    element,
                    offset: -1,
                    systemName: "chevron.up",
                    help: "Nach oben"
                )
                moveElementButton(
                    element,
                    offset: 1,
                    systemName: "chevron.down",
                    help: "Nach unten"
                )
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .opacity(enabled ? 1 : 0.55)
    }

    private func moveElementButton(
        _ element: TopBarElement,
        offset: Int,
        systemName: String,
        help: String
    ) -> some View {
        Button {
            monitor.moveTopBarElement(element, by: offset)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!monitor.canMoveTopBarElement(element, by: offset))
        .help(help)
        .accessibilityLabel(help)
    }

    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)

            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private func settingsRow<Trailing: View>(
        _ title: String,
        helper: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 11))
                Spacer(minLength: 8)
                trailing()
            }

            if let helper {
                Text(helper)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func groupSection(_ section: MenuBarGroupSection) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            MenuBarGroupHeader(group: section.group) { dragged, target in
                monitor.moveTopBarGroup(dragged, onto: target)
            }

            ForEach(section.elements) { element in
                topBarElementRow(element)
            }
        }
    }

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            settingsSection("Top-Leiste") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(monitor.settingsGroups) { section in
                        groupSection(section)
                    }

                    Text("Gruppen lassen sich per Drag & Drop verschieben, Elemente innerhalb einer Gruppe über die Pfeile. Gruppen bleiben zusammen und werden durch einen Trenner getrennt. Mindestens ein Element muss sichtbar bleiben.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            settingsSection("Darstellung") {
                settingsRow(
                    "Auslastung farbig hervorheben",
                    helper: "CPU und GPU werden ab 70 % orange und ab 90 % rot. RAM richtet sich nach dem Speicherdruck."
                ) {
                    Toggle("", isOn: $monitor.highlightMenuBarValues)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .accessibilityLabel("Auslastung farbig hervorheben")
                }
            }

            settingsSection("Allgemein") {
                VStack(alignment: .leading, spacing: 10) {
                    settingsRow("Intervall") {
                        Picker("", selection: $monitor.interval) {
                            ForEach(SystemMonitor.intervalOptions, id: \.self) { value in
                                Text(SystemMonitor.intervalLabel(value)).tag(value)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .frame(width: 82)
                        .accessibilityLabel("Aktualisierungsintervall")
                    }

                    settingsRow("Beim Anmelden öffnen") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { monitor.launchAtLogin },
                                set: { monitor.setLaunchAtLogin($0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .accessibilityLabel("Beim Anmelden öffnen")
                    }

                    if let error = monitor.loginItemError {
                        Text(error)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Divider()

            HStack(spacing: 12) {
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("Beenden", systemImage: "power")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer(minLength: 12)

                Button(role: .destructive) {
                    settingsAlert = .confirmUninstall
                } label: {
                    Label("App deinstallieren…", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Text("Entfernt Einstellungen, Autostart-Eintrag und die App (Papierkorb).")
                .font(.system(size: 9.5))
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

private struct MenuBarGroupHeader: View {
    let group: MenuBarMetricGroup
    let onDropGroup: (MenuBarMetricGroup, MenuBarMetricGroup) -> Void
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 6) {
            Text(group.title.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            Image(systemName: "line.3.horizontal")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
                .frame(width: 20, height: 15)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(isTargeted ? 0.10 : 0.035))
        )
        .contentShape(Rectangle())
        .draggable(group.rawValue)
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first,
                  let dragged = MenuBarMetricGroup(rawValue: raw) else {
                return false
            }
            onDropGroup(dragged, group)
            return true
        } isTargeted: { targeted in
            isTargeted = targeted
        }
        .help("Ziehen, um die Gruppe zu verschieben")
        .accessibilityLabel("Gruppe \(group.title)")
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
