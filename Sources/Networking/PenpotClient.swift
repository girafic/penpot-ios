import Foundation

/// Thin client over Penpot's RPC HTTP API (`{server}/api/rpc/command/<command>`).
///
/// Query commands are issued as GET (params in the query string), mutation commands as
/// POST with a JSON body. Authentication relies on the `auth-token` session cookie that
/// Penpot sets on `login-with-password`; `URLSession`'s shared cookie storage carries it
/// automatically on subsequent requests.
final class PenpotClient: Sendable {
    let baseURL: URL
    private let session: URLSession
    /// A share link's file (``SharedFile``): the pages and the team's fonts come from it,
    /// since Penpot serves a share link's `get-page` and `get-font-variants` only to a
    /// session. Nil for an account's client.
    let shared: SharedFile?
    /// Files kept offline, whose pages answer without the server (``pageJSON(fileID:pageID:revision:)``).
    let offline: OfflineStore

    init(baseURL: URL, session: URLSession = .shared, shared: SharedFile? = nil, offline: OfflineStore = .shared) {
        self.baseURL = baseURL
        self.session = session
        self.shared = shared
        self.offline = offline
    }

    func commandURL(_ command: String) -> URL {
        baseURL.appendingPathComponent("api/rpc/command/\(command)")
    }

    // MARK: - Generic transport

    /// GET query command. `params` keys are sent verbatim (Penpot uses kebab-case, e.g. `file-id`).
    func query<T: Decodable>(_ command: String, params: [String: String] = [:], as type: T.Type) async throws -> T {
        try await send(queryRequest(command, params: params), as: type)
    }

    func queryRequest(_ command: String, params: [String: String]) throws -> URLRequest {
        guard var components = URLComponents(url: commandURL(command), resolvingAgainstBaseURL: false) else {
            throw PenpotError.invalidURL
        }
        if !params.isEmpty {
            components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw PenpotError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// POST mutation command with a JSON body. `params` keys are kebab-case (e.g. `thread-id`).
    @discardableResult
    func mutation<T: Decodable>(_ command: String, params: [String: Any] = [:], as type: T.Type) async throws -> T {
        var request = URLRequest(url: commandURL(command))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: params)
        return try await send(request, as: type)
    }

    func send<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let (data, response) = try await transportData(for: request)
        return try Self.decode(T.self, data: data, response: response)
    }

    /// ``send(_:as:)``'s decoding: a 2xx body decodes, anything else is a ``PenpotError``.
    private static func decode<T: Decodable>(_ type: T.Type, data: Data, response: URLResponse) throws -> T {
        // Some mutations (e.g. mark-as-read) return an empty body on success.
        let body = try checkedBody(data, response: response)
        do {
            return try JSONDecoder.penpot.decode(T.self, from: body.isEmpty ? Data("null".utf8) : body)
        } catch {
            throw PenpotError.decoding(error)
        }
    }

    /// The RPC status handling: the body of a 2xx, anything else mapped to a ``PenpotError``.
    private static func checkedBody(_ data: Data, response: URLResponse) throws -> Data {
        guard let http = response as? HTTPURLResponse else { throw PenpotError.invalidResponse }
        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            throw PenpotError.unauthorized
        case 403:
            // A Penpot :restriction error (e.g. registration-disabled) is a real answer
            // carrying a JSON body with a `code` — surface it. Only body-less/HTML 403s
            // are the Cloudflare bot challenge; callers must not treat THOSE as
            // "session invalid" and log the user out.
            let body = String(data: data, encoding: .utf8)
            if PenpotError.errorCode(inBody: body) != nil {
                throw PenpotError.server(status: 403, body: body)
            }
            throw PenpotError.forbidden
        default:
            throw PenpotError.server(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }
    }

