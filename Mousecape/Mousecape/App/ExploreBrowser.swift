import AppKit
import Observation
import WebKit

/// Shows cursors-4u.com and turns its downloads into capes.
///
/// This is a real browser rather than a scraper: people see the site as its owner made it,
/// and only the files they choose to download are handled here.
@Observable
final class ExploreBrowser: NSObject {
    enum Status {
        case idle
        case downloading
        case installing
        case installed(CapeModel)
        case failed(String)
    }

    enum Section: String, CaseIterable, Identifiable {
        case sets = "Sets"
        case trending = "Trending"
        case newest = "Newest"
        case animated = "Animated"

        var id: Self { self }

        var url: URL {
            let path = switch self {
            case .sets: "sets"
            case .trending: "trending"
            case .newest: "cursor"
            case .animated: "animated"
            }
            return URL(string: "https://www.cursors-4u.com/\(path)")!
        }
    }

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private unowned let store: LibraryStore
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var downloads: [ObjectIdentifier: URL] = [:]

    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var isLoading = false
    private(set) var url: URL?
    private(set) var loadError: String?
    var status = Status.idle

    /// Pages about one cursor or set, which have a download button.
    var isCursorPage: Bool {
        guard let parts = url?.pathComponents else { return false }
        return parts.count == 3 && parts[1] == "cursor"
    }

    var section: Section? { Section.allCases.first { $0.url.path() == url?.path() } }

    init(store: LibraryStore) {
        self.store = store
        webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.underPageBackgroundColor = NSColor(srgbRed: 0.06, green: 0.065, blue: 0.09, alpha: 1)
        observations = [
            webView.observe(\.canGoBack) { [weak self] view, _ in MainActor.assumeIsolated { self?.canGoBack = view.canGoBack } },
            webView.observe(\.canGoForward) { [weak self] view, _ in MainActor.assumeIsolated { self?.canGoForward = view.canGoForward } },
            webView.observe(\.isLoading) { [weak self] view, _ in MainActor.assumeIsolated { self?.isLoading = view.isLoading } },
            webView.observe(\.url) { [weak self] view, _ in MainActor.assumeIsolated { self?.url = view.url } },
        ]
        open(.sets)
    }

    func open(_ section: Section) {
        loadError = nil
        webView.load(URLRequest(url: section.url))
    }

    func reload() {
        loadError = nil
        if webView.url == nil { open(.sets) } else { webView.reload() }
    }

    /// Presses the page's own download button, so the site counts the download as usual.
    func install() {
        status = .downloading
        webView.evaluateJavaScript("(() => { const b = document.querySelector('.download-button'); if (b) b.click(); return !!b })()") { [weak self] found, _ in
            if found as? Bool != true { self?.status = .failed("This page’s download button wasn’t found. Try the one on the page.") }
        }
        // In case the click leads nowhere, such as to a message on the page
        Task {
            try? await Task.sleep(for: .seconds(20))
            if case .downloading = status, downloads.isEmpty { status = .idle }
        }
    }

    /// The name of the cursor on the page, without the site's additions.
    private var pageName: String? {
        guard isCursorPage, let title = webView.title else { return nil }
        let name = String(title.split(separator: "|").first ?? "")
            .replacing(/(?i)^\s*animated\s+/, with: "")
            .replacing(/(?i)\s+cursor\s*$/, with: "")
            .replacing(/[\/:]/, with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return name.isEmpty ? nil : String(name.prefix(120))
    }

    private static func isSite(_ url: URL?) -> Bool {
        guard url?.scheme == "https", let host = url?.host() else { return false }
        return ["cursors-4u.com", "cursors-4u.net"].contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    private static let installable = CursorFile.extensions.union(["zip", "cape"])

    /// Whether a response should be saved rather than shown. The site serves packs as ZIP files and many older
    /// cursors as bare .ani or .cur files, so this goes by name, type and the server's own wish to download.
    private static func isDownload(_ response: URLResponse) -> Bool {
        let names = [response.suggestedFilename, response.url?.lastPathComponent].compactMap { $0 }
        if names.contains(where: { installable.contains(($0 as NSString).pathExtension.lowercased()) }) { return true }
        if ["application/x-navi-animation", "application/x-win-bitmap", "image/x-win-bitmap", "application/zip"].contains(response.mimeType?.lowercased()) { return true }
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        return disposition.lowercased().hasPrefix("attachment")
    }

    /// What a file really is, going by its first bytes. Names and types from a server can't be relied on.
    private static func kind(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file), let start = try? handle.read(upToCount: 12) else { return nil }
        try? handle.close()
        if start.starts(with: Data("RIFF".utf8)), start.dropFirst(8) == Data("ACON".utf8) { return "ani" }
        if start.starts(with: [0, 0, 2, 0]) { return "cur" }
        if start.starts(with: Data("PK".utf8)) { return "zip" }
        return file.pathExtension.lowercased() == "cape" ? "cape" : nil
    }
}

extension ExploreBrowser: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        // Frames inside the page, such as ads and comments, are left alone
        guard action.targetFrame?.isMainFrame ?? true else { return action.shouldPerformDownload ? .cancel : .allow }
        if Self.isSite(url) { return action.shouldPerformDownload ? .download : .allow }
        // Links to elsewhere belong in the person's browser; anything else trying to leave is ignored
        if action.navigationType == .linkActivated { openExternally(url) }
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if Self.isSite(response.response.url), Self.isDownload(response.response) { return .download }
        return response.canShowMIMEType ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if Self.isSite(url) { webView.load(action.request) } else if action.navigationType == .linkActivated { openExternally(url) }
        }
        return nil
    }

    private func openExternally(_ url: URL) {
        if ["https", "http"].contains(url.scheme) { NSWorkspace.shared.open(url) }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        loadError = nil
        if case .downloading = status { return }
        if case .installing = status { return }
        status = .idle
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // Reported when a page turns into a download or another page is opened first
        if error.code == NSURLErrorCancelled || error.domain == "WebKitErrorDomain" { return }
        loadError = error.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        begin(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        begin(download)
    }
}

extension ExploreBrowser: WKDownloadDelegate {
    private func begin(_ download: WKDownload) {
        download.delegate = self
        status = .downloading
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let name = (suggestedFilename as NSString).lastPathComponent
        let folder = FileManager.default.temporaryDirectory.appending(path: "Mousecape-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        downloads[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let name = pageName ?? url.deletingPathExtension().lastPathComponent
        status = .installing
        Task {
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            do {
                guard let kind = Self.kind(of: url) else { throw MousecapeError("“\(url.lastPathComponent)” isn’t a cursor.") }
                // Bare files have names like “54a-494f3ecc”, while the page says what they are
                let file = url.deletingLastPathComponent().appending(path: "install", directoryHint: .isDirectory).appending(path: "\(name).\(kind)")
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: url, to: file)
                let cape = try await store.install(file, named: name, source: "cursors-4u.com")
                status = cape.map(Status.installed) ?? .idle
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        if let url = downloads.removeValue(forKey: ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        status = .failed(error.localizedDescription)
    }
}
