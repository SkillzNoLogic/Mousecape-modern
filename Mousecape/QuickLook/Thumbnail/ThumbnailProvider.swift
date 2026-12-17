import QuickLookThumbnailing

/// Draws the icon of capes and cursor files in Finder.
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, (any Error)?) -> Void) {
        do {
            let sheet = try CursorSheet(contentsOf: request.fileURL)
            let side = min(request.maximumSize.width, request.maximumSize.height)
            let size = CGSize(width: side, height: side)
            handler(QLThumbnailReply(contextSize: size) { context in
                // The context is measured in pixels
                let rect = CGRect(x: 0, y: 0, width: side * request.scale, height: side * request.scale)
                context.setFillColor(CGColor(gray: 0.3, alpha: 1))
                context.addPath(CGPath(roundedRect: rect, cornerWidth: rect.width * 0.2, cornerHeight: rect.width * 0.2, transform: nil))
                context.fillPath()
                sheet.draw(in: context, rect: rect.insetBy(dx: rect.width * 0.06, dy: rect.width * 0.06))
                return true
            }, nil)
        } catch {
            handler(nil, error)
        }
    }
}
