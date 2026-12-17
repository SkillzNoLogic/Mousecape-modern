import AppKit

/// A square of premultiplied sRGB pixels with the first row on top. Copies share memory until one is changed,
/// so keeping whole drawings for undo costs little.
struct Bitmap: Equatable {
    let side: Int
    private(set) var pixels: [UInt32]

    init(side: Int) {
        self.side = side
        pixels = Array(repeating: 0, count: side * side)
    }

    /// Fits an image into the square, centered. Pixel art is enlarged only by whole steps, with hard edges.
    init(side: Int, image: CGImage, isPixelated: Bool) {
        self.init(side: side)
        var scale = Double(side) / Double(max(image.width, image.height))
        if isPixelated, scale > 1 { scale = scale.rounded(.down) }
        let size = CGSize(width: (Double(image.width) * scale).rounded(), height: (Double(image.height) * scale).rounded())
        let origin = CGPoint(x: ((Double(side) - size.width) / 2).rounded(.down), y: ((Double(side) - size.height) / 2).rounded(.down))
        withContext { context in
            context.interpolationQuality = isPixelated ? .none : .high
            context.drawUpright(image, in: CGRect(origin: origin, size: size))
        }
    }

    /// Draws with the origin in the top left corner, one unit per pixel.
    mutating func withContext(_ body: (CGContext) -> Void) {
        let side = side
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.translateBy(x: 0, y: CGFloat(side))
            context.scaleBy(x: 1, y: -1)
            body(context)
        }
    }

    var image: CGImage? {
        let data = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    var isEmpty: Bool { pixels.allSatisfy { $0 == 0 } }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < side && y < side
    }

    subscript(x: Int, y: Int) -> UInt32 {
        get { pixels[y * side + x] }
        set { pixels[y * side + x] = newValue }
    }

    /// The color of a pixel, or nil where it is fully transparent.
    func color(_ x: Int, _ y: Int) -> NSColor? {
        guard contains(x, y) else { return nil }
        let pixel = self[x, y]
        let alpha = Double(pixel >> 24)
        guard alpha > 0 else { return nil }
        return NSColor(srgbRed: Double(pixel & 255) / alpha, green: Double(pixel >> 8 & 255) / alpha, blue: Double(pixel >> 16 & 255) / alpha, alpha: alpha / 255)
    }

    static func pixel(_ color: NSColor) -> UInt32 {
        let color = color.usingColorSpace(.sRGB) ?? .black
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        let alpha = min(max(color.alphaComponent, 0), 1)
        return byte(color.redComponent * alpha) | byte(color.greenComponent * alpha) << 8 | byte(color.blueComponent * alpha) << 16 | byte(alpha) << 24
    }

    /// Fills the connected area of similar color around a point.
    mutating func fill(x: Int, y: Int, with color: NSColor, tolerance: Int, inside selection: CGRect?) {
        guard contains(x, y), selection?.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) ?? true else { return }
        let target = self[x, y], new = Self.pixel(color)

        func matches(_ pixel: UInt32) -> Bool {
            for shift in stride(from: UInt32(0), to: 32, by: 8) where abs(Int(pixel >> shift & 255) - Int(target >> shift & 255)) > tolerance { return false }
            return true
        }
        var visited = [Bool](repeating: false, count: side * side)
        var stack = [(x, y)]
        visited[y * side + x] = true
        while let (x, y) = stack.popLast() {
            self[x, y] = new
            for (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] where contains(nx, ny) && !visited[ny * side + nx] {
                guard selection?.contains(CGPoint(x: Double(nx) + 0.5, y: Double(ny) + 0.5)) ?? true, matches(self[nx, ny]) else { continue }
                visited[ny * side + nx] = true
                stack.append((nx, ny))
            }
        }
    }

    // MARK: Whole-image changes

    private func mapped(_ source: (Int, Int) -> (Int, Int)) -> Bitmap {
        var result = Bitmap(side: side)
        for y in 0..<side {
            for x in 0..<side {
                let (sx, sy) = source(x, y)
                if contains(sx, sy) { result[x, y] = self[sx, sy] }
            }
        }
        return result
    }

    func flippedHorizontally() -> Bitmap { mapped { (side - 1 - $0, $1) } }
    func flippedVertically() -> Bitmap { mapped { ($0, side - 1 - $1) } }
    func rotatedClockwise() -> Bitmap { mapped { ($1, side - 1 - $0) } }

    /// Moves the pixels inside an area, leaving the rest where it is.
    func moved(dx: Int, dy: Int, inside selection: CGRect?) -> Bitmap {
        guard let selection else { return mapped { ($0 - dx, $1 - dy) } }
        var result = self
        let columns = max(Int(selection.minX), 0)..<min(Int(selection.maxX), side), rows = max(Int(selection.minY), 0)..<min(Int(selection.maxY), side)
        for y in rows { for x in columns { result[x, y] = 0 } }
        for y in rows {
            for x in columns where contains(x + dx, y + dy) && self[x, y] != 0 { result[x + dx, y + dy] = self[x, y] }
        }
        return result
    }

    /// Adds a one-pixel border around everything drawn.
    func outlined(with color: NSColor) -> Bitmap {
        var result = self
        let pixel = Self.pixel(color)
        for y in 0..<side {
            for x in 0..<side where self[x, y] >> 24 < 128 {
                let touches = [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)].contains { contains($0, $1) && self[$0, $1] >> 24 >= 128 }
                if touches { result[x, y] = pixel }
            }
        }
        return result
    }

    func shadowed() -> Bitmap {
        guard let image else { return self }
        var result = Bitmap(side: side)
        let unit = Double(side) / 32
        result.withContext { context in
            // Shadow offsets ignore the flipped coordinates
            context.setShadow(offset: CGSize(width: 0, height: -1.2 * unit), blur: 1.8 * unit, color: CGColor(gray: 0, alpha: 0.6))
            context.drawUpright(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return result
    }

    func resized(to newSide: Int) -> Bitmap {
        guard newSide != side, let image else { return self }
        let isWholeStep = newSide % side == 0 || side % newSide == 0
        return Bitmap(side: newSide, image: image, isPixelated: newSide > side && isWholeStep)
    }
}

extension CGContext {
    /// Draws an image the right way up in a context whose origin is the top left corner.
    func drawUpright(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}
