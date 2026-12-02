import Foundation
import Observation

/// "Available Offline": files saved whole on the device (``OfflineStore``), so that the
/// grid, the page canvas, a board with Inspect, the player, the search and the assets
/// open without a connection. Comments, versions, sharing and export still need the
/// server.
///
/// Saving a file loads its outline and every page, and has everything those screens show
/// drawn on the device (or taken from the cache): each board as a PDF and a preview, the
/// canvas' islands, the boards and fixed layers the player shows, the assets' pictures.
/// One file at a time, two drawings at once, beside whatever is on screen: the renderer
/// serves the newest request first, so the screens' own boards don't wait long.
///
/// A kept file is brought up to date where the app is online anyway, when the dashboard
/// loads and when the file is opened; an unchanged one costs a 304. Copies belong to
/// accounts: the user's own Log Out removes theirs (``forget(accountID:)``).
@MainActor @Observable
final class OfflineFiles {
    static let shared = OfflineFiles()

    struct Progress: Equatable {
        var done = 0
        /// 0 while the file and its pages load.
        var total = 0
    }

    /// Where a file stands for an account.
    enum State: Equatable {
        case notKept
        /// Being saved, or waiting to be.
        case saving(Progress?)
        case saved(OfflineStore.Manifest)
        /// The last save stopped (no connection, a server error); what it kept stays.
        case failed(String)
    }

    /// What is kept, by ``key(server:fileID:)``.
    private(set) var manifests: [String: OfflineStore.Manifest] = [:]
    private var progress: [String: Progress] = [:]
    private var failures: [String: String] = [:]

    private struct Job {
        let key: String
        let file: FileListItem
        let client: PenpotClient
        let profileID: String
    }

    private var queue: [Job] = []
    private var current: (key: String, task: Task<Void, Never>)?
    private let store: OfflineStore

    init(store: OfflineStore = .shared) {
        self.store = store
        for manifest in store.manifests() {
            manifests[Self.key(server: manifest.server, fileID: manifest.file.id)] = manifest
        }
    }

    static func key(server: URL, fileID: String) -> String { "\(server.absoluteString)|\(fileID)" }

    // MARK: Reading

    func state(of fileID: String, server: URL, accountID: String?) -> State {
        let key = Self.key(server: server, fileID: fileID)
        guard let accountID, let manifest = manifests[key], manifest.accounts.contains(accountID) else {
            return .notKept
        }
        if let progress = progress[key] { return .saving(progress) }
        if queue.contains(where: { $0.key == key }) { return .saving(nil) }
        if let failure = failures[key] { return .failed(failure) }
        return manifest.complete ? .saved(manifest) : .saving(nil)
    }

    func isKept(_ fileID: String, server: URL, accountID: String?) -> Bool {
        state(of: fileID, server: server, accountID: accountID) != .notKept
    }

    /// The account's files kept on its server, by name.
    func files(accountID: String?, server: URL?) -> [OfflineStore.Manifest] {
        guard let accountID, let server else { return [] }
        return manifests.values
            .filter { $0.server == server && $0.accounts.contains(accountID) }
            .sorted { $0.file.name.localizedStandardCompare($1.file.name) == .orderedAscending }
    }

    // MARK: Keeping

    /// Saves the file for the account, or brings its copy up to date.
    func keep(_ file: FileListItem, client: PenpotClient, accountID: String, profileID: String?) {
        let server = client.baseURL
        let key = Self.key(server: server, fileID: file.id)
        var manifest = manifests[key] ?? OfflineStore.Manifest(file: file, server: server, accounts: [])
        if !manifest.accounts.contains(accountID) { manifest.accounts.append(accountID) }
        // A link opens a file without its team; the dashboard knows it.
        if file.teamId != nil || manifest.file.teamId == nil { manifest.file = file }
        manifests[key] = manifest
        store.write(manifest)
        failures[key] = nil
        enqueue(Job(key: key, file: manifest.file, client: client,
                    profileID: profileID ?? UUID().uuidString.lowercased()))
    }

