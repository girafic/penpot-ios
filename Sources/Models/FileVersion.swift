import Foundation

/// A version of a file as Penpot keeps it (`get-file-snapshot`, Penpot ≥ 2.16): the file
/// with the version's pages, which the server hands out with their pointers materialized
/// for Penpot's own "Preview version". The app shows it read-only, drawn on the device
/// (``BoardRenders/version``), and compares its boards with the file as it is now
/// (``VersionComparison``).
///
/// A design system's version is hundreds of MB of JSON (Carbon: 217 MB), and parsed whole
/// it took ten times that: an iPhone ends the app far below. So the snapshot is kept as it
/// came, in a file mapped into memory, walked once for where each page lies
/// (``JSONScanner``), and a page is parsed only when it is shown.
final class FileVersion: @unchecked Sendable {
    /// A page of the version: what the page switcher needs before the page is read.
    struct Page: Sendable, Hashable {
        let id: String
        let name: String
    }

    /// The version's (the snapshot's) id.
    let id: String
    let fileID: String
    /// The version's pages in the file's order.
    let pages: [Page]

    /// The snapshot as it came, mapped from ``file`` where it was downloaded to one.
    private let data: Data
    /// Where each page lies in ``data``.
    private let ranges: [String: Range<Int>]
    /// The download, removed with the version.
    private let file: URL?

    private let lock = NSLock()
    private var summaries: [String: PenpotPageSummary] = [:]
    private var prints: [String: [String: Int]] = [:]

    /// The snapshot's file: `data.pages` (the order) and `data.pagesIndex` (the pages).
    /// A page that still came as a pointer is left out; the server materializes them.
    /// `file` is where `data` was mapped from, removed when the version goes.
    init(snapshotID: String, data: Data, file: URL? = nil) throws {
        var fileID: String?
        var order: [String] = []
        var found: [(id: String, name: String, range: Range<Int>)] = []
        do {
            try data.withUnsafeBytes { bytes in
                var scan = JSONScanner(bytes)
                try scan.enterObject()
                while let key = try scan.nextKey() {
                    switch key {
                    case "id":
                        fileID = try scan.string()
                    case "data" where scan.peek() == UInt8(ascii: "{"):
                        try scan.enterObject()
                        while let key = try scan.nextKey() {
                            switch key {
                            case "pages" where scan.peek() == UInt8(ascii: "["):
                                try scan.enterArray()
                                while try scan.nextElement() { order.append(try scan.string()) }
                            case "pagesIndex" where scan.peek() == UInt8(ascii: "{"):
                                try scan.enterObject()
                                while let pageID = try scan.nextKey() {
                                    // A pointer (`[fragment-id, …]`) is skipped.
                                    guard scan.peek() == UInt8(ascii: "{") else { try scan.skipValue(); continue }
                                    let start = scan.offset
                                    var name: String?
                                    try scan.enterObject()
                                    while let key = try scan.nextKey() {
                                        if key == "name", scan.peek() == UInt8(ascii: "\"") {
                                            name = try scan.string()
                                        } else {
                                            try scan.skipValue()
                                        }
                                    }
                                    found.append((pageID, name ?? "Page", start..<scan.offset))
                                }
                            default:
                                try scan.skipValue()
                            }
                        }
                    default:
                        try scan.skipValue()
                    }
                }
            }
        } catch is JSONScanner.Malformed {
            throw PenpotError.invalidResponse
        }
        guard let fileID else { throw PenpotError.invalidResponse }

        let byID = Dictionary(found.map { ($0.id, $0) }) { first, _ in first }
        let ids = order.isEmpty ? found.map(\.id).sorted() : order
        id = snapshotID
        self.fileID = fileID
        pages = ids.compactMap { byID[$0].map { Page(id: $0.id, name: $0.name) } }
        ranges = byID.mapValues(\.range)
        self.data = data
        self.file = file
    }

    deinit {
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    /// The page as `get-page` sends it, for the renderer.
    func pageJSON(_ pageID: String) -> Data? {
        ranges[pageID].map { data.subdata(in: $0) }
    }

    /// The page's boards and the rest the grid shows; read once.
    func summary(_ pageID: String) throws -> PenpotPageSummary? {
        if let cached = lock.withLock({ summaries[pageID] }) { return cached }
        guard let json = pageJSON(pageID) else { return nil }
        let page: PenpotPage
        do {
            page = try JSONDecoder.penpot.decode(PenpotPage.self, from: json)
        } catch {
            throw PenpotError.decoding(error)
        }
        let summary = PenpotPageSummary(id: pageID, page: page)
        lock.withLock { summaries[pageID] = summary }
        return summary
    }

    /// The page's root boards, a hash of their shapes (``LiveFile/fingerprints(of:objects:)``).
    func fingerprints(_ pageID: String) throws -> [String: Int] {
        if let cached = lock.withLock({ prints[pageID] }) { return cached }
        guard let summary = try summary(pageID), let json = pageJSON(pageID) else { return [:] }
        let objects = ((try JSONSerialization.jsonObject(with: json) as? [String: Any])?["objects"]
                       as? [String: Any] ?? [:]).compactMapValues { $0 as? [String: Any] }
        let result = LiveFile.fingerprints(of: summary.boards.map(\.id), objects: objects)
        lock.withLock { prints[pageID] = result }
        return result
    }
}

/// A page of a version against the same page now: which of the version's boards changed
/// or were deleted since, and which boards were added since. A board counts as changed
/// when any shape in it differs (its fingerprint, as ``LiveFile`` tells live changes).
struct VersionComparison: Sendable {
    enum Change: Sendable {
        case unchanged, changed, deleted, added
    }

    /// The version's boards: unchanged, changed or deleted.
    let changes: [String: Change]
    /// The page's boards now, by id, to draw "now" beside the version.
    let current: [String: Board]
    /// Boards the page has now that the version doesn't, in the page's order.
    let added: [Board]

    /// `currentJSON` is the page now as `get-page` sends it; nil when the page is gone.
    init(version: FileVersion, pageID: String, currentJSON: Data?) throws {
        let boards = try version.summary(pageID)?.boards ?? []
        guard let currentJSON else {
            changes = Dictionary(uniqueKeysWithValues: boards.map { ($0.id, .deleted) })
            current = [:]
            added = []
            return
        }
        let page: PenpotPage
        do {
            page = try JSONDecoder.penpot.decode(PenpotPage.self, from: currentJSON)
        } catch {
            throw PenpotError.decoding(error)
        }
        let now = PenpotPageSummary(id: pageID, page: page).boards
        let objects = ((try JSONSerialization.jsonObject(with: currentJSON) as? [String: Any])?["objects"]
                       as? [String: Any] ?? [:]).compactMapValues { $0 as? [String: Any] }
        let nowPrints = LiveFile.fingerprints(of: now.map(\.id), objects: objects)
        let earlier = try version.fingerprints(pageID)

        var changes: [String: Change] = [:]
        for board in boards {
            if let print = nowPrints[board.id] {
                changes[board.id] = print == earlier[board.id] ? .unchanged : .changed
            } else {
                changes[board.id] = .deleted
            }
        }
        let versionIDs = Set(boards.map(\.id))
        self.changes = changes
        current = Dictionary(now.map { ($0.id, $0) }) { first, _ in first }
        added = now.filter { !versionIDs.contains($0.id) }
    }
}
