import SwiftUI

/// Soft color behind the window's content. Glass only shows its depth when there is something to bend.
struct Backdrop: View {
    let colors: [Color]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let first = colors.first ?? .blue
        let second = colors.dropFirst().first ?? first
        let strength = colorScheme == .dark ? 0.55 : 0.4

        ZStack {
            Rectangle().fill(.background)
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45], [0.6, 0.4], [1, 0.55],
                [0, 1], [0.4, 1], [1, 1],
            ], colors: [
                first.opacity(strength), second.opacity(strength * 0.5), second.opacity(strength),
                second.opacity(strength * 0.35), first.opacity(strength * 0.6), first.opacity(strength * 0.3),
                first.opacity(strength * 0.5), second.opacity(strength * 0.7), first.opacity(strength * 0.8),
            ])
        }
        .ignoresSafeArea()
        .animation(.smooth, value: colors)
    }
}
