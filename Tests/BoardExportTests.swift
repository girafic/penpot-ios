import JavaScriptCore
import UIKit
import XCTest
@testable import PenpotiOS

/// The exporter endpoint speaks transit+json (verbose): keywords as `"~:kw"`, uuids as
/// `"~u<lowercase>"`. These cover the hand-built encoding and the resource-map parsing.
final class BoardExportTests: XCTestCase {

    // MARK: Request body

    func testExportTransitBodyRoundTrips() throws {
        let data = try PenpotClient.exportTransitBody(
            fileID: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
            pageID: "11111111-2222-3333-4444-555555555555",
            objectID: "99999999-8888-7777-6666-555555555555",
            profileID: "7d3a8f10-0000-0000-0000-000000000000",
            type: .png, scale: 2, suffix: "@2x", name: "Board 1")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(body["~:wait"] as? Bool, true)
        XCTAssertEqual(body["~:cmd"] as? String, "~:export-shapes")
        XCTAssertEqual(body["~:profile-id"] as? String, "~u7d3a8f10-0000-0000-0000-000000000000")

        let exports = try XCTUnwrap(body["~:exports"] as? [[String: Any]])
        XCTAssertEqual(exports.count, 1)
        let entry = exports[0]
        // uuids are lowercased under the ~u tag regardless of input casing.
        XCTAssertEqual(entry["~:file-id"] as? String, "~uaaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")
        XCTAssertEqual(entry["~:page-id"] as? String, "~u11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(entry["~:object-id"] as? String, "~u99999999-8888-7777-6666-555555555555")
        XCTAssertEqual(entry["~:type"] as? String, "~:png")
        XCTAssertEqual(entry["~:scale"] as? Double, 2)
        XCTAssertEqual(entry["~:suffix"] as? String, "@2x")
        XCTAssertEqual(entry["~:name"] as? String, "Board 1")
    }

    // Several boards as images: one `export-shapes` job, a ZIP named after the file.
    func testSeveralBoardsAsImages() throws {
        let items = [PenpotClient.ExportItem(pageID: "p1", boardID: "b1", name: "Cover"),
                     PenpotClient.ExportItem(pageID: "p2", boardID: "b2", name: "~Agenda")]
        let data = try PenpotClient.exportTransitBody(fileID: "f", items: items, profileID: "u",
                                                      type: .png, scale: 2, suffix: "@2x", name: "Deck")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["~:cmd"] as? String, "~:export-shapes")
        XCTAssertEqual(body["~:wait"] as? Bool, true)
        XCTAssertEqual(body["~:name"] as? String, "Deck")
        let exports = try XCTUnwrap(body["~:exports"] as? [[String: Any]])
        XCTAssertEqual(exports.map { $0["~:object-id"] as? String }, ["~ub1", "~ub2"])
        XCTAssertEqual(exports.map { $0["~:page-id"] as? String }, ["~up1", "~up2"])
        XCTAssertEqual(exports[1]["~:name"] as? String, "~~Agenda")
        XCTAssertEqual(exports[1]["~:type"] as? String, "~:png")
        XCTAssertEqual(exports[1]["~:scale"] as? Double, 2)
        XCTAssertEqual(exports[1]["~:suffix"] as? String, "@2x")
    }

