import AppKit

/// The first frames of a cape or cursor file, drawn for Finder.
struct CursorSheet {
    let title: String
    let images: [CGImage]

    /// The most cursors worth drawing; a cape can have fifty that look alike.
    private static let limit = 24

    init(contentsOf url: URL) throws {
        if url.pathExtension.lowercased() == "cape" {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard let cape = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let cursors = cape["Cursors"] as? [String: [String: Any]] else { throw MousecapeError("This isn’t a cape.") }
            title = cape["CapeName"] as? String ?? url.deletingPathExtension().lastPathComponent
            let arrow = "com.apple.coregraphics.Arrow"
            let order = cursors.keys.sorted { $0 == arrow || ($1 != arrow && $0.localizedStandardCompare($1) == .orderedAscending) }
            var seen: Set<Data> = []
            var images: [CGImage] = []
            for key in order where images.count < Self.limit {
                // The largest file is the sharpest picture. Capes often repeat one cursor in several slots.
                guard let best = (cursors[key]?["Representations"] as? [Data])?.max(by: { $0.count < $1.count }), seen.insert(best).inserted,
                      let image = NSBitmapImageRep(data: best)?.cgImage else { continue }
                let frames = max(cursors[key]?["FrameCount"] as? Int ?? 1, 1)
                let frame = CGRect(x: 0, y: 0, width: image.width, height: max(image.height / frames, 1))
                if let first = image.cropping(to: frame) { images.append(first) }
            }
            self.images = images
        } else {
            let file = try CursorFile(contentsOf: url)
            title = url.deletingPathExtension().lastPathComponent
            images = [file.frames[file.steps[0].frame].last?.decoded()].compactMap { $0 }
        }
        if images.isEmpty { throw MousecapeError("There are no cursors in this file.") }
    }

    /// Rows and columns that fill a space of this shape.
    private func columns(in size: CGSize) -> Int {
        let ideal = (Double(images.count) * size.width / max(size.height, 1)).squareRoot().rounded(.up)
        return min(max(Int(ideal), 1), images.count)
    }

    func draw(in context: CGContext, rect: CGRect) {
        let columns = columns(in: rect.size)
        let rows = (images.count + columns - 1) / columns
        let cell = CGSize(width: rect.width / Double(columns), height: rect.height / Double(rows))
        context.interpolationQuality = .high
        for (index, image) in images.enumerated() {
            let origin = CGPoint(x: rect.minX + Double(index % columns) * cell.width, y: rect.maxY - Double(index / columns + 1) * cell.height)
            let space = CGRect(origin: origin, size: cell).insetBy(dx: cell.width * 0.12, dy: cell.height * 0.12)
            let scale = min(space.width / Double(image.width), space.height / Double(image.height))
            let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
            context.draw(image, in: CGRect(x: space.midX - size.width / 2, y: space.midY - size.height / 2, width: size.width, height: size.height))
        }
    }
}
