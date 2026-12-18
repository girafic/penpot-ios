import CoreGraphics
import Foundation

/// The markup of Penpot's Code tab (`ui/inspect/code.cljs`) for a shape of an ``InspectBoard``:
/// HTML (`util/code_gen/markup_html.cljs`) or SVG (`markup_svg.cljs`), and the page "Copy all
/// code" copies.
///
/// The HTML is Penpot's as `js-beautify` leaves it, checked against Penpot's frontend: a
/// comment and a `div` per shape (an `img` for images, closed by a stray `</img>` as in
/// Penpot), classes from ``InspectCSS/selector(_:)``, a layout's children in reverse order, a
/// rotated layout child in a wrapper, a text's content tree with the classes its runs get in
/// the CSS (`index-content`), list paragraphs in a `ul`. Shapes Penpot draws as SVG hold their
/// SVG. A text's `data-x`/`data-y` are relative to the board for the shape picked and
/// absolute below it, as Penpot translates only the picked shape (`translate-to-frame`).
///
/// The SVG comes from the app's renderer (``PenpotSVG/Page/markup(of:)``), which follows
/// Penpot's classic renderer, texts as SVG text like its export; attribute order, ids and
/// details aren't Penpot's. It is laid out like Penpot's: an element per line, two spaces per
/// level, a text's content on its element's line; empty `defs` are left out.
enum InspectMarkup {
    enum Kind: Hashable, CaseIterable {
        case html, svg
    }

    /// The HTML of the shape `id` and everything inside it.
    static func html(_ id: String, board: InspectBoard, server: URL?) -> String {
        guard let shape = board.shape(id) else { return "" }
        let writer = HTMLWriter(board: board, server: server)
        var lines: [String] = []
        // Penpot translates the picked shape to the board (`gsh/translate-to-frame`).
        writer.write(shape, level: 0, offset: CGPoint(x: board.rect.minX, y: board.rect.minY), into: &lines)
        return lines.joined(separator: "\n")
    }

    /// The SVG of the shape `id` alone, formatted.
    static func svg(_ id: String, board: InspectBoard) -> String {
        guard let svg = board.page.markup(of: id) else { return "" }
        var lines: [String] = []
        Formatter.lines(Formatter.parse(svg), level: 0, into: &lines)
        return lines.joined(separator: "\n")
    }

    /// Penpot's `page-template`: what "Copy all code" copies, the styles in the head and the
    /// markup in the body.
    static func page(style: String, markup: String) -> String {
        """
        <!DOCTYPE html>
        <html>
          <head>
            <style>
            \(style)
            </style>
          </head>
          <body>
          \(markup)
          </body>
        </html>
        """
    }

    /// `code` with the images and fonts it links to (`url(…)`, `src`, `href`) inside as data
    /// URIs, as Penpot's "Copy all code" embeds them (`http/fetch-data-uri`). The session's
    /// cookie goes along, so the file's images load; one that doesn't keeps its URL.
    static func embeddingResources(_ code: String, session: URLSession = .shared) async -> String {
        let pattern = #"url\(\s*['"]?(https?://[^'")\s]+)['"]?\s*\)|(?:src|href)="(https?://[^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return code }
        let range = NSRange(code.startIndex..., in: code)
        var urls = Set<String>()
        for match in regex.matches(in: code, range: range) {
            for group in 1...2 {
                if let found = Range(match.range(at: group), in: code) { urls.insert(String(code[found])) }
            }
        }
        let dataURIs = await withTaskGroup(of: (String, String?).self) { group in
            for written in urls {
                group.addTask {
                    // An attribute's URL is escaped markup.
                    let plain = written.replacingOccurrences(of: "&amp;", with: "&")
                    guard let url = URL(string: plain),
                          let (data, response) = try? await session.data(from: url),
                          let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                          data.count <= 20_000_000
                    else { return (written, nil) }
                    let type = http.mimeType ?? "application/octet-stream"
                    return (written, "data:\(type);base64,\(data.base64EncodedString())")
                }
            }
            var result: [String: String] = [:]
            for await (url, dataURI) in group { if let dataURI { result[url] = dataURI } }
            return result
        }
        var out = code
        // Longer URLs first: one may begin with another.
        for (url, dataURI) in dataURIs.sorted(by: { $0.key.count > $1.key.count }) {
            out = out.replacingOccurrences(of: url, with: dataURI)
        }
        return out
    }