    /// POST mutation whose response is a server-sent-events stream (commands declared
    /// `::sse/stream? true`, e.g. `restore-deleted-team-files`). Event payloads are
    /// transit-encoded, so they aren't decoded — the call succeeds when the stream ends
    /// with an `end` event and throws if the server emitted an `error` event instead.
    func sseMutation(_ command: String, params: [String: Any]) async throws {
        var request = URLRequest(url: commandURL(command))
        request.httpMethod = "POST"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: params)

        let (data, response) = try await transportData(for: request)
        guard let http = response as? HTTPURLResponse else { throw PenpotError.invalidResponse }
        switch http.statusCode {
        case 200..<300: break
        case 401: throw PenpotError.unauthorized
        case 403: throw PenpotError.forbidden
        default: throw PenpotError.server(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }

        let body = String(data: data, encoding: .utf8) ?? ""
        let events = body.split(separator: "\n")
            .filter { $0.hasPrefix("event:") }
            .map { $0.dropFirst("event:".count).trimmingCharacters(in: .whitespaces) }
        guard events.contains("end"), !events.contains("error") else {
            throw PenpotError.server(status: http.statusCode, body: body)
        }
    }

    /// Runs an SSE command and returns the data payload of its terminal `end` event.
    ///
    /// Like ``sseMutation`` but keeps the value the stream carries: `export-binfile` reports
    /// progress and ends with an `end` event whose payload is the URL of the generated file.
    /// Penpot transit-encodes payloads, so the raw `data:` string is returned as-is for the
    /// caller to parse.
    private func sseResult(_ command: String, params: [String: Any]) async throws -> String {
        var request = URLRequest(url: commandURL(command))
        request.httpMethod = "POST"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: params)

        let (data, response) = try await transportData(for: request)
        guard let http = response as? HTTPURLResponse else { throw PenpotError.invalidResponse }
        switch http.statusCode {
        case 200..<300: break
        case 401: throw PenpotError.unauthorized
        case 403: throw PenpotError.forbidden
        default: throw PenpotError.server(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }

        let body = String(data: data, encoding: .utf8) ?? ""
        guard let payload = Self.sseEndPayload(from: body) else {
            throw PenpotError.server(status: http.statusCode, body: body)
        }
        return payload
    }

