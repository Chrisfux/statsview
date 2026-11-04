import SwiftUI
import AppKit

struct DropdownContainerView: View {
    @ObservedObject var monitor: SystemMonitor
    var onLayoutChange: (() -> Void)?

    var body: some View {
        VStack(spacing: -1) {
            HStack {
                Spacer()
                DropdownArrow()
                    .fill(.regularMaterial)
                    .frame(width: 22, height: 10)
                    .padding(.trailing, 24)
            }

            DashboardView(monitor: monitor, onLayoutChange: onLayoutChange)
                .background(
                    .regularMaterial,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding([.horizontal, .bottom], 18)
        .shadow(color: .black.opacity(0.16), radius: 12, x: 0, y: 5)
        .background(Color.clear)
    }
}

private struct DropdownArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
