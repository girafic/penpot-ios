import XCTest
@testable import PenpotiOS

/// The files and boards kept at hand (``Favorites``).
@MainActor
final class FavoritesTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func file(_ id: String, _ name: String) -> FileListItem {
        FileListItem(id: id, name: name, projectId: "p", teamId: "t", modifiedAt: nil, isShared: nil, thumbnailId: nil)
    }

    private func board(_ id: String, _ name: String, x: Double = 0) -> Board {
        Board(id: id, pageID: "page", name: name, selrect: Selrect(x: x, y: 0, width: 390, height: 844))
    }

    func testAddRemoveNewestFirst() {
        let favorites = Favorites(directory: directory)
        favorites.toggle(file: file("f1", "Plants"), accountID: "a")
        favorites.toggle(file: file("f1", "Plants"), board: board("b1", "Home"), accountID: "a")
        XCTAssertEqual(favorites.list(accountID: "a").map(\.id), ["f1/b1", "f1"])
        XCTAssertTrue(favorites.contains(fileID: "f1", accountID: "a"))
        XCTAssertTrue(favorites.contains(fileID: "f1", boardID: "b1", accountID: "a"))
        XCTAssertFalse(favorites.contains(fileID: "f1", accountID: "other"), "each account has its own")
        favorites.toggle(file: file("f1", "Plants"), accountID: "a")
        XCTAssertEqual(favorites.list(accountID: "a").map(\.id), ["f1/b1"])
    }

    /// Kept on the device: a new start reads them again.
    func testKeptAcrossLaunches() {
        Favorites(directory: directory).toggle(file: file("f1", "Plants"), board: board("b1", "Home"), accountID: "a")
        let again = Favorites(directory: directory).list(accountID: "a")
        XCTAssertEqual(again.first?.board?.name, "Home")
        XCTAssertEqual(again.first?.file.name, "Plants")
    }

    /// The file opened takes its favorites' names and boards as they are now.
    func testRefreshTakesNewNames() {
        let favorites = Favorites(directory: directory)
        favorites.toggle(file: file("f1", "Plants"), board: board("b1", "Home"), accountID: "a")
        favorites.refresh(accountID: "a", fileID: "f1", name: "Plants app", boards: [board("b1", "Start", x: 40)])
        let item = Favorites(directory: directory).list(accountID: "a").first
        XCTAssertEqual(item?.file.name, "Plants app")
        XCTAssertEqual(item?.board?.name, "Start")
        XCTAssertEqual(item?.board?.selrect.x, 40)
    }

    /// Logging out deletes them.
    func testForget() {
        let favorites = Favorites(directory: directory)
        favorites.toggle(file: file("f1", "Plants"), accountID: "a")
        favorites.forget(accountID: "a")
        XCTAssertTrue(Favorites(directory: directory).list(accountID: "a").isEmpty)
    }

    /// A board opens in its file through a link to it, as Penpot's "Copy link" makes one.
    func testBoardLink() throws {
        let link = try XCTUnwrap(FavoritesView.link(server: URL(string: "https://design.penpot.app/")!,
                                                    file: file("f1", "Plants"), board: board("b1", "Home")))
        XCTAssertEqual(link.fileID, "f1")
        XCTAssertEqual(link.pageID, "page")
        XCTAssertEqual(link.boardIDs, ["b1"])
        XCTAssertEqual(link.teamID, "t")
    }
}
