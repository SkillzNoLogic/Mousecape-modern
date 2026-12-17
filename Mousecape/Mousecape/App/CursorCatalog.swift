import Foundation

/// Friendly names and grouping for the cursor identifiers macOS understands.
struct CursorKind: Identifiable, Hashable {
    enum Category: String, CaseIterable, Identifiable {
        case pointers = "Pointers"
        case dragging = "Dragging"
        case text = "Text & Precision"
        case busy = "Busy"
        case resizing = "Resizing"
        case windows = "Window Edges"
        case other = "Other"

        var id: Self { self }
    }

    let id: String
    let name: String
    let category: Category

    static func kind(for identifier: String) -> CursorKind {
        byID[identifier] ?? CursorKind(id: identifier, name: "Choose a Type", category: .other)
    }

    static func isKnown(_ identifier: String) -> Bool {
        byID[identifier] != nil
    }

    /// Every slot that makes sense to fill with one cursor. “Empty” is how apps hide the pointer, so it stays as it is.
    static var fillable: [String] { all.map(\.id).filter { $0 != "com.apple.coregraphics.Empty" } }

    static let arrowID = "com.apple.coregraphics.Arrow"

    static let all: [CursorKind] = [
        named("Arrow", "Arrow", .pointers),
        core(13, "Pointing Hand", .pointers),
        named("ArrowCtx", "Arrow with Menu", .pointers),
        core(24, "Contextual Menu", .pointers),
        core(40, "Help", .pointers),
        core(3, "Not Allowed", .pointers),

        core(12, "Open Hand", .dragging),
        core(11, "Closed Hand", .dragging),
        named("Move", "Move", .dragging),
        named("Copy", "Copy", .dragging),
        core(5, "Drag Copy", .dragging),
        named("Alias", "Alias", .dragging),
        core(2, "Drag Link", .dragging),
        core(25, "Poof", .dragging),

        named("IBeam", "Text", .text),
        named("IBeamXOR", "Text (Inverted)", .text),
        core(26, "Vertical Text", .text),
        core(7, "Crosshair", .text),
        core(8, "Crosshair 2", .text),
        core(41, "Cell", .text),
        core(20, "Cell (Inverted)", .text),
        core(42, "Zoom In", .text),
        core(43, "Zoom Out", .text),
        core(10, "Screenshot", .text),
        core(9, "Screenshot 2", .text),

        named("Wait", "Wait", .busy),
        core(4, "Busy", .busy),
        core(14, "Counting Up", .busy),
        core(15, "Counting Down", .busy),
        core(16, "Counting Up & Down", .busy),

        core(19, "Resize Left & Right", .resizing),
        core(17, "Resize Left", .resizing),
        core(18, "Resize Right", .resizing),
        core(23, "Resize Up & Down", .resizing),
        core(21, "Resize Up", .resizing),
        core(22, "Resize Down", .resizing),
        core(39, "Move in All Directions", .resizing),

        core(28, "Window Left & Right", .windows),
        core(38, "Window Left", .windows),
        core(27, "Window Right", .windows),
        core(32, "Window Up & Down", .windows),
        core(31, "Window Top", .windows),
        core(36, "Window Bottom", .windows),
        core(30, "Window Diagonal ⤢", .windows),
        core(29, "Window Top Right", .windows),
        core(37, "Window Bottom Left", .windows),
        core(34, "Window Diagonal ⤡", .windows),
        core(33, "Window Top Left", .windows),
        core(35, "Window Bottom Right", .windows),

        named("Empty", "Empty", .other),
    ]

    /// Guesses the slot from the role names Windows cursor sets use in their file names.
    static func suggestion(forFileName name: String) -> CursorKind? {
        let words = name.lowercased()
        // Windows roles without a counterpart on the Mac, some of which contain the name of another role
        if ["handwrit", "nwpen", "uparrow", "up arrow", "alternate", "location", "person"].contains(where: words.contains) { return nil }
        if words == "no" { return byID["com.apple.cursor.3"] }
        if let diagonal = words.firstMatch(of: /diagonal\D*([12])/) {
            return byID[diagonal.1 == "1" ? "com.apple.cursor.34" : "com.apple.cursor.30"]
        }
        let roles: [(String, [String])] = [
            ("com.apple.cursor.7", ["precision", "cross"]),
            ("com.apple.cursor.13", ["hand", "link", "pointing"]),
            ("com.apple.coregraphics.IBeam", ["beam", "text"]),
            ("com.apple.cursor.4", ["working", "appstarting", "background"]),
            ("com.apple.coregraphics.Wait", ["wait", "busy", "loading"]),
            ("com.apple.cursor.3", ["unavailable", "not-allowed", "notallowed", "forbidden", "sizeno"]),
            ("com.apple.cursor.40", ["help"]),
            ("com.apple.cursor.34", ["nwse", "dgn1"]),
            ("com.apple.cursor.30", ["nesw", "dgn2"]),
            ("com.apple.cursor.32", ["sizens", "vertical", "vert"]),
            ("com.apple.cursor.28", ["sizewe", "horizontal", "horz"]),
            ("com.apple.cursor.39", ["sizeall", "move"]),
            (arrowID, ["arrow", "normal", "default", "pointer"]),
        ]
        return roles.first { $0.1.contains(where: words.contains) }.flatMap { byID[$0.0] }
    }