    /// At most `maxCharacters` of `code` in whole lines, each line cut at `maxLineLength`: what
    /// a phone shows without stalling. An ellipsis marks what was left out.
    static func preview(_ code: String, maxCharacters: Int = 24_000, maxLineLength: Int = 600) -> String {
        guard code.count > maxCharacters || code.split(separator: "\n").contains(where: { $0.count > maxLineLength })
        else { return code }
        var out: [Substring] = []
        var total = 0
        for line in code.split(separator: "\n", omittingEmptySubsequences: false) {
            let shown = line.count > maxLineLength ? line.prefix(maxLineLength) + "…" : line
            if total + shown.count > maxCharacters, !out.isEmpty {
                out.append("…")
                break
            }
            out.append(shown)
            total += shown.count + 1
        }
        return out.joined(separator: "\n")
    }

    /// React's `escapeTextForBrowser`, which Penpot's markup goes through.
    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#x27;"
            default: out.append(character)
            }
        }
        return out
    }
}

// MARK: - HTML (`generate-html`)

private struct HTMLWriter {
    typealias Object = [String: Any]

    let board: InspectBoard
    let server: URL?

    private var objects: [String: Object] { board.objects }

    /// The shape as Penpot's `generate-html` writes it at `level`; `offset` is subtracted from
    /// a text's position (the picked shape only).
    func write(_ shape: Object, level: Int, offset: CGPoint?, into lines: inout [String]) {
        guard shape["selrect"] != nil else { return }
        let indent = String(repeating: "  ", count: level)
        let type = shape["type"] as? String ?? ""
        let name = shape["name"] as? String ?? ""
        let selector = InspectCSS.selector(shape)
        lines.append("\(indent)<!-- \(type): \(name) -->")
        var inner = level
        let wrapped = InspectCSS.hasWrapper(shape, objects: objects)
        if wrapped {
            lines.append("\(indent)<div class=\"\(selector)-wrapper\">")
            inner += 1
        }
        let pad = String(repeating: "  ", count: inner)
        let children = (shape["shapes"] as? [Any])?.compactMap { $0 as? String } ?? []
        if InspectCSS.isSVGMarkup(shape, objects: objects) {
            lines.append("\(pad)<div class=\"shape \(type) \(selector)\">")
            if let id = shape["id"] as? String, let svg = board.page.markup(of: id) {
                InspectMarkup.Formatter.lines(InspectMarkup.Formatter.parse(svg), level: inner + 1, into: &lines)
            }
            lines.append("\(pad)</div>")
        } else if type == "text" {
            lines.append("\(pad)<div class=\"shape text \(selector)\">")
            text(shape, level: inner + 1, offset: offset, into: &lines)
            lines.append("\(pad)</div>")
        } else if type == "image" {
            let media = shape["metadata"] as? Object ?? shape["fillImage"] as? Object
            let url = mediaURL(media?["id"] as? String ?? "")
            lines.append("\(pad)<img src=\"\(InspectMarkup.escape(url))\" class=\"shape image \(selector)\">")
            lines.append("\(pad)</img>")
        } else if children.isEmpty {
            lines.append("\(pad)<div class=\"shape \(type) \(selector)\">")
            lines.append("\(pad)</div>")
        } else {
            lines.append("\(pad)<div class=\"\(type) \(selector)\">")
            // A layout lays its children out in the reverse of their paint order.
            let ordered = InspectCSS.isAnyLayout(shape) ? children.reversed() : children
            for child in ordered {
                guard let object = objects[child] else { continue }
                write(object, level: inner + 1, offset: nil, into: &lines)
            }
            lines.append("\(pad)</div>")
        }
        if wrapped { lines.append("\(indent)</div>") }
    }

    /// `cfg/resolve-file-media`.
    private func mediaURL(_ id: String) -> String {
        guard var base = server?.absoluteString else { return "assets/by-file-media-id/\(id)" }
        while base.hasSuffix("/") { base.removeLast() }
        return "\(base)/assets/by-file-media-id/\(id)"
    }

    // MARK: Text (`html_text.cljs` with `is-code`, styles removed)

