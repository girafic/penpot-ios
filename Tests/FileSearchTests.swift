import XCTest
@testable import PenpotiOS

/// The file's search: texts and layer names from the page data, by root board, and what a
/// search finds in them, in the file's order.
final class FileSearchTests: XCTestCase {

    private static let root = "00000000-0000-0000-0000-000000000000"

    /// A board "Login" holding a renamed title text, a button component copy with its
    /// label, a hidden group with a text in it, and two "Label" texts; a text on the
    /// canvas outside every board.
    private static let pageJSON = """
        {"id": "page-1", "name": "Screens", "objects": {
          "\(root)": {"id": "\(root)", "type": "frame", "parentId": "\(root)",
            "shapes": ["board-1", "loose-text"]},
          "board-1": {"id": "board-1", "name": "Login", "type": "frame", "parentId": "\(root)",
            "frameId": "\(root)", "shapes": ["title", "button", "hidden-group", "label-a", "label-b"],
            "selrect": {"x": 0, "y": 0, "width": 390, "height": 844}},
          "title": {"id": "title", "name": "Headline", "type": "text", "parentId": "board-1",
            "content": {"type": "root", "children": [{"type": "paragraph-set", "children": [
              {"type": "paragraph", "children": [{"text": "Welcome "}, {"text": "back"}]},
              {"type": "paragraph", "children": [{"text": "Sign in to continue"}]}]}]}},
          "button": {"id": "button", "name": "Button / Primary", "type": "frame",
            "parentId": "board-1", "componentId": "c-1"},
          "button-label": {"id": "button-label", "name": "Continue", "type": "text",
            "parentId": "button",
            "content": {"type": "root", "children": [{"type": "paragraph-set", "children": [
              {"type": "paragraph", "children": [{"text": "Continue"}]}]}]}},
          "hidden-group": {"id": "hidden-group", "name": "Old", "type": "group",
            "parentId": "board-1", "hidden": true},
          "hidden-text": {"id": "hidden-text", "name": "Secret", "type": "text",
            "parentId": "hidden-group",
            "content": {"type": "root", "children": [{"type": "paragraph-set", "children": [
              {"type": "paragraph", "children": [{"text": "Secret"}]}]}]}},
          "label-a": {"id": "label-a", "name": "Label", "type": "text", "parentId": "board-1",
            "content": {"type": "root", "children": [{"type": "paragraph-set", "children": [
              {"type": "paragraph", "children": [{"text": "Label"}]}]}]}},
          "label-b": {"id": "label-b", "name": "Label", "type": "text", "parentId": "board-1",
            "content": {"type": "root", "children": [{"type": "paragraph-set", "children": [
              {"type": "paragraph", "children": [{"text": "Label"}]}]}]}},
          "loose-text": {"id": "loose-text", "name": "Note", "type": "text", "parentId": "\(root)",
            "content": {"type": "root", "children": [{"type": "paragraph-set", "children": [
              {"type": "paragraph", "children": [{"text": "Écran à revoir"}]}]}]}},
          "path-1": {"id": "path-1", "name": "Path", "type": "path", "parentId": "button",
            "content": [{"command": "move-to", "params": {"x": 0, "y": 0}}]}}}
        """

    private func page() throws -> PenpotPage {
        try JSONDecoder.penpot.decode(PenpotPage.self, from: Data(Self.pageJSON.utf8))
    }

    func testTextContentReadsParagraphsOnLinesOfTheirOwn() throws {
        let objects = try page().objects
        XCTAssertEqual(objects["title"]?.text, "Welcome back\nSign in to continue")
        // A path's `content` is its geometry, not text.
        XCTAssertNil(objects["path-1"]?.text)
        XCTAssertNil(objects["board-1"]?.text)
    }

