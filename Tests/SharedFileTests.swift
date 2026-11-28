import XCTest
@testable import PenpotiOS

/// What a share link opens: Penpot's view-only bundle (`get-view-only-bundle` with a
/// `share-id`), and the client that plays and draws a file from it, since Penpot serves a
/// share link's `get-page` and `get-font-variants` only to a session.
final class SharedFileTests: XCTestCase {

    /// A bundle as Penpot sends one for a share link of two of a file's pages: the server
    /// leaves the third out; one page inline, one as a fragment pointer.
    private let bundle = """
    {
      "permissions": {"type": "share-link", "canRead": true, "pages": ["p2", "p1"],
                      "isLogged": false, "whoComment": "team", "whoInspect": "team", "inTeam": false},
      "file": {
        "id": "file-1", "name": "Deck", "revn": 42, "projectId": "proj-1",
        "data": {
          "id": "file-1",
          "pages": ["p1", "p2"],
          "pagesIndex": {
            "p1": {"id": "p1", "name": "Intro", "background": "#101010",
                   "objects": {"00000000-0000-0000-0000-000000000000":
                                 {"id": "00000000-0000-0000-0000-000000000000", "type": "frame", "shapes": ["b1"]},
                               "b1": {"id": "b1", "name": "Cover", "type": "frame",
                                      "parentId": "00000000-0000-0000-0000-000000000000",
                                      "frameId": "00000000-0000-0000-0000-000000000000",
                                      "selrect": {"x": 0, "y": 0, "width": 1920, "height": 1080,
                                                  "x1": 0, "y1": 0, "x2": 1920, "y2": 1080}}}},
            "p2": ["fragment-9", {"created-at": "2026-11-03T06:00:24Z"}]
          }
        }
      },
      "project": {"id": "proj-1", "name": "Drafts", "teamId": "team-1"},
      "fonts": [{"id": "v1", "teamId": "team-1", "fontId": "font-1", "fontFamily": "Brand Sans",
                 "fontWeight": 400, "fontStyle": "normal", "woff1FileId": "media-1"}],
      "shareLinks": [], "libraries": [], "users": [], "profiles": []
    }
    """

    private func sharedFile() throws -> SharedFile {
        try SharedFile(bundle: Data(bundle.utf8), shareID: "share-1")
    }

    func testReadsTheBundle() throws {
        let file = try sharedFile()
        XCTAssertEqual(file.fileID, "file-1")
        XCTAssertEqual(file.name, "Deck")
        XCTAssertEqual(file.revision, 42)
        // The file carries no team id in a bundle: it is the project's.
        XCTAssertEqual(file.teamID, "team-1")
        XCTAssertEqual(file.fonts.map(\.fontFamily), ["Brand Sans"])
        XCTAssertEqual(file.fonts.first?.woff1FileId, "media-1")
        XCTAssertEqual(file.pointerPages, ["p2": "fragment-9"])
        // Only pages there is something of to show, until the pointer is fetched.
        XCTAssertEqual(file.pages, [CanvasPage(id: "p1", name: "Intro")])
    }

    // The renderer reads a page's JSON as `get-page` sends it, the player decodes it.
    func testPageJSONIsThePage() throws {
        let json = try XCTUnwrap(try sharedFile().pageJSON["p1"])
        let page = try JSONDecoder.penpot.decode(PenpotPage.self, from: json)
        XCTAssertEqual(page.name, "Intro")
        XCTAssertEqual(page.background, "#101010")
        XCTAssertEqual(page.viewerFrameIDs, ["b1"])
        XCTAssertNoThrow(try PenpotSVG.Page(pageJSON: json, server: URL(string: "https://design.penpot.app")!))
    }

    // A fetched pointer page takes its place in the file's order, with its name.
    func testResolvedPointerPageJoinsInOrder() throws {
        var file = try sharedFile()
        file.resolve("p2", json: Data(#"{"id": "p2", "name": "Outro", "objects": {}}"#.utf8))
        XCTAssertEqual(file.pages.map(\.name), ["Intro", "Outro"])
        // Only the pointers the bundle had: no page sneaks in.
        file.resolve("p3", json: Data(#"{"id": "p3", "name": "Secret", "objects": {}}"#.utf8))
        XCTAssertEqual(file.pages.map(\.id), ["p1", "p2"])
    }

    func testPointerObjectAndMissingPages() throws {
        let json = """
        {"file": {"id": "f", "name": "F", "teamId": "t",
                  "data": {"pages": ["a", "gone"],
                           "pagesIndex": {"a": {"type": "pointer", "id": "frag-a"}}}}}
        """
        let file = try SharedFile(bundle: Data(json.utf8), shareID: "s")
        XCTAssertEqual(file.teamID, "t")
        XCTAssertEqual(file.pointerPages, ["a": "frag-a"])
        XCTAssertTrue(file.pages.isEmpty)
        XCTAssertThrowsError(try SharedFile(bundle: Data(#"{"type": "not-found"}"#.utf8), shareID: "s"))
    }

    // Pages and fonts come from the file, never from the server, which wants a session.
    func testClientServesTheSharedFile() async throws {
        let client = PenpotClient(baseURL: URL(string: "https://design.penpot.app")!,
                                  session: .shareLink, shared: try sharedFile())
        let page = try await client.page(fileID: "file-1", pageID: "p1")
        XCTAssertEqual(page.name, "Intro")
        let fonts = try await client.fontVariants(teamID: "team-1")
        XCTAssertEqual(fonts.map(\.id), ["v1"])
        do {
            _ = try await client.pageJSON(fileID: "file-1", pageID: "p3")
            XCTFail("A page the link doesn't share")
        } catch PenpotError.server(let status, _) {
            XCTAssertEqual(status, 404)
        }
    }

    // Penpot's own view mode, for the link's viewers too.
    func testViewModeURLCarriesTheShareID() throws {
        let url = try XCTUnwrap(PenpotViewModeView.viewModeURL(
            baseURL: URL(string: "https://design.penpot.app")!, fileID: "f", pageID: "p",
            frameID: nil, index: 0, shareID: "s"))
        XCTAssertEqual(url.absoluteString, "https://design.penpot.app/#/view?file-id=f&page-id=p"
                       + "&section=interactions&index=0&share-id=s&wasm=false")
    }
}
