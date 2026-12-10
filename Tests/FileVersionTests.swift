import XCTest
@testable import PenpotiOS

/// A version of a file (`get-file-snapshot`) and how its boards stand against the file now.
final class FileVersionTests: XCTestCase {

    private static let root = "00000000-0000-0000-0000-000000000000"

    /// A page with boards "Home" (a rect in it), "Profile" and "Checkout"; `homeColor` is
    /// the rect's fill, `boards` the root's boards in their order.
    private static func page(homeColor: String, boards: [String]) -> String {
        let all: [String: String] = [
            "home": """
                "home": {"id": "home", "name": "Home", "type": "frame", "parentId": "\(root)",
                  "frameId": "\(root)", "shapes": ["hero"],
                  "selrect": {"x": 0, "y": 0, "width": 390, "height": 844}},
                "hero": {"id": "hero", "name": "Hero", "type": "rect", "parentId": "home", "frameId": "home",
                  "fills": [{"fillColor": "\(homeColor)", "fillOpacity": 1}],
                  "selrect": {"x": 24, "y": 80, "width": 342, "height": 240}}
                """,
            "profile": """
                "profile": {"id": "profile", "name": "Profile", "type": "frame", "parentId": "\(root)",
                  "frameId": "\(root)", "shapes": [],
                  "selrect": {"x": 460, "y": 0, "width": 390, "height": 844}}
                """,
            "checkout": """
                "checkout": {"id": "checkout", "name": "Checkout", "type": "frame", "parentId": "\(root)",
                  "frameId": "\(root)", "shapes": [],
                  "selrect": {"x": 920, "y": 0, "width": 390, "height": 844}}
                """,
            "onboarding": """
                "onboarding": {"id": "onboarding", "name": "Onboarding", "type": "frame", "parentId": "\(root)",
                  "frameId": "\(root)", "shapes": [],
                  "selrect": {"x": 1380, "y": 0, "width": 390, "height": 844}}
                """,
        ]
        let list = boards.map { "\"\($0)\"" }.joined(separator: ", ")
        return """
            {"id": "page-1", "name": "Screens", "objects": {
              "\(root)": {"id": "\(root)", "type": "frame", "parentId": "\(root)", "shapes": [\(list)]},
              \(boards.compactMap { all[$0] }.joined(separator: ",\n"))
            }}
            """
    }

    /// The snapshot's file as `get-file-snapshot` sends it: Home pink, Profile, Checkout.
    private static let snapshotJSON = """
        {"id": "file-1", "name": "App", "revn": 3,
         "data": {"pages": ["page-1"], "pagesIndex": {"page-1": \(page(homeColor: "#FF6FE0", boards: ["home", "profile", "checkout"]))}}}
        """

    func testReadsTheVersionsPagesAndBoards() throws {
        let version = try FileVersion(snapshotID: "snap-1", data: Data(Self.snapshotJSON.utf8))
        XCTAssertEqual(version.id, "snap-1")
        XCTAssertEqual(version.fileID, "file-1")
        XCTAssertEqual(version.pages.map(\.name), ["Screens"])
        XCTAssertEqual(Set(try version.summary("page-1")?.boards.map(\.name) ?? []), ["Home", "Profile", "Checkout"])
        XCTAssertNotNil(version.pageJSON("page-1"))
        XCTAssertEqual(try version.fingerprints("page-1").count, 3)
        XCTAssertNil(version.pageJSON("page-2"))
    }