    func testEntriesByRootBoard() throws {
        let entries = FileSearchIndex.entries(of: try page())
        func find(_ text: String, _ kind: FileSearchIndex.Entry.Kind) -> FileSearchIndex.Entry? {
            entries.first { $0.text == text && $0.kind == kind }
        }
        // Paragraphs on one line; the renamed text layer is found by its name too.
        XCTAssertEqual(find("Welcome back Sign in to continue", .text)?.boardID, "board-1")
        XCTAssertEqual(find("Headline", .layer)?.icon, .text)
        // A text layer named after its content only once.
        XCTAssertNil(find("Continue", .layer))
        XCTAssertEqual(find("Continue", .text)?.shapeID, "button-label")
        XCTAssertEqual(find("Button / Primary", .layer)?.icon, .component)
        // Forty "Label"s in a board are one.
        XCTAssertEqual(entries.filter { $0.text == "Label" }.count, 1)
        XCTAssertEqual(find("Label", .text)?.shapeID, "label-a")
        // What Penpot hides, nothing shows.
        XCTAssertNil(entries.first { $0.text == "Secret" || $0.text == "Old" })
        // Root boards are in the outline already.
        XCTAssertNil(find("Login", .layer))
        // A text outside every board.
        let loose = try XCTUnwrap(find("Écran à revoir", .text))
        XCTAssertNil(loose.boardID)
    }

    func testQueryIgnoresCaseAndAccentsAndWantsEveryWord() {
        XCTAssertTrue(SearchQuery("ecran").matches("Écran à revoir"))
        XCTAssertTrue(SearchQuery("  SIGN  continue ").matches("Welcome back Sign in to continue"))
        XCTAssertFalse(SearchQuery("sign out").matches("Welcome back Sign in to continue"))
        XCTAssertFalse(SearchQuery("   ").matches("anything"))
        XCTAssertTrue(SearchQuery("   ").isEmpty)
    }

    func testSearchFindsPagesBoardsComponentsTextsAndLayersInOrder() throws {
        let page = try page()
        let summary = PenpotPageSummary(id: "page-1", page: page)
        let corpus = FileSearchCorpus(pages: [summary], entries: ["page-1": FileSearchIndex.entries(of: page)])
        XCTAssertEqual(corpus.coveredPages, ["page-1"])

        let login = corpus.search(SearchQuery("log"), pages: [summary], components: [])
        XCTAssertEqual(login.boards.map(\.id), ["board-1"])
        XCTAssertTrue(login.texts.isEmpty)

        let screens = corpus.search(SearchQuery("screen"), pages: [summary], components: [])
        XCTAssertEqual(screens.pages.map(\.id), ["page-1"])

        // The board's texts first, then what lies outside every board.
        let texts = corpus.search(SearchQuery("e"), pages: [summary], components: [])
        XCTAssertEqual(texts.texts.last?.entry.shapeID, "loose-text")
        XCTAssertEqual(texts.texts.first?.entry.boardID, "board-1")

        let button = corpus.search(SearchQuery("primary"), pages: [summary], components: [])
        XCTAssertEqual(button.layers.map(\.entry.shapeID), ["button"])
        XCTAssertTrue(corpus.search(SearchQuery("nothing here"), pages: [summary], components: []).isEmpty)
    }

    /// The index goes beside the outline in the cache, never inside it: the grid opens
    /// from the outline, which stays small.
    func testIndexIsCachedApartFromTheOutline() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FileSearchTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = URL(string: "https://penpot.test")!
        let page = try page()
        let index = FileSearchIndex(revision: 3, pages: ["page-1": FileSearchIndex.entries(of: page)])
        var outline = FileOutline(revision: 3, pages: [PenpotPageSummary(id: "page-1", page: page)])
        outline.search = index

        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(outline), encoding: .utf8))
        XCTAssertFalse(encoded.contains("Welcome"))
        XCTAssertNil(try JSONDecoder().decode(FileOutline.self, from: Data(encoded.utf8)).search)

        let cache = FileOutlineCache(directory: directory)
        XCTAssertNil(cache.search(server: server, fileID: "file-1"))
        cache.store(search: index, server: server, fileID: "file-1")
        let cached = try XCTUnwrap(cache.search(server: server, fileID: "file-1"))
        XCTAssertEqual(cached.revision, 3)
        XCTAssertEqual(cached.pages["page-1"], index.pages["page-1"])
    }

    func testLongTextsAreCutToOneLine() {
        let long = String(repeating: "word ", count: 100) + "\n\nend"
        let cleaned = FileSearchIndex.clean(long)
        XCTAssertFalse(cleaned.contains("\n"))
        XCTAssertEqual(cleaned.count, FileSearchIndex.maxLength + 1)
        XCTAssertTrue(cleaned.hasSuffix("…"))
    }
}
