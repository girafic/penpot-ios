import Foundation

/// What a file's search finds below its boards: the texts and layer names of every page,
/// by the root board they lie in. The outline holds the boards, pages and components
/// themselves (``FileOutline``).
///
/// It is built from the same page data as the outline (``PenpotPage``): `get-file` when
/// the outline loads, `get-page` for a page an older cache has nothing of, a page that
/// changed live. A design system's runs to megabytes, so it is cached beside the outline
/// (``FileOutlineCache``), not in it: the board grid opens from the outline, the search
/// reads this only once someone searches.
struct FileSearchIndex: Codable, Sendable {
    /// The file's `revn` it was built at.
    let revision: Int?
    /// Page id → what the page holds.
    var pages: [String: [Entry]]

    struct Entry: Codable, Hashable, Sendable {
        enum Kind: String, Codable, Sendable {
            /// A text's content.
            case text
            /// A layer's name.
            case layer
        }

        /// What a layer row shows before the name.
        enum Icon: String, Codable, Sendable {
            case board, component, image, text
        }

        let kind: Kind
        let text: String
        /// The root board it lies in; nil for a shape on the canvas, outside every board.
        let boardID: String?
        /// The first shape with this text in that board, for the board's Inspect mode to
        /// select.
        let shapeID: String
        var icon: Icon? = nil
    }

    /// The longest text kept: enough to show and to match, not a document's worth.
    static let maxLength = 160

    /// Every text and every named layer of `page`, once per root board: a board with forty
    /// "Label" texts finds "Label" once. Root boards are left out (the outline has them),
    /// and so is whatever Penpot hides, which no board shows either.
    static func entries(of page: PenpotPage) -> [Entry] {
        let objects = page.objects
        var places: [String: Place] = [:]

        /// The root board a shape lies in, and whether it or a parent is hidden.
        func place(of start: String) -> Place {
            var path: [String] = []
            var current = start
            var found = Place(board: nil, hidden: false)
            while true {
                if let known = places[current] {
                    found = known
                    break
                }
                guard current != Board.rootFrameID, let shape = objects[current] else { break }
                path.append(current)
                guard let parent = shape.parentId, parent != Board.rootFrameID, parent != current,
                      path.count < 500 else {
                    // A root-level shape: a root board, or a shape on the canvas.
                    found = Place(board: shape.type == "frame" ? current : nil, hidden: false)
                    break
                }
                current = parent
            }
            // From the root down: a hidden parent hides everything inside it.
            for id in path.reversed() {
                found = Place(board: found.board, hidden: found.hidden || objects[id]?.hidden == true)
                places[id] = found
            }
            return places[start] ?? found
        }

        var seen = Set<String>()
        var entries: [Entry] = []
        // Sorted, so the shape a duplicate keeps doesn't change from launch to launch.
        for id in objects.keys.sorted() {
            guard id != Board.rootFrameID, let shape = objects[id] else { continue }
            let place = place(of: id)
            guard !place.hidden, place.board != id else { continue }

            func add(_ kind: Entry.Kind, _ raw: String?, icon: Entry.Icon?) {
                let text = clean(raw ?? "")
                guard !text.isEmpty,
                      seen.insert("\(place.board ?? "")|\(kind.rawValue)|\(text.lowercased())").inserted else { return }
                entries.append(Entry(kind: kind, text: text, boardID: place.board, shapeID: id, icon: icon))
            }

            if shape.type == "text" {
                let content = clean(shape.text ?? "")
                add(.text, content, icon: nil)
                // A text layer is named after its content until someone renames it.
                if let name = shape.name.map(clean), !name.isEmpty,
                   !content.lowercased().hasPrefix(name.lowercased()) {
                    add(.layer, name, icon: .text)
                }
            } else {
                add(.layer, shape.name, icon: Entry.Icon(shape))
            }
        }
        return entries
    }

    private struct Place {
        let board: String?
        let hidden: Bool
    }

    /// One line, at most ``maxLength`` characters.
    static func clean(_ text: String) -> String {
        let line = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return line.count > maxLength ? String(line.prefix(maxLength)) + "…" : line
    }
}

extension FileSearchIndex.Entry.Icon {
    init?(_ shape: Shape) {
        if shape.componentId != nil {
            self = .component
        } else {
            switch shape.type {
            case "frame": self = .board
            case "image": self = .image
            default: return nil
            }
        }
    }
}

