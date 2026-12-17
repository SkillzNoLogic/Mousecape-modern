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

    private init(frames: [[Picture]], steps: [Step]) {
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

// MARK: - Import

/// A cursor file waiting for its hot spot and slot to be confirmed.
///
/// Pictures are decoded on request, so a folder with hundreds of files stays small in memory.
struct CursorImport: Identifiable {
    let id = UUID()
    let name: String
    let suggestedKind: CursorKind?
    let thumbnail: CGImage
    let frameCount: Int
    let frameDuration: Double
    let originalStepCount: Int
    /// In points.
    let size: CGSize
    let hotSpot: CGPoint

    private let files: [CursorFile]
    private let frames: [Int]

    /// Finished images for a cursor, which can be shared by any number of slots.
    struct Artwork {
        let representations: [(scale: MCCursorScale, rep: NSBitmapImageRep)]
        let frameCount: Int
        let frameDuration: Double
        let size: CGSize
    }

    /// The standard size of a cursor, in points.
    private static let standardSize = 32.0

    /// Files that are the same cursor in different sizes, such as “Hand_32” and “Hand_64”, become one import.
    /// Unreadable files are returned by name so the rest of a set can still be used.
    ///
    /// `roles` assigns files to slots by lowercase file name; other files are matched by their name.
    static func read(_ urls: [URL], roles: [String: String] = [:]) -> (imports: [CursorImport], failed: [String]) {
        var groups: [(name: String, fullName: String, files: [CursorFile], slot: String?)] = []
        var failed: [String] = []
        for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            guard let file = try? CursorFile(contentsOf: url) else {
                failed.append(url.lastPathComponent)
                continue
            }
            let fullName = url.deletingPathExtension().lastPathComponent
            let name = fullName.replacing(/[\s_-]*\d{2,3}(px)?([-_x,]\d{2,3}(px)?)*$/, with: "")
            if name != fullName, let index = groups.firstIndex(where: { $0.name == name && $0.files[0].hasSameTiming(as: file) }) {
                groups[index].files.append(file)
                groups[index].slot = groups[index].slot ?? roles[url.lastPathComponent.lowercased()]
            } else {
                groups.append((name.isEmpty ? fullName : name, fullName, [file], roles[url.lastPathComponent.lowercased()]))
            }
        }
        // A number only means a size when there are several; on its own it can be part of the name
        for index in groups.indices where groups[index].files.count == 1 { groups[index].name = groups[index].fullName }
        // The name of the set itself may contain a role, as in “Link” from Zelda, so only look at what differs
        let shared = groups.count > 1 ? commonName(of: groups.map(\.name)) ?? "" : ""
        let imports = groups.compactMap { group in
            let ownName = group.name.hasPrefix(shared) && group.name != shared ? String(group.name.dropFirst(shared.count)) : group.name
            let kind = group.slot.map { $0.isEmpty ? nil : CursorKind.kind(for: $0) } ?? CursorKind.suggestion(forFileName: ownName.trimmingCharacters(in: CharacterSet(charactersIn: " -_.")))
            let cursor = CursorImport(name: group.name, files: group.files, suggestedKind: kind)
            if cursor == nil { failed.append(group.name) }
            return cursor
        }
        return (imports, failed)
    }

    private init?(name: String, files: [CursorFile], suggestedKind: CursorKind?) {
        let (frames, duration) = files[0].evenSteps(limit: ImportedImages.maximumFrames)
        let largest = Self.picture(in: files, frame: frames[0], width: .max)
        guard let thumbnail = Self.picture(in: files, frame: frames[0], width: 64).decoded() else { return nil }

        let scale = Self.standardSize / Double(max(largest.width, largest.height))
        size = CGSize(width: max((Double(largest.width) * scale).rounded(), 1), height: max((Double(largest.height) * scale).rounded(), 1))
        hotSpot = CGPoint(x: min((largest.hotSpot.x * scale * 2).rounded() / 2, size.width - 1),
                          y: min((largest.hotSpot.y * scale * 2).rounded() / 2, size.height - 1))
        self.thumbnail = thumbnail
        self.name = name
        self.files = files
        self.frames = frames
        frameCount = frames.count
        frameDuration = duration
        originalStepCount = files[0].steps.count
        self.suggestedKind = suggestedKind
    }

    /// The smallest picture that is at least as wide as asked for, or the largest there is.
    private static func picture(in files: [CursorFile], frame: Int, width: Int) -> CursorFile.Picture {
        let all = files.flatMap { $0.frames[frame] }.sorted { ($0.width, $0.data.count) < ($1.width, $1.data.count) }
        let width = all.first { $0.width >= width }?.width ?? all.last!.width
        return all.last { $0.width == width }!
    }

    private func images(width: Int) throws -> ImportedImages {
        let decoded = try frames.map { frame in
            guard let image = Self.picture(in: files, frame: frame, width: width).decoded() else {
                throw MousecapeError("The pictures in “\(name)” can’t be read.")
            }
            return image
        }
        return ImportedImages(frames: decoded, frameDuration: frameDuration)
    }

    /// The sharpest version of every frame.
    func preview() throws -> [CGImage] {
        try images(width: .max).frames
    }

    func artwork(upTo limit: MCCursorScale = .scale1000) throws -> Artwork {
        let largest = Self.picture(in: files, frame: frames[0], width: .max).width
        let representations: [(MCCursorScale, NSBitmapImageRep)] = try CursorModel.standardScales.compactMap { scale in
            let width = Int(size.width) * Int(scale.rawValue) / 100
            // Skip resolutions that would only be a blurry enlargement
            guard scale.rawValue <= limit.rawValue, scale == .scale100 || Double(largest) >= 0.75 * Double(width) else { return nil }
            guard let rep = try images(width: width).resized(toWidth: width).stacked() else {
                throw MousecapeError("“\(name)” couldn’t be converted.")
            }
            return (scale, rep)
        }
        return Artwork(representations: representations, frameCount: frameCount, frameDuration: frameDuration, size: size)
    }

    /// What the names have in common, used to name a cape made from a whole set.
    static func commonName(of imports: [CursorImport]) -> String? {
        commonName(of: imports.map(\.name))
    }

    private static func commonName(of names: [String]) -> String? {
        guard let first = names.first else { return nil }
        guard names.count > 1 else { return first }
        var prefix = names.dropFirst().reduce(first) { $0.commonPrefix(with: $1, options: .caseInsensitive) }
        // Don't stop in the middle of a word
        if names.contains(where: { $0.dropFirst(prefix.count).first?.isLetter == true }) {
            prefix = String(prefix.reversed().drop { $0.isLetter || $0.isNumber }.reversed())
        }
        prefix = prefix.trimmingCharacters(in: CharacterSet(charactersIn: " -_.,([").union(.whitespaces))
        return prefix.count >= 3 ? prefix : nil
    }
}

private extension CursorFile {
    func hasSameTiming(as other: CursorFile) -> Bool {
        frames.count == other.frames.count && steps.map(\.duration) == other.steps.map(\.duration) && steps.map(\.frame) == other.steps.map(\.frame)
    }
}
