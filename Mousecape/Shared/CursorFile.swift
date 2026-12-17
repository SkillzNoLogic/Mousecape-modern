import AppKit
import ImageIO

/// A Windows `.ani` or `.cur` file.
///
/// An `.ani` is a RIFF container whose frames are complete `.cur` files, each usually holding the same
/// picture at several sizes. Files come from the internet, so every offset is checked before it is used.
struct CursorFile {
    struct Picture {
        var width: Int
        var height: Int
        var hotSpot: CGPoint
        var data: Data
    }

    struct Step {
        var frame: Int
        /// In jiffies, 1/60 of a second.
        var duration: Int
    }

    var frames: [[Picture]]
    var steps: [Step]

    static let extensions: Set<String> = ["ani", "cur"]
    private static let maximumDimension = 1024

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        do {
            if data.starts(with: Data("RIFF".utf8)) {
                try self.init(animation: data)
            } else {
                self.init(frames: [try Self.pictures(in: data)], steps: [Step(frame: 0, duration: 60)])
            }
        } catch is Damaged {
            throw MousecapeError("“\(url.lastPathComponent)” is damaged or isn’t a cursor file Mousecape can read.")
        }
    }

    fileprivate struct Damaged: Error {}

    init(frames: [[Picture]], steps: [Step]) {
        self.frames = frames
        self.steps = steps
    }

    private init(animation data: Data) throws {
        guard data.count >= 12, data[8..<12] == Data("ACON".utf8) else { throw Damaged() }

        var frames: [[Picture]] = []
        var rates: [Int] = []
        var sequence: [Int] = []
        var defaultRate = 6

        func readChunks(from start: Int, to end: Int) throws {
            var offset = start
            while offset + 8 <= end {
                let id = String(decoding: data[offset..<offset + 4], as: UTF8.self)
                let body = offset + 8
                let length = min(try data.uint32(at: offset + 4), end - body)
                switch id {
                case "LIST" where length >= 4:
                    if data[body..<body + 4] == Data("fram".utf8) { try readChunks(from: body + 4, to: body + length) }
                case "anih":
                    defaultRate = try data.uint32(at: body + 28)
                    // Without this flag the frames are raw bitmaps, which practically no file uses
                    guard try data.uint32(at: body + 32) & 1 == 1 else { throw Damaged() }
                case "rate":
                    rates = try (0..<length / 4).map { try data.uint32(at: body + $0 * 4) }
                case "seq ":
                    sequence = try (0..<length / 4).map { try data.uint32(at: body + $0 * 4) }
                case "icon":
                    frames.append(try Self.pictures(in: Data(data[body..<body + length])))
                default:
                    break
                }
                offset = body + length + length % 2
            }
        }
        try readChunks(from: 12, to: data.count)

        if sequence.isEmpty { sequence = Array(frames.indices) }
        let steps: [Step] = sequence.enumerated().compactMap { index, frame in
            guard frames.indices.contains(frame) else { return nil }
            let rate = index < rates.count ? rates[index] : defaultRate
            return Step(frame: frame, duration: min(max(rate, 1), 3600))
        }
        if steps.isEmpty { throw Damaged() }
        self.init(frames: frames, steps: steps)
    }

    /// Reads the directory of a `.cur` (or `.ico`) file without decoding the pictures.
    private static func pictures(in data: Data) throws -> [Picture] {
        let type = try data.uint16(at: 2)
        guard try data.uint16(at: 0) == 0, type == 1 || type == 2 else { throw Damaged() }

        let pictures: [Picture] = try (0..<data.uint16(at: 4)).compactMap { index in
            let entry = 6 + index * 16
            let length = try data.uint32(at: entry + 8), offset = try data.uint32(at: entry + 12)
            guard length > 24, offset + length <= data.count else { return nil }
            let bytes = Data(data[offset..<offset + length])

            var (width, height) = (Int(data[entry]), Int(data[entry + 1]))
            if bytes.isPNG {
                (width, height) = (try bytes.bigEndianUInt32(at: 16), try bytes.bigEndianUInt32(at: 20))
            } else {
                // A size of 256 doesn't fit in the byte and is stored as 0
                if width == 0 { width = 256 }
                if height == 0 { height = 256 }
            }
            guard (1...maximumDimension).contains(width), (1...maximumDimension).contains(height) else { return nil }
            let hotSpot = type == 2 ? CGPoint(x: try data.uint16(at: entry + 4), y: try data.uint16(at: entry + 6)) : .zero
            return Picture(width: width, height: height, hotSpot: hotSpot, data: bytes)
        }
        guard !pictures.isEmpty else { throw Damaged() }
        // Where one size comes in several color depths, the biggest is the best
        return pictures.sorted { ($0.width, $0.data.count) < ($1.width, $1.data.count) }
    }

    /// Evenly timed frames covering one loop. macOS has a single duration for all frames and a limit on their
    /// number, so uneven or long animations are sampled at regular moments, which keeps their speed.
    func evenSteps(limit: Int) -> (frames: [Int], duration: Double) {
        let total = steps.reduce(0) { $0 + $1.duration }
        var unit = steps[0].duration
        for step in steps {
            var remainder = step.duration
            while remainder != 0 { (unit, remainder) = (remainder, unit % remainder) }
        }
        let count = steps.count == 1 ? 1 : min(total / unit, limit)
        let interval = Double(total) / Double(count)

        var index = 0, end = steps[0].duration
        let sampled = (0..<count).map { sample in
            let time = (Double(sample) + 0.5) * interval
            while Double(end) <= time, index < steps.count - 1 {
                index += 1
                end += steps[index].duration
            }
            return steps[index].frame
        }
        return (sampled, interval / 60)
    }
}

extension CursorFile.Picture {
    func decoded() -> CGImage? {
        var file = data
        if !data.isPNG {
            // ImageIO reads bitmaps of this kind only inside an icon file
            guard let depth = try? data.uint16(at: 14) else { return nil }
            var header = Data([0, 0, 1, 0, 1, 0, UInt8(width & 255), UInt8(height & 255), 0, 0, 1, 0])
            header.append(contentsOf: [UInt8(depth & 255), UInt8(depth >> 8)])
            for value in [UInt32(data.count), 22] {
                withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) }
            }
            file = header + data
        }
        guard let source = CGImageSourceCreateWithData(file as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

private extension Data {
    var isPNG: Bool { starts(with: [0x89, 0x50, 0x4E, 0x47]) }

    private func byte(_ offset: Int) throws -> Int {
        guard offset >= 0, offset < count else { throw CursorFile.Damaged() }
        return Int(self[startIndex + offset])
    }

    func uint16(at offset: Int) throws -> Int {
        try byte(offset) | byte(offset + 1) << 8
    }

    func uint32(at offset: Int) throws -> Int {
        try uint16(at: offset) | uint16(at: offset + 2) << 16
    }

    func bigEndianUInt32(at offset: Int) throws -> Int {
        try byte(offset) << 24 | byte(offset + 1) << 16 | byte(offset + 2) << 8 | byte(offset + 3)
    }
}
