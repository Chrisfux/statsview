import AppKit

final class MenuBarMetricsView: NSView {
    private static let columnWidth: CGFloat = 34
    private static let gap: CGFloat = 8
    private static let sidePadding: CGFloat = 2

    private var metrics: [MenuBarMetric] = []

    var showsGroupSeparators: Bool = true {
        didSet {
            if oldValue != showsGroupSeparators {
                needsDisplay = true
            }
        }
    }

    var requiredWidth: CGFloat {
        let columns = CGFloat(metrics.count) * Self.columnWidth
        let gaps = CGFloat(max(0, metrics.count - 1)) * Self.gap
        return Self.sidePadding * 2 + columns + gaps
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    func update(metrics: [MenuBarMetric]) {
        self.metrics = metrics
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !metrics.isEmpty else { return }

        let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .medium)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: NSColor.labelColor
        ]

        let half = bounds.height / 2
        var x = Self.sidePadding
        var previousGroup: MenuBarMetricGroup?

        for metric in metrics {
            if showsGroupSeparators,
               let previousGroup,
               previousGroup != metric.group {
                NSColor.labelColor.withAlphaComponent(0.20).setFill()
                NSRect(
                    x: floor(x - Self.gap / 2),
                    y: 3,
                    width: 1,
                    height: bounds.height - 6
                ).fill()
            }
            previousGroup = metric.group

            if let symbolName = metric.symbolName {
                drawSymbol(
                    symbolName,
                    in: NSRect(x: x, y: half, width: Self.columnWidth, height: half)
                )
            } else {
                drawCentered(
                    metric.label,
                    attributes: labelAttributes,
                    in: NSRect(x: x, y: half, width: Self.columnWidth, height: half)
                )
            }

            let valueColor: NSColor
            switch metric.tint {
            case .normal:
                valueColor = .labelColor
            case .warning:
                valueColor = .systemOrange
            case .critical:
                valueColor = .systemRed
            }

            let valueAttributes: [NSAttributedString.Key: Any] = [
                .font: valueFont,
                .foregroundColor: valueColor
            ]
            drawCentered(
                metric.value,
                attributes: valueAttributes,
                in: NSRect(x: x, y: 0, width: Self.columnWidth, height: half)
            )
            x += Self.columnWidth + Self.gap
        }
    }

    private func drawCentered(
        _ text: String,
        attributes: [NSAttributedString.Key: Any],
        in rect: NSRect
    ) {
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        let origin = NSPoint(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2
        )
        string.draw(at: origin)
    }

    private func drawSymbol(_ name: String, in rect: NSRect) {
        let configuration = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.labelColor]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else {
            return
        }

        let size = image.size
        let drawRect = NSRect(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        image.draw(in: drawRect)
    }
}
