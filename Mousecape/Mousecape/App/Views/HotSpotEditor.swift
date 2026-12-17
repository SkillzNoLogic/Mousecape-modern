import SwiftUI

/// Shows a cursor enlarged; clicking or dragging places the hot spot.
struct HotSpotEditor: View {
    let image: CGImage?
    let size: CGSize
    @Binding var hotSpot: CGPoint
    /// Draws lines across the whole image, for precise placement in larger views.
    var showsGuides = false

    @State private var dragged: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / max(size.width, 1), proxy.size.height / max(size.height, 1))
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            let point = dragged ?? hotSpot
            let mark = CGPoint(x: point.x * scale, y: point.y * scale)

            ZStack(alignment: .topLeading) {
                Checkerboard()
                if let image {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high)
                }
                if showsGuides {
                    Path {
                        $0.move(to: CGPoint(x: mark.x, y: 0))
                        $0.addLine(to: CGPoint(x: mark.x, y: fitted.height))
                        $0.move(to: CGPoint(x: 0, y: mark.y))
                        $0.addLine(to: CGPoint(x: fitted.width, y: mark.y))
                    }
                    .stroke(.red.opacity(0.6), lineWidth: 1)
                }
                Circle()
                    .fill(Color.red)
                    .strokeBorder(Color.white, lineWidth: 2)
                    .frame(width: 15, height: 15)
                    .shadow(radius: 2)
                    .position(mark)
            }
            .frame(width: fitted.width, height: fitted.height)
            .clipShape(.rect(cornerRadius: 8))
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { dragged = location($0.location, scale: scale) }
                    .onEnded {
                        // Written once per gesture so it undoes as one step
                        hotSpot = location($0.location, scale: scale)
                        dragged = nil
                    }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement()
        .accessibilityLabel("Click point")
        .accessibilityValue("\(hotSpot.x.formatted()), \(hotSpot.y.formatted())")
    }

    /// Snaps to half points, one pixel on a Retina display.
    private func location(_ point: CGPoint, scale: Double) -> CGPoint {
        CGPoint(x: min(max((point.x / scale * 2).rounded() / 2, 0), max(size.width - 1, 0)),
                y: min(max((point.y / scale * 2).rounded() / 2, 0), max(size.height - 1, 0)))
    }
}

private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let side = 8.0
            for row in 0...Int(size.height / side) {
                for column in 0...Int(size.width / side) where (row + column).isMultiple(of: 2) {
                    context.fill(Path(CGRect(x: Double(column) * side, y: Double(row) * side, width: side, height: side)),
                                 with: .color(.primary.opacity(0.07)))
                }
            }
        }
        .background(.primary.opacity(0.05))
    }
}
