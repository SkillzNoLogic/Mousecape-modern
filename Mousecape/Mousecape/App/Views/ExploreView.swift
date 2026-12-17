import SwiftUI
import WebKit

/// Browses cursors-4u.com, with its downloads installed as capes.
struct ExploreView: View {
    @Environment(LibraryStore.self) private var store
    let browser: ExploreBrowser

    var body: some View {
        WebPage(webView: browser.webView)
            .overlay {
                if let error = browser.loadError {
                    ContentUnavailableView {
                        Label("Can’t Reach Cursors-4U", systemImage: "wifi.slash")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") { browser.reload() }.buttonStyle(.glassProminent)
                    }
                    .background(.black)
                }
            }
            .clipShape(.rect(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.14)) }
            .overlay(alignment: .bottom) { statusBar.padding(.bottom, 16) }
            .padding([.horizontal, .bottom], 12)
            .animation(.snappy, value: statusID)
            .navigationTitle("Explore")
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button("Back", systemImage: "chevron.left") { browser.webView.goBack() }
                        .disabled(!browser.canGoBack)
                    Button("Forward", systemImage: "chevron.right") { browser.webView.goForward() }
                        .disabled(!browser.canGoForward)
                }
                ToolbarItem(placement: .principal) {
                    Picker("Section", selection: Binding { browser.section } set: { if let section = $0 { browser.open(section) } }) {
                        ForEach(ExploreBrowser.Section.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                    .pickerStyle(.segmented)
                }
                ToolbarSpacer(.flexible)
                ToolbarItem {
                    Button(browser.isLoading ? "Stop" : "Reload", systemImage: browser.isLoading ? "xmark" : "arrow.clockwise") {
                        if browser.isLoading { browser.webView.stopLoading() } else { browser.reload() }
                    }
                }
                ToolbarSpacer(.fixed)
                ToolbarItem {
                    Button("Install") { browser.install() }
                        .buttonStyle(.glassProminent)
                        .disabled(!browser.isCursorPage || isBusy)
                        .help(browser.isCursorPage ? "Add this to your capes" : "Open a cursor or set first")
                }
            }
    }

    private var isBusy: Bool {
        switch browser.status {
        case .downloading, .installing: true
        default: false
        }
    }

    private var statusID: Int {
        switch browser.status {
        case .idle: 0
        case .downloading: 1
        case .installing: 2
        case .installed: 3
        case .failed: 4
        }
    }

    @ViewBuilder private var statusBar: some View {
        switch browser.status {
        case .idle:
            EmptyView()
        case .downloading:
            bar { ProgressView().controlSize(.small); Text("Downloading…") }
        case .installing:
            bar { ProgressView().controlSize(.small); Text("Installing…") }
        case .installed(let cape):
            bar {
                if let cover = cape.coverCursor { SpriteView(cursor: cover).frame(width: 26, height: 26) }
                Text("Added \(cape.name)").lineLimit(1)
                Button("View") { store.selectedCapeID = cape.id }.buttonStyle(.bordered)
                if cape === store.appliedCape {
                    Label("In Use", systemImage: "checkmark.circle.fill")
                } else {
                    Button("Apply") { store.apply(cape) }.buttonStyle(.borderedProminent)
                }
            }
        case .failed(let message):
            bar {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message).lineLimit(2)
                Button("Dismiss") { browser.status = .idle }.buttonStyle(.bordered)
            }
        }
    }

    private func bar(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 10, content: content)
            .buttonBorderShape(.capsule)
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .glassEffect(.regular.tint(.black.opacity(0.5)), in: .capsule)
            .frame(maxWidth: 560)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Reuses one web view, so the page is still there after visiting another part of the app.
private struct WebPage: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
