import SwiftUI
import AppKit

struct DropdownContainerView: View {
    @ObservedObject var monitor: SystemMonitor
    var onLayoutChange: (() -> Void)?

    static let cornerRadius: CGFloat = 22

    var body: some View {
        DashboardView(monitor: monitor, onLayoutChange: onLayoutChange)
            .modifier(DropdownSurface(cornerRadius: Self.cornerRadius))
            .padding(EdgeInsets(top: 10, leading: 18, bottom: 18, trailing: 18))
            .background(Color.clear)
    }
}

private struct DropdownSurface: ViewModifier {
    let cornerRadius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .shadow(color: .black.opacity(0.16), radius: 14, x: 0, y: 5)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .clipShape(shape)
                .shadow(color: .black.opacity(0.16), radius: 12, x: 0, y: 5)
        }
    }
}
