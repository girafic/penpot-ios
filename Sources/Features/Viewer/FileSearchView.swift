import SwiftUI

/// A file's search: the field's text, what it finds, and the index it reads
/// (``FileSearchIndex``), which comes with a freshly loaded file, from the cache, or page by
/// page from the server for a file whose cached outline is older than the search.
@MainActor @Observable
final class FileSearchModel {
    var query = ""
    /// What the search found, for ``resultsQuery``; nil until the first search is done.
    private(set) var results: FileSearchResults?
    private(set) var resultsQuery = SearchQuery("")
    /// Pages still being read for the search: it doesn't cover them yet.
    private(set) var pagesLeft = 0
    /// Bumped whenever the index takes in more: the results are searched again.
    private(set) var version = 0

    @ObservationIgnored private var entries: [String: [FileSearchIndex.Entry]] = [:]
    @ObservationIgnored private var revision: Int?
    @ObservationIgnored private var corpus: (key: Int, corpus: FileSearchCorpus)?
    @ObservationIgnored private var indexing: Task<Void, Never>?

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isSearching: Bool { !trimmedQuery.isEmpty }

    /// A freshly loaded file's index: what the search reads from now on, cached for the
    /// next time.
    func adopt(_ index: FileSearchIndex, server: URL, fileID: String) {
        indexing?.cancel()
        indexing = nil
        pagesLeft = 0
        entries = index.pages
        revision = index.revision
        version += 1
        Task.detached(priority: .utility) {
            FileOutlineCache.shared.store(search: index, server: server, fileID: fileID)
        }
    }

    /// Gets the index ready for `pages`: from the cache, else page by page from the
    /// server (`get-page`, as the board detail loads them). Pages that changed live come
    /// from ``LiveFile`` instead.
    func prepare(client: PenpotClient, fileID: String, revision: Int?, pages: [PenpotPageSummary],
                 live: Set<String>) {
        guard indexing == nil else { return }
        if self.revision != revision, !entries.isEmpty {
            entries = [:]
        }
        indexing = Task { [weak self] in
            guard let self else { return }
            if entries.isEmpty {
                let server = client.baseURL
                // The cache's, else a file kept offline's (``OfflineStore``).
                let cached = await Task.detached(priority: .userInitiated) {
                    [FileOutlineCache.shared.search(server: server, fileID: fileID),
                     OfflineStore.shared.search(server: server, fileID: fileID)]
                        .first { $0?.revision == revision } ?? nil
                }.value
                if let cached {
                    entries = cached.pages
                    self.revision = revision
                    version += 1
                }
            }
            let missing = pages.filter { entries[$0.id] == nil && !live.contains($0.id) }
            guard !missing.isEmpty else {
                indexing = nil
                return
            }
            self.revision = revision
            pagesLeft = missing.count
            var complete = true
            for page in missing {
                guard !Task.isCancelled else { return }
                if let data = try? await client.page(fileID: fileID, pageID: page.id, revision: revision) {
                    let found = await Task.detached(priority: .userInitiated) {
                        FileSearchIndex.entries(of: data)
                    }.value
                    guard !Task.isCancelled else { return }
                    entries[page.id] = found
                } else {
                    // Not searched this time; the next search asks again.
                    entries[page.id] = []
                    complete = false
                }
                pagesLeft -= 1
                version += 1
            }
            if complete, client.shared == nil {
                let index = FileSearchIndex(revision: revision, pages: entries)
                let server = client.baseURL
                Task.detached(priority: .utility) {
                    FileOutlineCache.shared.store(search: index, server: server, fileID: fileID)
                }
            }
            indexing = nil
        }
    }

