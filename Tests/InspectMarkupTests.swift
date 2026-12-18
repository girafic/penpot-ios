import CoreGraphics
import XCTest
@testable import PenpotiOS

/// Penpot's Code tab markup (``InspectMarkup``). The expected HTML is what Penpot's frontend
/// (`code-gen/generate-formatted-markup-code`, penpot/penpot@develop) wrote for the same shapes
/// of the Plants-app template, its view-mode board as the frame.
final class InspectMarkupTests: XCTestCase {
    private let server = URL(string: "http://localhost:3450")!
    private let detail = "43a47cf1-669c-80f7-8004-18ac384449a6"
    private let search = "43a47cf1-669c-80f7-8004-18ac386b6a48"
    private let bubble = "43a47cf1-669c-80f7-8004-18ac384548f0"
    private let text90 = "43a47cf1-669c-80f7-8004-18ac38882c13"
    private let rect1 = "43a47cf1-669c-80f7-8004-18ac384548f3"
    private let iconSection = "43a47cf1-669c-80f7-8004-18ac38459e5c"

    /// Shapes of the template's "Detail" and "Search" boards, from `get-page`.
    private static let fixture = #"""
{"objects": {
"43a47cf1-669c-80f7-8004-18ac384449a6": {"fills":[{"fillColor":"#ebeaef","fillOpacity":1}],"frameId":"00000000-0000-0000-0000-000000000000","height":844,"id":"43a47cf1-669c-80f7-8004-18ac384449a6","name":"Detail","parentId":"00000000-0000-0000-0000-000000000000","points":[{"x":-11.099999999999973,"y":-1.1368683772161603e-13},{"x":378.9000000000001,"y":-1.1368683772161603e-13},{"x":378.9000000000001,"y":844.0000000000001},{"x":-11.099999999999973,"y":844.0000000000001}],"r1":0,"r2":0,"r3":0,"r4":0,"selrect":{"height":844,"width":390,"x":-11.099999999999943,"x1":-11.099999999999943,"x2":378.90000000000003,"y":0,"y1":0,"y2":844},"shapes":[],"strokes":[],"transform":{"a":1.0000000000000002,"b":0.0,"c":-3.308722450212111e-24,"d":1.0000000000000002,"e":0.0,"f":0.0},"type":"frame","width":390,"x":-11.099999999999943,"y":0},
"43a47cf1-669c-80f7-8004-18ac384548f0": {"fills":[],"frameId":"43a47cf1-669c-80f7-8004-18ac384449a6","height":97.99999999999977,"id":"43a47cf1-669c-80f7-8004-18ac384548f0","name":"UI / info-bubble","parentId":"43a47cf1-669c-80f7-8004-18ac38451676","points":[{"x":11.900008569566676,"y":501.00001069886855},{"x":109.90000856956667,"y":501.00001069886855},{"x":109.90000856956667,"y":599.0000106988683},{"x":11.900008569566676,"y":599.0000106988683}],"r1":0,"r2":0,"r3":0,"r4":0,"selrect":{"height":97.99999999999977,"width":97.99999999999999,"x":11.900008569566676,"x1":11.900008569566676,"x2":109.90000856956667,"y":501.00001069886855,"y1":501.00001069886855,"y2":599.0000106988683},"shapes":["43a47cf1-669c-80f7-8004-18ac384548f3","43a47cf1-669c-80f7-8004-18ac38459e5c","43a47cf1-669c-80f7-8004-18ac3845c4c0"],"showContent":true,"strokes":[],"transform":{"a":1.0,"b":0.0,"c":0.0,"d":1.0,"e":0.0,"f":0.0},"type":"frame","width":97.99999999999999,"x":11.900008569566676,"y":501.00001069886855},
"43a47cf1-669c-80f7-8004-18ac384548f3": {"fills":[{"fillColor":"#ffffff","fillColorRefFile":"40137fe0-77d2-11ec-9d4d-4d09213fc97f","fillColorRefId":"4153ef20-77d2-11ec-9d4d-4d09213fc97f","fillOpacity":1}],"frameId":"43a47cf1-669c-80f7-8004-18ac384548f0","height":97.99999999999994,"id":"43a47cf1-669c-80f7-8004-18ac384548f3","name":"Rect-1","parentId":"43a47cf1-669c-80f7-8004-18ac384548f0","points":[{"x":11.900008569566676,"y":501.00001069886855},{"x":109.90000856956664,"y":501.00001069886855},{"x":109.90000856956667,"y":599.0000106988683},{"x":11.900008569566682,"y":599.0000106988683}],"r1":30,"r2":30,"r3":30,"r4":30,"selrect":{"height":97.99999999999994,"width":98.00000000000001,"x":11.900008569566657,"x1":11.900008569566657,"x2":109.90000856956667,"y":501.0000106988685,"y1":501.0000106988685,"y2":599.0000106988684},"strokes":[],"transform":{"a":0.9999999999999996,"b":1.7347234759768076e-16,"c":6.245004513516502e-17,"d":0.9999999999999979,"e":0.0,"f":0.0},"type":"rect","width":98.00000000000001,"x":11.900008569566657,"y":501.0000106988685},
"43a47cf1-669c-80f7-8004-18ac38459e5c": {"fills":[{"fillImage":{"height":512,"id":"fc52be46-f849-80d0-8009-1db45868c66e","keepAspectRatio":false,"mtype":"image/png","width":512}}],"frameId":"43a47cf1-669c-80f7-8004-18ac384548f0","height":37,"id":"43a47cf1-669c-80f7-8004-18ac38459e5c","name":"icon-section","parentId":"43a47cf1-669c-80f7-8004-18ac384548f0","points":[{"x":41.90000856956665,"y":518.0000175405592},{"x":78.90000856956667,"y":518.0000175405592},{"x":78.90000856956667,"y":555.0000175405592},{"x":41.90000856956665,"y":555.0000175405592}],"r1":0,"r2":0,"r3":0,"r4":0,"selrect":{"height":37,"width":37.00000000000001,"x":41.90000856956666,"x1":41.90000856956666,"x2":78.90000856956667,"y":518.0000175405592,"y1":518.0000175405592,"y2":555.0000175405592},"strokes":[],"transform":{"a":1.0000000000000002,"b":-1.6543612251060553e-23,"c":-3.3087224502121107e-23,"d":0.9999999999999994,"e":0.0,"f":0.0},"type":"rect","width":37.00000000000001,"x":41.90000856956666,"y":518.0000175405592},
"43a47cf1-669c-80f7-8004-18ac3845c4c0": {"content":{"children":[{"children":[{"children":[{"fills":[{"fillColor":"#b1b2b5","fillOpacity":1}],"fontFamily":"Work Sans","fontId":"gfont-work-sans","fontSize":"14","fontStyle":"normal","fontVariantId":"regular","fontWeight":"400","text":"Type"}],"fills":[],"key":"ae99r","textAlign":"center","type":"paragraph"}],"type":"paragraph-set"}],"type":"root","verticalAlign":"center"},"fills":[],"frameId":"43a47cf1-669c-80f7-8004-18ac384548f0","growType":"fixed","height":18,"id":"43a47cf1-669c-80f7-8004-18ac3845c4c0","name":"Text-9","parentId":"43a47cf1-669c-80f7-8004-18ac384548f0","points":[{"x":25.900000000000055,"y":566},{"x":98.90000000000006,"y":566},{"x":98.90000000000006,"y":584},{"x":25.900000000000055,"y":584}],"positionData":[{"direction":"ltr","fills":[{"fillColor":"#b1b2b5","fillOpacity":1}],"fontFamily":"\"Work Sans\"","fontSize":"14px","fontStyle":"normal","fontWeight":"400","height":16.66666603088379,"letterSpacing":"normal","text":"Type","textDecoration":"none solid rgb(177, 178, 181)","textTransform":"none","width":31.37153434753418,"x":46.69861259460455,"y":583.256943821907}],"selrect":{"height":18,"width":73,"x":25.900000000000055,"x1":25.900000000000055,"x2":98.90000000000006,"y":566,"y1":566,"y2":584},"strokes":[],"transform":{"a":1.0,"b":0.0,"c":0.0,"d":1.0,"e":0.0,"f":0.0},"type":"text","width":73,"x":25.900000000000055,"y":566},
"43a47cf1-669c-80f7-8004-18ac386b6a48": {"fills":[{"fillColor":"#ebeaef","fillColorRefFile":"40137fe0-77d2-11ec-9d4d-4d09213fc97f","fillColorRefId":"42ed53d0-77d2-11ec-9d4d-4d09213fc97f","fillOpacity":1}],"frameId":"00000000-0000-0000-0000-000000000000","height":844,"id":"43a47cf1-669c-80f7-8004-18ac386b6a48","name":"Search","parentId":"00000000-0000-0000-0000-000000000000","points":[{"x":-901.1,"y":-1.1368683772161603e-13},{"x":-511.1,"y":-1.1368683772161603e-13},{"x":-511.1,"y":844.0000000000001},{"x":-901.1,"y":844.0000000000001}],"r1":0,"r2":0,"r3":0,"r4":0,"selrect":{"height":844,"width":390,"x":-901.1,"x1":-901.1,"x2":-511.1,"y":0,"y1":0,"y2":844},"shapes":[],"strokes":[],"transform":{"a":1.0,"b":0.0,"c":-3.308722450212111e-24,"d":1.0000000000000002,"e":0.0,"f":0.0},"type":"frame","width":390,"x":-901.1,"y":0},
"43a47cf1-669c-80f7-8004-18ac38882c13": {"content":{"children":[{"children":[{"children":[{"fills":[{"fillColor":"#ffffff","fillColorRefFile":"312984a9-e817-8099-8005-931bafbbd2d1","fillColorRefId":"43a47cf1-669c-80f7-8004-18ac388616b9","fillOpacity":1}],"fontFamily":"Work Sans","fontId":"gfont-work-sans","fontSize":"14","fontStyle":"normal","fontVariantId":"regular","fontWeight":"400","letterSpacing":"0","lineHeight":"1.2","path":"","text":"Crasula","textDecoration":"none","textTransform":"none","typographyRefFile":"fc52be46-f849-80d0-8009-1db4584ca5c3","typographyRefId":"43a47cf1-669c-80f7-8004-18ac38152852"}],"fills":[{"fillColor":"#ffffff","fillColorRefFile":"312984a9-e817-8099-8005-931bafbbd2d1","fillColorRefId":"43a47cf1-669c-80f7-8004-18ac388616b9","fillOpacity":1}],"fontFamily":"Work Sans","fontId":"gfont-work-sans","fontSize":"14","fontStyle":"normal","fontVariantId":"regular","fontWeight":"400","key":"ae99r","letterSpacing":"0","lineHeight":"1.2","path":"","textAlign":"center","textDecoration":"none","textTransform":"none","type":"paragraph","typographyRefFile":"fc52be46-f849-80d0-8009-1db4584ca5c3","typographyRefId":"43a47cf1-669c-80f7-8004-18ac38152852"}],"type":"paragraph-set"}],"type":"root","verticalAlign":"top"},"fills":[],"frameId":"43a47cf1-669c-80f7-8004-18ac3882ffb4","growType":"fixed","height":18,"id":"43a47cf1-669c-80f7-8004-18ac38882c13","name":"Text-90","parentId":"43a47cf1-669c-80f7-8004-18ac388694db","points":[{"x":-758.6435093876707,"y":167},{"x":-702.6435093876707,"y":167},{"x":-702.6435093876707,"y":185},{"x":-758.6435093876707,"y":185}],"positionData":[{"direction":"ltr","fills":[{"fillColor":"#ffffff","fillColorRefFile":"fc52be46-f849-80d0-8009-1db4584ca5c3","fillColorRefId":"43a47cf1-669c-80f7-8004-18ac388616b9","fillOpacity":1}],"fontFamily":"\"Work Sans\"","fontSize":"14px","fontStyle":"normal","fontWeight":"400","height":16.666667938232422,"letterSpacing":"normal","text":"Crasula","textDecoration":"none solid rgb(255, 255, 255)","textTransform":"none","width":51.250003814697266,"x":-756.2823982235777,"y":183.66666793823242}],"selrect":{"height":18,"width":56,"x":-758.6435093876707,"x1":-758.6435093876707,"x2":-702.6435093876707,"y":167,"y1":167,"y2":185},"strokes":[],"transform":{"a":1.0,"b":0.0,"c":0.0,"d":1.0,"e":0.0,"f":0.0},"type":"text","width":56,"x":-758.6435093876707,"y":167}
}}
"""#

    private func board(_ boardID: String,
                       _ change: (inout [String: [String: Any]]) -> Void = { _ in }) throws -> InspectBoard {
        var page = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Self.fixture.utf8)) as? [String: Any])
        var objects = try XCTUnwrap(page["objects"] as? [String: [String: Any]])
        change(&objects)
        page["objects"] = objects
        let data = try JSONSerialization.data(withJSONObject: page)
        return try XCTUnwrap(InspectBoard(page: PenpotSVG.Page(pageJSON: data, server: server), boardID: boardID))
    }

    func testHTMLOfABoardMatchesPenpot() throws {
        XCTAssertEqual(InspectMarkup.html(bubble, board: try board(detail), server: server), #"""
            <!-- frame: UI / info-bubble -->
            <div class="frame u-i-info-18ac384548f0">
              <!-- rect: Rect-1 -->
              <div class="shape rect rect1-18ac384548f3">
              </div>
              <!-- rect: icon-section -->
              <div class="shape rect iconsecti-18ac38459e5c">
              </div>
              <!-- text: Text-9 -->
              <div class="shape text text9-18ac3845c4c0">
                <div class="text-node-html" id="html-text-node-43a47cf1-669c-80f7-8004-18ac3845c4c0" data-x="25.900000000000055" data-y="566">
                  <div class="root rich-text root-0" xmlns="http://www.w3.org/1999/xhtml">
                    <div class="paragraph-set root-0-paragraph-set-0">
                      <p class="paragraph root-0-paragraph-set-0-paragraph-0" dir="auto"><span class="text-node root-0-paragraph-set-0-paragraph-0-text-0">Type</span></p>
                    </div>
                  </div>
                </div>
              </div>
            </div>
            """#)
    }

    /// Runs escaped as React escapes them, list paragraphs in a `ul`, an empty run as a no-break
    /// space; the picked text's position relative to the board.
    func testTextHTMLWithListsMatchesPenpot() throws {
        let content: [String: Any] = [
            "type": "root",
            "children": [["type": "paragraph-set", "children": [
                ["type": "paragraph", "children": [["text": "Fish & chips <b> \"q\" 'a'"], ["text": "two"]]],
                ["type": "paragraph", "listStyleType": "disc", "textDirection": "rtl", "children": [["text": "Item"]]],
                ["type": "paragraph", "listStyleType": "disc", "children": [["text": ""]]],
                ["type": "paragraph", "children": [["text": "After"]]],
            ]]],
        ]
        let board = try board(search) { $0[self.text90]?["content"] = content }
        XCTAssertEqual(InspectMarkup.html(text90, board: board, server: server), #"""
            <!-- text: Text-90 -->
            <div class="shape text text90-18ac38882c13">
              <div class="text-node-html" id="html-text-node-43a47cf1-669c-80f7-8004-18ac38882c13" data-x="142.45649061232928" data-y="167">
                <div class="root rich-text root-0" xmlns="http://www.w3.org/1999/xhtml">
                  <div class="paragraph-set root-0-paragraph-set-0">
                    <p class="paragraph root-0-paragraph-set-0-paragraph-0" dir="auto"><span class="text-node root-0-paragraph-set-0-paragraph-0-text-0">Fish &amp; chips &lt;b&gt; &quot;q&quot; &#x27;a&#x27;</span><span class="text-node root-0-paragraph-set-0-paragraph-0-text-1">two</span></p>
                    <ul>
                      <li dir="rtl" class="root-0-paragraph-set-0-paragraph-1"><span class="text-node root-0-paragraph-set-0-paragraph-1-text-0">Item</span></li>
                      <li dir="auto" class="root-0-paragraph-set-0-paragraph-2"><span class="text-node root-0-paragraph-set-0-paragraph-2-text-0">\#u{00A0}</span></li>
                    </ul>
                    <p class="paragraph root-0-paragraph-set-0-paragraph-3" dir="auto"><span class="text-node root-0-paragraph-set-0-paragraph-3-text-0">After</span></p>
                  </div>
                </div>
              </div>
            </div>
            """#)
    }

    /// A flex board lists its children in reverse; an image is an `img` (and Penpot's stray
    /// `</img>`); a rotated layout child sits in a wrapper.
    func testLayoutImageAndWrapperMatchPenpot() throws {
        let angle = 30 * Double.pi / 180
        let board = try board(detail) { objects in
            objects[self.bubble]?["layout"] = "flex"
            objects[self.iconSection]?["type"] = "image"
            objects[self.iconSection]?["metadata"] = ["id": "fc52be46-f849-80d0-8009-1db45868c66e", "width": 10,
                                                      "height": 10, "mtype": "image/png"]
            objects[self.rect1]?["transform"] = ["a": cos(angle), "b": sin(angle), "c": -sin(angle), "d": cos(angle),
                                                 "e": 0, "f": 0]
        }
        XCTAssertEqual(InspectMarkup.html(bubble, board: board, server: server), #"""
            <!-- frame: UI / info-bubble -->
            <div class="frame u-i-info-18ac384548f0">
              <!-- text: Text-9 -->
              <div class="shape text text9-18ac3845c4c0">
                <div class="text-node-html" id="html-text-node-43a47cf1-669c-80f7-8004-18ac3845c4c0" data-x="25.900000000000055" data-y="566">
                  <div class="root rich-text root-0" xmlns="http://www.w3.org/1999/xhtml">
                    <div class="paragraph-set root-0-paragraph-set-0">
                      <p class="paragraph root-0-paragraph-set-0-paragraph-0" dir="auto"><span class="text-node root-0-paragraph-set-0-paragraph-0-text-0">Type</span></p>
                    </div>
                  </div>
                </div>
              </div>
              <!-- image: icon-section -->
              <img src="http://localhost:3450/assets/by-file-media-id/fc52be46-f849-80d0-8009-1db45868c66e" class="shape image iconsecti-18ac38459e5c">
              </img>
              <!-- rect: Rect-1 -->
              <div class="rect1-18ac384548f3-wrapper">
                <div class="shape rect rect1-18ac384548f3">
                </div>
              </div>
            </div>
            """#)
    }

    /// A shape Penpot draws as SVG holds its SVG in the HTML.
    func testSVGMarkupShapeInHTML() throws {
        let board = try board(detail) { objects in
            objects[self.rect1]?["strokes"] = [["strokeWidth": 2, "strokeAlignment": "center", "strokeStyle": "solid",
                                                "strokeColor": "#000000", "strokeOpacity": 1]]
        }
        let html = InspectMarkup.html(bubble, board: board, server: server)
        let lines = html.components(separatedBy: "\n")
        let index = try XCTUnwrap(lines.firstIndex(of: "  <div class=\"shape rect rect1-18ac384548f3\">"))
        XCTAssertTrue(lines[index + 1].hasPrefix("    <svg id=\"screenshot-\(rect1)\""), lines[index + 1])
        XCTAssertTrue(lines.contains("    </svg>"))
    }

    /// The SVG: the shape alone at what it paints on, texts as SVG text from their stored
    /// positions, an element per line.
    func testSVGOfABoard() throws {
        let svg = InspectMarkup.svg(bubble, board: try board(detail))
        let lines = svg.components(separatedBy: "\n")
        XCTAssertTrue(lines[0].hasPrefix("<svg id=\"screenshot-\(bubble)\" viewBox=\""), lines[0])
        XCTAssertTrue(lines[0].contains("xmlns=\"http://www.w3.org/2000/svg\""))
        XCTAssertEqual(lines.last, "</svg>")
        XCTAssertFalse(svg.contains("foreignObject"))
        XCTAssertFalse(svg.contains("<defs></defs>"))
        let text = try XCTUnwrap(lines.first { $0.contains("<text ") })
        XCTAssertTrue(text.hasSuffix(">Type</text>"), text)
        XCTAssertTrue(text.contains("x=\"46.6986\""), text)
        XCTAssertTrue(text.contains("font-family:&quot;Work Sans&quot;;font-size:14px;font-weight:400;"), text)
        XCTAssertTrue(text.contains("fill:#b1b2b5;fill-opacity:1"), text)
        // Every line is indented by two spaces per level.
        for line in lines {
            let indent = line.prefix { $0 == " " }.count
            XCTAssertEqual(indent % 2, 0, line)
        }
    }

    func testFormatter() {
        var lines: [String] = []
        InspectMarkup.Formatter.lines(InspectMarkup.Formatter.parse(
            #"<svg a="1"><g><defs></defs><rect x="1"/><text x="1">A &amp; B</text><g data-x="a>b"><p>x <span>y</span></p></g></g></svg>"#
        ), level: 0, into: &lines)
        XCTAssertEqual(lines, [
            #"<svg a="1">"#,
            "  <g>",
            #"    <rect x="1"/>"#,
            #"    <text x="1">A &amp; B</text>"#,
            #"    <g data-x="a>b">"#,
            "      <p>x <span>y</span></p>",
            "    </g>",
            "  </g>",
            "</svg>",
        ])
    }

    func testPreviewCutsLongCode() {
        XCTAssertEqual(InspectMarkup.preview("a\nb"), "a\nb")
        XCTAssertEqual(InspectMarkup.preview("abcdef\nxy", maxCharacters: 100, maxLineLength: 3), "abc…\nxy")
        XCTAssertEqual(InspectMarkup.preview("aaaa\nbbbb\ncccc", maxCharacters: 9, maxLineLength: 10), "aaaa\nbbbb\n…")
    }

    func testPageTemplate() {
        XCTAssertEqual(InspectMarkup.page(style: ".a {}", markup: "<div>\n</div>"), """
            <!DOCTYPE html>
            <html>
              <head>
                <style>
                .a {}
                </style>
              </head>
              <body>
              <div>
            </div>
              </body>
            </html>
            """)
    }

    // MARK: - Copy all code

    private final class StubProtocol: URLProtocol {
        nonisolated(unsafe) static var responses: [String: (Int, String, Data)] = [:]
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let url = request.url!
            let (status, type, data) = Self.responses[url.absoluteString] ?? (404, "text/plain", Data())
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                           headerFields: ["Content-Type": type])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// Images and fonts go inside as data URIs; what can't be loaded keeps its URL.
    func testEmbeddingResources() async {
        StubProtocol.responses = [
            "https://penpot.test/assets/by-file-media-id/img": (200, "image/png", Data([1, 2, 3])),
            "https://fonts.gstatic.com/s/work.woff2": (200, "font/woff2", Data([4, 5])),
        ]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let session = URLSession(configuration: configuration)
        let code = """
            @font-face { src: url(https://fonts.gstatic.com/s/work.woff2) format('woff2'); }
            .a { background: url(https://penpot.test/assets/by-file-media-id/img) no-repeat; }
            <img src="https://penpot.test/assets/by-file-media-id/img" class="x">
            <image href="https://penpot.test/assets/by-file-media-id/missing"/>
            """
        let embedded = await InspectMarkup.embeddingResources(code, session: session)
        XCTAssertEqual(embedded, """
            @font-face { src: url(data:font/woff2;base64,BAU=) format('woff2'); }
            .a { background: url(data:image/png;base64,AQID) no-repeat; }
            <img src="data:image/png;base64,AQID" class="x">
            <image href="https://penpot.test/assets/by-file-media-id/missing"/>
            """)
    }
}
