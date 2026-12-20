import XCTest
@testable import PenpotiOS

/// Penpot's links in every shape they come in: hash routes (before 2.19, and every
/// comment email), query routes (2.19+), Penpot 1's ids in the path; and the ways they
/// reach the app (its own URL scheme, text with a link in it).
final class PenpotLinkTests: XCTestCase {

    private func link(_ string: String, file: StaticString = #filePath, line: UInt = #line) throws -> PenpotLink {
        try XCTUnwrap(PenpotLink(url: URL(string: string)!), file: file, line: line)
    }

    func testCommentEmail() throws {
        // `format-comment-url` in the backend: the hash route, still.
        let link = try link("https://design.penpot.app/#/workspace?file-id=f1&page-id=p1&team-id=t1&comment-id=c1")
        XCTAssertEqual(link.destination, .workspace)
        XCTAssertEqual(link.server.absoluteString, "https://design.penpot.app")
        XCTAssertEqual(link.teamID, "t1")
        XCTAssertEqual(link.fileID, "f1")
        XCTAssertEqual(link.pageID, "p1")
        XCTAssertEqual(link.commentID, "c1")
        XCTAssertEqual(link.serverLabel, "design.penpot.app")
    }

    func testQueryRouteWithBoards() throws {
        // 2.19+, "Copy link" with two boards selected: one `board-id` each.
        let link = try link("https://design.penpot.app/?screen=workspace&team-id=t1&file-id=f1&page-id=p1&board-id=b1&board-id=b2")
        XCTAssertEqual(link.destination, .workspace)
        XCTAssertEqual(link.boardIDs, ["b1", "b2"])
        XCTAssertEqual(link.server.absoluteString, "https://design.penpot.app")
    }

    func testPenpotOnePaths() throws {
        let workspace = try link("https://penpot.example.com/#/workspace/pr1/f1?page-id=p1")
        XCTAssertEqual(workspace.projectID, "pr1")
        XCTAssertEqual(workspace.fileID, "f1")
        XCTAssertEqual(workspace.pageID, "p1")

        let view = try link("https://penpot.example.com/#/view/f1/p1/3?token=x")
        XCTAssertEqual(view.destination, .viewer(.interactions))
        XCTAssertEqual(view.fileID, "f1")
        XCTAssertEqual(view.pageID, "p1")
        XCTAssertEqual(view.index, 3)

        let dashboard = try link("https://penpot.example.com/#/dashboard/team/t1/projects/pr1")
        XCTAssertEqual(dashboard.destination, .dashboard)
        XCTAssertEqual(dashboard.teamID, "t1")
        XCTAssertEqual(dashboard.projectID, "pr1")
    }

    func testViewMode() throws {
        let share = try link("http://localhost:3450/#/view?file-id=f1&page-id=p1&section=inspect&index=2&share-id=s1")
        XCTAssertEqual(share.destination, .viewer(.inspect))
        XCTAssertEqual(share.index, 2)
        XCTAssertEqual(share.shareID, "s1")
        XCTAssertEqual(share.server.absoluteString, "http://localhost:3450")
        XCTAssertEqual(share.serverLabel, "localhost:3450")

        let frame = try link("https://design.penpot.app/?screen=viewer&file-id=f1&page-id=p1&section=comments&frame-id=b1")
        XCTAssertEqual(frame.destination, .viewer(.comments))
        XCTAssertEqual(frame.frameID, "b1")
    }

    func testDashboard() throws {
        XCTAssertEqual(try link("https://design.penpot.app/#/dashboard/recent?team-id=t1").teamID, "t1")
        let files = try link("https://design.penpot.app/?screen=dashboard-files&team-id=t1&project-id=pr1")
        XCTAssertEqual(files.destination, .dashboard)
        XCTAssertEqual(files.projectID, "pr1")
        XCTAssertNil(files.fileID)
    }

    func testServerUnderAPath() throws {
        let link = try link("https://example.com/penpot/#/workspace?file-id=f1")
        XCTAssertEqual(link.server.absoluteString, "https://example.com/penpot")
    }

    func testNotPenpotLinks() {
        for string in ["https://design.penpot.app/",                       // no route
                       "https://design.penpot.app/#/workspace?team-id=t1", // the editor, but no file
                       "https://design.penpot.app/#/auth/login",
                       "https://design.penpot.app/#?template=x",
                       "https://example.com/page?id=1",
                       "mailto:someone@example.com"] {
            XCTAssertNil(PenpotLink(url: URL(string: string)!), string)
        }
    }

