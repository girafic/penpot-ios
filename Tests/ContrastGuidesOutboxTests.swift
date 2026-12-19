import CoreGraphics
import XCTest
@testable import PenpotiOS

/// Inspect's contrast check, the boards' layout grids and guides, the version compare's
/// differences, boards in iOS search and comments written without a connection.
final class ContrastGuidesOutboxTests: XCTestCase {
    private let root = PenpotSVG.rootID

    private func page(_ shapes: [[String: Any]], boardFill: String? = "#FFFFFF") -> [String: [String: Any]] {
        var board: [String: Any] = ["id": "board", "type": "frame", "parentId": root, "frameId": root,
                                    "selrect": ["x": 0, "y": 0, "width": 400, "height": 300],
                                    "shapes": shapes.map { $0["id"] as! String }]
        if let boardFill { board["fills"] = [["fillColor": boardFill, "fillOpacity": 1]] }
        var objects: [String: [String: Any]] = [root: ["id": root, "type": "frame", "shapes": ["board"]], "board": board]
        for shape in shapes { objects[shape["id"] as! String] = shape }
        return objects
    }

    private func rect(_ id: String, fill: String, opacity: Double = 1, x: Double = 0, width: Double = 400,
                      type: String = "rect") -> [String: Any] {
        ["id": id, "type": type, "parentId": "board", "frameId": "board",
         "selrect": ["x": x, "y": 0, "width": width, "height": 300],
         "fills": [["fillColor": fill, "fillOpacity": opacity]]]
    }

    private func text(fill: String = "#777777", size: String = "14", weight: String = "400") -> [String: Any] {
        ["id": "text", "type": "text", "parentId": "board", "frameId": "board",
         "selrect": ["x": 100, "y": 100, "width": 100, "height": 20],
         "content": ["type": "root", "children": [["type": "paragraph-set", "children": [
             ["type": "paragraph", "children": [["text": "Hello", "fills": [["fillColor": fill, "fillOpacity": 1]],
                                                  "fontSize": size, "fontWeight": weight]]]]]]]]
    }

    // MARK: Contrast

    func testRatiosFollowWCAG() throws {
        let black = try XCTUnwrap(InspectContrast.RGB(hex: "#000000"))
        XCTAssertEqual(InspectContrast.ratio(black, .white), 21, accuracy: 0.001)
        let gray = try XCTUnwrap(InspectContrast.RGB(hex: "#777"))
        let ratio = InspectContrast.ratio(gray, .white)
        XCTAssertEqual(ratio, 4.478, accuracy: 0.005)
        // Cut, not rounded: just under 4.5 must not read as passing.
        XCTAssertEqual(InspectContrast.format(ratio), "4.47:1")
        XCTAssertTrue(InspectContrast.isLarge(fontSize: 24, weight: 400))
        XCTAssertTrue(InspectContrast.isLarge(fontSize: 19, weight: 700))
        XCTAssertFalse(InspectContrast.isLarge(fontSize: 19, weight: 400))
    }

    func testBackgroundIsTheTopmostOpaqueFillUnderTheText() {
        let objects = page([rect("dark", fill: "#000000"), text()])
        XCTAssertEqual(InspectContrast.background(behind: "text", objects: objects), .colors([.init(r: 0, g: 0, b: 0)]))
        // Half transparent black over the white board: mid gray.
        let veiled = page([rect("veil", fill: "#000000", opacity: 0.5), text()])
        guard case .colors(let colors) = InspectContrast.background(behind: "text", objects: veiled) else {
            return XCTFail("expected a color")
        }
        XCTAssertEqual(colors.map(\.hex), ["#808080"])
        // A shape beside the text doesn't count; nothing opaque at all reads as white.
        let beside = page([rect("side", fill: "#000000", x: 300, width: 100), text()], boardFill: nil)
        XCTAssertEqual(InspectContrast.background(behind: "text", objects: beside), .colors([.white]))
        // Shapes painted over the text don't count either.
        let over = page([text(), rect("over", fill: "#000000")])
        XCTAssertEqual(InspectContrast.background(behind: "text", objects: over), .colors([.white]))
        let photo = page([rect("photo", fill: "#000000", type: "image"), text()])
        XCTAssertEqual(InspectContrast.background(behind: "text", objects: photo), .image)
    }

