import Foundation

/// File share-link commands. Penpot has no dedicated "list share links" query — the web
/// app reads them from the viewer bundle (`get-view-only-bundle`), so this does too.
extension PenpotClient {

    /// The view-only bundle of a file: existing share links + the ordered page ids.
    func viewOnlyBundle(fileID: String) async throws -> ViewOnlyBundle {
        try await query("get-view-only-bundle", params: ["file-id": fileID], as: ViewOnlyBundle.self)
    }

    /// Creates a public share link (`create-share-link`). `whoComment`/`whoInspect` are
    /// exactly `"all"` or `"team"` (the web dialog's values). All four params are required
    /// by the backend schema — pass every page id for a whole-file link. POSTed because
    /// the GET helper can't encode the `pages` array.
    @discardableResult
    func createShareLink(fileID: String, whoComment: String, whoInspect: String,
                         pageIDs: [String]) async throws -> PenpotShareLink {
        try await mutation("create-share-link", params: [
            "file-id": fileID,
            "who-comment": whoComment,
            "who-inspect": whoInspect,
            "pages": pageIDs,
        ], as: PenpotShareLink.self)
    }

    /// Revokes a share link (`delete-share-link`); the URL stops working for everyone.
    func deleteShareLink(id: String) async throws {
        _ = try await mutation("delete-share-link", params: ["id": id], as: EmptyResponse.self)
    }

    // MARK: Opening a share link

    /// A client for what a share link opens (``SharedFile``): its view-only bundle, and the
    /// pages that came as pointers. Fetched without any account's session, so the server
    /// answers for the link alone (its pages, libraries trimmed to them) even where a
    /// signed-in account could see more, and the renders never carry that account's cookie.
    static func sharedFile(server: URL, fileID: String, shareID: String) async throws -> PenpotClient {
        let loader = PenpotClient(baseURL: server, session: .shareLink)
        let bundle = try await loader.rawQuery("get-view-only-bundle",
                                               params: ["file-id": fileID, "share-id": shareID])
        var file = try await Task.detached(priority: .userInitiated) {
            try SharedFile(bundle: bundle, shareID: shareID)
        }.value
        for (pageID, fragmentID) in file.pointerPages {
            if let json = try? await loader.sharedFragmentJSON(fileID: fileID, fragmentID: fragmentID,
                                                               shareID: shareID) {
                file.resolve(pageID, json: json)
            }
        }
        return PenpotClient(baseURL: server, session: .shareLink, shared: file)
    }

    /// A pointer page of a share link's file (`get-file-fragment`, which Penpot answers
    /// without a session for the pages the link shares), as `get-page` sends a page.
    private func sharedFragmentJSON(fileID: String, fragmentID: String, shareID: String) async throws -> Data {
        let data = try await rawQuery("get-file-fragment",
                                      params: ["file-id": fileID, "fragment-id": fragmentID, "share-id": shareID])
        // Current servers send the page as `data`, 2.0-era ones as `content` (``FileFragment``).
        guard let fragment = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let page = (fragment["data"] ?? fragment["content"]) as? [String: Any] else {
            throw PenpotError.invalidResponse
        }
        return try JSONSerialization.data(withJSONObject: page)
    }

    /// Whether an account may open the file itself, not only what a share link of it shows:
    /// `has-file-libraries`, the lightest call that checks read access. `token` is the
    /// session of an account that isn't the active one (the shared cookie storage holds
    /// only the active one's).
    func canRead(fileID: String, token: String? = nil) async -> Bool {
        var request = URLRequest(url: commandURL("has-file-libraries"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.httpShouldHandleCookies = false
            request.setValue("\(SessionStore.cookieName)=\(token)", forHTTPHeaderField: "Cookie")
        }
        guard let body = try? JSONSerialization.data(withJSONObject: ["file-id": fileID]) else { return false }
        request.httpBody = body
        guard let (_, response) = try? await transportData(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        return (200..<300).contains(status)
    }

    /// The public viewer URL for a share link — the same URL the web app's share dialog
    /// copies. `pageID` may be nil; the viewer then falls back to the file's first page.
    func shareURL(fileID: String, pageID: String?, shareID: String) -> URL? {
        var query = "file-id=\(fileID)"
        if let pageID { query += "&page-id=\(pageID)" }
        query += "&section=interactions&index=0&share-id=\(shareID)"
        return URL(string: "\(baseURL.absoluteString)/#/view?\(query)")
    }
}

extension URLSession {
    /// For what a share link opens: its own cookie storage, empty, so no account's session
    /// goes along (``PenpotClient/sharedFile(server:fileID:shareID:)``).
    static let shareLink = URLSession(configuration: .ephemeral)
}
