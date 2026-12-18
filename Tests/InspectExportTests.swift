import XCTest
@testable import PenpotiOS

/// Inspect's exports (Penpot's `inspect/exports.cljs`) and the components' annotations.
final class InspectExportTests: XCTestCase {
    private typealias ShapeExport = PenpotClient.ShapeExport
    private let fileID = "6b1c3d1e-0000-4000-8000-000000000001"
    private let pageID = "6b1c3d1e-0000-4000-8000-000000000002"
    private let shapeID = "6b1c3d1e-0000-4000-8000-000000000003"

    /// A shape's own exports, as Penpot keeps them; formats the exporter doesn't know drop out.
    func testShapeExportsAreReadFromTheShape() {
        let shape: [String: Any] = ["exports": [
            ["type": "png", "scale": 2, "suffix": "@2x"],
            ["type": "svg", "scale": 1, "suffix": ""],
            ["type": "gif", "scale": 1, "suffix": ""],
        ]]
        XCTAssertEqual(ShapeExport.of(shape), [
            ShapeExport(format: .png, scale: 2, suffix: "@2x"),
            ShapeExport(format: .svg, scale: 1, suffix: ""),
        ])
        XCTAssertEqual(ShapeExport.of([:]), [])
        XCTAssertEqual(ShapeExport.default, ShapeExport(format: .png, scale: 1, suffix: ""))
    }

    /// Penpot's scale choices, with an export's own scale in its place when it is none of them.
    func testScaleOptions() {
        XCTAssertEqual(ShapeExport(format: .png, scale: 2, suffix: "").scaleOptions, [0.5, 0.75, 1, 1.5, 2, 3, 4, 6])
        XCTAssertEqual(ShapeExport(format: .png, scale: 5, suffix: "").scaleOptions, [0.5, 0.75, 1, 1.5, 2, 3, 4, 5, 6])
    }

    private func entries(_ exports: [ShapeExport]) throws -> [[String: Any]] {
        let body = try PenpotClient.shapeExportBody(fileID: fileID, pageID: pageID, objectID: shapeID, name: "Nav",
                                                    exports: exports, profileID: fileID)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["~:cmd"] as? String, "~:export-shapes")
        XCTAssertEqual(json["~:wait"] as? Bool, true)
        XCTAssertNil(json["~:name"], "the exporter names the file after the entries")
        return try XCTUnwrap(json["~:exports"] as? [[String: Any]])
    }

    /// One export: the exporter names its file after the entry alone, so the suffix goes into
    /// the name too, as Penpot's own request does.
    func testOneExportCarriesItsSuffixInTheName() throws {
        let list = try entries([ShapeExport(format: .png, scale: 2, suffix: "@2x")])
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0]["~:name"] as? String, "Nav@2x")
        XCTAssertEqual(list[0]["~:suffix"] as? String, "@2x")
        XCTAssertEqual(list[0]["~:type"] as? String, "~:png")
        XCTAssertEqual(list[0]["~:scale"] as? Double, 2)
        XCTAssertEqual(list[0]["~:object-id"] as? String, "~u" + shapeID)
        XCTAssertEqual(list[0]["~:page-id"] as? String, "~u" + pageID)
    }

    /// Several: each with its own format, scale and suffix, all named after the shape (a ZIP
    /// of "name + suffix" files).
    func testSeveralExportsKeepTheirOwnSettings() throws {
        let list = try entries([ShapeExport(format: .png, scale: 2, suffix: "@2x"),
                                ShapeExport(format: .svg, scale: 1, suffix: "")])
        XCTAssertEqual(list.map { $0["~:name"] as? String }, ["Nav", "Nav"])
        XCTAssertEqual(list.map { $0["~:type"] as? String }, ["~:png", "~:svg"])
        XCTAssertEqual(list.map { $0["~:suffix"] as? String }, ["@2x", ""])
    }

    /// A component's annotation, trimmed; empty ones count as none.
    func testAnnotationsOfAFilesComponents() throws {
        let json = #"""
        [{"id": "c1", "name": "Card", "annotation": "  Tap opens the plant.\n"},
         {"id": "c2", "name": "Button", "annotation": "   "},
         {"id": "c3", "name": "Icon"}]
        """#
        let components = try JSONDecoder().decode([LibraryComponent].self, from: Data(json.utf8))
        let annotations = ComponentAnnotations.annotations(of: FileAssets(components: components))
        XCTAssertEqual(annotations, ["c1": "Tap opens the plant."])
    }

    /// An outline cached before annotations were kept is loaded anew once.
    func testOutlinesWithoutAnnotationsAreLoadedAnew() {
        var outline = FileOutline(revision: 1, pages: [], assets: FileAssets(), name: "File")
        XCTAssertFalse(outline.isCurrent)
        outline.assetsVersion = FileOutline.currentAssetsVersion
        XCTAssertTrue(outline.isCurrent)
        outline.assets = nil
        XCTAssertFalse(outline.isCurrent)
    }
}