    func testStylesTabShowsTheContrastPanel() throws {
        let objects = page([rect("dark", fill: "#000000"), text(fill: "#FFFFFF")])
        let panels = InspectStyles.panels("text", objects: objects, context: .init(), format: .hex, server: nil)
        let panel = try XCTUnwrap(panels.first { $0.kind == .contrast })
        let rows = try XCTUnwrap(panel.groups.first)
        XCTAssertEqual(rows.first { $0.detail == "21.00:1" }?.copy, "21.00:1")
        XCTAssertEqual(rows.filter { $0.style == .verdict(true) }.count, 2)
        // The panel sits right below the text's own.
        let kinds = panels.map(\.kind)
        XCTAssertEqual(kinds.firstIndex(of: .contrast), kinds.firstIndex(of: .text).map { $0 + 1 })

        let gray = InspectStyles.panels("text", objects: page([text(fill: "#777777")]), context: .init(),
                                        format: .hex, server: nil)
        let grayRows = try XCTUnwrap(gray.first { $0.kind == .contrast }?.groups.first)
        XCTAssertEqual(grayRows.filter { $0.style == .verdict(false) }.count, 2, "4.47:1 fails AA and AAA")
    }

    // MARK: Layout grids and guides

    func testColumnGridsFollowPenpotsGenericGrid() throws {
        // Twelve stretched columns with a 20 gutter fill 1000 exactly.
        let stretch = try XCTUnwrap(LayoutGuides.generic(start: 0, total: 1000,
                                                         params: ["size": 12, "gutter": 20, "margin": 0, "type": "stretch"]))
        XCTAssertEqual(stretch.count, 12)
        XCTAssertEqual(stretch.itemLength, 65, accuracy: 1e-9)
        XCTAssertEqual(stretch.position(11) + stretch.itemLength, 1000, accuracy: 1e-9)
        let center = try XCTUnwrap(LayoutGuides.generic(start: 0, total: 400,
                                                        params: ["size": 3, "itemLength": 100, "gutter": 10, "type": "center"]))
        XCTAssertEqual((0..<3).map(center.position), [40, 150, 260])
        let right = try XCTUnwrap(LayoutGuides.generic(start: 0, total: 300,
                                                       params: ["size": 2, "itemLength": 50, "gutter": 10, "margin": 20, "type": "right"]))
        XCTAssertEqual((0..<2).map(right.position), [170, 230])
        // No count: as many as fit (`calculate-size`), the gutter stretched to fill.
        let auto = try XCTUnwrap(LayoutGuides.generic(start: 0, total: 300,
                                                      params: ["itemLength": 50, "gutter": 10, "margin": 0, "type": "stretch"]))
        XCTAssertEqual(auto.count, 5)
        XCTAssertEqual(auto.gutter, 12.5, accuracy: 1e-9)
    }

    func testGridsAreDrawnForBoardsThatShowThem() {
        var objects = page([])
        objects["board"]?["grids"] = [
            ["type": "column", "display": true,
             "params": ["size": 4, "gutter": 0, "margin": 0, "type": "stretch", "color": ["color": "#DE4762", "opacity": 0.1]]],
            ["type": "square", "display": true, "params": ["size": 100, "color": ["color": "#000000", "opacity": 0.4]]],
            ["type": "row", "display": false, "params": ["size": 3, "gutter": 8]],
        ]
        let drawings = LayoutGuides.grids(boardID: "board", objects: objects)
        XCTAssertEqual(drawings.count, 2)
        // Columns without a gutter are lines: the first's left edge and every right edge.
        XCTAssertEqual(drawings[0].marks.count, 5)
        // A 100 square grid on 400×300: four vertical and three horizontal lines.
        XCTAssertEqual(drawings[1].marks.count, 7)
        XCTAssertEqual(drawings[1].opacity, 0.4)
    }

    func testGuidesOfThePageAndOfABoard() {
        let page: [String: Any] = ["guides": [
            "g1": ["id": "g1", "axis": "x", "position": 120, "frameId": NSNull()],
            "g2": ["id": "g2", "axis": "y", "position": 50, "frameId": "board"],
            "g3": ["id": "g3", "axis": "x", "position": 900],
            "g4": ["id": "g4", "axis": "y", "position": 10, "frameId": "elsewhere", "color": "#00FF00"],
        ]]
        let guides = LayoutGuides.guides(page: page)
        XCTAssertEqual(guides.count, 4)
        let lines = LayoutGuides.guideLines(guides, boardID: "board", objects: self.page([]))
        // The page's guide across the board, the board's own; one beyond it and one of
        // another board left out.
        XCTAssertEqual(lines.map { $0.1 }, [CGPoint(x: 120, y: 0), CGPoint(x: 0, y: 50)])
        // Older files keep them in `options`.
        XCTAssertEqual(LayoutGuides.guides(page: ["options": ["guides": page["guides"]!]]).count, 4)
    }