    private func text(_ shape: Object, level: Int, offset: CGPoint?, into lines: inout [String]) {
        let pad = String(repeating: "  ", count: level)
        var attributes = "class=\"text-node-html\" id=\"html-text-node-\(InspectMarkup.escape(shape["id"] as? String ?? ""))\""
        if let x = (shape["x"] as? NSNumber)?.doubleValue {
            attributes += " data-x=\"\(InspectCSS.js(x - (offset?.x ?? 0)))\""
        }
        if let y = (shape["y"] as? NSNumber)?.doubleValue {
            attributes += " data-y=\"\(InspectCSS.js(y - (offset?.y ?? 0)))\""
        }
        guard let content = shape["content"] as? Object, content["type"] as? String != nil || content["text"] is String
        else {
            lines.append("\(pad)<div \(attributes)></div>")
            return
        }
        lines.append("\(pad)<div \(attributes)>")
        node(content, path: nil, index: 0, parentType: nil, isListItem: false, level: level + 1, into: &lines)
        lines.append("\(pad)</div>")
    }

    /// `render-node*`: a block node on its lines, a paragraph and its runs on one line.
    private func node(_ node: Object, path: String?, index: Int, parentType: String?, isListItem: Bool,
                      level: Int, into lines: inout [String]) {
        let pad = String(repeating: "  ", count: level)
        let type = node["type"] as? String
        let id = (path.map { $0 + "-" } ?? "") + (type ?? "text") + "-\(index)"
        if node["text"] is String {
            lines.append(pad + span(node, id: id))
            return
        }
        let children = (node["children"] as? [Any])?.compactMap { $0 as? Object } ?? []
        switch type {
        case "root":
            lines.append("\(pad)<div class=\"root rich-text \(id)\" xmlns=\"http://www.w3.org/1999/xhtml\">")
            self.children(children, of: id, type: "root", level: level + 1, into: &lines)
            lines.append("\(pad)</div>")
        case "paragraph-set":
            lines.append("\(pad)<div class=\"paragraph-set \(id)\">")
            self.children(children, of: id, type: "paragraph-set", level: level + 1, into: &lines)
            lines.append("\(pad)</div>")
        case "paragraph":
            let dir = InspectMarkup.escape(node["textDirection"] as? String ?? "auto")
            let runs = children.enumerated().map { offset, child -> String in
                guard child["text"] is String else { return "" }
                return span(child, id: "\(id)-\(child["type"] as? String ?? "text")-\(offset)")
            }.joined()
            lines.append(isListItem
                         ? "\(pad)<li dir=\"\(dir)\" class=\"\(id)\">\(runs)</li>"
                         : "\(pad)<p class=\"paragraph \(id)\" dir=\"\(dir)\">\(runs)</p>")
        default:
            break
        }
    }

    /// `render-children`: in a paragraph set, runs of list paragraphs go in a `ul`.
    private func children(_ children: [Object], of path: String, type: String, level: Int,
                          into lines: inout [String]) {
        guard type == "paragraph-set" else {
            for (index, child) in children.enumerated() {
                node(child, path: path, index: index, parentType: type, isListItem: false, level: level, into: &lines)
            }
            return
        }
        let pad = String(repeating: "  ", count: level)
        var index = 0
        while index < children.count {
            let isList = Self.isListParagraph(children[index])
            var end = index
            while end < children.count, Self.isListParagraph(children[end]) == isList { end += 1 }
            if isList {
                lines.append("\(pad)<ul>")
                for item in index..<end {
                    node(children[item], path: path, index: item, parentType: type, isListItem: true,
                         level: level + 1, into: &lines)
                }
                lines.append("\(pad)</ul>")
            } else {
                for item in index..<end {
                    node(children[item], path: path, index: item, parentType: type, isListItem: false,
                         level: level, into: &lines)
                }
            }
            index = end
        }
    }

    /// `txt/list-paragraph?`.
    private static func isListParagraph(_ node: Object) -> Bool {
        node["listStyleType"] as? String == "disc"
    }

    /// `render-text*`: an empty run keeps a no-break space.
    private func span(_ leaf: Object, id: String) -> String {
        let text = leaf["text"] as? String ?? ""
        return "<span class=\"text-node \(id)\">\(text.isEmpty ? "\u{00A0}" : InspectMarkup.escape(text))</span>"
    }
}

// MARK: - Formatting

extension InspectMarkup {
    /// Lays out markup as Penpot's code view shows it after `js-beautify`: an element per line,
    /// two spaces per level, an element holding only text or inline elements on one line.
    enum Formatter {
        indirect enum Node {
            /// `open` is the whole opening tag.
            case element(name: String, open: String, children: [Node])
            case empty(String)
            case text(String)
            case comment(String)
        }

