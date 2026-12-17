import SwiftUI

/// Confirms where a dropped `.ani` or `.cur` file goes and which point of it clicks.
struct CursorImportView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let cursorImport: CursorImport
    let pending: LibraryStore.PendingImport

    @State private var preview: [CGImage] = []
    @State private var target: CapeModel.ID?
    @State private var newName = ""
    @State private var hotSpot = CGPoint.zero
    @State private var slot = CursorKind.arrowID
    @State private var frame = 0
    @State private var isPlaying = true

    private var isAnimation: Bool { cursorImport.frameCount > 1 }
    private var slots: [String] { slot == MassImportView.everySlot ? CursorKind.fillable : store.slots(for: slot) }
    private var destination: ImportDestination { target.map(ImportDestination.cape) ?? .new(name: newName) }
    private var targetCape: CapeModel? { store.capes.first { $0.id == target } }

    private var summary: String {
        guard isAnimation else { return "Static cursor" }
        let count = cursorImport.frameCount
        let length = (cursorImport.frameDuration * Double(count)).formatted(.number.precision(.fractionLength(0...1)))
        return cursorImport.originalStepCount > count
            ? "\(cursorImport.originalStepCount) frames, reduced to \(count). Plays at the same speed, \(length) s."
            : "\(count) frames, \(length) s"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(cursorImport.name).font(.title2.bold()).lineLimit(1).truncationMode(.middle)
                Text(summary).font(.callout).foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 22) {
                HotSpotEditor(image: preview.indices.contains(frame) ? preview[frame] : cursorImport.thumbnail, size: cursorImport.size, hotSpot: $hotSpot, showsGuides: true)
                    .frame(width: 288, height: 288)

                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Click Point").font(.headline)
                        Text("Click the preview where this cursor should click.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            NumberField("X", value: limited(\.x, to: cursorImport.size.width))
                            NumberField("Y", value: limited(\.y, to: cursorImport.size.height))
                        }
                        Button("Use File’s Point") { hotSpot = cursorImport.hotSpot }
                            .disabled(hotSpot == cursorImport.hotSpot)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Use For").font(.headline)
                        Picker("Use For", selection: $slot) {
                            Text("Every Cursor").tag(MassImportView.everySlot)
                            Divider()
                            KindOptions()
                        }
                        .labelsHidden()
                        if let replaced {
                            Text(replaced).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        DestinationPicker(target: $target, newName: $newName)
                    }
                }
                .frame(width: 200, alignment: .leading)
            }

            if isAnimation { filmstrip }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { store.cancelImport() }
                    .keyboardShortcut(.cancelAction)
                Button("Add Without Applying") { finish(applying: false) }
                Button("Apply") { finish(applying: true) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .help("Save this cursor to the cape and start using it now")
            }
        }
        .padding(24)
        .frame(width: 558)
        .onAppear {
            hotSpot = cursorImport.hotSpot
            slot = pending.slot ?? cursorImport.suggestedKind?.id ?? store.selectedSlot ?? CursorKind.arrowID
            target = pending.cape ?? store.selectedCapeID
            newName = pending.capeName ?? cursorImport.name
            preview = (try? cursorImport.preview()) ?? []
            isPlaying = isAnimation && !reduceMotion
        }
        .task(id: isPlaying) {
            while isPlaying, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(cursorImport.frameDuration))
                if !Task.isCancelled { frame = (frame + 1) % cursorImport.frameCount }
            }
        }
    }

    private var filmstrip: some View {
        HStack(spacing: 10) {
            Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") { isPlaying.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(preview.indices, id: \.self) { index in
                        Button {
                            isPlaying = false
                            frame = index
                        } label: {
                            Image(decorative: preview[index], scale: 1)
                                .resizable()
                                .scaledToFit()
                                .padding(4)
                                .frame(width: 38, height: 38)
                                .background(.quaternary, in: .rect(cornerRadius: 8))
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: index == frame ? 2 : 0) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Frame \(index + 1)")
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 40)
        }
    }

    private var replaced: String? {
        guard let targetCape else { return nil }
        let count = slots.count { targetCape.cursor(for: $0) != nil }
        guard count > 0 else { return nil }
        return slots.count == 1 ? "Replaces this cape’s current cursor." : "Replaces all \(count) cursors this cape has."
    }

    private func limited(_ axis: WritableKeyPath<CGPoint, CGFloat>, to length: CGFloat) -> Binding<CGFloat> {
        Binding { hotSpot[keyPath: axis] } set: { hotSpot[keyPath: axis] = min(max($0, 0), length - 1) }
    }

    private func finish(applying: Bool) {
        // Commits a number still being typed
        NSApp.keyWindow?.makeFirstResponder(nil)
        store.finishImport(cursorImport, slots: slots, hotSpot: hotSpot, destination: destination, applying: applying)
    }
}