    // MARK: Versions

    func testDifferencesMarkChangedPixels() {
        let white: [UInt8] = [255, 255, 255, 255]
        let black: [UInt8] = [0, 0, 0, 255]
        let nearly: [UInt8] = [250, 250, 250, 255]
        let out = VersionDifferences.compare(white + white + nearly, black + white + white)
        XCTAssertEqual(Array(out[0..<3]), [0xFF, 0x6F, 0xE0])
        XCTAssertEqual(Array(out[4..<7]), [255, 255, 255])
        // Anti-aliasing noise is no change.
        XCTAssertEqual(out[8], 255)
    }

    // MARK: Search

    func testBoardIdentifiersRoundTrip() throws {
        let board = KnownBoard(id: "b1", name: "Home", pageID: "p1", pageName: "Screens")
        let id = Spotlight.identifier(accountID: "acc", fileID: "f1", board: board)
        let item = try XCTUnwrap(Spotlight.parse(id))
        XCTAssertEqual(item, Spotlight.Item(accountID: "acc", fileID: "f1", pageID: "p1", boardID: "b1"))
        XCTAssertNil(Spotlight.parse("acc/f1/p1/"))
        XCTAssertEqual(Spotlight.boardDomain(accountID: "acc", fileID: "f1"), "acc.f1")
    }

    func testBoardsGoWithTheirFile() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileDirectoryBoards-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileDirectory(directory: directory, indexesSpotlight: false)
        let account = "0f3a6c1e-1111-4222-8333-944455556666"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let seeded = #"{"files":[{"id":"f1","name":"One","teamID":"t","teamName":"Team"}]}"#
        try Data(seeded.utf8).write(to: directory.appendingPathComponent("\(account).json"))

        let boards = (0..<(FileDirectory.boardLimit + 3)).map {
            KnownBoard(id: "b\($0)", name: "Board \($0)", pageID: "p", pageName: "Page")
        }
        await store.noteBoards(accountID: account, fileID: "f1", boards: boards, previews: [:])
        let kept = await store.boards(accountID: account, fileID: "f1")
        XCTAssertEqual(kept.count, FileDirectory.boardLimit)
        // A file the app doesn't know gets none.
        await store.noteBoards(accountID: account, fileID: "unknown", boards: boards, previews: [:])
        let unknown = await store.boards(accountID: account, fileID: "unknown")
        XCTAssertTrue(unknown.isEmpty)
        // Kept on disk, and gone with the file.
        let reread = FileDirectory(directory: directory, indexesSpotlight: false)
        let rereadBoards = await reread.boards(accountID: account, fileID: "f1")
        XCTAssertEqual(rereadBoards.count, FileDirectory.boardLimit)
        await reread.remove(accountID: account, fileID: "f1")
        let afterRemove = await reread.boards(accountID: account, fileID: "f1")
        XCTAssertTrue(afterRemove.isEmpty)
    }

    // MARK: Comments without a connection

    @MainActor
    func testOutboxKeepsCommentsUntilSentOrDeleted() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CommentOutbox-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let outbox = CommentOutbox(url: url)
        outbox.add(accountID: "a", fileID: "f", target: .thread(pageID: "p", frameID: "b", position: Point(x: 1, y: 2)),
                   content: "New pin")
        outbox.add(accountID: "a", fileID: "f", target: .reply(threadID: "t"), content: "A reply")
        outbox.add(accountID: "other", fileID: "f", target: .reply(threadID: "t"), content: "Not mine")

        let reread = CommentOutbox(url: url)
        XCTAssertEqual(reread.items.count, 3)
        XCTAssertEqual(reread.threads(accountID: "a", fileID: "f", pageID: "p", frameID: "b").map(\.content), ["New pin"])
        XCTAssertEqual(reread.replies(accountID: "a", threadID: "t").map(\.content), ["A reply"])
        XCTAssertTrue(reread.hasWaiting(accountID: "a"))

        reread.forget(accountID: "a")
        XCTAssertEqual(reread.items.map(\.accountID), ["other"])
        reread.remove(reread.items[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "an empty outbox leaves no file")
    }
}