extension PenpotFile {
    /// What the search finds below the boards of every page that came resolved.
    var searchIndex: FileSearchIndex {
        var pages: [String: [FileSearchIndex.Entry]] = [:]
        for (id, entry) in data?.pagesIndex ?? [:] {
            if case .page(let page) = entry { pages[id] = FileSearchIndex.entries(of: page) }
        }
        return FileSearchIndex(revision: revn, pages: pages)
    }
}

/// What a search is for: every word of it must be in what it finds, whatever the case
/// and the accents ("ecran" finds "Écran").
struct SearchQuery: Equatable, Sendable {
    let terms: [String]

    init(_ text: String) {
        terms = Self.fold(text).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    var isEmpty: Bool { terms.isEmpty }

    /// Whether `folded` (a ``fold(_:)``ed text) holds every term.
    func matches(folded: String) -> Bool {
        !terms.isEmpty && terms.allSatisfy { folded.contains($0) }
    }

    func matches(_ text: String) -> Bool { matches(folded: Self.fold(text)) }

    /// Where the first term starts in `text`, for a snippet that shows it.
    func firstMatch(in text: String) -> Range<String.Index>? {
        guard let term = terms.first else { return nil }
        return text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

/// A file's search, over the outline and the index: what it finds, in the file's order.
struct FileSearchResults: Sendable {
    var pages: [PenpotPageSummary] = []
    var boards: [Board] = []
    var components: [LibraryComponent] = []
    var texts: [Hit] = []
    var layers: [Hit] = []

    var isEmpty: Bool {
        pages.isEmpty && boards.isEmpty && components.isEmpty && texts.isEmpty && layers.isEmpty
    }

    /// An entry of the index, on its page.
    struct Hit: Identifiable, Hashable, Sendable {
        let pageID: String
        let entry: FileSearchIndex.Entry
        var id: String { "\(pageID)/\(entry.boardID ?? "")/\(entry.kind.rawValue)/\(entry.shapeID)" }
    }
}

/// The index, ready to search again on every keystroke: each entry folded once, in the
/// order its results list: page by page, the boards as the grid shows them (what lies
/// outside every board after them), then alphabetically.
struct FileSearchCorpus: Sendable {
    private struct Item: Sendable {
        let hit: FileSearchResults.Hit
        let folded: String
    }

    private let items: [Item]
    /// The pages the index has (and so searches), of those in the outline.
    let coveredPages: Set<String>

    init(pages: [PenpotPageSummary], entries: [String: [FileSearchIndex.Entry]]) {
        var items: [Item] = []
        for page in pages {
            guard let pageEntries = entries[page.id] else { continue }
            var order: [String: Int] = [:]
            for (index, board) in page.boards.enumerated() { order[board.id] = index }
            let sorted = pageEntries.map { (entry: $0, folded: SearchQuery.fold($0.text)) }.sorted { lhs, rhs in
                let left = lhs.entry.boardID.flatMap { order[$0] } ?? Int.max
                let right = rhs.entry.boardID.flatMap { order[$0] } ?? Int.max
                if left != right { return left < right }
                if lhs.folded != rhs.folded { return lhs.folded < rhs.folded }
                return lhs.entry.shapeID < rhs.entry.shapeID
            }
            items += sorted.map { Item(hit: .init(pageID: page.id, entry: $0.entry), folded: $0.folded) }
        }
        self.items = items
        coveredPages = Set(pages.map(\.id).filter { entries[$0] != nil })
    }

    func search(_ query: SearchQuery, pages: [PenpotPageSummary], components: [LibraryComponent]) -> FileSearchResults {
        var results = FileSearchResults()
        guard !query.isEmpty else { return results }
        results.pages = pages.filter { query.matches($0.name) }
        results.boards = pages.flatMap(\.boards).filter { query.matches($0.name) }
        results.components = components
            .filter { $0.deleted != true && $0.mainInstance != nil
                && query.matches([$0.path, $0.name].compactMap { $0 }.joined(separator: " ")) }
            .sorted { ($0.path ?? "", $0.name) < ($1.path ?? "", $1.name) }
        for item in items where query.matches(folded: item.folded) {
            switch item.hit.entry.kind {
            case .text: results.texts.append(item.hit)
            case .layer: results.layers.append(item.hit)
            }
        }
        return results
    }
}
