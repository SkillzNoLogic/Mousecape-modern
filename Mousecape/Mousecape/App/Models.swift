import AppKit
import Observation
import SwiftUI

/// Forwards key-value observing on the Objective-C models to a closure.
final class KeyValueObserver: NSObject {
    private let object: NSObject
    private let keys: [String]
    private let onChange: (String) -> Void

    init(_ object: NSObject, keys: [String], onChange: @escaping (String) -> Void) {
        self.object = object
        self.keys = keys
        self.onChange = onChange
        super.init()
        keys.forEach { object.addObserver(self, forKeyPath: $0, options: [], context: nil) }
    }

    func invalidate() {
        keys.forEach { object.removeObserver(self, forKeyPath: $0) }
    }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        // The models are only ever changed on the main thread.
        MainActor.assumeIsolated { onChange(keyPath ?? "") }
    }
}

// MARK: - Cursor

/// Observable wrapper around `MCCursor`, so SwiftUI follows edits and undo.
@Observable
final class CursorModel: Identifiable {
    @ObservationIgnored let cursor: MCCursor
    @ObservationIgnored private var observer: KeyValueObserver?
    @ObservationIgnored private var cachedStill: CGImage?
    @ObservationIgnored private var cachedPalette: [Color]?
    private var revision = 0

    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }

    init(_ cursor: MCCursor) {
        self.cursor = cursor
        observer = KeyValueObserver(cursor, keys: ["identifier", "frameDuration", "frameCount", "size", "hotSpot", "representations"]) { [weak self] _ in
            self?.cachedStill = nil
            if let self { Self.unpacked.removeObject(forKey: self) }
            self?.cachedPalette = nil
            self?.revision += 1
        }
    }

    func invalidate() {
        observer?.invalidate()
        observer = nil
    }

    private func tracked<T>(_ value: T) -> T {
        _ = revision
        return value
    }

    var identifier: String {
        get { tracked(cursor.identifier ?? "") }
        set { if newValue != cursor.identifier { cursor.identifier = newValue } }
    }

    var kind: CursorKind { .kind(for: identifier) }

    var size: CGSize {
        get { tracked(cursor.size) }
        set {
            let old = cursor.size
            let new = CGSize(width: min(max(newValue.width, 1), 256), height: min(max(newValue.height, 1), 256))
            guard new != old else { return }
            cursor.size = new
            // Keep the hot spot on the same part of the image
            if old.width > 0, old.height > 0 {
                hotSpot = CGPoint(x: hotSpot.x * new.width / old.width, y: hotSpot.y * new.height / old.height)
            }
        }
    }

    var hotSpot: CGPoint {
        get { tracked(cursor.hotSpot) }
        set {
            let point = CGPoint(x: min(max(newValue.x, 0), max(size.width - 1, 0)),
                                y: min(max(newValue.y, 0), max(size.height - 1, 0)))
            if point != cursor.hotSpot { cursor.hotSpot = point }
        }
    }

    var frameCount: Int {
        get { tracked(Int(cursor.frameCount)) }
        set {
            let count = min(max(newValue, 1), ImportedImages.maximumFrames)
            guard count != frameCount else { return }
            cursor.frameCount = UInt(count)
            // The stored image is a stack of frames, so the height of one frame follows from the count
            if let rep = largestRep, rep.pixelsWide > 0 {
                let scale = Double(rep.pixelsWide) / size.width
                size = CGSize(width: size.width, height: Double(rep.pixelsHigh) / Double(count) / scale)
            }
        }
    }

    var frameDuration: Double {
        get { tracked(cursor.frameDuration) }
        set {
            let duration = min(max(newValue, 0.01), 10)
            if duration != cursor.frameDuration { cursor.frameDuration = duration }
        }
    }

    // MARK: Images

    static let standardScales: [MCCursorScale] = [.scale100, .scale200, .scale500, .scale1000]

    /// Unpacked animations, which the system may drop at any time.
    private static let unpacked: NSCache<CursorModel, NSArray> = {
        let cache = NSCache<CursorModel, NSArray>()
        cache.totalCostLimit = 24_000_000
        return cache
    }()

    private var scales: [Int] { tracked(cursor.scales.compactMap { Int($0) }.sorted()) }

    private func rep(_ scale: Int) -> NSBitmapImageRep? {
        MCCursorScale(rawValue: UInt(scale)).flatMap { cursor.representation(for: $0) as? NSBitmapImageRep }
    }

    private var largestRep: NSBitmapImageRep? { scales.last.flatMap(rep) }

    /// Enough for the largest preview in the app on a Retina display.
    private var previewScale: Int? { scales.first { $0 >= 500 } ?? scales.last }

    var hasImage: Bool { !scales.isEmpty }
    var hasHighResolution: Bool { (scales.last ?? 0) >= 200 }

    /// Every frame from the sharpest image. Takes a lot of memory for long animations, so don't keep it around.
    var frames: [CGImage] { Self.frames(of: largestRep, count: frameCount) }

    /// The first frame, sized for previews.
    var still: CGImage? {
        _ = revision
        if let cachedStill { return cachedStill }
        cachedStill = autoreleasepool { Self.copies(of: previewScale.flatMap(rep), count: frameCount, limit: 1).first }
        return cachedStill
    }

    /// All frames, sized for previews.
    var animation: [CGImage] {
        _ = revision
        guard frameCount > 1 else { return [still].compactMap { $0 } }
        if let known = Self.unpacked.object(forKey: self) as? [CGImage] { return known }
        let frames = autoreleasepool { Self.copies(of: previewScale.flatMap(rep), count: frameCount, limit: .max) }
        Self.unpacked.setObject(frames as NSArray, forKey: self, cost: frames.reduce(0) { $0 + $1.bytesPerRow * $1.height })
        return frames
    }

    func firstFrame(for scale: MCCursorScale) -> CGImage? {
        guard scales.contains(Int(scale.rawValue)) else { return nil }
        return autoreleasepool { Self.copies(of: rep(Int(scale.rawValue)), count: frameCount, limit: 1).first }
    }

    /// Frames that don't keep the whole image they were cut from in memory.
    private static func copies(of rep: NSBitmapImageRep?, count: Int, limit: Int) -> [CGImage] {
        frames(of: rep, count: count).prefix(limit).compactMap { frame in
            let context = CGContext(data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
            return context?.makeImage()
        }
    }

    /// The cursor's most prominent colors, or none if it is black and white.
    var palette: [Color] {
        _ = revision
        if let cachedPalette { return cachedPalette }
        let palette = still.map(Self.palette) ?? []
        cachedPalette = palette
        return palette
    }

    private static func palette(of image: CGImage) -> [Color] {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        // Weigh twelve bands of hue by how much vivid color falls in each
        var weights = [Double](repeating: 0, count: 12)
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] > 100 {
            let alpha = Double(pixels[index + 3])
            let color = NSColor(srgbRed: Double(pixels[index]) / alpha, green: Double(pixels[index + 1]) / alpha,
                                blue: Double(pixels[index + 2]) / alpha, alpha: 1)
            if color.saturationComponent > 0.3, color.brightnessComponent > 0.3 {
                weights[min(Int(color.hueComponent * 12), 11)] += color.saturationComponent * color.brightnessComponent
            }
        }
        return weights.enumerated().filter { $0.element > 2 }.sorted { $0.element > $1.element }.prefix(2).map {
            Color(hue: (Double($0.offset) + 0.5) / 12, saturation: 0.75, brightness: 0.95)
        }
    }

    private static func frames(of rep: NSBitmapImageRep?, count: Int) -> [CGImage] {
        guard let image = rep?.cgImage, count > 0, image.height >= count else { return [] }
        if count == 1 { return [image] }
        let height = image.height / count
        return (0..<count).compactMap {
            image.cropping(to: CGRect(x: 0, y: $0 * height, width: image.width, height: height))
        }
    }

    /// Replaces the cursor's artwork, working out the resolution and frame layout from the image.
    func replaceImages(with imported: ImportedImages) throws {
        var images = imported
        // A much taller than wide image is almost certainly a stack of square frames
        if images.frames.count == 1, images.height % images.width == 0 {
            let ratio = images.height / images.width
            if (3...ImportedImages.maximumFrames).contains(ratio), let split = images.split(into: ratio) {
                images = split
            }
        }
        if images.width > 640 {
            images = images.resized(toWidth: 320)
        }

        // Pick the scale that brings the cursor closest to the usual 32 points
        let scale = Self.standardScales.min {
            abs(log2(Double(images.width) / (Double($0.rawValue) / 100) / 32)) < abs(log2(Double(images.width) / (Double($1.rawValue) / 100) / 32))
        }!
        guard let rep = images.stacked() else { throw MousecapeError("The image couldn’t be converted.") }

        removeAllImages()
        store(rep, images: images, scale: scale)
        hotSpot = hotSpot // clamp to the new size
    }

    /// Sets the artwork for one resolution, leaving the others alone.
    func setImages(_ imported: ImportedImages, for scale: MCCursorScale) throws {
        var images = imported
        let hasOthers = scales.contains { $0 != Int(scale.rawValue) }
        if hasOthers {
            if images.frames.count == 1, frameCount > 1 {
                images = images.split(into: frameCount) ?? images
            }
            guard images.frames.count == frameCount else {
                throw MousecapeError("The other resolutions of this cursor have \(frameCount) frame\(frameCount == 1 ? "" : "s"), so this one needs the same number.")
            }
            let expected = size.height / size.width
            guard abs(Double(images.height) / Double(images.width) - expected) < 0.1 * expected else {
                throw MousecapeError("This image has different proportions than the cursor’s other resolutions.")
            }
            // Files are matched to a resolution by pixel width when a cape is opened
            let width = Int((size.width * Double(scale.rawValue) / 100).rounded())
            if images.width != width { images = images.resized(toWidth: width) }
        }
        guard let rep = images.stacked() else { throw MousecapeError("The image couldn’t be converted.") }
        store(rep, images: images, scale: scale)
    }

    /// Replaces everything about the cursor with a converted `.ani` or `.cur` file.
    func replaceImages(with artwork: CursorImport.Artwork, hotSpot: CGPoint) {
        removeAllImages()
        // Before the images, because the model derives the cursor size from both
        cursor.frameCount = UInt(artwork.frameCount)
        frameDuration = artwork.frameDuration
        for (scale, rep) in artwork.representations { cursor.setRepresentation(rep, for: scale) }
        size = artwork.size
        self.hotSpot = hotSpot
    }

    private func removeAllImages() {
        for scale in scales {
            if let old = MCCursorScale(rawValue: UInt(scale)) { cursor.removeRepresentation(for: old) }
        }
    }

    private func store(_ rep: NSBitmapImageRep, images: ImportedImages, scale: MCCursorScale) {
        // The model derives the cursor size from the first image and the frame count, so set the count first
        if images.frames.count != Int(cursor.frameCount) { cursor.frameCount = UInt(images.frames.count) }
        if let duration = images.frameDuration { frameDuration = duration }
        else if images.frames.count > 1, frameDuration >= 1 { frameDuration = 0.1 }
        cursor.setRepresentation(rep, for: scale)
    }

    func removeImage(for scale: MCCursorScale) {
        cursor.removeRepresentation(for: scale)
    }
}

