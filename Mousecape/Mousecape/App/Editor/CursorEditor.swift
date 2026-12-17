import AppKit
import Observation
import SwiftUI

/// State and actions of the drawing editor.
@Observable
final class CursorEditor {
    enum Tool: String, CaseIterable, Identifiable {
        case pencil, brush, eraser, fill, line, rectangle, ellipse, move, select, eyedropper, hotSpot

        var id: Self { self }

        var name: String {
            switch self {
            case .pencil: "Pencil"
            case .brush: "Brush"
            case .eraser: "Eraser"
            case .fill: "Fill"
            case .line: "Line"
            case .rectangle: "Rectangle"
            case .ellipse: "Ellipse"
            case .move: "Move"
            case .select: "Select"
            case .eyedropper: "Pick Color"
            case .hotSpot: "Click Point"
            }
        }

        var symbol: String {
            switch self {
            case .pencil: "pencil"
            case .brush: "paintbrush.pointed"
            case .eraser: "eraser"
            case .fill: "drop.fill"
            case .line: "line.diagonal"
            case .rectangle: "rectangle"
            case .ellipse: "circle"
            case .move: "arrow.up.and.down.and.arrow.left.and.right"
            case .select: "rectangle.dashed"
            case .eyedropper: "eyedropper"
            case .hotSpot: "scope"
            }
        }

        var key: Character {
            switch self {
            case .pencil: "n"
            case .brush: "b"
            case .eraser: "e"
            case .fill: "g"
            case .line: "l"
            case .rectangle: "u"
            case .ellipse: "o"
            case .move: "v"
            case .select: "m"
            case .eyedropper: "i"
            case .hotSpot: "h"
            }
        }

        /// Whether the size slider matters.
        var hasSize: Bool { [.pencil, .brush, .eraser, .line, .rectangle, .ellipse].contains(self) }
        var isShape: Bool { [.rectangle, .ellipse].contains(self) }
    }

    /// Where an existing cursor came from, so it goes back there.
    struct Origin {
        let cape: CapeModel.ID
        let name: String
        let slot: String
    }

    private(set) var drawing = Drawing(side: 32)
    var origin: Origin?

    var tool = Tool.pencil
    var color = Color(.sRGB, red: 0.49, green: 0.83, blue: 0.99)
    var brushSize = 1.0
    var fillsShapes = false
    var mirrorsHorizontally = false
    var showsOnionSkin = false
    var showsGrid = true
    private(set) var selection: CGRect?

    private(set) var frameIndex = 0
    private(set) var layerIndex = 0
    var isPlaying = false

    private var undoStack: [Drawing] = []
    private var redoStack: [Drawing] = []
    private static let undoLimit = 100

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var frame: Drawing.Frame { drawing.frames[frameIndex] }
    var layer: Drawing.Layer { frame.layers[layerIndex] }
    var nsColor: NSColor { NSColor(color).usingColorSpace(.sRGB) ?? .black }

    init() {
        if let data = try? Data(contentsOf: Self.draftURL), let draft = try? PropertyListDecoder().decode(Drawing.self, from: data) { drawing = draft }
    }

    // MARK: Documents

    private static var draftURL: URL { .applicationSupportDirectory.appending(path: "Mousecape/Drawing.plist") }

    /// Keeps unfinished work, layers included, for the next launch.
    func saveDraft() {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? encoder.encode(drawing).write(to: Self.draftURL, options: .atomic)
    }

    func open(_ new: Drawing, origin: Origin? = nil) {
        // Opening can be undone as well, in case the last drawing was still wanted
        if !drawing.isEmpty { remember() } else { undoStack = []; redoStack = [] }
        drawing = new
        self.origin = origin
        frameIndex = 0
        layerIndex = new.frames[0].layers.count - 1
        selection = nil
        isPlaying = false
        brushSize = max((Double(new.side) / 32).rounded(), 1)
    }

    // MARK: Undo

    private func remember() {
        undoStack.append(drawing)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack = []
    }

    /// Makes one undoable change.
    func change(_ body: (inout Drawing) -> Void) {
        var new = drawing
        body(&new)
        guard new != drawing else { return }
        remember()
        drawing = new
        clampIndices()
    }