    /// Searches for the field's text, a moment after the last keystroke.
    func run(pages: [PenpotPageSummary], components: [LibraryComponent],
             live: [String: [FileSearchIndex.Entry]]) async {
        let query = SearchQuery(trimmedQuery)
        guard !query.isEmpty else {
            results = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }

        var hasher = Hasher()
        hasher.combine(version)
        hasher.combine(live)
        for page in pages {
            hasher.combine(page.id)
            for board in page.boards {
                hasher.combine(board.id)
                hasher.combine(board.name)
            }
        }
        let key = hasher.finalize()
        let corpus: FileSearchCorpus
        if let cached = self.corpus, cached.key == key {
            corpus = cached.corpus
        } else {
            let entries = self.entries.merging(live) { _, changed in changed }
            corpus = await Task.detached(priority: .userInitiated) {
                FileSearchCorpus(pages: pages, entries: entries)
            }.value
            self.corpus = (key, corpus)
        }
        guard !Task.isCancelled else { return }
        let found = await Task.detached(priority: .userInitiated) {
            corpus.search(query, pages: pages, components: components)
        }.value
        guard !Task.isCancelled else { return }
        results = found
        resultsQuery = query
    }
}

/// What a file's search found: its pages, boards and components by name, then the texts
/// and layer names inside the boards (Penpot's layers panel searches those two:
/// "Text content" and "Layer names"). A text or a layer opens its board with Inspect on
/// it; one outside every board opens the page's canvas.
struct FileSearchResultsView<BoardTile: View, BoardDestination: View>: View {
    @Bindable var search: FileSearchModel
    let pages: [PenpotPageSummary]
    let components: [LibraryComponent]
    @ViewBuilder let boardTile: (Board) -> BoardTile
    /// A board's detail, Inspect on the given shape if there is one.
    @ViewBuilder let boardDetail: (Board, String?) -> BoardDestination
    let openCanvas: (PenpotPageSummary) -> Void

