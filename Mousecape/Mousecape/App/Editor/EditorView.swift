import SwiftUI
import UniformTypeIdentifiers

/// Draws cursors pixel by pixel or with smooth strokes, in layers and animation frames.
struct EditorView: View {
    @Environment(LibraryStore.self) private var store
    @Bindable var editor: CursorEditor

    /// Screen points per pixel, or nil to fit the window.
    @State private var zoom: Double?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var effectsApplyToAllFrames = true

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ScrollView(showsIndicators: false) { tools }.frame(width: 150)
                CanvasArea(editor: editor, zoom: $zoom)
                ScrollView(showsIndicators: false) { LayersPanel(editor: editor) }.frame(width: 190)
            }
            FramesBar(editor: editor)
        }
        .padding([.horizontal, .bottom], 14)
        .navigationTitle("Draw")
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar { toolbar }
        .dropDestination(for: URL.self) { urls, _ in
            open(urls)
            return true
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.image] + .cursorFiles, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { open(urls) }
        }
        .fileExporter(isPresented: $isExporting, document: ExportedDrawing(editor.drawing),
                      contentType: editor.drawing.frames.count > 1 ? .animatedCursor : .png,
                      defaultFilename: editor.origin?.name ?? "My Cursor") { _ in }
        .onDisappear {
            editor.isPlaying = false
            store.saveDrawing()
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Undo", systemImage: "arrow.uturn.backward") { editor.undo() }.disabled(!editor.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { editor.redo() }.disabled(!editor.canRedo)
        }
        ToolbarItemGroup {
            Menu("New", systemImage: "doc.badge.plus") {
                Section("Blank") {
                    ForEach(Drawing.sides, id: \.self) { side in
                        Button("\(side) × \(side)") { editor.open(Drawing(side: side)) }
                    }
                }
                Menu("From a macOS Cursor") {
                    ForEach(CursorKind.all.filter { SystemCursor.image(for: $0.id) != nil }) { kind in
                        Button(kind.name) { if let drawing = SystemCursor.drawing(of: kind.id) { editor.open(drawing) } }
                    }
                }
            }
            .help("Start a new drawing")
            Button("Open Image", systemImage: "photo.badge.plus") { isImporting = true }
                .help("Add an image as a layer, or open a cursor file")
            Button("Export", systemImage: "square.and.arrow.up") { isExporting = true }
                .disabled(editor.drawing.isEmpty)
                .help("Save as a PNG, or as an .ani if it is animated")
        }
        ToolbarSpacer(.flexible)
        ToolbarItemGroup {
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { changeZoom(by: 0.5) }
            Button("Fit", systemImage: "arrow.up.left.and.down.right.magnifyingglass") { zoom = nil }.help("Fit the window")
            Button("Zoom In", systemImage: "plus.magnifyingglass") { changeZoom(by: 2) }
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("Use Cursor") { store.useDrawing() }
                .buttonStyle(.glassProminent)
                .help("Add this drawing to a cape")
        }
    }

    private func changeZoom(by factor: Double) {
        zoom = min(max((zoom ?? 512 / Double(editor.drawing.side)) * factor, 1), 48)
    }

    /// Cursor files replace the drawing; pictures are added to it.
    private func open(_ urls: [URL]) {
        let cursors = urls.filter { CursorFile.extensions.contains($0.pathExtension.lowercased()) }
        if !cursors.isEmpty {
            guard let file = CursorImport.read(cursors).imports.first, let images = try? file.preview() else {
                store.alert = .init(title: "That Cursor Can’t Be Opened", message: "The file couldn’t be read.")
                return
            }
            editor.open(Drawing(images: images, frameDuration: file.frameDuration, hotSpot: file.hotSpot, size: file.size))
            return
        }
        do {
            let images = try ImportedImages.read(urls)
            if images.frames.count > 1 {
                editor.open(Drawing(images: images.frames, frameDuration: images.frameDuration ?? 0.1, hotSpot: .zero,
                                    size: CGSize(width: images.width, height: images.height)))
            } else {
                editor.addLayer(image: images.frames[0], name: urls[0].deletingPathExtension().lastPathComponent)
            }
        } catch {
            store.alert = .init(title: "That Image Can’t Be Opened", message: error.localizedDescription)
        }
    }

    // MARK: Tools

    private var tools: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 6), count: 3), spacing: 6) {
                ForEach(CursorEditor.Tool.allCases) { tool in
                    Button { editor.tool = tool } label: {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 15))
                            .frame(width: 38, height: 34)
                            .background(editor.tool == tool ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.07)), in: .rect(cornerRadius: 9))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("\(tool.name) (\(String(tool.key).uppercased()))")
                    .accessibilityLabel(tool.name)
                    .accessibilityAddTraits(editor.tool == tool ? .isSelected : [])
                }
            }
            .panel()

            VStack(alignment: .leading, spacing: 10) {
                Text(editor.tool.name).font(.headline)
                if editor.tool.hasSize {
                    HStack {
                        Slider(value: $editor.brushSize, in: 1...max(Double(editor.drawing.side) / 4, 4))
                        Text("\(Int(editor.brushSize.rounded()))").monospacedDigit().frame(width: 24, alignment: .trailing)
                    }
                    .accessibilityLabel("Size")
                }
                if editor.tool.isShape { Toggle("Filled", isOn: $editor.fillsShapes) }
                Toggle("Mirror", isOn: $editor.mirrorsHorizontally).help("Draw on both sides at once")
                Toggle("Grid", isOn: $editor.showsGrid)
                if editor.tool == .hotSpot {
                    LabeledContent("At", value: "\(editor.drawing.hotSpot.x.formatted()), \(editor.drawing.hotSpot.y.formatted())")
                    Button("Center") {
                        let middle = Double(editor.drawing.side) / 2
                        editor.change { $0.hotSpot = CGPoint(x: middle, y: middle) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .controlSize(.small)
            .panel()

            VStack(spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Self.swatches, id: \.self) { hex in
                        Button { editor.color = Color(hex: hex) } label: {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(hex: hex))
                                .strokeBorder(.white.opacity(0.25))
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Color \(String(hex, radix: 16))")
                    }
                }
                ColorPicker("Custom", selection: $editor.color)
            }
            .frame(maxWidth: .infinity)
            .panel()

            Menu("Effects", systemImage: "sparkles") {
                ForEach(CursorEditor.Effect.allCases) { effect in
                    Button(effect.rawValue, systemImage: effect.symbol) { editor.apply(effect, toAllFrames: effectsApplyToAllFrames) }
                }
                Divider()
                Toggle("Apply to All Frames", isOn: $effectsApplyToAllFrames)
            }
            .buttonStyle(.glass)
        }
    }

    private static let swatches = [0xFFFFFF, 0x000000, 0x8E8E93, 0x7DD3FC, 0xF472B6, 0xFBBF24, 0x6EE7B7, 0x60A5FA, 0xEF4444, 0xF97316, 0xA855F7, 0x22C55E]
}

private extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

extension View {
    /// The smoked glass the editor's tools sit on.
    func panel() -> some View {
        padding(10).glassEffect(.regular.tint(.black.opacity(0.3)), in: .rect(cornerRadius: 18))
    }
}

// MARK: - Canvas

private struct CanvasArea: View {
    let editor: CursorEditor
    @Binding var zoom: Double?
    @FocusState private var isFocused: Bool
    @State private var pointer: CGPoint?
    @State private var zoomAtPinch: Double?

    var body: some View {
        GeometryReader { proxy in
            let side = Double(editor.drawing.side)
            let fitted = max(min(proxy.size.width, proxy.size.height) - 24, 64) / side
            let scale = zoom ?? fitted
            ScrollView([.horizontal, .vertical]) {
                canvas(scale: scale)
                    .frame(width: side * scale, height: side * scale)
                    .padding(12)
                    .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
            .scrollIndicators(zoom == nil ? .never : .automatic)
            .scrollDisabled(zoom == nil)
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if zoomAtPinch == nil { zoomAtPinch = scale }
                        zoom = min(max(zoomAtPinch! * value.magnification, 1), 48)
                    }
                    .onEnded { _ in zoomAtPinch = nil }
            )
        }
        .background(.black.opacity(0.25), in: .rect(cornerRadius: 22))
        .clipShape(.rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.1)) }
        .overlay(alignment: .topLeading) {
            Text("\(editor.drawing.side) × \(editor.drawing.side)" + (editor.origin.map { " · \($0.name)" } ?? ""))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(12)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(phases: .down) { press in
            guard press.modifiers.subtracting(.capsLock).isEmpty else { return .ignored }
            switch press.key {
            case .leftArrow: editor.selectFrame(editor.frameIndex - 1)
            case .rightArrow: editor.selectFrame(editor.frameIndex + 1)
            case .space: editor.isPlaying.toggle()
            case .delete, .deleteForward: editor.apply(.clear, toAllFrames: false)
            default:
                if press.characters == "[" { editor.brushSize = max(editor.brushSize - 1, 1); return .handled }
                if press.characters == "]" { editor.brushSize = min(editor.brushSize + 1, Double(editor.drawing.side) / 4); return .handled }
                guard let tool = CursorEditor.Tool.allCases.first(where: { String($0.key) == press.characters.lowercased() }) else { return .ignored }
                editor.tool = tool
            }
            return .handled
        }
    }

    private func canvas(scale: Double) -> some View {
        let drawing = editor.drawing, index = editor.frameIndex, side = drawing.side
        let image = drawing.composite(index).image
        let previous = editor.showsOnionSkin && !editor.isPlaying && index > 0 ? drawing.composite(index - 1).image : nil

        return Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            // Two grays at a fixed size on screen, so transparency reads the same at any zoom
            context.fill(Path(rect), with: .color(Color(white: 0.22)))
            var squares = Path()
            let check = max(scale >= 8 ? scale / 2 : 6, 4)
            for row in 0...Int(size.height / check) {
                for column in 0...Int(size.width / check) where (row + column).isMultiple(of: 2) {
                    squares.addRect(CGRect(x: Double(column) * check, y: Double(row) * check, width: check, height: check))
                }
            }
            context.fill(squares, with: .color(Color(white: 0.28)))

            if let previous {
                context.opacity = 0.3
                context.draw(Image(decorative: previous, scale: 1).interpolation(.none), in: rect)
                context.opacity = 1
            }
            if let image { context.draw(Image(decorative: image, scale: 1).interpolation(.none), in: rect) }
            guard !editor.isPlaying else { return }

            if editor.showsGrid, scale >= 7 {
                var lines = Path()
                for line in 1..<side {
                    let position = Double(line) * scale
                    lines.move(to: CGPoint(x: position, y: 0)); lines.addLine(to: CGPoint(x: position, y: size.height))
                    lines.move(to: CGPoint(x: 0, y: position)); lines.addLine(to: CGPoint(x: size.width, y: position))
                }
                context.stroke(lines, with: .color(.white.opacity(0.09)), lineWidth: 0.5)
            }
            if editor.mirrorsHorizontally {
                context.stroke(Path { $0.move(to: CGPoint(x: size.width / 2, y: 0)); $0.addLine(to: CGPoint(x: size.width / 2, y: size.height)) },
                               with: .color(.accentColor.opacity(0.7)), lineWidth: 1)
            }
            if let selection = editor.selection {
                let outline = Path(CGRect(x: selection.minX * scale, y: selection.minY * scale, width: selection.width * scale, height: selection.height * scale))
                context.stroke(outline, with: .color(.black), lineWidth: 1.5)
                context.stroke(outline, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
            }
            let mark = CGPoint(x: drawing.hotSpot.x * scale, y: drawing.hotSpot.y * scale)
            let radius = editor.tool == .hotSpot ? 8.0 : 5
            let circle = Path(ellipseIn: CGRect(x: mark.x - radius, y: mark.y - radius, width: radius * 2, height: radius * 2))
            context.fill(circle, with: .color(.red.opacity(editor.tool == .hotSpot ? 1 : 0.6)))
            context.stroke(circle, with: .color(.white), lineWidth: 1.5)

            if let pointer, editor.tool.hasSize {
                let brush = editor.brushSize.rounded()
                let shape: Path
                if editor.tool == .brush {
                    let radius = editor.brushSize * scale / 2
                    shape = Path(ellipseIn: CGRect(x: pointer.x - radius, y: pointer.y - radius, width: radius * 2, height: radius * 2))
                } else {
                    let offset = ((brush - 1) / 2).rounded(.down)
                    shape = Path(CGRect(x: ((pointer.x / scale).rounded(.down) - offset) * scale, y: ((pointer.y / scale).rounded(.down) - offset) * scale,
                                        width: brush * scale, height: brush * scale))
                }
                context.stroke(shape, with: .color(.black.opacity(0.6)), lineWidth: 2)
                context.stroke(shape, with: .color(.white), lineWidth: 1)
            }
        }
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    isFocused = true
                    pointer = value.location
                    if value.translation == .zero { editor.drag(to: pixel(value.startLocation, scale: scale)) }
                    editor.drag(to: pixel(value.location, scale: scale), constrained: NSEvent.modifierFlags.contains(.shift))
                }
                .onEnded { _ in editor.endDrag() }
        )
        .onContinuousHover { phase in
            if case .active(let location) = phase { pointer = location } else { pointer = nil }
        }
        .accessibilityLabel("Drawing, frame \(index + 1) of \(drawing.frames.count)")
    }

    private func pixel(_ location: CGPoint, scale: Double) -> CGPoint {
        CGPoint(x: location.x / scale, y: location.y / scale)
    }
}