    func undo() {
        guard stroke == nil, let last = undoStack.popLast() else { return }
        redoStack.append(drawing)
        drawing = last
        clampIndices()
    }

    func redo() {
        guard stroke == nil, let next = redoStack.popLast() else { return }
        undoStack.append(drawing)
        drawing = next
        clampIndices()
    }

    private func clampIndices() {
        frameIndex = min(frameIndex, drawing.frames.count - 1)
        layerIndex = min(layerIndex, drawing.frames[frameIndex].layers.count - 1)
        if let selection, selection.maxX > Double(drawing.side) || selection.maxY > Double(drawing.side) { self.selection = nil }
    }

    // MARK: Drawing

    private struct Stroke {
        let before: Drawing
        let start: CGPoint
        var last: CGPoint
        let isErasing: Bool
    }

    @ObservationIgnored private var stroke: Stroke?

    /// Handles a press or drag at a position in pixels.
    func drag(to point: CGPoint, constrained: Bool = false) {
        let isStart = stroke == nil
        if isStart {
            isPlaying = false
            // Nothing would be visible on a hidden layer
            if !layer.isVisible, ![.select, .eyedropper, .hotSpot].contains(tool) { drawing.frames[frameIndex].layers[layerIndex].isVisible = true }
            stroke = Stroke(before: drawing, start: point, last: point, isErasing: tool == .eraser)
        }
        guard let stroke else { return }
        let base = stroke.before.frames[frameIndex].layers[layerIndex].bitmap
        let pixel = CGPoint(x: point.x.rounded(.down), y: point.y.rounded(.down))

        switch tool {
        case .pencil, .brush, .eraser:
            edit { drawSegment(on: &$0, from: stroke.last, to: point) }
        case .fill:
            if isStart { edit { $0.fill(x: Int(pixel.x), y: Int(pixel.y), with: nsColor, tolerance: 24, inside: selection) } }
        case .line, .rectangle, .ellipse:
            edit {
                $0 = base
                drawShape(on: &$0, from: stroke.start, to: point, constrained: constrained)
            }
        case .move:
            let dx = Int((point.x - stroke.start.x).rounded()), dy = Int((point.y - stroke.start.y).rounded())
            edit { $0 = base.moved(dx: dx, dy: dy, inside: selection) }
        case .select:
            let side = Double(drawing.side)
            func limited(_ value: CGFloat) -> CGFloat { min(max(value, 0), side) }
            let x = [limited(stroke.start.x), limited(point.x)].sorted(), y = [limited(stroke.start.y), limited(point.y)].sorted()
            selection = CGRect(x: x[0].rounded(.down), y: y[0].rounded(.down), width: x[1].rounded(.up) - x[0].rounded(.down), height: y[1].rounded(.up) - y[0].rounded(.down))
        case .eyedropper:
            if let picked = drawing.composite(frameIndex).color(Int(pixel.x), Int(pixel.y)) { color = Color(nsColor: picked.withAlphaComponent(1)) }
        case .hotSpot:
            // Half pixels allow the exact center of an even-sized cursor
            let limit = Double(drawing.side) - 0.5
            drawing.hotSpot = CGPoint(x: min(max((point.x * 2).rounded() / 2, 0), limit), y: min(max((point.y * 2).rounded() / 2, 0), limit))
        }
        self.stroke?.last = point
    }

    func endDrag() {
        guard let stroke else { return }
        self.stroke = nil
        if tool == .select {
            // A click without dragging clears the selection
            if abs(stroke.last.x - stroke.start.x) < 1, abs(stroke.last.y - stroke.start.y) < 1 { selection = nil }
            return
        }
        if tool == .move, let old = selection {
            selection = old.offsetBy(dx: (stroke.last.x - stroke.start.x).rounded(), dy: (stroke.last.y - stroke.start.y).rounded())
                .intersection(CGRect(x: 0, y: 0, width: drawing.side, height: drawing.side))
            if selection?.isEmpty != false { selection = nil }
        }
        guard drawing != stroke.before else { return }
        let after = drawing
        drawing = stroke.before
        remember()
        drawing = after
    }

    private func edit(_ body: (inout Bitmap) -> Void) {
        body(&drawing.frames[frameIndex].layers[layerIndex].bitmap)
    }