    /// Lets go of the account's copy; the files go when no account keeps them.
    func release(_ fileID: String, server: URL, accountID: String) {
        let key = Self.key(server: server, fileID: fileID)
        guard var manifest = manifests[key] else { return }
        manifest.accounts.removeAll { $0 == accountID }
        guard manifest.accounts.isEmpty else {
            manifests[key] = manifest
            store.write(manifest)
            return
        }
        manifests[key] = nil
        failures[key] = nil
        queue.removeAll { $0.key == key }
        let store = store
        if let current, current.key == key {
            current.task.cancel()
            // Only once the save has stopped writing.
            Task { await current.task.value; store.remove(server: server, fileID: fileID) }
        } else {
            store.remove(server: server, fileID: fileID)
        }
    }

    /// Brings the account's copies on the client's server up to date, those not complete
    /// first finished.
    func refresh(client: PenpotClient, accountID: String?, profileID: String?) {
        guard NetworkStatus.shared.isOnline else { return }
        for manifest in files(accountID: accountID, server: client.baseURL) {
            refresh(manifest.file.id, client: client, accountID: accountID, profileID: profileID)
        }
    }

    /// Brings one file's copy up to date, if the account keeps it.
    func refresh(_ fileID: String, client: PenpotClient, accountID: String?, profileID: String?) {
        let key = Self.key(server: client.baseURL, fileID: fileID)
        guard NetworkStatus.shared.isOnline, let accountID, let manifest = manifests[key],
              manifest.accounts.contains(accountID) else { return }
        enqueue(Job(key: key, file: manifest.file, client: client,
                    profileID: profileID ?? UUID().uuidString.lowercased()))
    }

    /// The user's own Log Out: nothing of the account stays (`docs/privacy.md`).
    func forget(accountID: String) {
        for manifest in manifests.values where manifest.accounts.contains(accountID) {
            release(manifest.file.id, server: manifest.server, accountID: accountID)
        }
    }

    // MARK: Saving

    private func enqueue(_ job: Job) {
        guard current?.key != job.key, !queue.contains(where: { $0.key == job.key }) else { return }
        queue.append(job)
        runNext()
    }

    private func runNext() {
        guard current == nil, !queue.isEmpty else { return }
        let job = queue.removeFirst()
        let task = Task { await self.save(job) }
        current = (job.key, task)
        Task {
            await task.value
            self.current = nil
            self.runNext()
        }
    }

