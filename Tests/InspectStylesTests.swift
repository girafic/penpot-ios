import CoreGraphics
import XCTest
@testable import PenpotiOS

/// Penpot's Inspect Styles tab (``InspectStyles``). The stroke shorthands and a color row's
/// copied text were checked against Penpot's frontend (`generate-stroke-shorthand`,
/// `clipboard-value`, penpot/penpot@develop).
final class InspectStylesTests: XCTestCase {
    private let root = InspectCSS.rootID
    private let box: [String: Any] = ["x": 0, "y": 0, "width": 200, "height": 100]

    private func objects(_ shapes: [[String: Any]], board: [String: Any] = [:]) -> [String: [String: Any]] {
        var boardShape: [String: Any] = ["id": "board", "type": "frame", "name": "Board", "parentId": root,
                                         "frameId": root, "selrect": ["x": 0, "y": 0, "width": 400, "height": 300],
                                         "shapes": shapes.map { $0["id"] as! String }]
        boardShape.merge(board) { $1 }
        var objects: [String: [String: Any]] = [
            root: ["id": root, "type": "frame", "parentId": root, "shapes": ["board"]],
            "board": boardShape,
        ]
        for shape in shapes { objects[shape["id"] as! String] = shape }
        return objects
    }

    private func panels(_ id: String, _ objects: [String: [String: Any]], context: InspectStyles.Context = .init(),
                        format: InspectCSS.ColorFormat = .hex) -> [InspectStyles.Panel] {
        InspectStyles.panels(id, objects: objects, context: context, format: format, server: URL(string: "https://penpot.test"))
    }

    private func token(_ name: String, _ resolved: String, type: String = "color") -> InspectStyles.Token {
        InspectStyles.Token(name: name, type: type, resolved: resolved)
    }

    func testRectangleGetsPenpotsPanelsWithItsTokens() throws {
        var context = InspectStyles.Context()
        context.tokens = ["color.primary": token("color.primary", "#6911D4"),
                          "radius.md": token("radius.md", "8", type: "borderRadius")]
        context.activeThemes = ["Light"]
        context.activeSets = ["core", "light"]
        let rect: [String: Any] = [
            "id": "r", "type": "rect", "name": "Card", "parentId": "board", "frameId": "board",
            "selrect": box, "opacity": 1, "r1": 8, "r2": 8, "r3": 8, "r4": 8,
            "fills": [["fillColor": "#6911d4", "fillOpacity": 1], ["fillColor": "#ffffff", "fillOpacity": 0.5]],
            "appliedTokens": ["fill": "color.primary", "r1": "radius.md"],
        ]
        let result = panels("r", objects([rect]), context: context)
        XCTAssertEqual(result.map(\.kind), [.token, .visibility, .geometry, .fill])

        XCTAssertEqual(result[0].groups[0].map(\.detail), ["Light", "core, light"])

        let geometry = result[2]
        XCTAssertEqual(geometry.shorthand, "border-radius: 8px 8px 8px 8px;", "as Penpot writes it")
        let radius = try XCTUnwrap(geometry.groups[0].first { $0.term == "Border start start radius" })
        XCTAssertEqual(radius.detail, "radius.md", "a token shows its name")
        XCTAssertEqual(radius.copy, "radius.md", "and copies it")
        XCTAssertEqual(radius.token?.resolved, "8")
        let width = try XCTUnwrap(geometry.groups[0].first { $0.term == "Width" })
        XCTAssertEqual(width.detail, "200px")
        XCTAssertEqual(width.copy, "width: 200px;")

        // The fill token counts on the first fill, which it resolves to (case aside).
        let fills = result[3].groups[0]
        XCTAssertEqual(fills.map(\.term), ["Background", "Background"])
        XCTAssertEqual(fills[0].token?.name, "color.primary")
        XCTAssertNil(fills[1].token)
        XCTAssertEqual(fills[1].detail, "#ffffff 50%")
        XCTAssertEqual(fills[1].copy, "background: #ffffff80;")
        XCTAssertEqual(result[3].shorthand, "background-color: #6911d4FF; background-color: #ffffff80;")
    }

