import AppKit

/// The artwork macOS uses when a cape leaves a slot alone.
///
/// Read from the system's own files rather than from the window server, which would return the cape in use.
enum SystemCursor {
    private static let folder = URL(filePath: "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/Resources/cursors")
    private static var cache: [String: CGImage?] = [:]

    private static let files: [String: String] = [
        "com.apple.coregraphics.ArrowCtx": "contextualmenu",
        "com.apple.coregraphics.IBeam": "ibeamhorizontal",
        "com.apple.coregraphics.IBeamXOR": "ibeamhorizontal",
        "com.apple.coregraphics.Alias": "makealias",
        "com.apple.coregraphics.Copy": "copy",
        "com.apple.cursor.2": "makealias",
        "com.apple.cursor.3": "notallowed",
        "com.apple.cursor.4": "busybutclickable",
        "com.apple.cursor.5": "copy",
        "com.apple.cursor.7": "cross",
        "com.apple.cursor.8": "screenshotselection",
        "com.apple.cursor.9": "screenshotwindow",
        "com.apple.cursor.10": "screenshotwindow",
        "com.apple.cursor.11": "closedhand",
        "com.apple.cursor.12": "openhand",
        "com.apple.cursor.13": "pointinghand",
        "com.apple.cursor.14": "countinguphand",
        "com.apple.cursor.15": "countingdownhand",
        "com.apple.cursor.16": "countingupandownhand",
        "com.apple.cursor.17": "resizeleft",
        "com.apple.cursor.18": "resizeright",
        "com.apple.cursor.19": "resizeleftright",
        "com.apple.cursor.20": "cell",
        "com.apple.cursor.21": "resizeup",
        "com.apple.cursor.22": "resizedown",
        "com.apple.cursor.23": "resizeupdown",
        "com.apple.cursor.24": "contextualmenu",
        "com.apple.cursor.25": "poof",
        "com.apple.cursor.26": "ibeamvertical",
        "com.apple.cursor.27": "resizeeast",
        "com.apple.cursor.28": "resizeeastwest",
        "com.apple.cursor.29": "resizenortheast",
        "com.apple.cursor.30": "resizenortheastsouthwest",
        "com.apple.cursor.31": "resizenorth",
        "com.apple.cursor.32": "resizenorthsouth",
        "com.apple.cursor.33": "resizenorthwest",
        "com.apple.cursor.34": "resizenorthwestsoutheast",
        "com.apple.cursor.35": "resizesoutheast",
        "com.apple.cursor.36": "resizesouth",
        "com.apple.cursor.37": "resizesouthwest",
        "com.apple.cursor.38": "resizewest",
        "com.apple.cursor.39": "move",
        "com.apple.cursor.40": "help",
        "com.apple.cursor.41": "cell",
        "com.apple.cursor.42": "zoomin",
        "com.apple.cursor.43": "zoomout",
    ]

    /// Stands in for the few cursors that have no file.
    static func symbol(for identifier: String) -> String {
        switch identifier {
        case "com.apple.coregraphics.Wait": "timelapse"
        case "com.apple.coregraphics.Empty": "circle.dotted"
        default: "cursorarrow"
        }
    }

    static func image(for identifier: String) -> CGImage? {
        if let cached = cache[identifier] { return cached }
        let image = files[identifier].flatMap(load)
        cache[identifier] = .some(image)
        return image
    }

    /// A new drawing of a macOS cursor, with its click point.
    static func drawing(of identifier: String) -> Drawing? {
        guard let image = image(for: identifier), let name = files[identifier], let directory = directory(of: name) else { return nil }
        let info = NSDictionary(contentsOf: directory.appending(path: "info.plist"))
        let size = CGSize(width: Double(image.width) / scale, height: Double(image.height) / scale)
        let hotSpot = CGPoint(x: info?["hotx"] as? Double ?? size.width / 2, y: info?["hoty"] as? Double ?? size.height / 2)
        return Drawing(images: [image], frameDuration: 0.1, hotSpot: hotSpot, size: size)
    }

    private static let scale = 4.0

    private static func directory(of name: String) -> URL? {
        // Newer systems keep redesigned cursors in a folder named after the release
        let version = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return [folder.appending(path: "macos\(version)/\(name)"), folder.appending(path: name)]
            .first { FileManager.default.fileExists(atPath: $0.appending(path: "cursor.pdf").path) }
    }

    private static func load(_ name: String) -> CGImage? {
        guard let directory = directory(of: name),
              let page = CGPDFDocument(directory.appending(path: "cursor.pdf") as CFURL)?.page(at: 1) else { return nil }

        let info = NSDictionary(contentsOf: directory.appending(path: "info.plist"))
        let frames = max(info?["frames"] as? Int ?? 1, 1)
        let box = page.getBoxRect(.mediaBox)
        let height = box.height / Double(frames)
        guard let context = CGContext(data: nil, width: Int(box.width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        // Frames are stacked with the first one on top
        context.translateBy(x: -box.minX, y: -box.minY - (box.height - height))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