    /// Pulls the `data:` payload of the terminating `end` event out of a buffered SSE body,
    /// or `nil` if the stream carried an `error` event or never reached `end`.
    static func sseEndPayload(from body: String) -> String? {
        var currentEvent: String?
        var currentData: [String] = []
        var endPayload: String?
        var sawError = false
        func commit() {
            if currentEvent == "error" { sawError = true }
            if currentEvent == "end", !currentData.isEmpty { endPayload = currentData.joined(separator: "\n") }
            currentEvent = nil
            currentData = []
        }
        for raw in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if line.isEmpty { commit(); continue }
            if line.hasPrefix("event:") {
                currentEvent = line.dropFirst("event:".count).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                currentData.append(String(line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)))
            }
        }
        commit()
        return sawError ? nil : endPayload
    }

    // MARK: - File export

    /// What an export does with the file's linked libraries — `export-binfile`'s `type`
    /// (Penpot ≥ 2.19), in the order Penpot's own download dialog lists them.
    enum BinfileExportType: String, CaseIterable, Identifiable {
        case includeLibraries = "include-libraries"
        case mergeLibraries = "merge-libraries"
        case detachLibraries = "detach-libraries"
        /// Keeps library references to re-link on import; only offered where the server
        /// advertises `export-link-later`.
        case linkLater = "link-later"

        var id: String { rawValue }
    }

    /// Exports a file as a native Penpot binary (`.penpot`) and returns the archive bytes.
    ///
    /// `export-binfile` is an SSE command: the server builds the archive, stores it briefly
    /// (~60 min) under `/assets/by-id/<id>`, and streams that URL back as the `end` payload —
    /// which this then follows to download the bytes. The `version` param was removed in
    /// Penpot 2.12, so it is deliberately not sent.
    ///
    /// 2.19 replaced the `include-libraries` / `embed-assets` flags with `type`. Older
    /// servers still require the flags and ignore `type`, so both are sent (`link-later`
    /// has no legacy form and falls back to detaching there).
    func exportBinfile(fileID: String, type: BinfileExportType) async throws -> Data {
        let payload = try await sseResult("export-binfile", params: [
            "file-id": fileID,
            "type": type.rawValue,
            "include-libraries": type == .includeLibraries,
            "embed-assets": type == .mergeLibraries,
        ])
        guard let url = Self.assetURL(fromSSEPayload: payload, baseURL: baseURL) else {
            throw PenpotError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let (data, response) = try await transportData(for: request)
        guard let http = response as? HTTPURLResponse else { throw PenpotError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw PenpotError.unauthorized
        case 403: throw PenpotError.forbidden
        default: throw PenpotError.server(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }
    }

    /// Recovers the download URL from an `export-binfile` SSE payload. The payload is normally
    /// an absolute URL, but Penpot transit-encodes it (e.g. `["~#'","https://…"]`), so we scan
    /// for the URL rather than decode transit. Falls back to resolving a relative
    /// `/assets/by-id/…` path against the server base URL.
    static func assetURL(fromSSEPayload raw: String, baseURL: URL) -> URL? {
        if let match = raw.range(of: #"https?://[^\s"'\]\\]+"#, options: .regularExpression) {
            return URL(string: String(raw[match]))
        }
        if let match = raw.range(of: #"/assets/by-id/[^\s"'\]\\]+"#, options: .regularExpression) {
            return URL(string: String(raw[match]), relativeTo: baseURL)?.absoluteURL
        }
        return nil
    }

    /// Performs the request, retrying once on a transient transport failure.
    ///
    /// Penpot is served over HTTP/2 behind Cloudflare. An idle connection pooled by
    /// `URLSession` can be closed by the edge and then reused before the client notices,
    /// surfacing as `NSURLErrorNetworkConnectionLost` (-1005). In that race the request
    /// bytes never reached the server, so an immediate retry on a fresh connection
    /// recovers transparently. A brief timeout is treated the same way.
    ///
    /// `x-client` identification sent on every request. The 2.17 backend can be
    /// configured (client-header-check flag) to 403 RPC calls without it; the web
    /// client always sends one.
    static let clientHeader: String = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        return "penpot-ios/\(version)"
    }()

    private static func identified(_ request: URLRequest) -> URLRequest {
        var request = request
        request.setValue(clientHeader, forHTTPHeaderField: "x-client")
        return request
    }

    /// Internal (not private): extensions in other files — the exporter endpoint in
    /// `PenpotClient+Export` — build non-RPC requests on top of it.
    func transportData(for request: URLRequest) async throws -> (Data, URLResponse) {
        #if DEBUG
        if NetworkStatus.simulatesOffline { throw URLError(.notConnectedToInternet) }
        #endif
        let request = Self.identified(request)
        do {
            return try await session.data(for: request)
        } catch let error as URLError where Self.isRetriableTransportError(error) {
            return try await session.data(for: request)
        }
    }

    /// Like ``transportData(for:)``, the body written to a file instead of held in memory
    /// (a design system's version runs to hundreds of MB). The caller owns the file; an
    /// answer outside 2xx is read back and mapped like ``rawQuery(_:params:)``'s.
    func transportDownload(for request: URLRequest, to destination: URL) async throws {
        #if DEBUG
        if NetworkStatus.simulatesOffline { throw URLError(.notConnectedToInternet) }
        #endif
        let request = Self.identified(request)
        let (location, response): (URL, URLResponse)
        do {
            (location, response) = try await session.download(for: request)
        } catch let error as URLError where Self.isRetriableTransportError(error) {
            (location, response) = try await session.download(for: request)
        }
        defer { try? FileManager.default.removeItem(at: location) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            _ = try Self.checkedBody((try? Data(contentsOf: location)) ?? Data(), response: response)
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: location, to: destination)
    }

    /// Like ``transportData(for:)`` but without the transient-failure retry — for
    /// non-idempotent uploads (binfile import) where a retry after a timeout or dropped
    /// connection could duplicate server-side work. (Chunk uploads do retry: Penpot
    /// ≥ 2.18 rejects a resent chunk, see ``uploadChunk(sessionID:index:data:)``.)
    func transportDataNoRetry(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: Self.identified(request))
    }

    private static func isRetriableTransportError(_ error: URLError) -> Bool {
        switch error.code {
        case .networkConnectionLost, .timedOut:
            return true
        default:
            return false
        }
    }

    // MARK: - Auth

    @discardableResult
    func login(email: String, password: String) async throws -> Profile {
        try await mutation("login-with-password",
                           params: ["email": email, "password": password],
                           as: Profile.self)
    }

    func profile() async throws -> Profile {
        try await query("get-profile", as: Profile.self)
    }

    /// Provisions a throwaway demo account and returns its credentials. Requires no auth;
    /// the caller logs in with the returned email/password. Only succeeds when the server
    /// has the `demo-users` flag enabled, otherwise the server rejects the command.
    @discardableResult
    func createDemoProfile() async throws -> DemoProfile {
        try await mutation("create-demo-profile", as: DemoProfile.self)
    }

    func logout() async {
        _ = try? await mutation("logout", as: EmptyResponse.self)
    }

    /// Ends the session `token` belongs to on the server. The cookie goes in by hand: the
    /// account may not be the active one, and the shared storage may no longer hold it
    /// (the app drops it as soon as it signs out).
    func logout(token: String) async {
        var request = URLRequest(url: commandURL("logout"))
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("\(SessionStore.cookieName)=\(token)", forHTTPHeaderField: "Cookie")
        request.httpBody = Data("{}".utf8)
        _ = try? await transportDataNoRetry(for: request)
    }

    // MARK: - Teams / projects / files

    func teams() async throws -> [Team] {
        try await query("get-teams", as: [Team].self)
    }

    func teamMembers(teamID: String) async throws -> [TeamMember] {
        try await query("get-team-members", params: ["team-id": teamID], as: [TeamMember].self)
    }

    func projects(teamID: String) async throws -> [Project] {
        try await query("get-projects", params: ["team-id": teamID], as: [Project].self)
    }

    func projectFiles(projectID: String) async throws -> [FileListItem] {
        try await query("get-project-files", params: ["project-id": projectID], as: [FileListItem].self)
    }

    enum FileOutlineResult {
        /// The cached outline whose ETag was sent is still current.
        case notModified
        case loaded(FileOutline, etag: String?)
    }

    /// The file's pages and root boards, from `get-file` with every `pagesIndex` pointer
    /// resolved (fragments fetched and stitched back in, mirroring the web client's
    /// `resolve-file`).
    ///
    /// `get-file` assembles and sends the whole file: tens of MB and up to a minute for a
    /// design system, of which the grid needs a few KB. Pass the ETag of a cached outline:
    /// when the file is unchanged (same revn, vern and permissions) the server answers 304
    /// in milliseconds without assembling anything.
    ///
    /// Deliberately sends NO `features` param: the backend then realizes pointer-map AND
    /// objects-map data server-side (guaranteed on Penpot 2.0 → develop). Do NOT add a
    /// `features` array copied from the web client: declaring "fdata/pointer-map" is
    /// exactly what makes pagesIndex arrive as pointers, and the server rejects a client
    /// that doesn't declare every team feature. The pointer handling here is defense in
    /// depth, not the normal path.
    func fileOutline(id: String, ifNoneMatch etag: String? = nil) async throws -> FileOutlineResult {
        var request = try queryRequest("get-file", params: ["id": id])
        // The conditional request is ours: keep URLCache from answering or rewriting it.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }

        let started = Date()
        let (data, response) = try await transportData(for: request)
        let http = response as? HTTPURLResponse
        if http?.statusCode == 304 { return .notModified }

        var file = try Self.decode(PenpotFile.self, data: data, response: response)
        NSLog("PenpotClient — get-file %@: %.1f MB in %.1f s", id,
              Double(data.count) / 1_000_000, Date().timeIntervalSince(started))
        let pointers = file.unresolvedPointerPages
        if !pointers.isEmpty {
            file = file.resolvingPointerPages(await resolvePages(fileID: file.id, pointers: pointers))
        }
        return .loaded(file.outline, etag: http?.value(forHTTPHeaderField: "ETag"))
    }

    /// One page's raw `get-page` JSON (objects fully resolved), for the on-device renderer,
    /// which reads far more of each shape than the app's models decode.
    ///
    /// A file kept offline (``OfflineStore``) answers from its copy when that is at
    /// `revision`, the file's revision the caller shows, or when the server can't be
    /// reached.
    func pageJSON(fileID: String, pageID: String, revision: Int? = nil) async throws -> Data {
        if let shared {
            guard let json = shared.pageJSON[pageID] else { throw PenpotError.server(status: 404, body: nil) }
            return json
        }
        let store = offline
        if let revision, let kept = store.page(server: baseURL, fileID: fileID, pageID: pageID, revision: revision) {
            return kept
        }
        if !NetworkStatus.shared.isOnline,
           let kept = store.page(server: baseURL, fileID: fileID, pageID: pageID, revision: nil) {
            return kept
        }
        do {
            return try await rawQuery("get-page", params: ["file-id": fileID, "page-id": pageID])
        } catch where NetworkStatus.isConnectivityError(error) {
            guard let kept = store.page(server: baseURL, fileID: fileID, pageID: pageID, revision: nil) else { throw error }
            return kept
        }
    }

    /// A query command's body as it came (2xx), for JSON the app's models don't decode.
    func rawQuery(_ command: String, params: [String: String]) async throws -> Data {
        let (data, response) = try await transportData(for: queryRequest(command, params: params))
        return try Self.checkedBody(data, response: response)
    }

    /// The file's first page alone (`get-page` without a page id): a fraction of a second
    /// where `get-file` takes many, so the grid can show something while the whole file
    /// loads.
    func firstPage(fileID: String) async throws -> PenpotPageSummary {
        let page = try await query("get-page", params: ["file-id": fileID], as: PenpotPage.self)
        guard let id = page.id else { throw PenpotError.invalidResponse }
        return PenpotPageSummary(id: id, page: page)
    }

    /// One file-data fragment (`get-file-fragment`; effectively immutable server-side —
    /// a modified pointer gets a new fragment id).
    func fileFragment(fileID: String, fragmentID: String) async throws -> PenpotPage {
        let fragment = try await query("get-file-fragment",
                                       params: ["file-id": fileID, "fragment-id": fragmentID],
                                       as: FileFragment.self)
        guard let page = fragment.page else { throw PenpotError.invalidResponse }
        return page
    }

    /// A single fully-resolved page (`get-page`) — the server dereferences pointers and
    /// objects-maps unconditionally here, so this is the fallback of last resort. A file
    /// kept offline answers as in ``pageJSON(fileID:pageID:revision:)``.
    func page(fileID: String, pageID: String, revision: Int? = nil) async throws -> PenpotPage {
        if shared == nil, !offline.contains(server: baseURL, fileID: fileID) {
            return try await query("get-page",
                                   params: ["file-id": fileID, "page-id": pageID],
                                   as: PenpotPage.self)
        }
        let json = try await pageJSON(fileID: fileID, pageID: pageID, revision: revision)
        do {
            return try JSONDecoder.penpot.decode(PenpotPage.self, from: json)
        } catch {
            throw PenpotError.decoding(error)
        }
    }

    /// Parallel fragment fetches with per-page failure tolerance: fragment → `get-page`
    /// → drop that page. One bad fragment must not blank the whole file.
    private func resolvePages(fileID: String, pointers: [String: String]) async -> [String: PenpotPage] {
        await withTaskGroup(of: (String, PenpotPage?).self) { group in
            for (pageID, fragmentID) in pointers {
                group.addTask {
                    if let page = try? await self.fileFragment(fileID: fileID, fragmentID: fragmentID) {
                        return (pageID, page)
                    }
                    return (pageID, try? await self.page(fileID: fileID, pageID: pageID))
                }
            }
            var resolved: [String: PenpotPage] = [:]
            for await (pageID, page) in group {
                if let page { resolved[pageID] = page }
            }
            return resolved
        }
    }

    /// Returns a map of board (frame) id → thumbnail media id.
    func objectThumbnails(fileID: String) async throws -> [String: String] {
        let raw = try await query("get-file-object-thumbnails", params: ["file-id": fileID], as: [String: String].self)
        return Self.frameThumbnails(from: raw)
    }

    /// Penpot keys object thumbnails by a composite `"<file-id>/<page-id>/<frame-id>/frame"`.
    /// Re-key by the bare frame id (unique within a file) so callers can look up by board id.
    /// Tolerates an older bare-frame-id format too.
    /// Every object thumbnail of the file by Penpot's key, `<file>/<page>/<id>/<tag>`.
    func objectThumbnailKeys(fileID: String) async throws -> [String: String] {
        try await query("get-file-object-thumbnails", params: ["file-id": fileID], as: [String: String].self)
    }

    /// Component thumbnails (tag `component`) by the id of the component's main copy.
    static func componentThumbnails(from raw: [String: String]) -> [String: String] {
        var byShape: [String: String] = [:]
        for (key, mediaID) in raw {
            let parts = key.split(separator: "/")
            if parts.count >= 2, parts.last == "component" {
                byShape[String(parts[parts.count - 2])] = mediaID
            }
        }
        return byShape
    }

    static func frameThumbnails(from raw: [String: String]) -> [String: String] {
        var byFrame: [String: String] = [:]
        for (key, mediaID) in raw {
            let parts = key.split(separator: "/")
            if parts.count == 1 {
                byFrame[key] = mediaID
            } else if parts.last == "frame", parts.count >= 2 {
                byFrame[String(parts[parts.count - 2])] = mediaID
            }
        }
        return byFrame
    }

    // MARK: - Comments

    func commentThreads(fileID: String) async throws -> [CommentThread] {
        try await query("get-comment-threads", params: ["file-id": fileID], as: [CommentThread].self)
    }

    func comments(threadID: String) async throws -> [Comment] {
        try await query("get-comments", params: ["thread-id": threadID], as: [Comment].self)
    }

    /// Threads in `team` that have comments the current user hasn't read yet.
    ///
    /// This is the only team-wide thread query Penpot offers. `get-comment-threads` documents a
    /// `team-id` param but its implementation ignores it and requires a `file-id`.
    func unreadCommentThreads(teamID: String) async throws -> [CommentThread] {
        try await query("get-unread-comment-threads", params: ["team-id": teamID], as: [CommentThread].self)
    }

    /// Unread threads across every team, newest first.
    ///
    /// One team failing is tolerated — its threads are simply missing — but if every team
    /// fails the error is rethrown, so callers don't render "nothing unread" for a network
    /// outage or an expired session.
    func unreadCommentThreads(teams: [Team]) async throws -> [CommentThread] {
        guard !teams.isEmpty else { return [] }
        return try await withThrowingTaskGroup(of: [CommentThread].self) { group in
            for team in teams {
                group.addTask { try await self.unreadCommentThreads(teamID: team.id) }
            }
            var all: [CommentThread] = []
            var failures = 0
            var lastError: Error?
            while true {
                do {
                    guard let threads = try await group.next() else { break }
                    all.append(contentsOf: threads)
                } catch {
                    failures += 1
                    lastError = error
                }
            }
            if let lastError, failures == teams.count { throw lastError }
            return all.sorted {
                PenpotDate.sortKey($0.modifiedAt ?? $0.createdAt) > PenpotDate.sortKey($1.modifiedAt ?? $1.createdAt)
            }
        }
    }

    /// Marks every given thread as read in one round trip.
    func markThreadsRead(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        _ = try await mutation("mark-all-threads-as-read", params: ["threads": ids], as: EmptyResponse.self)
    }

    func commentProfiles(fileID: String) async throws -> [String: Profile] {
        try await query("get-profiles-for-file-comments",
                        params: ["file-id": fileID],
                        as: ProfilesResponse.self).byID
    }

    @discardableResult
    func createCommentThread(fileID: String, pageID: String, frameID: String,
                             position: Point, content: String) async throws -> CommentThread {
        try await commentMutation("create-comment-thread", params: [
            "file-id": fileID,
            "page-id": pageID,
            "frame-id": frameID,
            "position": ["x": position.x, "y": position.y],
            "content": content,
        ], content: content, as: CommentThread.self)
    }

    @discardableResult
    func createComment(threadID: String, content: String) async throws -> Comment {
        try await commentMutation("create-comment",
                                  params: ["thread-id": threadID, "content": content],
                                  content: content,
                                  as: Comment.self)
    }

    /// Runs a comment mutation, adding the `mentions` param (profile ids parsed from the
    /// content's `@[Name](id)` markup — the web client derives it the same way) so the
    /// server notifies the mentioned users. Servers older than 2.7 reject the unknown key,
    /// so a 400 with mentions attached is retried once without it: the markup still
    /// round-trips, only the notification is lost.
    private func commentMutation<T: Decodable>(_ command: String, params: [String: Any],
                                               content: String, as type: T.Type) async throws -> T {
        let mentions = CommentMention.extractIDs(from: content)
        guard !mentions.isEmpty else {
            return try await mutation(command, params: params, as: type)
        }
        var withMentions = params
        withMentions["mentions"] = mentions
        do {
            return try await mutation(command, params: withMentions, as: type)
        } catch PenpotError.server(let status, _) where status == 400 {
            return try await mutation(command, params: params, as: type)
        }
    }

    /// Moves a comment thread's pin to a new canvas position.
    func updateThreadPosition(id: String, frameID: String, position: Point) async throws {
        _ = try await mutation("update-comment-thread-position", params: [
            "id": id,
            "frame-id": frameID,
            "position": ["x": position.x, "y": position.y],
        ], as: EmptyResponse.self)
    }

    func setThreadResolved(id: String, isResolved: Bool) async throws {
        _ = try await mutation("update-comment-thread",
                               params: ["id": id, "is-resolved": isResolved],
                               as: EmptyResponse.self)
    }

    func markThreadRead(id: String) async throws {
        _ = try await mutation("update-comment-thread-status",
                               params: ["id": id],
                               as: EmptyResponse.self)
    }

    /// Edits the text of an existing comment. Mentions are re-derived from the new content,
    /// matching the web client's update behavior.
    func updateComment(id: String, content: String) async throws {
        _ = try await commentMutation("update-comment",
                                      params: ["id": id, "content": content],
                                      content: content,
                                      as: EmptyResponse.self)
    }

    /// Deletes a single comment. Deleting a thread's first comment removes the whole thread.
    func deleteComment(id: String) async throws {
        _ = try await mutation("delete-comment", params: ["id": id], as: EmptyResponse.self)
    }

    /// Deletes an entire comment thread and all of its comments.
    func deleteCommentThread(id: String) async throws {
        _ = try await mutation("delete-comment-thread", params: ["id": id], as: EmptyResponse.self)
    }
}

/// Used for commands whose response body we don't care about.
struct EmptyResponse: Decodable {
    init() {}
    init(from decoder: Decoder) throws {}
}