    func testColorSpacesAndColorRowCopies() throws {
        let rect: [String: Any] = ["id": "r", "type": "rect", "parentId": "board", "frameId": "board", "selrect": box,
                                   "fills": [["fillColor": "#ff0000", "fillOpacity": 0.5]]]
        let rgba = try XCTUnwrap(panels("r", objects([rect]), format: .rgba).first { $0.kind == .fill }).groups[0][0]
        XCTAssertEqual(rgba.detail, "rgba(255, 0, 0, 0.5)")
        XCTAssertEqual(rgba.copy, "background: rgba(255, 0, 0, 0.5);")
        let hsla = try XCTUnwrap(panels("r", objects([rect]), format: .hsla).first { $0.kind == .fill }).groups[0][0]
        XCTAssertEqual(hsla.copy, "background: hsla(0, 100%, 50%, 0.5);")
        // Penpot's css-term turns every capital into a dash.
        XCTAssertEqual(InspectStyles.cssTerm("Font Color"), "font--color")
        XCTAssertEqual(InspectStyles.cssTerm("Background"), "background")
        XCTAssertEqual(InspectStyles.cssTerm("Border color"), "border-color")
    }

    func testStrokeShorthandsMatchPenpot() throws {
        let gradient: [String: Any] = ["type": "linear", "startX": 0, "startY": 0, "endX": 1, "endY": 1, "width": 1,
                                       "stops": [["color": "#000000", "opacity": 1, "offset": 0],
                                                 ["color": "#ffffff", "opacity": 1, "offset": 1]]]
        let rect: [String: Any] = [
            "id": "r", "type": "rect", "parentId": "board", "frameId": "board", "selrect": box,
            "strokes": [["strokeWidth": 2, "strokeStyle": "solid", "strokeAlignment": "inner",
                         "strokeColor": "#ff0000", "strokeOpacity": 0.5],
                        ["strokeWidth": 1, "strokeStyle": "dashed", "strokeAlignment": "center",
                         "strokeColorGradient": gradient]],
        ]
        let stroke = try XCTUnwrap(panels("r", objects([rect])).first { $0.kind == .stroke })
        XCTAssertEqual(stroke.shorthand,
                       "border: 2px solid #ff000080; border-image: linear-gradient(116.57deg, rgba(0, 0, 0, 1) 0%,rgba(255, 255, 255, 1) 100%) 100 / 1px;")
        XCTAssertEqual(stroke.groups.count, 2)
        XCTAssertEqual(stroke.groups[0].map(\.term), ["Border color", "Border style", "Border width"])
        XCTAssertEqual(stroke.groups[0][1].detail, "solid")

        let sides: [String: Any] = [
            "id": "s", "type": "rect", "parentId": "board", "frameId": "board", "selrect": box,
            "strokes": [["strokeWidth": 2, "strokeWidthTop": 1, "strokeWidthRight": 2, "strokeWidthBottom": 3,
                         "strokeWidthLeft": 4, "strokeStyle": "solid", "strokeAlignment": "inner",
                         "strokeColor": "#00ff00", "strokeOpacity": 1]],
            "appliedTokens": ["strokeWidthTop": "border.thin"],
        ]
        var context = InspectStyles.Context()
        context.tokens = ["border.thin": token("border.thin", "1", type: "borderWidth")]
        let perSide = try XCTUnwrap(panels("s", objects([sides]), context: context, format: .rgba).first { $0.kind == .stroke })
        XCTAssertEqual(perSide.shorthand,
                       "border: 2px solid rgba(0, 255, 0, 1); border-block-start-width: 1px; border-inline-end-width: 2px; border-block-end-width: 3px; border-inline-start-width: 4px;")
        XCTAssertEqual(perSide.groups[0].map(\.term), ["Border color", "Border style", "Border block start width",
                                                      "Border inline end width", "Border block end width",
                                                      "Border inline start width"])
        XCTAssertEqual(perSide.groups[0][2].token?.name, "border.thin", "a side's own token")
    }