    private func save(_ job: Job) async {
        progress[job.key] = Progress()
        defer { progress[job.key] = nil }
        do {
            try await save(job.file, client: job.client, profileID: job.profileID, key: job.key)
            failures[job.key] = nil
        } catch {
            guard !Task.isCancelled, manifests[job.key] != nil else { return }
            NSLog("OfflineFiles — %@ not saved: %@", job.file.name, String(describing: error))
            failures[job.key] = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func save(_ file: FileListItem, client: PenpotClient, profileID: String, key: String) async throws {
        let server = client.baseURL
        let store = store

        // The outline: unchanged since the last save costs a 304. The file screen may
        // have loaded a newer one just now; that one is asked about then.
        let kept = store.outline(server: server, fileID: file.id)
        let base = [FileOutlineCache.shared.entry(server: server, fileID: file.id), kept]
            .compactMap { $0 }
            .filter { $0.outline.assets != nil && !$0.etag.isEmpty }
            .max { ($0.outline.revision ?? -1) < ($1.outline.revision ?? -1) }
        let outline: FileOutline
        let etag: String
        switch try await client.fileOutline(id: file.id, ifNoneMatch: base?.etag) {
        case .notModified:
            guard let base else { throw PenpotError.invalidResponse }
            if let manifest = manifests[key], manifest.complete, manifest.revision == base.outline.revision,
               manifest.renderVersion == BoardPreviewRenderer.Key.renderVersion {
                return
            }
            (outline, etag) = (base.outline, base.etag)
            if let index = FileOutlineCache.shared.search(server: server, fileID: file.id),
               index.revision == outline.revision {
                store.store(search: index, server: server, fileID: file.id)
            }
        case .loaded(let loaded, let newTag):
            (outline, etag) = (loaded, newTag ?? "")
            if let newTag {
                FileOutlineCache.shared.store(.init(etag: newTag, outline: loaded), server: server, fileID: file.id)
            }
            if let index = loaded.search {
                store.store(search: index, server: server, fileID: file.id)
                FileOutlineCache.shared.store(search: index, server: server, fileID: file.id)
            }
        }
        try Task.checkCancellation()
        let revision = outline.revision ?? 0
        // Without its team, text in the team's fonts would be drawn, and cached, in another.
        var file = file
        if file.teamId == nil || file.name.isEmpty {
            let projectID = file.projectId ?? outline.projectID
            var teamID = file.teamId
            if teamID == nil, let projectID { teamID = try? await client.project(id: projectID).teamId }
            file = FileListItem(id: file.id, name: file.name.isEmpty ? outline.name ?? "" : file.name,
                                projectId: projectID, teamId: teamID, modifiedAt: file.modifiedAt,
                                isShared: file.isShared, thumbnailId: file.thumbnailId)
        }

        // Every page, as the renderer and the player read it.
        for summary in outline.pages {
            try Task.checkCancellation()
            let json = try await client.pageJSON(fileID: file.id, pageID: summary.id, revision: revision)
            store.store(pageJSON: json, server: server, fileID: file.id, pageID: summary.id, revision: revision)
        }
        try Task.checkCancellation()
        store.store(outline: .init(etag: etag, outline: outline), server: server, fileID: file.id)
        guard var manifest = manifests[key] else { throw CancellationError() }
        manifest.file = file
        manifest.revision = revision
        manifest.complete = false
        manifests[key] = manifest
        store.write(manifest)

        // What the screens draw.
        let renders = BoardRenders(client: client, fileID: file.id, revision: revision,
                                   profileID: profileID, teamID: file.teamId)
        let work = await drawings(of: outline, renders: renders)
        progress[key] = Progress(done: 0, total: work.count)
        var done = 0
        var missing = 0
        try await withThrowingTaskGroup(of: Bool.self) { group in
            var next = work.makeIterator()
            func add() {
                guard let item = next.next() else { return }
                group.addTask { @MainActor in
                    let drawn = await item.draw(renders)
                    // From the cache into the copy, as it comes.
                    for renderKey in item.keys(renders) {
                        guard let data = await BoardPreviewRenderer.shared.cachedData(for: renderKey) else { continue }
                        await Task.detached(priority: .utility) { store.store(render: data, for: renderKey) }.value
                    }
                    return drawn
                }
            }
            add(); add()
            while let drawn = try await group.next() {
                try Task.checkCancellation()
                // Without a connection nothing more can be drawn: the save stops, and the
                // next one goes on from what is in.
                guard NetworkStatus.shared.isOnline else { throw URLError(.notConnectedToInternet) }
                done += 1
                if !drawn { missing += 1 }
                progress[key] = Progress(done: done, total: work.count)
                add()
            }
        }
        try Task.checkCancellation()
        store.keepOnly(revision: revision, pageIDs: Set(outline.pages.map(\.id)), server: server, fileID: file.id)
        guard var finished = manifests[key] else { throw CancellationError() }
        finished.complete = true
        finished.renderVersion = BoardPreviewRenderer.Key.renderVersion
        finished.savedAt = ISO8601DateFormatter().string(from: Date())
        finished.bytes = store.size(server: server, fileID: file.id)
        manifests[key] = finished
        store.write(finished)
        if missing > 0 {
            NSLog("OfflineFiles — %@: %d of %d drawings failed", file.name, missing, work.count)
        }
    }

    /// One thing a screen draws, and the cache keys it lands under.
    private enum Drawing {
        /// A board, island or layer as a PDF, and as a preview where it shows as one.
        case board(Board, preview: Bool)
        /// An asset's picture (``BoardRenders/picture(of:id:name:pixels:)``).
        case asset(@Sendable () -> PenpotSVG.Drawing, id: String, name: String, pixels: Double)

        func draw(_ renders: BoardRenders) async -> Bool {
            switch self {
            case let .board(board, preview):
                guard await renders.vector(of: board, exporterFallback: false) != nil else { return false }
                if preview { _ = await renders.preview(of: board) }
                return true
            case let .asset(drawing, id, name, pixels):
                return await renders.picture(of: drawing(), id: id, name: name, pixels: pixels) != nil
            }
        }

        func keys(_ renders: BoardRenders) -> [BoardPreviewRenderer.Key] {
            switch self {
            case let .board(board, preview):
                [renders.key(for: board, kind: .vector)] + (preview ? [renders.key(for: board, kind: .preview)] : [])
            case let .asset(_, id, _, _):
                [BoardPreviewRenderer.Key(server: renders.client.baseURL.absoluteString, fileID: renders.fileID,
                                          boardID: id, revision: renders.revision ?? 0, kind: .preview)]
            }
        }
    }

    /// Everything the file's screens draw: the grid's and the board detail's boards, the
    /// canvas' islands, the boards the player can reach (nested ones too) or, where shapes
    /// stay fixed when scrolling, their two layers, and the assets' pictures.
    private func drawings(of outline: FileOutline, renders: BoardRenders) async -> [Drawing] {
        var work: [Drawing] = []
        for summary in outline.pages {
            let roots = Set(summary.boards.map(\.id))
            work += summary.boards.map { .board($0, preview: true) }
            if let islands = await LocalBoardRenderer.shared.islands(onPage: summary.id, using: renders)?.islands {
                work += islands.map { island in
                    let box = island.bounds
                    return .board(Board(id: island.id, pageID: summary.id, name: "",
                                        selrect: Selrect(x: box.minX, y: box.minY, width: box.width, height: box.height)),
                                  preview: true)
                }
            }
            // One page at a time: a design system's pages together are hundreds of MB.
            guard let json = store.page(server: renders.client.baseURL, fileID: renders.fileID,
                                        pageID: summary.id, revision: renders.revision),
                  let page = try? JSONDecoder.penpot.decode(PenpotPage.self, from: json) else { continue }
            let model = PrototypeModel(pageID: summary.id, page: page)
            for id in Self.playable(model) {
                guard let board = model.board(id) else { continue }
                if !model.fixedShapes(onBoard: id).isEmpty {
                    for prefix in [PenpotSVG.Page.scrollLayerPrefix, PenpotSVG.Page.fixedLayerPrefix] {
                        work.append(.board(Board(id: prefix + id, pageID: board.pageID, name: board.name,
                                                 selrect: board.selrect), preview: false))
                    }
                } else if !roots.contains(id) {
                    work.append(.board(board, preview: false))
                }
            }
        }
        if let assets = outline.assets {
            let server = renders.client.baseURL
            work += assets.components.compactMap(\.mainInstance).map { .board($0, preview: true) }
            work += assets.media.map { media in
                .asset({ PenpotSVG.mediaDrawing(media, server: server) },
                       id: "media-\(media.id)", name: media.name, pixels: 400)
            }
            var customFonts: [FontVariant] = []
            if let teamID = renders.teamID, assets.typographies.contains(where: { $0.fontId.hasPrefix("custom-") }) {
                customFonts = (try? await renders.client.fontVariants(teamID: teamID)) ?? []
            }
            work += assets.typographies.map { typography in
                .asset({ PenpotSVG.typographySample(typography, server: server, customFonts: customFonts) },
                       id: "typography-\(typography.id)", name: typography.name, pixels: 192)
            }
        }
        return work
    }

    /// The boards the player can show on the page: those it pages through, the flows'
    /// starts, and every board their interactions lead to, and on from there.
    private static func playable(_ model: PrototypeModel) -> [String] {
        var seen: Set<String> = []
        var stack = model.viewerBoards + model.flows.compactMap(\.startingFrame)
        var order: [String] = []
        while let id = stack.popLast() {
            guard model.board(id) != nil, seen.insert(id).inserted else { continue }
            order.append(id)
            stack += model.destinations(fromBoard: id)
        }
        return order
    }
}