        /// Elements that stay inside their parent's line.
        static let inline: Set<String> = ["span", "tspan", "a", "b", "i", "em", "strong", "br", "sub", "sup",
                                          "small", "code", "textPath"]

        /// A tree of well-formed markup (what the app's writers produce).
        static func parse(_ markup: String) -> [Node] {
            let bytes = Array(markup.utf8)
            var stack: [(name: String, open: String, children: [Node])] = [("", "", [])]
            var index = 0
            func string(_ range: Range<Int>) -> String {
                String(decoding: bytes[range], as: UTF8.self)
            }
            func append(_ node: Node) { stack[stack.count - 1].children.append(node) }
            while index < bytes.count {
                guard bytes[index] == UInt8(ascii: "<") else {
                    var end = index
                    while end < bytes.count, bytes[end] != UInt8(ascii: "<") { end += 1 }
                    append(.text(string(index..<end)))
                    index = end
                    continue
                }
                if bytes[index...].starts(with: "<!--".utf8) {
                    var end = index + 4
                    while end < bytes.count, !bytes[end...].starts(with: "-->".utf8) { end += 1 }
                    end = min(end + 3, bytes.count)
                    append(.comment(string(index..<end)))
                    index = end
                    continue
                }
                // The tag ends at the first `>` outside quotes.
                var end = index + 1
                var quote: UInt8?
                while end < bytes.count {
                    let byte = bytes[end]
                    if let open = quote {
                        if byte == open { quote = nil }
                    } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                        quote = byte
                    } else if byte == UInt8(ascii: ">") {
                        break
                    }
                    end += 1
                }
                end = min(end + 1, bytes.count)
                let tag = string(index..<end)
                index = end
                if tag.hasPrefix("</") {
                    let name = String(tag.dropFirst(2).dropLast()).trimmingCharacters(in: .whitespaces)
                    // Close up to the matching element; a stray closing tag is dropped.
                    guard stack.dropFirst().contains(where: { $0.name == name }) else { continue }
                    while stack.count > 1 {
                        let element = stack.removeLast()
                        append(.element(name: element.name, open: element.open, children: element.children))
                        if element.name == name { break }
                    }
                } else if tag.hasSuffix("/>") || tag.hasPrefix("<!") || tag.hasPrefix("<?") {
                    append(.empty(tag))
                } else {
                    let name = String(tag.dropFirst().prefix { !$0.isWhitespace && $0 != ">" && $0 != "/" })
                    stack.append((name, tag, []))
                }
            }
            while stack.count > 1 {
                let element = stack.removeLast()
                append(.element(name: element.name, open: element.open, children: element.children))
            }
            return stack[0].children
        }

        static func lines(_ nodes: [Node], level: Int, into lines: inout [String]) {
            let pad = String(repeating: "  ", count: level)
            for node in nodes {
                switch node {
                case .comment(let text), .empty(let text):
                    lines.append(pad + text)
                case .text(let text):
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { lines.append(pad + trimmed) }
                case .element(let name, let open, let children):
                    // Penpot's SVG view drops `<defs></defs>`.
                    if name == "defs", children.allSatisfy(isBlank) { continue }
                    if children.allSatisfy(isInline) {
                        lines.append(pad + open + children.map(inlineMarkup).joined() + "</\(name)>")
                    } else {
                        lines.append(pad + open)
                        self.lines(children, level: level + 1, into: &lines)
                        lines.append(pad + "</\(name)>")
                    }
                }
            }
        }

        private static func isBlank(_ node: Node) -> Bool {
            if case .text(let text) = node { return text.allSatisfy(\.isWhitespace) }
            return false
        }

        private static func isInline(_ node: Node) -> Bool {
            switch node {
            case .text: true
            case .comment: false
            case .empty(let tag): inline.contains(tagName(tag))
            case .element(let name, _, let children): inline.contains(name) && children.allSatisfy(isInline)
            }
        }

        private static func tagName(_ tag: String) -> String {
            String(tag.dropFirst().prefix { !$0.isWhitespace && $0 != ">" && $0 != "/" })
        }

        private static func inlineMarkup(_ node: Node) -> String {
            switch node {
            case .text(let text), .comment(let text), .empty(let text): text
            case .element(let name, let open, let children): open + children.map(inlineMarkup).joined() + "</\(name)>"
            }
        }
    }
}