// MARK: - Layers

private struct LayersPanel: View {
    @Bindable var editor: CursorEditor

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 6) {
                Text("Preview").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 0) {
                    preview.frame(maxWidth: .infinity).padding(.vertical, 10).background(.white)
                    preview.frame(maxWidth: .infinity).padding(.vertical, 10).background(.black)
                }
                .clipShape(.rect(cornerRadius: 10))
                .help("Actual size on light and dark")
            }
            .panel()

            VStack(spacing: 6) {
                HStack {
                    Text("Layers").font(.headline)
                    Spacer()
                    Button("Add Layer", systemImage: "plus") { editor.addLayer() }
                }
                // The top layer comes first, as it covers the others
                ForEach(Array(editor.frame.layers.enumerated().reversed()), id: \.element.id) { index, layer in
                    LayerRow(editor: editor, index: index, layer: layer)
                }
                HStack {
                    Text("Opacity").font(.callout)
                    OpacitySlider(opacity: editor.layer.opacity) { opacity in editor.updateLayer(editor.layerIndex) { $0.opacity = opacity } }
                        .id(editor.layer.id)
                }
                HStack(spacing: 14) {
                    Button("Move Up", systemImage: "chevron.up") { editor.moveLayer(by: 1) }.disabled(editor.layerIndex == editor.frame.layers.count - 1)
                    Button("Move Down", systemImage: "chevron.down") { editor.moveLayer(by: -1) }.disabled(editor.layerIndex == 0)
                    Button("Duplicate Layer", systemImage: "plus.square.on.square") { editor.duplicateLayer() }
                    Spacer()
                    Button("Delete Layer", systemImage: "trash") { editor.deleteLayer() }.disabled(editor.frame.layers.count == 1)
                }
                .padding(.top, 2)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .panel()

            VStack(alignment: .leading, spacing: 6) {
                Text("Canvas").font(.headline)
                Picker("Size", selection: Binding { editor.drawing.side } set: { side in editor.change { $0 = $0.resized(to: side) } }) {
                    ForEach(Drawing.sides, id: \.self) { Text("\($0) px").tag($0) }
                }
                Text("Scales the drawing. 32 suits pixel art, 128 or more smooth shapes.").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel()
        }
    }

    @ViewBuilder private var preview: some View {
        if let image = editor.drawing.composite(editor.frameIndex).image {
            Image(decorative: image, scale: 1)
                .interpolation(editor.drawing.side <= 64 ? .none : .high)
                .resizable()
                .frame(width: 32, height: 32)
        }
    }
}