    /// Runs drawing code once, or twice when mirrored, limited to the selection.
    private func paint(on bitmap: inout Bitmap, _ body: (CGContext) -> Void) {
        let side = Double(bitmap.side)
        bitmap.withContext { context in
            if let selection { context.clip(to: selection) }
            body(context)
            if mirrorsHorizontally {
                context.translateBy(x: side, y: 0)
                context.scaleBy(x: -1, y: 1)
                body(context)
            }
        }
    }

    private func drawSegment(on bitmap: inout Bitmap, from start: CGPoint, to end: CGPoint) {
        let isErasing = tool == .eraser
        if tool == .brush {
            paint(on: &bitmap) { context in
                context.setStrokeColor(nsColor.cgColor)
                context.setLineCap(.round)
                context.setLineWidth(brushSize)
                context.move(to: start)
                // A dot needs some length to be drawn
                context.addLine(to: start == end ? CGPoint(x: end.x + 0.01, y: end.y) : end)
                context.strokePath()
            }
        } else {
            let size = brushSize.rounded()
            paint(on: &bitmap) { context in
                context.setShouldAntialias(false)
                context.setBlendMode(isErasing ? .clear : .normal)
                context.setFillColor(nsColor.cgColor)
                for point in Self.pixels(from: start, to: end) { context.fill(Self.square(at: point, size: size)) }
            }
        }
    }

    private static func square(at point: CGPoint, size: Double) -> CGRect {
        let offset = ((size - 1) / 2).rounded(.down)
        return CGRect(x: point.x - offset, y: point.y - offset, width: size, height: size)
    }

    /// Every pixel on the way between two points, without gaps.
    static func pixels(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        var x = Int(start.x.rounded(.down)), y = Int(start.y.rounded(.down))
        let endX = Int(end.x.rounded(.down)), endY = Int(end.y.rounded(.down))
        let dx = abs(endX - x), dy = -abs(endY - y), stepX = x < endX ? 1 : -1, stepY = y < endY ? 1 : -1
        var error = dx + dy
        var pixels: [CGPoint] = []
        while true {
            pixels.append(CGPoint(x: x, y: y))
            if x == endX, y == endY { return pixels }
            let doubled = 2 * error
            if doubled >= dy { error += dy; x += stepX }
            if doubled <= dx { error += dx; y += stepY }
        }
    }

    private func drawShape(on bitmap: inout Bitmap, from start: CGPoint, to end: CGPoint, constrained: Bool) {
        var end = end
        if constrained {
            let dx = end.x - start.x, dy = end.y - start.y
            if tool == .line {
                let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * .pi / 4, length = hypot(dx, dy)
                end = CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
            } else {
                let length = max(abs(dx), abs(dy))
                end = CGPoint(x: start.x + (dx < 0 ? -length : length), y: start.y + (dy < 0 ? -length : length))
            }
        }
        let size = brushSize.rounded()
        paint(on: &bitmap) { context in
            context.setFillColor(nsColor.cgColor)
            context.setStrokeColor(nsColor.cgColor)
            if tool == .line {
                context.setShouldAntialias(false)
                for point in Self.pixels(from: start, to: end) { context.fill(Self.square(at: point, size: size)) }
                return
            }
            let left = min(start.x, end.x).rounded(.down), top = min(start.y, end.y).rounded(.down)
            let rect = CGRect(x: left, y: top, width: max(start.x, end.x).rounded(.down) - left + 1, height: max(start.y, end.y).rounded(.down) - top + 1)
            let path = tool == .rectangle ? CGPath(rect: rect, transform: nil) : CGPath(ellipseIn: rect, transform: nil)
            if tool == .rectangle { context.setShouldAntialias(false) }
            context.addPath(path)
            if fillsShapes {
                context.fillPath()
            } else {
                // The outline grows inward, so the shape stays within the dragged area
                let inner = rect.insetBy(dx: size, dy: size)
                if inner.width > 0, inner.height > 0, !inner.isNull {
                    context.addPath(tool == .rectangle ? CGPath(rect: inner, transform: nil) : CGPath(ellipseIn: inner, transform: nil))
                }
                context.fillPath(using: .evenOdd)
            }
        }
    }

    // MARK: Layers

    func selectLayer(_ index: Int) { layerIndex = index }