    /// Cursors that look alike on the Mac, edited as one in the simple view. Everything else stands alone.
    private static let groups: [(name: String, members: [String])] = {
        func core(_ numbers: Int...) -> [String] { numbers.map { "com.apple.cursor.\($0)" } }
        func named(_ name: String) -> String { "com.apple.coregraphics.\(name)" }
        return [
            ("Arrow", [arrowID, named("ArrowCtx")] + core(24)),
            ("Pointing Hand", core(13)),
            ("Text", [named("IBeam"), named("IBeamXOR")]),
            ("Wait", [named("Wait")]),
            ("Busy", core(4, 14, 15, 16)),
            ("Crosshair", core(7, 8)),
            ("Grab", core(12, 11)),
            ("Copy", [named("Copy")] + core(5)),
            ("Link", [named("Alias")] + core(2)),
            ("Not Allowed", core(3)),
            ("Help", core(40)),
            ("Move", core(39) + [named("Move")]),
            ("Resize ↔", core(28, 27, 38, 19, 17, 18)),
            ("Resize ↕", core(32, 31, 36, 23, 21, 22)),
            ("Resize ⤢", core(30, 29, 37)),
            ("Resize ⤡", core(34, 33, 35)),
            ("Vertical Text", core(26)),
            ("Cell", core(41, 20)),
            ("Zoom In", core(42)),
            ("Zoom Out", core(43)),
            ("Screenshot", core(10, 9)),
            ("Poof", core(25)),
        ]
    }()

    /// One entry per group, carrying the identifier of its first member.
    static let simple: [CursorKind] = groups.map { CursorKind(id: $0.members[0], name: $0.name, category: kind(for: $0.members[0]).category) }

    static func group(of identifier: String) -> [String] {
        groups.first { $0.members.contains(identifier) }?.members ?? [identifier]
    }

    /// The names Windows itself uses for the cursors it can replace.
    static let windowsRoles = [
        "arrow": arrowID, "help": "com.apple.cursor.40", "appstarting": "com.apple.cursor.4", "wait": "com.apple.coregraphics.Wait",
        "crosshair": "com.apple.cursor.7", "ibeam": "com.apple.coregraphics.IBeam", "no": "com.apple.cursor.3", "hand": "com.apple.cursor.13",
        "sizens": "com.apple.cursor.32", "sizewe": "com.apple.cursor.28", "sizenwse": "com.apple.cursor.34", "sizenesw": "com.apple.cursor.30",
        "sizeall": "com.apple.cursor.39",
    ]

    /// Windows has one cursor per resize direction where the Mac has several. These are the others a Windows cursor stands for.
    static func variants(of identifier: String) -> [String] {
        let numbers: [Int] = switch identifier {
        case "com.apple.cursor.32": [31, 36, 23, 21, 22]
        case "com.apple.cursor.28": [27, 38, 19, 17, 18]
        case "com.apple.cursor.34": [33, 35]
        case "com.apple.cursor.30": [29, 37]
        default: []
        }
        return numbers.map { "com.apple.cursor.\($0)" }
    }

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    private static let order = Dictionary(uniqueKeysWithValues: all.enumerated().map { ($1.id, $0) })

    static func sortIndex(of identifier: String) -> Int {
        order[identifier] ?? .max
    }

    private static func named(_ suffix: String, _ name: String, _ category: Category) -> CursorKind {
        CursorKind(id: "com.apple.coregraphics.\(suffix)", name: name, category: category)
    }

    private static func core(_ number: Int, _ name: String, _ category: Category) -> CursorKind {
        CursorKind(id: "com.apple.cursor.\(number)", name: name, category: category)
    }
}
