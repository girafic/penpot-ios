import UIKit
import WebKit

/// Renders boards on the device: the page's `get-page` data becomes an SVG document per
/// board (``PenpotSVG``), a hidden `WKWebView` lays it out, and `createPDF` turns it into a
/// vector PDF. Text is laid out from its content like Penpot's editor does, not from
/// stored positions.
///
/// WebKit only draws here; the app shows the PDFs natively (``BoardVectorView``), which
/// zooms without WebKit's 10× limit. PDFs land in ``BoardPreviewRenderer``'s cache.
///
/// Two boards render at a time, each in its own web view (and web content process), the
/// most recently requested first: that is what is on screen. A request whose view went away
/// leaves the queue. A page's data is fetched and parsed once for all its boards; the last
/// two parsed pages stay in memory.
@MainActor
final class LocalBoardRenderer {
    static let shared = LocalBoardRenderer()

    private struct Job {
        let source: Source
        var waiters: [UUID: CheckedContinuation<Data?, Never>]

        var name: String {
            switch source {
            case let .board(board, _): board.name
            case let .drawing(_, name, _): name
            }
        }
    }

    /// What a job draws: a board (or island, or layer) of a page, or a document made
    /// elsewhere (an asset's sample, ``PenpotSVG/typographySample(_:server:customFonts:)``).
    private enum Source {
        case board(Board, BoardRenders)
        case drawing(PenpotSVG.Drawing, name: String, server: URL)
    }

    private var jobs: [BoardPreviewRenderer.Key: Job] = [:]
    /// Pending job keys, oldest first; the newest runs next.
    private var order: [BoardPreviewRenderer.Key] = []
    private let workers = 2
    private var running = 0
    private var pages: [String: Task<PenpotSVG.Page, Error>] = [:]
    private var pageOrder: [String] = []
    private var idleWebViews: [WKWebView] = []

    /// The board's PDF, rendered on the device if it isn't cached yet.
    func pdf(of board: Board, using renders: BoardRenders) async throws -> Data {
        try await pdf(.board(board, renders), key: renders.key(for: board, kind: .vector))
    }

    /// A document made elsewhere, drawn like a board and cached under `key`.
    func pdf(of drawing: PenpotSVG.Drawing, name: String, server: URL, key: BoardPreviewRenderer.Key) async throws -> Data {
        try await pdf(.drawing(drawing, name: name, server: server), key: key)
    }