    /// More than this many of a kind wait behind "Show all".
    private static var limit: Int { 50 }
    @State private var expanded: Set<String> = []

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 16)]

    var body: some View {
        if let results = search.results, results.isEmpty, search.pagesLeft == 0 {
            EmptyStateView(title: "No matches found for “\(search.trimmedQuery)”",
                           icon: .search,
                           description: "Try a different search term.")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if search.pagesLeft > 0 {
                        HStack(spacing: 12) {
                            PencilLoaderView()
                                .frame(width: 44)
                            Text("Searching for “\(search.trimmedQuery)”…")
                                .font(.workSans(.footnote))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    if let results = search.results {
                        sections(results)
                    }
                }
                .padding()
            }
        }
    }

    @ViewBuilder
    private func sections(_ results: FileSearchResults) -> some View {
        if !results.pages.isEmpty {
            section("Pages", count: results.pages.count) {
                PenpotCard {
                    rows(results.pages, kind: "pages") { page in
                        Button { openCanvas(page) } label: {
                            PenpotCardRow {
                                row(icon: .document, text: page.name, detail: nil)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        if !results.boards.isEmpty {
            section("Boards", count: results.boards.count) {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(shown(results.boards, kind: "boards"), id: \.id) { board in
                        boardTile(board)
                    }
                }
                showAll(results.boards.count, kind: "boards")
            }
        }
        if !results.components.isEmpty {
            section("Components", count: results.components.count) {
                PenpotCard {
                    rows(results.components, kind: "components") { component in
                        if let board = component.mainInstance {
                            NavigationLink { boardDetail(board, nil) } label: {
                                PenpotCardRow {
                                    row(icon: .component, text: component.name,
                                        detail: [component.path, pageName(board.pageID)]
                                            .compactMap { $0?.isEmpty == false ? $0 : nil }
                                            .joined(separator: " · "))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        if !results.texts.isEmpty {
            section("Texts", count: results.texts.count) {
                PenpotCard { rows(results.texts, kind: "texts") { hit($0) } }
            }
        }
        if !results.layers.isEmpty {
            section("Layers", count: results.layers.count) {
                PenpotCard { rows(results.layers, kind: "layers") { hit($0) } }
            }
        }
    }

    /// A text or a layer: its board with Inspect on it, or the canvas where it lies
    /// outside every board.
    @ViewBuilder
    private func hit(_ hit: FileSearchResults.Hit) -> some View {
        let page = pages.first { $0.id == hit.pageID }
        let board = hit.entry.boardID.flatMap { id in page?.boards.first { $0.id == id } }
        let icon: AppIcon? = switch hit.entry.kind {
        case .text: .text
        case .layer: hit.entry.icon.map(\.appIcon)
        }
        let detail = [board?.name, page?.name].compactMap { $0 }.joined(separator: " · ")
        let label = PenpotCardRow { row(icon: icon, text: snippet(hit.entry.text), detail: detail) }
        if let board {
            NavigationLink { boardDetail(board, hit.entry.shapeID) } label: { label }
                .buttonStyle(.plain)
        } else if let page {
            Button { openCanvas(page) } label: { label }
                .buttonStyle(.plain)
        }
    }

    private func row(icon: AppIcon?, text: Text, detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Group {
                if let icon { icon.image(size: 16) } else { Color.clear }
            }
            .frame(width: 16, height: 16)
            .foregroundStyle(.secondary)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            VStack(alignment: .leading, spacing: 2) {
                text
                    .font(.workSans(.subheadline))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.workSans(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func row(icon: AppIcon?, text: String, detail: String?) -> some View {
        row(icon: icon, text: Text(highlighted(text)), detail: detail)
    }

    /// A long text from a little before its first match, so the match shows.
    private func snippet(_ text: String) -> Text {
        guard text.count > 60, let match = search.resultsQuery.firstMatch(in: text),
              text.distance(from: text.startIndex, to: match.lowerBound) > 30 else {
            return Text(highlighted(text))
        }
        let start = text.index(match.lowerBound, offsetBy: -20)
        let from = text[start...].firstIndex(of: " ").map { text.index(after: $0) } ?? start
        return Text(highlighted("…" + text[from...]))
    }

    /// The text with what the search found in it in semibold.
    private func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        for term in search.resultsQuery.terms {
            var searchStart = attributed.startIndex
            while searchStart < attributed.endIndex,
                  let range = attributed[searchStart...].range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
                attributed[range].font = .workSans(.subheadline, weight: .semibold)
                attributed[range].foregroundColor = .primary
                searchStart = range.upperBound
            }
        }
        return attributed
    }

    private func pageName(_ id: String) -> String? {
        pages.count > 1 ? pages.first { $0.id == id }?.name : nil
    }

    private func section<Content: View>(_ title: LocalizedStringKey, count: Int,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.workSans(.title3, weight: .bold))
                Spacer()
                Text(verbatim: count.formatted())
                    .font(.workSans(.caption))
                    .foregroundStyle(.secondary)
            }
            content()
        }
    }

    private func shown<Item>(_ items: [Item], kind: String) -> [Item] {
        expanded.contains(kind) ? items : Array(items.prefix(Self.limit))
    }

    /// A card's rows, a hairline between each two, and "Show all" under the first fifty.
    @ViewBuilder
    private func rows<Item: Identifiable, Row: View>(_ items: [Item], kind: String,
                                                      @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        let visible = shown(items, kind: kind)
        ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
            if index > 0 { PenpotCardDivider() }
            row(item)
        }
        if visible.count < items.count {
            PenpotCardDivider()
            Button {
                expanded.insert(kind)
            } label: {
                PenpotCardRow(showsChevron: false) {
                    Text("Show All")
                        .font(.workSans(.subheadline))
                        .foregroundStyle(Color.penpotAccent)
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func showAll(_ count: Int, kind: String) -> some View {
        if !expanded.contains(kind), count > Self.limit {
            Button("Show All") { expanded.insert(kind) }
                .buttonStyle(.penpot(.link))
        }
    }
}

private extension FileSearchIndex.Entry.Icon {
    var appIcon: AppIcon {
        switch self {
        case .board: .board
        case .component: .component
        case .image: .image
        case .text: .text
        }
    }
}