private struct OpacitySlider: View {
    let onCommit: (Double) -> Void
    @State private var value: Double

    init(opacity: Double, onCommit: @escaping (Double) -> Void) {
        self.onCommit = onCommit
        _value = State(initialValue: opacity)
    }

    var body: some View {
        Slider(value: $value, in: 0...1) { isEditing in
            if !isEditing { onCommit(value) }
        }
        .accessibilityLabel("Layer opacity")
    }
}

private struct LayerRow: View {
    let editor: CursorEditor
    let index: Int
    let layer: Drawing.Layer

    var body: some View {
        HStack(spacing: 8) {
            Button(layer.isVisible ? "Hide" : "Show", systemImage: layer.isVisible ? "eye" : "eye.slash") {
                editor.updateLayer(index) { $0.isVisible.toggle() }
            }
            .frame(width: 20)
            Button { editor.selectLayer(index) } label: {
                HStack(spacing: 8) {
                    if let image = layer.bitmap.image {
                        Image(decorative: image, scale: 1).interpolation(.none).resizable().frame(width: 24, height: 24)
                            .background(.white.opacity(0.12), in: .rect(cornerRadius: 5))
                    }
                    Text(layer.name).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(5)
        .background(index == editor.layerIndex ? AnyShapeStyle(.tint.opacity(0.35)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 9))
        .opacity(layer.isVisible ? 1 : 0.5)
    }
}

// MARK: - Frames

private struct FramesBar: View {
    @Bindable var editor: CursorEditor

    var body: some View {
        let count = editor.drawing.frames.count
        HStack(spacing: 12) {
            Button(editor.isPlaying ? "Pause" : "Play", systemImage: editor.isPlaying ? "pause.fill" : "play.fill") { editor.isPlaying.toggle() }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(count == 1)

            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(Array(editor.drawing.frames.enumerated()), id: \.element.id) { index, _ in
                        Button {
                            editor.isPlaying = false
                            editor.selectFrame(index)
                        } label: { thumbnail(index) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Frame \(index + 1)")
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 38)

            HStack(spacing: 12) {
                Button("Add Frame", systemImage: "plus") { editor.addFrame(copying: false) }.disabled(!editor.canAddFrame)
                Button("Duplicate Frame", systemImage: "plus.square.on.square") { editor.addFrame(copying: true) }.disabled(!editor.canAddFrame)
                Button("Move Frame Left", systemImage: "chevron.left") { editor.moveFrame(by: -1) }.disabled(editor.frameIndex == 0)
                Button("Move Frame Right", systemImage: "chevron.right") { editor.moveFrame(by: 1) }.disabled(editor.frameIndex == count - 1)
                Button("Delete Frame", systemImage: "trash") { editor.deleteFrame() }.disabled(count == 1)
            }
            .buttonStyle(.borderless)

            if count > 1 {
                HStack(spacing: 4) {
                    TextField("Milliseconds per frame", value: Binding {
                        Int((editor.drawing.frameDuration * 1000).rounded())
                    } set: { value in
                        editor.change { $0.frameDuration = Double(min(max(value, 10), 5000)) / 1000 }
                    }, format: .number.grouping(.never))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 52)
                    Text("ms").foregroundStyle(.secondary)
                }
                Toggle("Onion", isOn: $editor.showsOnionSkin).help("Show the previous frame faintly")
            }
            Text("\(editor.frameIndex + 1) of \(count)").monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
        .labelStyle(.iconOnly)
        .panel()
        .task(id: editor.isPlaying) {
            while editor.isPlaying, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(editor.drawing.frameDuration))
                if !Task.isCancelled { editor.selectFrame((editor.frameIndex + 1) % editor.drawing.frames.count) }
            }
        }
    }

    private func thumbnail(_ index: Int) -> some View {
        Group {
            if let image = editor.drawing.composite(index).image {
                Image(decorative: image, scale: 1).interpolation(.none).resizable()
            }
        }
        .frame(width: 36, height: 36)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: index == editor.frameIndex ? 2 : 0) }
    }
}

// MARK: - Export

private struct ExportedDrawing: FileDocument {
    static let readableContentTypes: [UTType] = []
    static let writableContentTypes: [UTType] = [.png, .animatedCursor]

    private let drawing: Drawing

    init(_ drawing: Drawing) { self.drawing = drawing }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        guard let file = drawing.exported() else { throw CocoaError(.fileWriteUnknown) }
        return FileWrapper(regularFileWithContents: file.data)
    }
}
