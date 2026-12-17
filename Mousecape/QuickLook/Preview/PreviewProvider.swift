import QuickLookUI

/// Shows a cape or cursor file when Space is pressed in Finder.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let sheet = try CursorSheet(contentsOf: request.fileURL)
        let size = sheet.images.count == 1 ? CGSize(width: 320, height: 320) : CGSize(width: 720, height: 480)
        let reply = QLPreviewReply(contextSize: size, isBitmap: true) { context, _ in
            // Mid-gray, so black and white cursors both stand out
            context.setFillColor(CGColor(gray: 0.36, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
            sheet.draw(in: context, rect: CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20))
        }
        reply.title = sheet.title
        return reply
    }
}