    func testTextBlocksAndTheirShorthand() throws {
        var context = InspectStyles.Context()
        context.tokens = ["font.body": token("font.body", "16", type: "fontSizes")]
        context.typographyName = { id, _ in id == "typo-1" ? "Body / Regular" : nil }
        let leaf: [String: Any] = ["text": "Hello", "fontId": "gfont-work-sans", "fontFamily": "Work Sans",
                                   "fontSize": "16", "fontWeight": "500", "lineHeight": "1.5",
                                   "typographyRefId": "typo-1",
                                   "fills": [["fillColor": "#333333", "fillOpacity": 1]]]
        let plain: [String: Any] = ["text": "World"]
        let text: [String: Any] = [
            "id": "t", "type": "text", "parentId": "board", "frameId": "board", "selrect": box,
            "appliedTokens": ["fontSize": "font.body"],
            "content": ["type": "root", "children": [["type": "paragraph-set", "children": [
                ["type": "paragraph", "children": [leaf]],
                ["type": "paragraph", "listStyleType": "disc", "children": [plain]],
            ]]]],
        ]
        let result = panels("t", objects([text]), context: context)
        // The app's own contrast check follows Penpot's text panel.
        XCTAssertEqual(result.map(\.kind), [.geometry, .text, .contrast])
        let panel = result[1]
        XCTAssertEqual(panel.groups.count, 2)
        let first = panel.groups[0]
        XCTAssertEqual(first.map(\.term), ["Font Color", "Typography", "Font Family", "Font Style", "Font Size",
                                           "Font Weight", "Line Height", "Letter Spacing", "Text Decoration",
                                           "Text Transform", ""])
        XCTAssertEqual(first[1].detail, "Body / Regular")
        XCTAssertEqual(first[2].copy, "font-family: \"Work Sans\";")
        XCTAssertEqual(first[4].detail, "font.body")
        XCTAssertEqual(first.last?.detail, "Hello")
        // Penpot's defaults under the second block; its list style.
        let second = panel.groups[1]
        XCTAssertEqual(second.first { $0.term == "Font Family" }?.detail, "Source Sans Pro")
        XCTAssertEqual(second.first { $0.term == "List Style" }?.copy, "list-style-type: disc;")
        XCTAssertEqual(panel.shorthand,
                       "font:normal none 500 16/1.5 \"Work Sans\";font:normal none 400 14/1.2 \"sourcesanspro\";")
    }

    func testVariantContainerListsItsPropertiesValues() throws {
        func component(_ id: String, _ properties: [(String, String)]) -> LibraryComponent {
            LibraryComponent(id: id, name: id, path: nil, mainInstanceId: nil, mainInstancePage: nil,
                             variantId: "set", variantProperties: properties.map { .init(name: $0.0, value: $0.1) },
                             deleted: nil)
        }
        var context = InspectStyles.Context()
        context.components = ["a": component("a", [("Size", "S"), ("State", "Default")]),
                              "b": component("b", [("Size", "L"), ("State", "Default")]),
                              "c": component("c", [("Size", "S"), ("State", "")])]
        let set: [String: Any] = ["id": "set", "type": "frame", "parentId": "board", "frameId": "board", "selrect": box,
                                  "isVariantContainer": true, "shapes": ["va", "vb"]]
        let a: [String: Any] = ["id": "va", "type": "frame", "parentId": "set", "frameId": "set", "selrect": box, "componentId": "a"]
        let b: [String: Any] = ["id": "vb", "type": "frame", "parentId": "set", "frameId": "set", "selrect": box, "componentId": "b"]
        let copy: [String: Any] = ["id": "copy", "type": "frame", "parentId": "board", "frameId": "board", "selrect": box,
                                   "componentId": "c"]
        let all = objects([set, a, b, copy])
        let container = panels("set", all, context: context)
        XCTAssertEqual(container.first?.kind, .variant)
        // The variants in the container's order, the topmost first.
        XCTAssertEqual(container.first?.groups[0].map(\.detail), ["L, S", "Default"])
        let variant = panels("copy", all, context: context)
        XCTAssertEqual(variant.first?.groups[0].map(\.detail), ["S", "--"])
    }