// MARK: - Cape

/// Observable wrapper around `MCCursorLibrary`.
@Observable
final class CapeModel: Identifiable {
    @ObservationIgnored let library: MCCursorLibrary
    @ObservationIgnored private var observer: KeyValueObserver?
    @ObservationIgnored var onRename: (() -> Void)?
    private var revision = 0
    private(set) var cursors: [CursorModel] = []

    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }

    init(_ library: MCCursorLibrary) {
        self.library = library
        observer = KeyValueObserver(library, keys: ["name", "author", "identifier", "version", "hiDPI", "playsAnimation", "dirty", "cursors"]) { [weak self] key in
            guard let self else { return }
            if key == "cursors" { self.reloadCursors() }
            if key == "name" { self.onRename?() }
            self.revision += 1
        }
        reloadCursors()
    }

    func invalidate() {
        observer?.invalidate()
        observer = nil
        cursors.forEach { $0.invalidate() }
    }

    private func reloadCursors() {
        let current = (library.cursors as? Set<MCCursor>).map(Array.init) ?? []
        let known = Dictionary(uniqueKeysWithValues: cursors.map { (ObjectIdentifier($0.cursor), $0) })
        let updated = current.map { known[ObjectIdentifier($0)] ?? CursorModel($0) }
        let kept = Set(updated.map(\.id))
        cursors.filter { !kept.contains($0.id) }.forEach { $0.invalidate() }
        cursors = updated
    }

    private func tracked<T>(_ value: T) -> T {
        _ = revision
        return value
    }

    var name: String {
        get { tracked(library.name ?? "") }
        set { if newValue != library.name, !newValue.isEmpty { library.name = newValue } }
    }

    var author: String {
        get { tracked(library.author ?? "") }
        set { if newValue != library.author { library.author = newValue } }
    }

    var version: Double {
        get { tracked(library.version?.doubleValue ?? 1) }
        set { if newValue != library.version?.doubleValue { library.version = NSNumber(value: newValue) } }
    }

    /// Off to apply animated cursors as their first frame.
    var playsAnimation: Bool {
        get { tracked(library.playsAnimation) }
        set { if newValue != library.playsAnimation { library.playsAnimation = newValue } }
    }

    var hasAnimation: Bool { cursors.contains { $0.frameCount > 1 } }

    /// Doubles as the file name, so it has to be unique and free of slashes.
    var identifier: String {
        get { tracked(library.identifier ?? "") }
        set {
            let value = newValue.trimmingCharacters(in: .whitespaces)
            guard value != library.identifier, !value.isEmpty, !value.contains("/"), !value.hasPrefix(".") else { return }
            if let others = library.library?.capes(withIdentifier: value), !others.isEmpty { return }
            library.identifier = value
        }
    }

    var isDirty: Bool { tracked(library.isDirty) }
    var isHighResolution: Bool { cursors.contains { $0.hasHighResolution } }

    var sortedCursors: [CursorModel] {
        cursors.sorted {
            let (a, b) = (CursorKind.sortIndex(of: $0.identifier), CursorKind.sortIndex(of: $1.identifier))
            return a == b ? $0.identifier < $1.identifier : a < b
        }
    }

    /// The cursor that represents the cape in lists and headers.
    var coverCursor: CursorModel? {
        let usable = sortedCursors.filter(\.hasImage)
        return usable.first { $0.identifier == CursorKind.arrowID } ?? usable.first
    }

    /// Colors for the glass and backdrop around this cape.
    var palette: [Color] {
        for cursor in [coverCursor].compactMap({ $0 }) + sortedCursors where !cursor.palette.isEmpty { return cursor.palette }
        return [.blue, .indigo]
    }

    /// Puts the same cursor in several slots.
    func fill(_ slots: [String], with artwork: CursorImport.Artwork, hotSpot: CGPoint) throws {
        for slot in slots { try update(slot) { $0.replaceImages(with: artwork, hotSpot: hotSpot) } }
    }

    /// Cursor types this cape doesn't replace yet.
    var unusedKinds: [CursorKind] {
        let used = Set(cursors.map(\.identifier))
        return CursorKind.all.filter { !used.contains($0.id) }
    }

    func cursor(for slot: String) -> CursorModel? {
        cursors.first { $0.identifier == slot }
    }

    /// Changes the cursor in a slot, adding it only once it has been filled in successfully.
    func update(_ slot: String, _ change: (CursorModel) throws -> Void) throws {
        if let existing = cursor(for: slot) { return try change(existing) }
        let cursor = MCCursor()
        cursor.identifier = slot
        let model = CursorModel(cursor)
        defer { model.invalidate() }
        try change(model)
        library.addCursor(cursor)
    }

    /// Goes back to the macOS cursor in these slots.
    func clear(_ slots: [String]) {
        for cursor in cursors where slots.contains(cursor.identifier) { library.removeCursor(cursor.cursor) }
    }
}