    func testAppScheme() throws {
        var components = URLComponents()
        components.scheme = PenpotLink.appScheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "url", value: "https://design.penpot.app/#/workspace?file-id=f1&team-id=t1")]
        let link = try XCTUnwrap(PenpotLink(appURL: components.url!))
        XCTAssertEqual(link.fileID, "f1")
        XCTAssertEqual(link.teamID, "t1")
        XCTAssertNil(PenpotLink(appURL: URL(string: "https://design.penpot.app/#/workspace?file-id=f1")!))
    }

    // What the share extension hands the app: the whole link, its own query and route
    // intact (the view mode's `&`s, a hash route's `#`).
    func testAppURLCarriesTheWholeLink() throws {
        for string in ["https://design.penpot.app/?screen=viewer&file-id=f1&page-id=p1&index=2&share-id=s1",
                       "https://design.penpot.app/#/workspace?team-id=t1&file-id=f1&page-id=p1&board-id=b1&board-id=b2"] {
            let link = try self.link(string)
            let appURL = try XCTUnwrap(link.appURL)
            XCTAssertEqual(appURL.scheme, PenpotLink.appScheme)
            XCTAssertEqual(PenpotLink(appURL: appURL), link)
        }
    }

    func testLinkInText() throws {
        let text = "Have a look: https://design.penpot.app/#/workspace?file-id=f1&team-id=t1&page-id=p1 thanks!"
        let link = try XCTUnwrap(PenpotLink(text: text))
        XCTAssertEqual(link.pageID, "p1")
        XCTAssertEqual(try XCTUnwrap(PenpotLink(text: "  design.penpot.app/#/workspace?file-id=f1\n")).fileID, "f1")
        XCTAssertNil(PenpotLink(text: "no link here"))
    }
}

/// Handoff's links: Penpot's own routes, which the app reads back when another iPhone hands
/// a screen over.
final class HandoffLinkTests: XCTestCase {
    private let server = URL(string: "https://design.penpot.app/")!

    func testWorkspaceLinksReadBack() throws {
        let url = try XCTUnwrap(Handoff.workspaceURL(server: server, fileID: "f", teamID: "t", pageID: "p", boardID: "b"))
        XCTAssertEqual(url.absoluteString, "https://design.penpot.app/#/workspace?team-id=t&file-id=f&page-id=p&board-id=b")
        let link = try XCTUnwrap(PenpotLink(url: url))
        XCTAssertEqual(link.fileID, "f")
        XCTAssertEqual(link.teamID, "t")
        XCTAssertEqual(link.pageID, "p")
        XCTAssertEqual(link.boardIDs, ["b"])
        XCTAssertEqual(Handoff.workspaceURL(server: server, fileID: "f", teamID: nil)?.absoluteString,
                       "https://design.penpot.app/#/workspace?file-id=f")
    }

    func testViewModeLinkReadsBack() throws {
        let url = try XCTUnwrap(Handoff.viewModeURL(server: server, fileID: "f", pageID: "p", boardID: "b"))
        XCTAssertEqual(url.absoluteString, "https://design.penpot.app/#/view?file-id=f&page-id=p&frame-id=b&section=interactions")
        let link = try XCTUnwrap(PenpotLink(url: url))
        XCTAssertEqual(link.frameID, "b")
        XCTAssertEqual(link.pageID, "p")
    }

    // MARK: - What Handoff offers

    /// The screen on top is offered: a board over its file, the file again once it is gone.
    @MainActor
    func testHandoffOffersTheTopScreen() {
        let offers = HandoffOffers()
        let file = HandoffOffers.Offer(id: UUID(), url: URL(string: "https://penpot.example/file"), title: "File")
        let cover = HandoffOffers.Offer(id: UUID(), url: URL(string: "https://penpot.example/canvas"), title: "Canvas")
        offers.offer(file)
        XCTAssertEqual(offers.current, file.url)
        offers.offer(cover)
        XCTAssertEqual(offers.current, cover.url)
        offers.withdraw(cover.id)
        XCTAssertEqual(offers.current, file.url)
        offers.withdraw(file.id)
        XCTAssertNil(offers.current)
    }

    /// A screen changing its link (another page, the file's team once known) keeps its place.
    @MainActor
    func testAChangedHandoffLinkKeepsItsPlace() {
        let offers = HandoffOffers()
        var file = HandoffOffers.Offer(id: UUID(), url: nil, title: "")
        let board = HandoffOffers.Offer(id: UUID(), url: URL(string: "https://penpot.example/board"), title: "Board")
        offers.offer(file)
        XCTAssertNil(offers.current)
        offers.offer(board)
        file.url = URL(string: "https://penpot.example/file")
        offers.offer(file)
        XCTAssertEqual(offers.current, board.url)
        XCTAssertEqual(offers.offers.count, 2)
        offers.withdraw(board.id)
        XCTAssertEqual(offers.current, file.url)
    }
}
