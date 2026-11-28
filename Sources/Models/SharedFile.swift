import Foundation

/// What a share link opens: Penpot's view-only bundle (`get-view-only-bundle` with the
/// link's `share-id`), the one call Penpot answers for a share link without a session.
/// `get-page`, `get-font-variants` and the comment commands take a `share-id` too, but
/// only signed in. So the pages and the team's fonts come from here, and a client made
/// with it (``PenpotClient/shared``) hands them to the player and the renderer.
///
/// The server leaves out every page the link doesn't share (`permissions.pages`), and
/// trims the linked libraries to what those pages use.
struct SharedFile: Sendable {
    let shareID: String
    let fileID: String
    let name: String
    let teamID: String?
    /// The file's `revn`, keying the renders as for an account's file.
    let revision: Int?
    /// The team's own fonts, as `get-font-variants` lists them.
    let fonts: [FontVariant]
    /// page id → fragment id of the pages that came as pointers (`get-file-fragment`).
    let pointerPages: [String: String]

    /// The shared pages in the file's order, also the pointer pages not fetched yet.
    private let pageOrder: [String]
    /// Each page as `get-page` sends it.
    private(set) var pageJSON: [String: Data]
    private var pageNames: [String: String]

    /// The pages there is something of to show, in the file's order.
    var pages: [CanvasPage] {
        pageOrder.compactMap { id in pageJSON[id].map { _ in CanvasPage(id: id, name: pageNames[id] ?? "") } }
    }

    init(bundle data: Data, shareID: String) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let file = root["file"] as? [String: Any],
              let fileID = file["id"] as? String else { throw PenpotError.invalidResponse }
        let fileData = file["data"] as? [String: Any] ?? [:]
        let index = fileData["pagesIndex"] as? [String: Any] ?? [:]
        // `data.pages` is the authored order; the index alone has none.
        let order = (fileData["pages"] as? [String]) ?? index.keys.sorted()

        var json: [String: Data] = [:], names: [String: String] = [:], pointers: [String: String] = [:]
        for id in order {
            switch index[id] {
            case let page as [String: Any] where page["objects"] != nil:
                json[id] = try JSONSerialization.data(withJSONObject: page)
                names[id] = page["name"] as? String
            // A pointer: `[fragment-id, {meta}]`, or defensively `{"type": "pointer", "id": …}`
            // (see ``PageEntry``).
            case let pointer as [Any]:
                if let fragment = pointer.first as? String { pointers[id] = fragment }
            case let pointer as [String: Any] where pointer["type"] as? String == "pointer":
                if let fragment = pointer["id"] as? String { pointers[id] = fragment }
            default:
                continue
            }
        }

        var fonts: [FontVariant] = []
        if let list = root["fonts"] as? [Any], !list.isEmpty,
           let listData = try? JSONSerialization.data(withJSONObject: list) {
            fonts = (try? JSONDecoder.penpot.decode([FontVariant].self, from: listData)) ?? []
        }

        self.shareID = shareID
        self.fileID = fileID
        name = file["name"] as? String ?? ""
        teamID = file["teamId"] as? String ?? (root["project"] as? [String: Any])?["teamId"] as? String
        revision = (file["revn"] as? NSNumber)?.intValue
        self.fonts = fonts
        pointerPages = pointers
        pageOrder = order.filter { json[$0] != nil || pointers[$0] != nil }
        pageJSON = json
        pageNames = names
    }

    /// A pointer page, fetched: its JSON as `get-page` sends it.
    mutating func resolve(_ pageID: String, json: Data) {
        guard pointerPages[pageID] != nil,
              let page = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return }
        pageJSON[pageID] = json
        pageNames[pageID] = page["name"] as? String
    }
}