    // Several boards as a PDF: Penpot's "Export boards as PDF" (`export-frames`), one
    // document. Its entries carry only what its spec asks for.
    func testSeveralBoardsAsOnePDF() throws {
        let items = [PenpotClient.ExportItem(pageID: "p1", boardID: "b1", name: "Cover"),
                     PenpotClient.ExportItem(pageID: "p1", boardID: "b2", name: "Agenda")]
        let data = try PenpotClient.exportTransitBody(fileID: "f", items: items, profileID: "u",
                                                      type: .pdf, scale: 1, suffix: "", name: "Deck")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["~:cmd"] as? String, "~:export-frames")
        XCTAssertEqual(body["~:wait"] as? Bool, true)
        // Without it current exporters reject the job.
        XCTAssertEqual(body["~:is-wasm"] as? Bool, false)
        let exports = try XCTUnwrap(body["~:exports"] as? [[String: Any]])
        XCTAssertEqual(Set(exports[0].keys), ["~:file-id", "~:page-id", "~:object-id", "~:name"])
        // One board alone stays a plain export of that board.
        let single = try PenpotClient.exportTransitBody(fileID: "f", items: [items[0]], profileID: "u",
                                                        type: .pdf, scale: 1, suffix: "", name: "Deck")
        let singleBody = try XCTUnwrap(JSONSerialization.jsonObject(with: single) as? [String: Any])
        XCTAssertEqual(singleBody["~:cmd"] as? String, "~:export-shapes")
    }

    // The device's own "boards as PDF": every page of every board's document, each on
    // its own box, in order.
    func testBoardDocumentsJoinIntoOnePDF() throws {
        func document(_ size: CGSize) -> CGPDFDocument {
            let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
                context.beginPage()
                UIColor.red.setFill()
                context.fill(CGRect(x: 10, y: 10, width: 20, height: 20))
            }
            return CGPDFDocument(CGDataProvider(data: data as CFData)!)!
        }
        let joined = NSMutableData()
        let context = try XCTUnwrap(CGContext(consumer: CGDataConsumer(data: joined as CFMutableData)!,
                                              mediaBox: nil, nil))
        XCTAssertTrue(BoardRenders.append(document(CGSize(width: 1920, height: 1080)), to: context))
        XCTAssertTrue(BoardRenders.append(document(CGSize(width: 375, height: 812)), to: context))
        context.closePDF()
        let result = try XCTUnwrap(CGPDFDocument(CGDataProvider(data: joined as CFData)!))
        XCTAssertEqual(result.numberOfPages, 2)
        XCTAssertEqual(result.page(at: 1)?.getBoxRect(.mediaBox).size, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(result.page(at: 2)?.getBoxRect(.mediaBox).size, CGSize(width: 375, height: 812))

        // The exporter's PDFs of several pages, one after the other in one document.
        let pages = try XCTUnwrap(BoardRenders.joined([joined as Data, joined as Data]))
        XCTAssertEqual(CGPDFDocument(CGDataProvider(data: pages as CFData)!)?.numberOfPages, 4)
        XCTAssertNil(BoardRenders.joined([Data("not a pdf".utf8)]))
    }

    // WebKit's createPDF cuts a board taller than 14,400 pt into pages of at most that
    // height: the board is all of them, one under the other, not the first one stretched.
    func testATallRenderIsItsPagesOneUnderTheOther() throws {
        let data = NSMutableData()
        let context = try XCTUnwrap(CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!,
                                              mediaBox: nil, nil))
        for (height, color) in [(CGFloat(14_400), UIColor.red), (600, .blue)] {
            var box = CGRect(x: 0, y: 0, width: 100, height: height)
            context.beginPage(mediaBox: &box)
            context.setFillColor(color.cgColor)
            context.fill(box)
            context.endPage()
        }
        context.closePDF()
        let document = try XCTUnwrap(CGPDFDocument(CGDataProvider(data: data as CFData)!))
        XCTAssertEqual(document.boardSize, CGSize(width: 100, height: 15_000))

        let size = CGSize(width: 10, height: 1_500)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            document.drawBoard(in: context.cgContext, rect: CGRect(origin: .zero, size: size))
        }
        var pixels = [UInt8](repeating: 0, count: 10 * 1_500 * 4)
        let bitmap = try XCTUnwrap(CGContext(data: &pixels, width: 10, height: 1_500, bitsPerComponent: 8,
                                             bytesPerRow: 40, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(try XCTUnwrap(image.cgImage), in: CGRect(origin: .zero, size: size))
        // Rows counted from the top: the first page ends at 1,440 of 1,500.
        func color(atRow row: Int) -> (red: UInt8, blue: UInt8) {
            let offset = (row * 10 + 5) * 4
            return (pixels[offset], pixels[offset + 2])
        }
        XCTAssertGreaterThan(color(atRow: 10).red, 200)
        XCTAssertGreaterThan(color(atRow: 1_430).red, 200)
        XCTAssertGreaterThan(color(atRow: 1_450).blue, 200)
        XCTAssertLessThan(color(atRow: 1_450).red, 50)
        XCTAssertGreaterThan(color(atRow: 1_495).blue, 200)
    }

    // The download goes to the server the app talks to, whatever public URI the
    // exporter put in (a devenv's https port, a LAN address).
    func testDownloadAddressUsesTheAppsServer() {
        let base = URL(string: "http://localhost:3450")!
        let uri = URL(string: "https://localhost:3449/assets/by-id/abc")!
        XCTAssertEqual(PenpotClient.reachable(uri, on: base).absoluteString, "http://localhost:3450/assets/by-id/abc")
        let same = URL(string: "https://design.penpot.app/assets/by-id/abc")!
        XCTAssertEqual(PenpotClient.reachable(same, on: URL(string: "https://design.penpot.app")!), same)
    }

    // Leading `~`/`^` in user-controlled strings must be escaped per transit rules.
    func testTransitStringEscaping() {
        XCTAssertEqual(PenpotClient.transitString("~tilde"), "~~tilde")
        XCTAssertEqual(PenpotClient.transitString("^caret"), "~^caret")
        XCTAssertEqual(PenpotClient.transitString("plain ~ inside"), "plain ~ inside")
        XCTAssertEqual(PenpotClient.transitString(""), "")
    }

    // MARK: Response parsing

    private let base = URL(string: "https://design.penpot.app")!

    // Verbatim response shape from the verified contract (wait=true single export).
    func testExportResourceParsesContractResponse() throws {
        let json = """
        {
          "~:id": "~u0198f2a0-0000-0000-0000-000000000000",
          "~:name": "Board 1",
          "~:filename": "Board 1@2x.png",
          "~:mtype": "image/png",
          "~:uri": "https://design.penpot.app/assets/by-id/0198f2a0-1111-0000-0000-000000000000"
        }
        """
        let resource = try XCTUnwrap(
            PenpotClient.exportResource(fromTransit: Data(json.utf8), baseURL: base))
        XCTAssertEqual(resource.filename, "Board 1@2x.png")
        XCTAssertEqual(resource.mtype, "image/png")
        XCTAssertEqual(resource.uri?.absoluteString,
                       "https://design.penpot.app/assets/by-id/0198f2a0-1111-0000-0000-000000000000")
    }

    // Pre-2.12 servers answer wait=true without a uri — parse succeeds, uri stays nil
    // (the client then reports the exporter as unavailable).
    func testExportResourceWithoutURI() throws {
        let json = #"{"~:id": "~uabc", "~:filename": "x.png", "~:mtype": "image/png"}"#
        let resource = try XCTUnwrap(
            PenpotClient.exportResource(fromTransit: Data(json.utf8), baseURL: base))
        XCTAssertNil(resource.uri)
    }

    func testExportResourceResolvesRelativeURI() throws {
        let json = #"{"~:filename": "x.svg", "~:uri": "/assets/by-id/123"}"#
        let resource = try XCTUnwrap(
            PenpotClient.exportResource(fromTransit: Data(json.utf8), baseURL: base))
        XCTAssertEqual(resource.uri?.absoluteString, "https://design.penpot.app/assets/by-id/123")
    }

    // Transit's compact JSON encoding wraps maps as ["^ ", k1, v1, …] and tags typed
    // values (~r = URI) — the live SaaS exporter answers in this form.
    func testExportResourceParsesCompactTransitForm() throws {
        let json = """
        ["^ ", "~:id", "~u0198f2a0-0000-0000-0000-000000000000",
               "~:name", "Board 1",
               "~:filename", "Board 1.png",
               "~:mtype", "image/png",
               "~:uri", "~rhttps://design.penpot.app/assets/by-id/123"]
        """
        let resource = try XCTUnwrap(
            PenpotClient.exportResource(fromTransit: Data(json.utf8), baseURL: base))
        XCTAssertEqual(resource.filename, "Board 1.png")
        XCTAssertEqual(resource.uri?.absoluteString, "https://design.penpot.app/assets/by-id/123")
    }

    // A ~r-tagged uri in the verbose object form must be untagged too; a resource with a
    // uri but no filename is still usable (the client falls back to its own name).
    func testExportResourceUntagsURIAndToleratesMissingFilename() throws {
        let json = #"{"~:uri": "~rhttps://design.penpot.app/assets/by-id/9", "~:mtype": "image/png"}"#
        let resource = try XCTUnwrap(
            PenpotClient.exportResource(fromTransit: Data(json.utf8), baseURL: base))
        XCTAssertNil(resource.filename)
        XCTAssertEqual(resource.uri?.absoluteString, "https://design.penpot.app/assets/by-id/9")
    }

    // Penpot registers a CUSTOM transit tag "uri" (multi-char), so the live server sends
    // the uri as a tagged map {"~#uri": …} (verbose) or ["~#uri", …] (compact) — exactly
    // the case that once surfaced as a bogus "no export service". Verified live 2026-08-06.
    func testExportResourceUnwrapsCustomTaggedURI() throws {
        let verbose = """
        {"~:id": "~uabc", "~:filename": "metaball_cover_penpot.png", "~:mtype": "image/png",
         "~:uri": {"~#uri": "https://design.penpot.app/assets/by-id/42"}}
        """
        let fromVerbose = try XCTUnwrap(
            PenpotClient.exportResource(fromTransit: Data(verbose.utf8), baseURL: base))
        XCTAssertEqual(fromVerbose.filename, "metaball_cover_penpot.png")
        XCTAssertEqual(fromVerbose.uri?.absoluteString, "https://design.penpot.app/assets/by-id/42")

        let compact = """
        ["^ ", "~:filename", "x.png", "~:uri", ["~#uri", "https://design.penpot.app/assets/by-id/7"]]
        """
        let fromCompact = try XCTUnwrap(
            PenpotClient.exportResource(fromTransit: Data(compact.utf8), baseURL: base))
        XCTAssertEqual(fromCompact.uri?.absoluteString, "https://design.penpot.app/assets/by-id/7")
    }

    // Non-transit bodies (HTML error pages, arrays) must yield nil, not a bogus resource.
    func testExportResourceRejectsGarbage() {
        XCTAssertNil(PenpotClient.exportResource(fromTransit: Data("<html></html>".utf8), baseURL: base))
        XCTAssertNil(PenpotClient.exportResource(fromTransit: Data("[1,2]".utf8), baseURL: base))
        XCTAssertNil(PenpotClient.exportResource(fromTransit: Data(#"{"~:id": "~ux"}"#.utf8), baseURL: base))
        XCTAssertNil(PenpotClient.exportResource(fromTransit: Data(#"["^ ", "~:id", "~ux"]"#.utf8), baseURL: base))
    }

    // MARK: Errors & files

    // Exporter error bodies are transit-encoded — the summary must surface the short
    // hint/code, stripped of the "~:" tag, not the raw body.
    func testTransitErrorSummary() {
        let error = PenpotError.server(
            status: 400,
            body: #"{"~:type": "~:validation", "~:code": "~:spec-validation"}"#)
        XCTAssertEqual(error.errorDescription,
                       String(format: .appLocalized("Request failed (%lld): %@"), 400, "spec-validation"))
    }

    func testExportedDocumentFileSanitizesName() throws {
        let doc = try ExportedDocument.file(data: Data("x".utf8), filename: "a/b\\c:d.png")
        XCTAssertEqual(doc.url.lastPathComponent, "a-b-c-d.png")
        let fallback = try ExportedDocument.file(data: Data("x".utf8), filename: "  ",
                                                 fallbackName: "board.png")
        XCTAssertEqual(fallback.url.lastPathComponent, "board.png")
    }

    // The .penpot path delegates to file(...) and must keep its exact old behavior.
    func testExportedDocumentPenpotKeepsBehavior() throws {
        XCTAssertEqual(try ExportedDocument.penpot(data: Data("x".utf8), name: "My File").url.lastPathComponent,
                       "My File.penpot")
        XCTAssertEqual(try ExportedDocument.penpot(data: Data("x".utf8), name: "a/b").url.lastPathComponent,
                       "a-b.penpot")
        XCTAssertEqual(try ExportedDocument.penpot(data: Data("x".utf8), name: " ").url.lastPathComponent,
                       "file.penpot")
        XCTAssertEqual(try ExportedDocument.penpot(data: Data("x".utf8), name: "done.PENPOT").url.lastPathComponent,
                       "done.PENPOT")
    }

    // MARK: Web view CSS injection

    // The injected CSS must reach the page verbatim: once a backtick in a CSS comment ended
    // the JS template literal it was pasted into, and every hiding rule silently vanished.
    func testStyleInjectionScriptKeepsCSSVerbatim() {
        let tricky = "/* `quoted` ${x} \\ “≥” */ [class*='cookie' i] { display: none !important; }"
        for css in [tricky, PenpotCanvasView.hideChromeCSS, PenpotViewModeView.hideViewerChromeCSS] {
            let context = JSContext()!
            context.evaluateScript("""
                var captured = null;
                var document = { createElement: function () { return {}; },
                                 head: { appendChild: function (el) { captured = el.textContent; } } };
                """)
            context.evaluateScript(PenpotWebView.styleInjectionScript(css: css))
            XCTAssertNil(context.exception, "script threw: \(String(describing: context.exception))")
            XCTAssertEqual(context.objectForKeyedSubscript("captured")?.toString(), css)
        }
    }

    /// A JS context with just enough of a page for the route and input-guard scripts.
    private func pageContext(search: String, hash: String) -> JSContext {
        let context = JSContext()!
        context.evaluateScript("""
            var window = this;
            var location = { search: '\(search)', hash: '\(hash)' };
            var history = { pushState: function () {}, replaceState: function () {} };
            var listeners = {}, routes = [];
            window.addEventListener = function (type, fn) { (listeners[type] = listeners[type] || []).push(fn); };
            window.dispatchEvent = function (e) { routes.push(e.detail); };
            var document = { addEventListener: function () {} };
            function CustomEvent(type, init) { this.type = type; this.detail = init.detail; }
            """)
        context.evaluateScript(PenpotWebView.routeJS)
        context.evaluateScript(PenpotWebView.readOnlyGuardJS)
        return context
    }

    // Penpot 2.19 moved from hash routing (`#/workspace?…`) to query routing
    // (`/?screen=workspace&…`). The input guard keyed on the hash, saw no workspace and let
    // every tap through, so boards could be dragged. Both forms must block; only auth may not.
    func testReadOnlyGuardBlocksWorkspaceInBothRoutingStyles() {
        let cases: [(search: String, hash: String, route: String, blocked: Bool)] = [
            ("?screen=workspace&file-id=f", "", "workspace", true),
            ("", "#/workspace?file-id=f", "workspace", true),
            ("?screen=viewer&file-id=f", "", "viewer", true),
            ("", "#/view?file-id=f", "viewer", true),
            ("?screen=auth-login", "", "auth-login", false),
            ("", "#/auth/login", "auth-login", false),
            ("", "", "", true),
        ]
        for c in cases {
            let context = pageContext(search: c.search, hash: c.hash)
            XCTAssertEqual(context.evaluateScript("window.__penpotRoute()")?.toString(), c.route,
                           "route of \(c.search)\(c.hash)")
            let blocked = context.evaluateScript("""
                (function () {
                  var blocked = false;
                  var e = { isTrusted: true, preventDefault: function () { blocked = true; },
                            stopImmediatePropagation: function () {} };
                  listeners['pointerdown'].forEach(function (fn) { fn(e); });
                  return blocked;
                })()
                """)?.toBool()
            XCTAssertNil(context.exception, "script threw: \(String(describing: context.exception))")
            XCTAssertEqual(blocked, c.blocked, "pointerdown on \(c.search)\(c.hash)")
        }
    }

    // The new router navigates with pushState, which fires no hashchange: route changes are
    // reported from the hooked history API (session expiry → `auth-login`).
    func testRouteChangesAreReportedFromHistoryAPI() {
        let context = pageContext(search: "?screen=viewer", hash: "")
        context.evaluateScript("""
            history.replaceState(null, '', '?screen=viewer');
            location.search = '?screen=auth-login';
            history.pushState(null, '', '?screen=auth-login');
            """)
        XCTAssertNil(context.exception, "script threw: \(String(describing: context.exception))")
        XCTAssertEqual(context.evaluateScript("routes.join(',')")?.toString(), "viewer,auth-login")
    }
}