    func addLayer(image: CGImage? = nil, name: String? = nil) {
        guard frame.layers.count < 12 else { return }
        let bitmap = image.map { Bitmap(side: drawing.side, image: $0, isPixelated: max($0.width, $0.height) <= drawing.side) } ?? Bitmap(side: drawing.side)
        let index = layerIndex + 1
        change { $0.frames[frameIndex].layers.insert(Drawing.Layer(name: name ?? "Layer \(frame.layers.count + 1)", bitmap: bitmap), at: index) }
        layerIndex = index
    }

    func duplicateLayer() {
        guard frame.layers.count < 12 else { return }
        var copy = layer
        copy.id = UUID()
        copy.name += " Copy"
        change { $0.frames[frameIndex].layers.insert(copy, at: layerIndex + 1) }
        layerIndex += 1
    }

    func deleteLayer() {
        guard frame.layers.count > 1 else { return }
        change { $0.frames[frameIndex].layers.remove(at: layerIndex) }
    }

    func moveLayer(by offset: Int) {
        let target = layerIndex + offset
        guard frame.layers.indices.contains(target) else { return }
        change { $0.frames[frameIndex].layers.swapAt(layerIndex, target) }
        layerIndex = target
    }

    func updateLayer(_ index: Int, _ body: (inout Drawing.Layer) -> Void) {
        change { body(&$0.frames[frameIndex].layers[index]) }
    }

    // MARK: Frames

    func selectFrame(_ index: Int) {
        frameIndex = min(max(index, 0), drawing.frames.count - 1)
        layerIndex = min(layerIndex, frame.layers.count - 1)
    }

    var canAddFrame: Bool { drawing.frames.count < ImportedImages.maximumFrames }

    func addFrame(copying: Bool) {
        guard canAddFrame else { return }
        var new = copying ? frame : Drawing(side: drawing.side).frames[0]
        new.id = UUID()
        for index in new.layers.indices { new.layers[index].id = UUID() }
        change { $0.frames.insert(new, at: frameIndex + 1) }
        selectFrame(frameIndex + 1)
    }

    func deleteFrame() {
        guard drawing.frames.count > 1 else { return }
        change { $0.frames.remove(at: frameIndex) }
    }

    func moveFrame(by offset: Int) {
        let target = frameIndex + offset
        guard drawing.frames.indices.contains(target) else { return }
        change { $0.frames.swapAt(frameIndex, target) }
        frameIndex = target
    }

    // MARK: Effects

    enum Effect: String, CaseIterable, Identifiable {
        case flipHorizontal = "Flip Horizontally"
        case flipVertical = "Flip Vertically"
        case rotate = "Rotate Right"
        case outline = "Outline in Current Color"
        case shadow = "Add Shadow"
        case clear = "Clear"

        var id: Self { self }
        var symbol: String {
            switch self {
            case .flipHorizontal: "arrow.left.and.right.righttriangle.left.righttriangle.right"
            case .flipVertical: "arrow.up.and.down.righttriangle.up.righttriangle.down"
            case .rotate: "rotate.right"
            case .outline: "square.dashed.inset.filled"
            case .shadow: "shadow"
            case .clear: "trash"
            }
        }
    }

    /// Changes the current layer, or that layer in every frame.
    func apply(_ effect: Effect, toAllFrames: Bool) {
        let color = nsColor, selection = selection
        change { drawing in
            for frame in toAllFrames ? Array(drawing.frames.indices) : [frameIndex] where drawing.frames[frame].layers.indices.contains(layerIndex) {
                let bitmap = drawing.frames[frame].layers[layerIndex].bitmap
                drawing.frames[frame].layers[layerIndex].bitmap = switch effect {
                case .flipHorizontal: bitmap.flippedHorizontally()
                case .flipVertical: bitmap.flippedVertically()
                case .rotate: bitmap.rotatedClockwise()
                case .outline: bitmap.outlined(with: color)
                case .shadow: bitmap.shadowed()
                case .clear: Self.cleared(bitmap, inside: selection)
                }
            }
        }
    }

    private static func cleared(_ bitmap: Bitmap, inside selection: CGRect?) -> Bitmap {
        guard let selection else { return Bitmap(side: bitmap.side) }
        var bitmap = bitmap
        bitmap.withContext { $0.clear(selection) }
        return bitmap
    }
}
