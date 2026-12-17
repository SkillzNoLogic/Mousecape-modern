import SwiftUI

/// The whole window as one slab of smoked glass: the desktop blurred behind it, darkened,
/// with a faint gradient in the cape's colors.
struct Backdrop: View {
    let colors: [Color]
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let first = colors.first ?? .blue
        let second = colors.dropFirst().first ?? first

        ZStack {
            if reduceTransparency {
                Color(white: 0.09)
            } else {
                DesktopBlur()
                Color.black.opacity(0.62)
            }
            LinearGradient(colors: [first.opacity(0.26), .clear, second.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
            // Light catching the top of the slab
            LinearGradient(colors: [.white.opacity(0.07), .clear], startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
        .animation(.smooth, value: colors)
    }
}

/// SwiftUI's materials blur what is inside the window; this blurs what is behind it.
private struct DesktopBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // Stays frosted when another app is in front
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
