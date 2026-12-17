import Foundation

/// A downloaded cursor pack: a ZIP of cursor files, often with the `install.inf` Windows uses to assign them.
struct CursorArchive {
    let files: [URL]
    /// Slots by lowercase file name, from `install.inf`. Empty for roles the Mac doesn't have.
    let roles: [String: String]

    private let folder: URL
    private static let maximumSize = 200_000_000

    init(unpacking archive: URL) throws {
        let name = archive.lastPathComponent
        let size = (try? archive.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0, size < Self.maximumSize else { throw MousecapeError("“\(name)” is empty or too large.") }

        folder = FileManager.default.temporaryDirectory.appending(path: "Mousecape-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path(percentEncoded: false), folder.path(percentEncoded: false)]
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Stops an archive that unpacks to far more than it should
        let deadline = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: deadline)
        process.waitUntilExit()
        deadline.cancel()
        guard process.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: folder)
            throw MousecapeError("“\(name)” couldn’t be unpacked.")
        }

        let keys: [URLResourceKey] = [.isRegularFileKey]
        let contents = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])?
            .compactMap { $0 as? URL }
            // Leaves out links, which could point anywhere
            .filter { (try? $0.resourceValues(forKeys: Set(keys)).isRegularFile) == true } ?? []
        files = contents
        roles = contents.first { $0.pathExtension.lowercased() == "inf" }.map(Self.roles) ?? [:]
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Reads lines such as `HKCU,"Control Panel\Cursors","Hand",,"%10%\Cursors\1\link.ani"`.
    private static func roles(in file: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: file), data.count < 1_000_000,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? String(data: data, encoding: .windowsCP1252)
        else { return [:] }
        var roles: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let match = line.firstMatch(of: /(?i)"Control Panel\\Cursors"\s*,\s*"?(\w+)"?\s*,[^,]*,\s*"([^"]+)"/) else { continue }
            let path = match.2.split(separator: "\\").last.map(String.init) ?? ""
            roles[path.lowercased()] = CursorKind.windowsRoles[match.1.lowercased()] ?? ""
        }
        return roles
    }
}
