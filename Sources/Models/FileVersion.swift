import Foundation

/// A version of a file as Penpot keeps it (`get-file-snapshot`, Penpot ≥ 2.16): the file
/// with the version's pages, which the server hands out with their pointers materialized
/// for Penpot's own "Preview version". The app shows it read-only, drawn on the device
/// (``BoardRenders/version``), and compares its boards with the file as it is now
/// (``VersionComparison``).
struct FileVersion: Sendable {
    /// The version's (the snapshot's) id.
    let id: String
    let fileID: String
    /// The version's pages in the file's order.
    let pages: [PenpotPageSummary]
    /// Each page as `get-page` sends it, for the renderer.
    let pageJSON: [String: Data]
    /// Each page's root boards, a hash of their shapes (``LiveFile/fingerprints(of:objects:)``).
    let fingerprints: [String: [String: Int]]

    /// The snapshot's file: `data.pages` (the order) and `data.pagesIndex` (the pages).
    /// A page that still came as a pointer is left out; the server materializes them.
    init(snapshotID: String, data: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fileID = root["id"] as? String else { throw PenpotError.invalidResponse }
        let fileData = root["data"] as? [String: Any] ?? [:]
        let index = fileData["pagesIndex"] as? [String: Any] ?? [:]
        let order = (fileData["pages"] as? [String]) ?? index.keys.sorted()

        var pages: [PenpotPageSummary] = [], json: [String: Data] = [:]
        var prints: [String: [String: Int]] = [:]
        for id in order {
            guard let page = index[id] as? [String: Any], let objects = page["objects"] as? [String: Any] else { continue }
            let pageData = try JSONSerialization.data(withJSONObject: page)
            let decoded: PenpotPage
            do {
                decoded = try JSONDecoder.penpot.decode(PenpotPage.self, from: pageData)
            } catch {
                throw PenpotError.decoding(error)
            }
            let summary = PenpotPageSummary(id: id, page: decoded)
            pages.append(summary)
            json[id] = pageData
            prints[id] = LiveFile.fingerprints(of: summary.boards.map(\.id),
                                               objects: objects.compactMapValues { $0 as? [String: Any] })
        }
        id = snapshotID
        self.fileID = fileID
        self.pages = pages
        pageJSON = json
        fingerprints = prints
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
        let boards = version.pages.first { $0.id == pageID }?.boards ?? []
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
        let earlier = version.fingerprints[pageID] ?? [:]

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
