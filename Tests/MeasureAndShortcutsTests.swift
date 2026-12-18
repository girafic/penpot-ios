import XCTest
@testable import PenpotiOS

/// Inspect's distances between two shapes (Penpot's `measurements.cljs`), and the files iOS
/// search and Shortcuts offer (``FileDirectory``, ``Spotlight``).
final class MeasureAndShortcutsTests: XCTestCase {

    // MARK: - Distances

    private func lengths(_ distances: [InspectOverlay.Distance]) -> [CGFloat] {
        distances.map { ($0.length * 100).rounded() / 100 }
    }

    /// Without a shape to measure against, the board: from each edge of the selection to
    /// the board's, through the selection's middle.
    func testBoardHoldsTheSelection() {
        let distances = InspectOverlay.distances(from: CGRect(x: 0, y: 0, width: 400, height: 800),
                                                 to: CGRect(x: 50, y: 100, width: 100, height: 40))
        XCTAssertEqual(distances, [
            .init(from: CGPoint(x: 100, y: 0), to: CGPoint(x: 100, y: 100)),
            .init(from: CGPoint(x: 100, y: 800), to: CGPoint(x: 100, y: 140)),
            .init(from: CGPoint(x: 0, y: 120), to: CGPoint(x: 50, y: 120)),
            .init(from: CGPoint(x: 400, y: 120), to: CGPoint(x: 150, y: 120)),
        ])
    }

    /// Two rows of a list, one under the other: only the gap between them, through the
    /// middle of the shape measured against. (The Café Linde menu: 92 px.)
    func testShapesAboveEachOther() {
        let distances = InspectOverlay.distances(from: CGRect(x: 20, y: 240, width: 354, height: 68),
                                                 to: CGRect(x: 20, y: 80, width: 354, height: 68))
        XCTAssertEqual(distances, [.init(from: CGPoint(x: 197, y: 240), to: CGPoint(x: 197, y: 148))])
        XCTAssertEqual(lengths(distances), [92])
    }

    func testShapesSideBySide() {
        let distances = InspectOverlay.distances(from: CGRect(x: 300, y: 100, width: 50, height: 50),
                                                 to: CGRect(x: 100, y: 100, width: 100, height: 50))
        XCTAssertEqual(distances, [.init(from: CGPoint(x: 300, y: 125), to: CGPoint(x: 200, y: 125))])
    }

    /// A shape inside the selection: from its edges to the selection's.
    func testShapeInsideTheSelection() {
        let distances = InspectOverlay.distances(from: CGRect(x: 120, y: 120, width: 20, height: 20),
                                                 to: CGRect(x: 100, y: 100, width: 100, height: 100))
        XCTAssertEqual(lengths(distances), [20, 60, 20, 60])
        XCTAssertEqual(distances.first, .init(from: CGPoint(x: 130, y: 120), to: CGPoint(x: 130, y: 100)))
    }

    /// Edges that line up measure nothing.
    func testAlignedEdgesHaveNoDistance() {
        XCTAssertTrue(InspectOverlay.distances(from: CGRect(x: 0, y: 0, width: 100, height: 100),
                                               to: CGRect(x: 0, y: 0, width: 100, height: 100)).isEmpty)
    }

    // MARK: - Files for iOS search and Shortcuts

    private func file(_ id: String, team: String, opened: TimeInterval? = nil, name: String? = nil) -> KnownFile {
        KnownFile(id: id, name: name ?? id, teamID: team, teamName: "Team \(team)", projectID: "p",
                  projectName: "Project", openedAt: opened.map { Date(timeIntervalSince1970: $0) })
    }

    /// The recent files keep when they were opened; files opened earlier stay; a team that
    /// couldn't be read keeps its files; a team the account left takes its files along.
    func testMergeKeepsOpenedFilesAndUnreadTeams() {
        let previous = [
            file("a", team: "1", opened: 200),
            file("b", team: "1", opened: 100),
            file("c", team: "2"),
            file("x", team: "3", opened: 300),
        ]
        let merged = FileDirectory.merge(previous: previous, recent: [file("a", team: "1", name: "A renamed")],
                                         teams: ["1", "2"], readTeams: ["1"])
        XCTAssertEqual(merged.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(merged[0].name, "A renamed")
        XCTAssertEqual(merged[0].openedAt, Date(timeIntervalSince1970: 200))
    }

    func testMergeDropsFilesNoLongerRecentAndNeverOpened() {
        let merged = FileDirectory.merge(previous: [file("old", team: "1")], recent: [file("new", team: "1")],
                                         teams: ["1"], readTeams: ["1"])
        XCTAssertEqual(merged.map(\.id), ["new"])
    }

    func testMergeKeepsTheLatestOpenedFiles() {
        let previous = (0..<60).map { file("f\($0)", team: "1", opened: TimeInterval($0)) }
        let merged = FileDirectory.merge(previous: previous, recent: [], teams: ["1"], readTeams: ["1"])
        XCTAssertEqual(merged.count, FileDirectory.openedLimit)
        XCTAssertEqual(merged.first?.id, "f59")
        XCTAssertFalse(merged.contains { $0.id == "f9" })
    }

    func testDetailNamesProjectAndTeam() {
        XCTAssertEqual(file("a", team: "1").detail, "Project · Team 1")
        var drafts = file("a", team: "1")
        drafts.projectName = nil
        XCTAssertEqual(drafts.detail, "Team 1")
    }

    func testSpotlightIdentifierRoundTrips() throws {
        let id = Spotlight.identifier(accountID: "acc-1", fileID: "file-2")
        let parsed = try XCTUnwrap(Spotlight.parse(id))
        XCTAssertEqual(parsed.accountID, "acc-1")
        XCTAssertEqual(parsed.fileID, "file-2")
        XCTAssertNil(Spotlight.parse("no-slash"))
        XCTAssertNil(Spotlight.parse("a/b/c"))
        XCTAssertNil(Spotlight.parse("/b"))
    }

    /// A file of a removed account leaves no trace: its list goes with it.
    func testForgetRemovesTheAccountsFiles() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileDirectoryTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileDirectory(directory: directory, indexesSpotlight: false)
        let account = "0f3a6c1e-1111-4222-8333-944455556666"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let seeded = #"{"files":[{"id":"f1","name":"One","teamID":"t","teamName":"Team"}]}"#
        try Data(seeded.utf8).write(to: directory.appendingPathComponent("\(account).json"))

        let files = await store.files(accountID: account)
        XCTAssertEqual(files.map(\.name), ["One"])
        await store.remove(accountID: account, fileID: "f1")
        let afterRemove = await store.files(accountID: account)
        XCTAssertTrue(afterRemove.isEmpty)
        await store.forget(accountID: account)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("\(account).json").path))
    }
}