    func testShadowAndBlur() throws {
        let rect: [String: Any] = [
            "id": "r", "type": "rect", "parentId": "board", "frameId": "board", "selrect": box,
            "shadow": [["style": "drop-shadow", "offsetX": 0, "offsetY": 2, "blur": 4, "spread": 0,
                        "color": ["color": "#000000", "opacity": 0.2]]],
            "blur": ["type": "layer-blur", "value": 3],
        ]
        let result = panels("r", objects([rect]))
        let shadow = try XCTUnwrap(result.first { $0.kind == .shadow })
        XCTAssertEqual(shadow.groups[0].map(\.term), ["Shadow Color", "Drop shadow"])
        XCTAssertEqual(shadow.groups[0][1].detail, "0px 2px 4px 0px")
        XCTAssertEqual(shadow.groups[0][1].copy, "box-shadow: 0px 2px 4px 0px #00000033;")
        XCTAssertEqual(shadow.shorthand, "box-shadow: 0px 2px 4px 0px #00000033;")
        let blur = try XCTUnwrap(result.first { $0.kind == .blur })
        XCTAssertEqual(blur.groups[0].map(\.copy), ["filter: blur(3px);"])
    }

    func testFlexElementAndLayout() throws {
        let board: [String: Any] = ["layout": "flex", "layoutFlexDir": "row", "layoutGap": ["rowGap": 4, "columnGap": 8],
                                    "layoutPadding": ["p1": 10, "p2": 10, "p3": 10, "p4": 10],
                                    "appliedTokens": ["p1": "space.md"]]
        let child: [String: Any] = ["id": "c", "type": "rect", "parentId": "board", "frameId": "board", "selrect": box,
                                    "layoutItemHSizing": "fill", "layoutItemMargin": ["m1": 2, "m2": 0, "m3": 0, "m4": 0]]
        var context = InspectStyles.Context()
        context.tokens = ["space.md": token("space.md", "10", type: "spacing")]
        let all = objects([child], board: board)
        let layout = try XCTUnwrap(panels("board", all, context: context).first { $0.kind == .layout })
        XCTAssertEqual(layout.groups[0].first { $0.term == "Display" }?.detail, "flex")
        XCTAssertEqual(layout.groups[0].first { $0.term == "Padding block start" }?.token?.name, "space.md")
        XCTAssertNotNil(layout.shorthand)
        let element = try XCTUnwrap(panels("c", all).first { $0.kind == .flexElement })
        XCTAssertEqual(element.groups[0].first { $0.term == "Flex" }?.detail, "1")
        XCTAssertTrue(element.shorthand?.hasSuffix(" flex: 1 0 0;") ?? false, element.shorthand ?? "")
    }

    /// A theme picked in the token view: its sets resolve the tokens, while a fill's color
    /// token is still matched under the file's own themes.
    func testThemesPickedInTheTokenView() throws {
        typealias Library = TokenLibrary
        let light = Library.TokenSet(name: "light", tokens: [.init(name: "bg", type: "color", value: "#ffffff", description: nil)])
        let dark = Library.TokenSet(name: "dark", tokens: [.init(name: "bg", type: "color", value: "#000000", description: nil)])
        let library = Library(sets: [light, dark],
                              themes: [.init(name: "Light", group: "Mode", sets: ["light"]),
                                       .init(name: "Dark", group: "Mode", sets: ["dark"])],
                              activeThemes: ["Mode/Light"], activeSets: ["light"])
        XCTAssertEqual(library.themeGroups.map(\.group), ["Mode"])
        XCTAssertEqual(library.themeGroups[0].themes.map(\.name), ["Light", "Dark"])
        let switched = library.activating(["Mode/Dark"])
        XCTAssertEqual(switched.activeSets, ["dark"])
        XCTAssertEqual(switched.resolver(selecting: nil).tokens["bg"]?.value, "#000000")

        let context = InspectStyles.Context(assets: FileAssets(tokens: library), themes: ["Mode/Dark"])
        XCTAssertEqual(context.activeThemes, ["Dark"])
        let rect: [String: Any] = ["id": "r", "type": "rect", "parentId": "board", "frameId": "board", "selrect": box,
                                   "fills": [["fillColor": "#ffffff", "fillOpacity": 1]], "appliedTokens": ["fill": "bg"]]
        let fill = try XCTUnwrap(panels("r", objects([rect]), context: context).first { $0.kind == .fill }).groups[0][0]
        XCTAssertEqual(fill.token?.name, "bg", "the token is the fill's under the file's own theme")
        XCTAssertEqual(fill.token?.resolved, "#000000", "and resolves under the one picked")
    }
}