    private func pdf(_ source: Source, key: BoardPreviewRenderer.Key) async throws -> Data {
        if let data = await BoardPreviewRenderer.shared.cachedData(for: key) { return data }
        let waiter = UUID()
        let data = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                enqueue(key, source: source, waiter: waiter, continuation: continuation)
            }
        } onCancel: {
            Task { @MainActor in self.leave(key, waiter: waiter) }
        }
        guard let data else { throw CancellationError() }
        return data
    }

    /// The page's shapes outside any board, and the paint order of its root shapes, for the
    /// page canvas; from the same page data the boards are drawn from. Islands draw through
    /// ``pdf(of:using:)`` as boards whose id is their ``PenpotSVG/Island/id``.
    func islands(onPage pageID: String, using renders: BoardRenders) async
        -> (islands: [PenpotSVG.Island], layers: [String: Int])? {
        guard let page = try? await page(pageID, using: renders,
                                         revision: renders.pageRevision ?? renders.revision ?? 0) else { return nil }
        return (page.islands, page.layers)
    }

    /// The parsed page the board is drawn from, for the Inspect mode.
    func page(of board: Board, using renders: BoardRenders) async -> PenpotSVG.Page? {
        try? await page(board.pageID, using: renders, revision: renders.revision(for: board.id))
    }

    /// The parsed page if it is still in memory at `revision`, without fetching it.
    func cachedPage(_ pageID: String, fileID: String, server: URL, revision: Int) async -> PenpotSVG.Page? {
        let key = "\(server.absoluteString)|\(fileID)|\(pageID)|\(revision)"
        return try? await pages[key]?.value
    }

    // MARK: - Queue

    private func enqueue(_ key: BoardPreviewRenderer.Key, source: Source,
                         waiter: UUID, continuation: CheckedContinuation<Data?, Never>) {
        if jobs[key] != nil {
            jobs[key]?.waiters[waiter] = continuation
            order.removeAll { $0 == key }
        } else {
            jobs[key] = Job(source: source, waiters: [waiter: continuation])
        }
        order.append(key)
        runNext()
    }

    /// A caller went away: it stops waiting, and a job nobody waits for leaves the queue.
    private func leave(_ key: BoardPreviewRenderer.Key, waiter: UUID) {
        guard let continuation = jobs[key]?.waiters.removeValue(forKey: waiter) else { return }
        continuation.resume(returning: nil)
        if jobs[key]?.waiters.isEmpty == true, order.contains(key) {
            jobs[key] = nil
            order.removeAll { $0 == key }
        }
    }

    private func runNext() {
        while running < workers, let key = order.popLast(), let job = jobs[key] {
            running += 1
            let webView = idleWebViews.popLast() ?? makeWebView()
            Task {
                var data: Data?
                do {
                    switch job.source {
                    case let .board(board, renders):
                        data = try await render(board, using: renders, in: webView, key: key)
                    case let .drawing(drawing, _, server):
                        data = try await render(drawing, server: server, in: webView)
                    }
                } catch {
                    NSLog("LocalBoardRenderer — %@ failed: %@", job.name, String(describing: error))
                }
                if let data { await BoardPreviewRenderer.shared.store(data, for: key) }
                for continuation in jobs.removeValue(forKey: key)?.waiters.values.map({ $0 }) ?? [] {
                    continuation.resume(returning: data)
                }
                idleWebViews.append(webView)
                running -= 1
                runNext()
            }
        }
        if running == 0, order.isEmpty {
            // Idle: let the web content processes go.
            idleWebViews.forEach { $0.removeFromSuperview() }
            idleWebViews = []
        }
    }

    // MARK: - Rendering

    private func render(_ board: Board, using renders: BoardRenders, in webView: WKWebView,
                        key: BoardPreviewRenderer.Key) async throws -> Data {
        // Fonts and images come from the server: drawn without them, the board would be
        // cached wrong for its revision.
        guard NetworkStatus.shared.isOnline else { throw URLError(.notConnectedToInternet) }
        let started = Date()
        let page = try await page(board.pageID, using: renders, revision: key.revision)
        let baseURL = renders.client.baseURL
        if let cookie = SessionStore.authCookie(for: baseURL) {
            await webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
        }
        let loader = PageLoader()
        webView.navigationDelegate = loader
        // An opaque web view paints white under the page, into the PDF too: a board without
        // a fill, an island and the prototype's fixed layer all showed as white rects, where
        // Penpot shows the canvas (or the board under the fixed layer) through them.
        webView.isOpaque = false
        webView.backgroundColor = .clear

        // Texts Penpot's editor never laid out have stale sizes, and so have the flex
        // layouts around them: WebKit lays the board out first, as the editor would.
        var layout: [String: CGRect] = [:]
        if page.needsLayout(board: board.id), let probe = page.layoutProbe(board: board.id) {
            try await loader.load(probe, baseURL: baseURL, in: webView)
            await fontsLoaded(in: webView)
            if let json = try? await webView.evaluateJavaScript(PenpotSVG.layoutScript) as? String {
                layout = page.layout(measured: json, board: board.id)
            }
        }
        guard let drawing = page.drawing(board: board.id, layout: layout) else { throw PenpotError.invalidResponse }
        try await loader.load(drawing.html, baseURL: baseURL, in: webView)
        await fontsLoaded(in: webView)
        let configuration = WKPDFConfiguration()
        configuration.rect = CGRect(origin: .zero, size: drawing.size)
        let data = try await webView.pdf(configuration: configuration)
        NSLog("LocalBoardRenderer — %@ in %.2f s (%.0f KB SVG%@)", board.name,
              Date().timeIntervalSince(started), Double(drawing.html.utf8.count) / 1000,
              layout.isEmpty ? "" : ", laid out")
        return data
    }

    private func render(_ drawing: PenpotSVG.Drawing, server: URL, in webView: WKWebView) async throws -> Data {
        guard NetworkStatus.shared.isOnline else { throw URLError(.notConnectedToInternet) }
        if let cookie = SessionStore.authCookie(for: server) {
            await webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
        }
        let loader = PageLoader()
        webView.navigationDelegate = loader
        webView.isOpaque = false
        webView.backgroundColor = .clear
        try await loader.load(drawing.html, baseURL: server, in: webView)
        await fontsLoaded(in: webView)
        let configuration = WKPDFConfiguration()
        configuration.rect = CGRect(origin: .zero, size: drawing.size)
        return try await webView.pdf(configuration: configuration)
    }

    /// Fonts come from Penpot (`@font-face`); text laid out before they arrive would be
    /// measured and cut into the PDF in a fallback face. Layout is forced first, which is
    /// what requests the fonts. A font that never loads mustn't hold the board.
    private func fontsLoaded(in webView: WKWebView) async {
        _ = try? await webView.callAsyncJavaScript(
            "document.body.getBoundingClientRect(); await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 5000))]); return true",
            contentWorld: .page)
    }

    /// The parsed page, fetched once for all its boards.
    private func page(_ pageID: String, using renders: BoardRenders, revision: Int) async throws -> PenpotSVG.Page {
        let shareID = renders.client.shared?.shareID
        let version = renders.version
        let key = "\(renders.client.baseURL.absoluteString)|\(renders.cacheFileID)|\(pageID)|\(revision)|\(shareID ?? "")"
        if let task = pages[key] {
            pageOrder.removeAll { $0 == key }
            pageOrder.append(key)
            return try await task.value
        }
        let task = Task<PenpotSVG.Page, Error> {
            let json: Data
            if let version {
                guard let page = version.pageJSON(pageID) else { throw PenpotError.server(status: 404, body: nil) }
                json = page
            } else {
                json = try await renders.client.pageJSON(fileID: renders.fileID, pageID: pageID, revision: revision)
            }
            let server = renders.client.baseURL
            let page = try await Task.detached(priority: .userInitiated) {
                try PenpotSVG.Page(pageJSON: json, server: server)
            }.value
            page.shareID = shareID
            if let teamID = renders.teamID, !page.customFontIDs.isEmpty {
                page.customFonts = (try? await renders.client.fontVariants(teamID: teamID)) ?? []
            }
            return page
        }
        pages[key] = task
        pageOrder.append(key)
        while pageOrder.count > 2 { pages[pageOrder.removeFirst()] = nil }
        do {
            return try await task.value
        } catch {
            pages[key] = nil
            pageOrder.removeAll { $0 == key }
            throw error
        }
    }

    /// A worker's web view, kept for the next board and released when the queue runs dry.
    ///
    /// It sits in the window, at the bottom, covered by the app's own views: outside any
    /// window WebKit throttles it (timers and font loads stall the render), and a view taken
    /// out of the window after loading never finishes `createPDF`.
    private func makeWebView() -> WKWebView {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768))
        webView.isUserInteractionEnabled = false
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?
            .insertSubview(webView, at: 0)
        return webView
    }

    /// Bridges one `loadHTMLString` to async/await.
    private final class PageLoader: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, Error>?

        func load(_ html: String, baseURL: URL, in webView: WKWebView) async throws {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                webView.loadHTMLString(html, baseURL: baseURL)
            }
        }

        private func finish(_ error: Error?) {
            if let error { continuation?.resume(throwing: error) } else { continuation?.resume() }
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            finish(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            finish(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            finish(PenpotError.invalidResponse)
        }
    }
}
