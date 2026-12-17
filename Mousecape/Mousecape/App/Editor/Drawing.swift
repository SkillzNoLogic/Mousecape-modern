import AppKit

/// A cursor being drawn: animation frames, each made of layers.
struct Drawing: Equatable {
    struct Layer: Identifiable, Equatable {
        var id = UUID()
        var name: String
        var isVisible = true
        var opacity = 1.0
        var bitmap: Bitmap
    }

    struct Frame: Identifiable, Equatable {
        var id = UUID()
        var layers: [Layer]
    }

    static let sides = [16, 24, 32, 48, 64, 96, 128, 256]

    var side: Int
    var frames: [Frame]
    /// Seconds per frame. The Mac uses one duration for the whole animation.
    var frameDuration = 0.1
    /// In pixels from the top left.
    var hotSpot = CGPoint.zero

    init(side: Int) {
        self.side = side
        frames = [Frame(layers: [Layer(name: "Layer 1", bitmap: Bitmap(side: side))])]
    }

    /// Starts from existing pictures, at the closest size that keeps their detail.
    init(images: [CGImage], frameDuration: Double, hotSpot: CGPoint, size: CGSize) {
        let longest = images.map { max($0.width, $0.height) }.max() ?? 32
        let side = Self.sides.first { $0 >= longest } ?? Self.sides.last!
        self.init(side: side)
        let isPixelated = longest <= side
        frames = images.map { Frame(layers: [Layer(name: "Layer 1", bitmap: Bitmap(side: side, image: $0, isPixelated: isPixelated))]) }
        self.frameDuration = frameDuration

        // Follow the same placement as the pictures
        if let first = images.first, size.width > 0 {
            var scale = Double(side) / Double(longest)
            if isPixelated { scale = scale.rounded(.down) }
            let width = Double(first.width) * scale, height = Double(first.height) * scale
            self.hotSpot = CGPoint(x: ((Double(side) - width) / 2).rounded(.down) + hotSpot.x / size.width * width,
                                   y: ((Double(side) - height) / 2).rounded(.down) + hotSpot.y / size.height * height)
        }
    }

    func composite(_ frame: Int) -> Bitmap {
        let layers = frames[frame].layers.filter(\.isVisible)
        if layers.count == 1, layers[0].opacity == 1 { return layers[0].bitmap }
        var result = Bitmap(side: side)
        result.withContext { context in
            for layer in layers {
                guard let image = layer.bitmap.image else { continue }
                context.setAlpha(layer.opacity)
                context.drawUpright(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            }
        }
        return result
    }

    var isEmpty: Bool { frames.allSatisfy { $0.layers.allSatisfy(\.bitmap.isEmpty) } }

    func resized(to newSide: Int) -> Drawing {
        var result = self
        result.side = newSide
        for frame in frames.indices {
            for layer in frames[frame].layers.indices {
                result.frames[frame].layers[layer].bitmap = frames[frame].layers[layer].bitmap.resized(to: newSide)
            }
        }
        let scale = Double(newSide) / Double(side)
        result.hotSpot = CGPoint(x: hotSpot.x * scale, y: hotSpot.y * scale)
        return result
    }
}

// MARK: - Files

extension Drawing: Codable {
    private enum Keys: CodingKey { case side, frames, frameDuration, hotSpot }

    private struct StoredLayer: Codable {
        var name: String
        var isVisible: Bool
        var opacity: Double
        var png: Data
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        let side = try container.decode(Int.self, forKey: .side)
        let stored = try container.decode([[StoredLayer]].self, forKey: .frames)
        guard Self.sides.contains(side), !stored.isEmpty, stored.count <= ImportedImages.maximumFrames, stored.allSatisfy({ !$0.isEmpty }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Not a drawing"))
        }
        self.init(side: side)
        frames = stored.map { layers in
            Frame(layers: layers.map { layer in
                let image = NSBitmapImageRep(data: layer.png)?.cgImage
                return Layer(name: layer.name, isVisible: layer.isVisible, opacity: layer.opacity,
                             bitmap: image.map { Bitmap(side: side, image: $0, isPixelated: true) } ?? Bitmap(side: side))
            })
        }
        frameDuration = try container.decode(Double.self, forKey: .frameDuration)
        hotSpot = try container.decode(CGPoint.self, forKey: .hotSpot)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(side, forKey: .side)
        try container.encode(frameDuration, forKey: .frameDuration)
        try container.encode(hotSpot, forKey: .hotSpot)
        try container.encode(frames.map { $0.layers.map {
            StoredLayer(name: $0.name, isVisible: $0.isVisible, opacity: $0.opacity, png: $0.bitmap.png ?? Data())
        } }, forKey: .frames)
    }

    /// The finished picture as a `.png`, or the animation as an `.ani`.
    func exported() -> (data: Data, fileExtension: String)? {
        let pictures = frames.indices.compactMap { composite($0).png }
        guard pictures.count == frames.count else { return nil }
        if pictures.count == 1 { return (pictures[0], "png") }

        func bytes(_ values: [Int], size: Int) -> Data {
            Data(values.flatMap { value in (0..<size).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } })
        }
        func chunk(_ id: String, _ data: Data) -> Data {
            Data(id.utf8) + bytes([data.count], size: 4) + data + (data.count % 2 == 1 ? Data([0]) : Data())
        }
        let icons = pictures.map { png in
            chunk("icon", bytes([0, 2, 1], size: 2) + bytes([side, side, 0, 0], size: 1)
                + bytes([Int(hotSpot.x), Int(hotSpot.y)], size: 2) + bytes([png.count, 22], size: 4) + png)
        }
        let rate = max(Int((frameDuration * 60).rounded()), 1)
        let header = chunk("anih", bytes([36, frames.count, frames.count, 0, 0, 0, 0, rate, 1], size: 4))
        return (chunk("RIFF", Data("ACON".utf8) + header + chunk("LIST", Data("fram".utf8) + icons.reduce(Data(), +))), "ani")
    }
}

extension Bitmap {
    var png: Data? { image.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) } }
}
