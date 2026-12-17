import AppKit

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
    /// Small drawings are enlarged with hard edges, so they stay crisp on Retina displays.
    private var isPixelArt = false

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

    /// A finished drawing, imported the same way as a file.
    init?(drawing: Drawing, name: String) {
        let hotSpot = drawing.hotSpot
        let pictures = drawing.frames.indices.compactMap { index in
            drawing.composite(index).png.map { [CursorFile.Picture(width: drawing.side, height: drawing.side, hotSpot: hotSpot, data: $0)] }
        }
        guard pictures.count == drawing.frames.count, let thumbnail = drawing.composite(0).image else { return nil }
        let file = CursorFile(frames: pictures, steps: pictures.indices.map { CursorFile.Step(frame: $0, duration: 6) })
        let scale = Self.standardSize / Double(drawing.side)
        self.name = name
        self.thumbnail = thumbnail
        self.hotSpot = CGPoint(x: min(hotSpot.x * scale, Self.standardSize - 1), y: min(hotSpot.y * scale, Self.standardSize - 1))
        suggestedKind = nil
        files = [file]
        frames = Array(pictures.indices)
        frameCount = pictures.count
        frameDuration = drawing.frameDuration
        originalStepCount = pictures.count
        size = CGSize(width: Self.standardSize, height: Self.standardSize)
        isPixelArt = drawing.side <= 64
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
            guard scale.rawValue <= limit.rawValue else { return nil }
            // A long animation at the largest size would take hundreds of megabytes
            guard scale.rawValue <= 200 || width * width * 4 * frames.count <= 64_000_000 else { return nil }
            let isSharp = scale == .scale100 || Double(largest) >= 0.75 * Double(width)
            let isEnlarged = isPixelArt && width > largest && width % largest == 0 && scale.rawValue <= 500
            guard isSharp || isEnlarged else { return nil }
            guard let rep = try images(width: width).resized(toWidth: width, isPixelated: isEnlarged).stacked() else {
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
