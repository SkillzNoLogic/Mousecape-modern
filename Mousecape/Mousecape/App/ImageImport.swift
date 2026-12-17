import AppKit
import ImageIO
import UniformTypeIdentifiers

/// One or more frames read from files the user dropped or picked.
struct ImportedImages {
    /// The window server rejects cursors with more frames than this.
    static let maximumFrames = 24

    var frames: [CGImage]
    /// Seconds per frame, when the source file specifies it.
    var frameDuration: Double?

    var width: Int { frames.first?.width ?? 0 }
    var height: Int { frames.first?.height ?? 0 }

    /// Reads a single image, an animated GIF/PNG, or several images as the frames of one animation.
    static func read(_ urls: [URL]) throws -> ImportedImages {
        let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var frames: [CGImage] = []
        var duration: Double?

        for url in sorted {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
                throw MousecapeError("“\(url.lastPathComponent)” isn’t an image Mousecape can read.")
            }
            let images = (0..<CGImageSourceGetCount(source)).compactMap { CGImageSourceCreateImageAtIndex(source, $0, nil) }

            if images.count > 1, let delay = animationDelay(of: source) {
                frames += images
                duration = duration ?? delay
            } else if let largest = images.max(by: { $0.width < $1.width }) {
                frames.append(largest)
            }
        }

        guard let first = frames.first else {
            throw MousecapeError("No images were found in those files.")
        }
        guard frames.allSatisfy({ $0.width == first.width && $0.height == first.height }) else {
            throw MousecapeError("All frames of an animation need to be the same size.")
        }

        return ImportedImages(frames: frames, frameDuration: duration).limitedToMaximumFrames()
    }

    /// Splits a tall image holding vertically stacked frames.
    func split(into count: Int) -> ImportedImages? {
        guard frames.count == 1, count > 1, height % count == 0 else { return nil }
        let frameHeight = height / count
        let parts = (0..<count).compactMap {
            frames[0].cropping(to: CGRect(x: 0, y: $0 * frameHeight, width: width, height: frameHeight))
        }
        return parts.count == count ? ImportedImages(frames: parts, frameDuration: frameDuration) : nil
    }

    func resized(toWidth newWidth: Int) -> ImportedImages {
        let newHeight = max(1, Int((Double(height) * Double(newWidth) / Double(width)).rounded()))
        let images = frames.compactMap { frame in
            Self.draw(width: newWidth, height: newHeight) { context in
                context.interpolationQuality = .high
                context.draw(frame, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
            }
        }
        return images.count == frames.count ? ImportedImages(frames: images, frameDuration: frameDuration) : self
    }

    /// The cape format stores animation frames stacked top to bottom in one image.
    func stacked() -> NSBitmapImageRep? {
        let image = Self.draw(width: width, height: height * frames.count) { context in
            for (index, frame) in frames.enumerated() {
                let y = (frames.count - 1 - index) * height
                context.draw(frame, in: CGRect(x: 0, y: y, width: width, height: height))
            }
        }
        return image.map { NSBitmapImageRep(cgImage: $0) }
    }

    private func limitedToMaximumFrames() -> ImportedImages {
        guard frames.count > Self.maximumFrames else { return self }
        let step = Double(frames.count) / Double(Self.maximumFrames)
        let kept = (0..<Self.maximumFrames).map { frames[Int(Double($0) * step)] }
        return ImportedImages(frames: kept, frameDuration: frameDuration.map { $0 * step })
    }

    private static func draw(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        body(context)
        return context.makeImage()
    }

    private static func animationDelay(of source: CGImageSource) -> Double? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let keys: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
        ]
        for (dictionary, unclamped, clamped) in keys {
            guard let values = properties[dictionary] as? [CFString: Any] else { continue }
            if let delay = (values[unclamped] ?? values[clamped]) as? Double {
                return delay > 0.01 ? delay : 0.1
            }
        }
        return nil
    }
}

struct MousecapeError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}