    /// The version is walked, not parsed: the pages in `pages`' order with their names
    /// (escapes and all), pointers left out, each page's JSON exactly the page.
    func testFindsThePagesWithoutParsingTheFile() throws {
        let tricky = #"{"id": "p2", "name": "Caf\u00e9 \"Linde\" {draft}", "objects": {"a": {"name": "}]\\", "n": -1.5e3, "ok": true, "x": null, "shapes": []}}}"#
        let json = """
            {"name": "File", "revn": 9, "data": {"options": {"x": [1, {"y": "]"}]},
              "pagesIndex": {"p1": \(Self.page(homeColor: "#FF6FE0", boards: ["home"])),
                             "p2": \(tricky),
                             "p3": ["fragment-1", {"id": "p3"}]},
              "pages": ["p2", "p1", "p3"]},
             "id": "file-9"}
            """
        let version = try FileVersion(snapshotID: "snap-9", data: Data(json.utf8))
        XCTAssertEqual(version.fileID, "file-9")
        XCTAssertEqual(version.pages, [.init(id: "p2", name: "Café \"Linde\" {draft}"), .init(id: "p1", name: "Screens")])
        let page = try XCTUnwrap(version.pageJSON("p2"))
        let parsed = try JSONSerialization.jsonObject(with: page) as? NSDictionary
        let expected = try JSONSerialization.jsonObject(with: Data(tricky.utf8)) as? NSDictionary
        XCTAssertEqual(parsed, expected)
        XCTAssertNil(version.pageJSON("p3"))
    }

    func testABrokenVersionIsAnInvalidResponse() {
        for json in ["", "[1]", #"{"id": "f", "data": {"pagesIndex": {"p1": {"name": "x"#, #"{"data": {}}"#] {
            XCTAssertThrowsError(try FileVersion(snapshotID: "s", data: Data(json.utf8)), json) { error in
                guard case PenpotError.invalidResponse = error else { return XCTFail("\(error)") }
            }
        }
    }

    /// Home's rect changed color, Profile stayed, Checkout went, Onboarding came.
    func testComparesTheVersionWithThePageNow() throws {
        let version = try FileVersion(snapshotID: "snap-1", data: Data(Self.snapshotJSON.utf8))
        let now = Self.page(homeColor: "#7B2DE3", boards: ["home", "profile", "onboarding"])
        let comparison = try VersionComparison(version: version, pageID: "page-1", currentJSON: Data(now.utf8))
        XCTAssertEqual(comparison.changes["home"], .changed)
        XCTAssertEqual(comparison.changes["profile"], .unchanged)
        XCTAssertEqual(comparison.changes["checkout"], .deleted)
        XCTAssertEqual(comparison.added.map(\.name), ["Onboarding"])
        XCTAssertEqual(comparison.current["home"]?.name, "Home")
    }

    /// The same page, re-serialized with its keys in another order, is no change.
    func testTheSamePageIsUnchanged() throws {
        let version = try FileVersion(snapshotID: "snap-1", data: Data(Self.snapshotJSON.utf8))
        let same = Self.page(homeColor: "#FF6FE0", boards: ["home", "profile", "checkout"])
        let object = try JSONSerialization.jsonObject(with: Data(same.utf8))
        let reordered = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let comparison = try VersionComparison(version: version, pageID: "page-1", currentJSON: reordered)
        XCTAssertEqual(Set(comparison.changes.values), [.unchanged])
        XCTAssertTrue(comparison.added.isEmpty)
    }

    /// A page deleted since: every board of it is deleted.
    func testAPageGoneSinceDeletesItsBoards() throws {
        let version = try FileVersion(snapshotID: "snap-1", data: Data(Self.snapshotJSON.utf8))
        let comparison = try VersionComparison(version: version, pageID: "page-1", currentJSON: nil)
        XCTAssertEqual(Set(comparison.changes.values), [.deleted])
        XCTAssertTrue(comparison.added.isEmpty)
    }

    /// A version's renders are cached apart from the file's, and never change.
    func testVersionRendersHaveTheirOwnCacheKey() throws {
        let version = try FileVersion(snapshotID: "snap-1", data: Data(Self.snapshotJSON.utf8))
        let client = PenpotClient(baseURL: URL(string: "https://penpot.example")!)
        let board = try XCTUnwrap(version.summary("page-1")?.boards.first)
        let live = BoardRenders(client: client, fileID: "file-1", revision: 7, profileID: "p")
        let old = BoardRenders(client: client, fileID: "file-1", revision: 7, profileID: "p", version: version)
        XCTAssertEqual(live.key(for: board, kind: .vector).fileID, "file-1")
        XCTAssertEqual(old.key(for: board, kind: .vector).fileID, "file-1@snap-1")
        XCTAssertEqual(old.key(for: board, kind: .vector).revision, 0)
        XCTAssertNotEqual(live.key(for: board, kind: .vector), old.key(for: board, kind: .vector))
    }
}
