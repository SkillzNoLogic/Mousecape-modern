import SwiftUI

/// Draws a cursor, playing its animation when it has one.
struct SpriteView: View {
    let cursor: CursorModel
    var isAnimated = true

    @AppStorage("MCHandedness") private var handedness = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if cursor.frameCount > 1, isAnimated, !reduceMotion, case let frames = cursor.animation, frames.count > 1 {
                let duration = max(cursor.frameDuration, 0.02)
                TimelineView(.periodic(from: .now, by: duration)) { context in
                    let step = Int(context.date.timeIntervalSinceReferenceDate / duration)
                    image(frames[step % frames.count])
                }
            } else if let frame = cursor.still {
                image(frame)
            }
        }
        .scaleEffect(x: handedness == 1 && MCCursorIsPointer(cursor.identifier) ? -1 : 1)
        .accessibilityHidden(true)
    }

    private func image(_ frame: CGImage) -> some View {
        Image(decorative: frame, scale: 1)
            .resizable()
            .interpolation(.high)
            .aspectRatio(cursor.size.width > 0 && cursor.size.height > 0 ? cursor.size.width / cursor.size.height : nil,
                         contentMode: .fit)
    }
}

/// The cursor macOS uses when a cape leaves a slot alone.
struct SystemCursorView: View {
    let identifier: String

    var body: some View {
        Group {
            if let image = SystemCursor.image(for: identifier) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: SystemCursor.symbol(for: identifier)).resizable().scaledToFit().padding(6)
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Turns the real pointer into the given cursor while it is over this view.
    @ViewBuilder
    func pointerPreview(of cursor: CursorModel?) -> some View {
        if let cursor, let frame = cursor.still, cursor.size.width > 0, cursor.size.height > 0 {
            pointerStyle(.image(Image(decorative: frame, scale: Double(frame.width) / cursor.size.width),
                                hotSpot: UnitPoint(x: cursor.hotSpot.x / cursor.size.width,
                                                   y: cursor.hotSpot.y / cursor.size.height)))
        } else {
            self
        }
    }
}
