import SwiftUI
import UIKit

/// Shows all boards in a file as a grid of Penpot-rendered thumbnails.
struct FileViewerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.locale) private var locale
    let file: FileListItem
    /// The Penpot link the file was opened with (``PenpotLink``): where in it to go.
    let link: PenpotLink?

    /// Changes others save while the file is open, and who else has it open.
    @State private var live: LiveFile

    init(file: FileListItem, link: PenpotLink? = nil) {
        self.file = file
        self.link = link
        _live = State(initialValue: LiveFile(fileID: file.id))
    }

    /// What a link doesn't say: the file's name and team, from the file once it is in.
    @State private var loadedName: String?
    @State private var loadedTeamID: String?
    @State private var linkFollowed = false
    /// A board, a comment, a board to start the player on: where the link leads.
    @State private var linkedBoard: LinkedBoard?
    @State private var linkedThread: CommentThread?
    @State private var viewModeStartBoardID: String?

    private var fileName: String { file.name.isEmpty ? loadedName ?? "" : file.name }
    private var teamID: String? { file.teamId ?? loadedTeamID }

    @State private var pages: [PenpotPageSummary] = []
    @State private var thumbnails: [String: String] = [:]
    /// The file's `revn`: keys the previews rendered for boards without a thumbnail.
    @State private var revision: Int?
    /// The file's library (``FileAssetsView``).
    @State private var assets: FileAssets?
    /// Only the first page is shown so far; the whole file is still loading.
    @State private var showsFirstPageOnly = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    /// The file exists, but its team isn't one's own: Penpot's "no permission" page.
    @State private var noAccess = false
    /// The server can't be reached: the grid shows the outline the device had.
    @State private var isOffline = false
    @State private var loadedProjectID: String?
    /// A copy kept offline was brought up to date for this visit (once: live changes
    /// reload the outline often, and a new revision draws every board again).
    @State private var offlineRefreshed = false
    @State private var canvasPage: PenpotPageSummary?
    @State private var nativeCanvasPage: PenpotPageSummary?
    @State private var viewModePage: PenpotPageSummary?
    @State private var showShareLinks = false
    @State private var showVersions = false
    @State private var showFileInfo = false
    @State private var exportBoardTarget: Board?
    /// Boards picked for one export (``selectionBar``); nil when the grid isn't selecting.
    @State private var selectedBoards: Set<String>?
    @State private var showsExportBoards = false
    @State private var isExporting = false
    @State private var exportedDocument: ExportedDocument?
    /// What others saved while the file is open (``FileChangesSheet``), and the board
    /// picked there, opened once the sheet is gone.
    @State private var showsChanges = false
    @State private var changedBoardToOpen: Board?
    /// Boards on their way to the print panel (``BoardPrinting``).
    @State private var printJob: BoardPrintJob?
    @State private var actionError: String?
    /// The search over the file's pages, boards, components, texts and layers.
    @State private var search = FileSearchModel()
    @State private var showsSearch = false
    /// No board is pushed over the grid.
    @State private var isOnTop = true

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 16)]

    /// The pages as they are now: those that changed live since the outline was loaded too.
    private var shownPages: [PenpotPageSummary] { pages.map { live.page($0.id) ?? $0 } }
    private var hasAnyContent: Bool { shownPages.contains(where: \.hasContent) }
    private var canvasPages: [CanvasPage] { pages.map { CanvasPage(id: $0.id, name: $0.name) } }

    var body: some View {
        content
            // Handoff: the file in Penpot's editor on the Mac.
            .handoff(Handoff.workspaceURL(server: appState.client?.baseURL, fileID: file.id, teamID: teamID),
                     title: fileName)
            .navigationTitle(fileName)
            .navigationBarTitleDisplayMode(.inline)
            // While picking boards, only Cancel leaves: no way back mid-selection.
            .navigationBarBackButtonHidden(selectedBoards != nil)
            .searchable(text: $search.query, isPresented: $showsSearch,
                        placement: .navigationBarDrawer(displayMode: .automatic),
                        prompt: Text("Search…"))
            .penpotShortcuts(isActive: !isCovered, shortcuts)
            .toolbar {
                if selectedBoards != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Cancel") { withAnimation { selectedBoards = nil } }
                    }
                } else if !noAccess {
                    fileToolbar
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let selectedBoards { selectionBar(selectedBoards) }
            }
            .sheet(isPresented: $showsExportBoards) {
                ExportBoardSheet(boards: boardsSelected) { format, scale in
                    Task { await exportBoards(boardsSelected, format: format, scale: scale) }
                }
            }
            .task { await load() }
            // Not a `.task`: that ends when a board is pushed over the file.
            .onAppear {
                if let client = appState.client { live.start(client: client) }
                isOnTop = true
                appState.openFiles.insert(ObjectIdentifier(live))
            }
            .onDisappear { isOnTop = false }
            .onRemoval {
                live.stop()
                appState.openFiles.remove(ObjectIdentifier(live))
            }
            // Pages added, renamed or deleted, a version restored, a connection lost: the
            // outline again (revalidated, so cheap when nothing changed).
            .onChange(of: live.reloadCount) { Task { await load() } }
            // A favorite of this file or its boards takes their names as they are now.
            .onChange(of: pages.map(\.id).joined() + fileName, initial: true) {
                Favorites.shared.refresh(accountID: appState.accountID, fileID: file.id, name: fileName,
                                         boards: shownPages.flatMap(\.boards))
            }
            .environment(live)
            .penpotRefreshable { await load() }
            // Reload on dismiss so boards added elsewhere in the meantime (e.g. on the
            // desktop) show up as thumbnails right away.
            .fullScreenCover(item: $canvasPage, onDismiss: { Task { await load() } }) { page in
                if let baseURL = appState.client?.baseURL {
                    PenpotCanvasView(baseURL: baseURL, fileID: file.id, teamID: teamID,
                                     pages: canvasPages, initialPageID: page.id, title: fileName)
                        .environment(live)
                }
            }
            .fullScreenCover(item: $nativeCanvasPage) { page in
                PageCanvasView(page: page, fileID: file.id, revision: revision,
                               thumbnails: thumbnails, teamID: teamID,
                               pages: shownPages, fileName: fileName)
                    .environment(live)
            }
            .fullScreenCover(item: $viewModePage, onDismiss: { viewModeStartBoardID = nil }) { page in
                PrototypePlayerView(fileID: file.id, teamID: teamID, revision: revision,
                                    pages: canvasPages, initialPageID: page.id,
                                    initialBoardID: viewModeStartBoardID,
                                    title: fileName, thumbnails: thumbnails)
                    .environment(live)
            }
            .navigationDestination(item: $linkedBoard) { linked in
                if let baseURL = appState.client?.baseURL {
                    let page = shownPages.first { $0.id == linked.board.pageID }
                    BoardDetailView(fileID: file.id,
                                    board: linked.board,
                                    mediaID: thumbnails[linked.board.id],
                                    baseURL: baseURL,
                                    revision: revision,
                                    teamID: teamID,
                                    pages: canvasPages,
                                    pageBoardIDs: Set(page?.boards.map(\.id) ?? []),
                                    pageBoards: page?.boards ?? [],
                                    thumbnails: thumbnails,
                                    favoriteFile: keptFile)
                        .environment(live)
                }
            }
            .sheet(item: $linkedThread) { thread in
                CommentThreadSheet(fileID: file.id, thread: thread)
            }
            .sheet(isPresented: $showShareLinks) {
                ShareLinksSheet(fileID: file.id, fallbackPageIDs: pages.map(\.id))
            }
            // Restore bumps revn and regenerates all thumbnails server-side — reload so
            // boards re-fetch (new media ids, so no cache invalidation needed).
            .sheet(isPresented: $showVersions) {
                VersionsSheet(fileID: file.id, teamID: teamID, revision: revision,
                              liveRevision: { live.revision(of: $0) },
                              onRestored: { Task { await load() } })
            }
            // The board opens once the sheet is gone: pushed while it goes, it stays blank.
            .sheet(isPresented: $showsChanges, onDismiss: {
                guard let board = changedBoardToOpen else { return }
                changedBoardToOpen = nil
                linkedBoard = LinkedBoard(board: shownPages.flatMap(\.boards).first { $0.id == board.id } ?? board)
            }) {
                if let baseURL = appState.client?.baseURL {
                    FileChangesSheet(live: live, baseURL: baseURL) { board in
                        changedBoardToOpen = board
                        showsChanges = false
                    }
                }
            }
            .sheet(isPresented: $showFileInfo) {
                FileInfoSheet(fileID: file.id, fileName: fileName, file: keptFile)
            }
            .sheet(item: $exportBoardTarget) { board in
                ExportBoardSheet(board: board) { format, scale in
                    Task { await exportBoard(board, format: format, scale: scale) }
                }
            }
            .fileExportPresentation(isExporting: $isExporting, document: $exportedDocument)
            .boardPrinting($printJob)
            .alert("Something went wrong", isPresented: actionErrorAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(actionError ?? "")
            }
    }

    /// A board, a sheet or another screen is over the grid: the keyboard is theirs.
    private var isCovered: Bool {
        !isOnTop || canvasPage != nil || nativeCanvasPage != nil || viewModePage != nil || linkedThread != nil
            || showShareLinks || showVersions || showFileInfo || showsExportBoards || exportBoardTarget != nil
            || exportedDocument != nil || actionError != nil || printJob != nil || showsChanges
    }

    private var shortcuts: [PenpotShortcut: () -> Void] {
        if let selectedBoards {
            var actions: [PenpotShortcut: () -> Void] = [.cancel: { withAnimation { self.selectedBoards = nil } }]
            if !selectedBoards.isEmpty { actions[.print] = { printBoards(boardsSelected) } }
            return actions
        }
        return [.search: { showsSearch = true }]
    }

    @ToolbarContentBuilder
    private var fileToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { showFileInfo = true } label: { AppIcon.info.image }
                .accessibilityLabel("File info")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showVersions = true } label: { AppIcon.history.image }
                .accessibilityLabel("Version history")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { showShareLinks = true } label: { AppIcon.share.image }
                .accessibilityLabel("Share links")
        }
    }

    // MARK: Selecting boards

    /// The picked boards in the file's order: pages first to last, each page's boards as
    /// the grid shows them.
    private var boardsSelected: [Board] {
        guard let selectedBoards else { return [] }
        return shownPages.flatMap(\.boards).filter { selectedBoards.contains($0.id) }
    }

    private func toggle(_ board: Board) {
        guard var selection = selectedBoards else { return }
        if selection.remove(board.id) == nil { selection.insert(board.id) }
        selectedBoards = selection
    }

    /// How many boards are picked, and the way on to printing or exporting them. On one
    /// row "Print" is its icon alone: spelled out beside the count and "Export", a phone's
    /// width broke all three inside the word. Where even that doesn't fit (large text), the
    /// buttons go under the count, both spelled out.
    private func selectionBar(_ selection: Set<String>) -> some View {
        let count = Text("\(selection.count) boards")
            .font(.workSans(.subheadline, weight: .medium))
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                count
                Spacer(minLength: 0)
                Button { printBoards(boardsSelected) } label: {
                    AppIcon.printer.image(size: AppIcon.defaultSize)
                }
                .buttonStyle(.penpot(.secondary, size: .compact))
                .accessibilityLabel(Text("Print"))
                Button("Export") { showsExportBoards = true }
                    .buttonStyle(.penpot(.primary, size: .compact))
            }
            VStack(alignment: .leading, spacing: 8) {
                count
                HStack(spacing: 12) {
                    Button("Print") { printBoards(boardsSelected) }
                        .buttonStyle(.penpot(.secondary, size: .compact, fullWidth: true, besidePrimary: true))
                    Button("Export") { showsExportBoards = true }
                        .buttonStyle(.penpot(.primary, size: .compact, fullWidth: true))
                }
            }
        }
        .disabled(selection.isEmpty)
        .penpotReadableWidth(.form)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var actionErrorAlert: Binding<Bool> {
        Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && (pages.isEmpty || (showsFirstPageOnly && !hasAnyContent)) {
            LoadingView(message: "Loading file…")
        } else if noAccess, !hasAnyContent {
            RequestAccessView(fileID: file.id)
        } else if let errorMessage, !hasAnyContent {
            ErrorStateView(message: errorMessage) { Task { await load() } }
        } else if !hasAnyContent, assets?.isEmpty ?? true {
            emptyFileView
        } else if let baseURL = appState.client?.baseURL, search.isSearching {
            searchResults(baseURL: baseURL)
        } else if let baseURL = appState.client?.baseURL {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if isOffline {
                        offlineNotice
                    }
                    if !live.peers.isEmpty {
                        peersRow(baseURL: baseURL)
                    }
                    if !live.changes.isEmpty {
                        FileChangesRow(live: live) { showsChanges = true }
                    }
                    if let assets, !assets.isEmpty {
                        assetsRow(assets)
                    }
                    ForEach(shownPages) { page in
                        pageSection(page, baseURL: baseURL)
                    }
                    if showsFirstPageOnly {
                        HStack(spacing: 12) {
                            PencilLoaderView()
                                .frame(width: 44)
                            Text("Loading file…")
                                .font(.workSans(.footnote))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding()
            }
        }
    }

    /// Shown when no page has boards or canvas objects. The canvas stays reachable so
    /// an empty file isn't a dead end (and files whose page data the app couldn't read
    /// remain viewable), but editing only happens in Penpot on a computer.
    private var emptyFileView: some View {
        EmptyStateView(title: "File is empty",
                       icon: .board,
                       description: "This file has no boards or objects yet. Use Penpot on your computer to add content.") {
            if let firstPage = pages.first {
                Button {
                    canvasPage = firstPage
                } label: {
                    AppIcon.expand.label("Open canvas")
                }
                .buttonStyle(.penpot(.primary, size: .compact))
            }
        }
    }

    /// A page's buttons beside its name: export, play, the canvas.
    @ViewBuilder
    private func pageActions(_ page: PenpotPageSummary) -> some View {
        if !page.boards.isEmpty {
            // Several boards at once: the page's boards picked, to export or leave out.
            Button {
                withAnimation { selectedBoards = Set(page.boards.map(\.id)) }
            } label: {
                AppIcon.download.image
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Export boards")
            // As in Penpot, every page plays: one without interactions pages through
            // its boards.
            Button { viewModePage = page } label: {
                AppIcon.play.image
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Play prototype")
        }
        // The native canvas shows boards and loose shapes alike; Penpot's own (web)
        // canvas is one tap away from there.
        Button {
            nativeCanvasPage = page
        } label: {
            AppIcon.expand.image
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Open canvas")
    }

    @ViewBuilder
    private func pageSection(_ page: PenpotPageSummary, baseURL: URL) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(page.name).font(.workSans(.title3, weight: .bold))
                Spacer()
                // Explicit plural entry in the catalog ("%lld boards") — the automatic
                // inflect engine can't be trusted for German.
                Text("\(page.boards.count) boards")
                    .font(.workSans(.caption))
                    .foregroundStyle(.secondary)
                if let selectedBoards {
                    if !page.boards.isEmpty {
                        let all = page.boards.allSatisfy { selectedBoards.contains($0.id) }
                        Button(all ? "Deselect All" : "Select All") {
                            let ids = page.boards.map(\.id)
                            self.selectedBoards = all ? selectedBoards.subtracting(ids) : selectedBoards.union(ids)
                        }
                        .buttonStyle(.penpot(.link))
                    }
                } else {
                    pageActions(page)
                }
            }

            if page.boards.isEmpty {
                if page.canvasObjectCount > 0 {
                    canvasContentCard(for: page)
                } else {
                    Text("No boards on this page")
                        .font(.workSans(.footnote))
                        .foregroundStyle(.secondary)
                }
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(page.boards) { board in
                        boardTile(board, baseURL: baseURL)
                    }
                }
            }
        }
    }

    /// A board in the grid or among the search's results: it opens, or while the grid
    /// selects, it is picked.
    @ViewBuilder
    private func boardTile(_ board: Board, baseURL: URL) -> some View {
        if let selectedBoards {
            Button { toggle(board) } label: {
                boardCard(board, baseURL: baseURL)
                    .overlay(alignment: .topTrailing) {
                        SelectionMark(isOn: selectedBoards.contains(board.id))
                            .padding(8)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selectedBoards.contains(board.id) ? .isSelected : [])
        } else {
            NavigationLink {
                boardDetail(board, baseURL: baseURL)
            } label: {
                boardCard(board, baseURL: baseURL)
            }
            .buttonStyle(.plain)
            .draggableBoard(board) { renders(of: board) }
            .contextMenu {
                Button { exportBoardTarget = board } label: {
                    AppIcon.download.label("Export board…")
                }
                Button { printBoards([board]) } label: {
                    AppIcon.printer.label("Print…")
                }
                Button {
                    withAnimation { selectedBoards = [board.id] }
                } label: {
                    AppIcon.tick.label("Select")
                }
                FavoriteMenuButton(file: keptFile, board: board)
            }
        }
    }

    /// A board's detail: a root board beside its page's others; any other (a component's
    /// main copy, often nested) alone. With a shape, it opens in Inspect on that shape.
    private func boardDetail(_ board: Board, baseURL: URL, inspecting shapeID: String? = nil) -> some View {
        let page = shownPages.first { $0.id == board.pageID }
        let isRoot = page?.boards.contains { $0.id == board.id } ?? false
        return BoardDetailView(fileID: file.id,
                               board: board,
                               mediaID: thumbnails[board.id],
                               baseURL: baseURL,
                               revision: revision,
                               teamID: teamID,
                               pages: canvasPages,
                               pageBoardIDs: Set(page?.boards.map(\.id) ?? []),
                               pageBoards: isRoot ? page?.boards ?? [] : [],
                               thumbnails: thumbnails,
                               inspectShapeID: shapeID,
                               favoriteFile: keptFile)
            .environment(live)
    }

    /// What the search finds, searched again as the field, the index or the file change.
    private func searchResults(baseURL: URL) -> some View {
        FileSearchResultsView(search: search, pages: shownPages,
                              components: assets?.components ?? [],
                              boardTile: { boardTile($0, baseURL: baseURL) },
                              boardDetail: { boardDetail($0, baseURL: baseURL, inspecting: $1) },
                              openCanvas: { nativeCanvasPage = $0 })
            .task(id: SearchRun(query: search.trimmedQuery, version: search.version, revision: revision,
                                pages: pages.count, live: live.searchEntries)) {
                if let client = appState.client {
                    search.prepare(client: client, fileID: file.id, revision: revision, pages: shownPages,
                                   live: Set(live.searchEntries.keys))
                }
                await search.run(pages: shownPages, components: assets?.components ?? [],
                                 live: live.searchEntries)
            }
    }

    /// The boards, as they are now, to the print panel: one under its own name, several
    /// under the file's.
    private func printBoards(_ boards: [Board]) {
        let items = boards.compactMap { board in renders(of: board).map { (board, $0) } }
        guard !items.isEmpty else { return }
        printJob = BoardPrintJob(name: boards.count == 1 ? boards[0].name : fileName, boards: items)
    }

    private func renders(of board: Board) -> BoardRenders? {
        guard let client = appState.client else { return nil }
        return BoardRenders(client: client, fileID: file.id, revision: live.revision(of: board.id) ?? revision,
                            profileID: appState.profile?.id ?? UUID().uuidString.lowercased(), teamID: teamID)
    }

    /// A board in the grid. One that changed live is drawn here: Penpot's thumbnail shows
    /// the old one.
    private func boardCard(_ board: Board, baseURL: URL) -> some View {
        BoardThumbnailCard(fileID: file.id,
                           revision: live.revision(of: board.id) ?? revision,
                           board: board,
                           mediaID: live.revision(of: board.id) == nil ? thumbnails[board.id] : nil,
                           baseURL: baseURL,
                           teamID: teamID,
                           staleMediaID: thumbnails[board.id])
    }

    /// Shown for a page whose only content lives directly on the canvas (outside any
    /// board). Penpot renders no thumbnails for loose shapes; the native canvas draws them.
    private func canvasContentCard(for page: PenpotPageSummary) -> some View {
        Button { nativeCanvasPage = page } label: {
            VStack(spacing: 8) {
                AppIcon.board.image
                    .font(.workSans(.title2))
                    .foregroundStyle(.secondary)
                Text("\(page.canvasObjectCount) objects on the canvas")
                    .font(.workSans(.subheadline, weight: .medium))
                Text("Not inside a board — open the canvas to view them.")
                    .font(.workSans(.footnote))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(.systemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.separator, style: StrokeStyle(lineWidth: 1, dash: [6, 4])))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the live canvas")
    }

    /// A big file takes `get-file` tens of seconds, so: a file opened before shows its
    /// cached outline at once and is only revalidated (304 when unchanged); a file opened
    /// for the first time shows its first page alone while the whole file loads.
    private func load() async {
        guard let client = appState.client else { return }
        isLoading = true
        errorMessage = nil
        let cache = FileOutlineCache.shared
        // Kept offline (``OfflineStore``): without a network that copy is what the boards
        // were drawn for, and it stays when the caches are emptied.
        let kept = OfflineStore.shared.outline(server: client.baseURL, fileID: file.id)
        let cached = (NetworkStatus.shared.isOnline ? nil : kept)
            ?? cache.entry(server: client.baseURL, fileID: file.id) ?? kept
        if pages.isEmpty, let cached { apply(cached.outline) }

        let firstPage: Task<Void, Never>? = pages.isEmpty ? Task {
            guard let page = try? await client.firstPage(fileID: file.id),
                  !Task.isCancelled, pages.isEmpty else { return }
            pages = [page]
            showsFirstPageOnly = true
        } : nil
        defer {
            firstPage?.cancel()
            showsFirstPageOnly = false
        }

        do {
            async let thumbsTask = client.objectThumbnails(fileID: file.id)
            // An outline cached before the library, name, project or the components'
            // annotations were kept lacks them: load the file anew once.
            let etag = cached?.outline.isCurrent == true ? cached?.etag : nil
            switch try await client.fileOutline(id: file.id, ifNoneMatch: etag) {
            case .notModified:
                break
            case .loaded(let outline, let etag):
                firstPage?.cancel()
                apply(outline)
                if let index = outline.search {
                    search.adopt(index, server: client.baseURL, fileID: file.id)
                }
                if let etag {
                    cache.store(.init(etag: etag, outline: outline), server: client.baseURL, fileID: file.id)
                }
            }
            isOffline = false
            // iOS search and Shortcuts know it from now on (``FileDirectory``).
            if let accountID = appState.accountID {
                let name = fileName, teamID = teamID, projectID = file.projectId ?? loadedProjectID
                let fileID = file.id
                let boards = pages.flatMap { page in
                    page.boards.map { KnownBoard(id: $0.id, name: $0.name, pageID: page.id, pageName: page.name) }
                }
                Task {
                    await FileDirectory.shared.noteOpened(client: client, accountID: accountID, fileID: fileID,
                                                          name: name, teamID: teamID, projectID: projectID)
                    let previews = await BoardPreviewRenderer.shared.cachedPreviews(fileID: fileID)
                    await FileDirectory.shared.noteBoards(accountID: accountID, fileID: fileID, boards: boards,
                                                          previews: previews)
                }
            }
            // A copy kept offline catches up (a 304 when unchanged).
            if !offlineRefreshed {
                offlineRefreshed = true
                OfflineFiles.shared.refresh(file.id, client: client, accountID: appState.accountID,
                                            profileID: appState.profile?.id)
            }
            thumbnails = try await thumbsTask
            isLoading = false
            await followLink()
        } catch {
            isOffline = NetworkStatus.isConnectivityError(error) && !pages.isEmpty && !showsFirstPageOnly
            // A cached outline stays up (offline, server hiccup); a lone first page would
            // pass for the whole file, so it makes way for the error.
            if showsFirstPageOnly { pages = [] }
            if case PenpotError.unauthorized = error {
                appState.logout()
            } else {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                // Penpot answers "not found" for a file one may not read; it shows its "no
                // permission" page when the file exists (`get-file-info`).
                if (error as? PenpotError)?.serverErrorCode == "object-not-found", !hasAnyContent {
                    noAccess = (try? await client.fileExists(id: file.id)) ?? false
                    // Gone or not readable: iOS search no longer offers it.
                    if let accountID = appState.accountID {
                        let fileID = file.id
                        Task { await FileDirectory.shared.remove(accountID: accountID, fileID: fileID) }
                    }
                }
            }
        }
        isLoading = false
    }

    private func apply(_ outline: FileOutline) {
        pages = outline.pages
        revision = outline.revision
        assets = outline.assets
        loadedName = outline.name
        loadedProjectID = outline.projectID
        live.rebase(outline.revision)
        showsFirstPageOnly = false
        // A file opened from a link without its team: the team is the project's.
        if teamID == nil, let projectID = outline.projectID, let client = appState.client {
            Task { loadedTeamID = try? await client.project(id: projectID).teamId }
        }
    }

    // MARK: Offline

    /// The file as "Available Offline" keeps it: its name and team from the outline where
    /// a link opened it without them.
    private var keptFile: FileListItem {
        FileListItem(id: file.id, name: fileName, projectId: file.projectId ?? loadedProjectID,
                     teamId: teamID, modifiedAt: file.modifiedAt, isShared: file.isShared,
                     thumbnailId: file.thumbnailId)
    }

    /// No connection: which copy the grid shows.
    private var offlineNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            AppIcon.noConnection.image
                .foregroundStyle(Color.penpotIconGray)
            Group {
                if let server = appState.client?.baseURL,
                   case .saved(let manifest) = OfflineFiles.shared.state(of: file.id, server: server,
                                                                          accountID: appState.accountID) {
                    Text("No connection. This is the copy saved \(PenpotDate.relative(from: manifest.savedAt, locale: locale)).")
                } else {
                    Text("No connection. This is the file as it was last loaded.")
                }
            }
            .font(.workSans(.footnote))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Links

    /// Goes where the link the file was opened with leads, once its pages are in: a
    /// comment's thread, a board (the editor's selection, or the view mode's inspect tab),
    /// the player at the view mode's board, or a page's canvas.
    private func followLink() async {
        guard let link, !linkFollowed, !pages.isEmpty, let client = appState.client else { return }
        linkFollowed = true
        let page = link.pageID.flatMap { id in shownPages.first { $0.id == id } }

        if let commentID = link.commentID {
            linkedThread = try? await client.commentThreads(fileID: file.id).first { $0.id == commentID }
            if linkedThread != nil { return }
        }
        switch link.destination {
        case .workspace:
            if let boardID = link.boardIDs.first, let board = await board(boardID, pageID: link.pageID) {
                linkedBoard = LinkedBoard(board: board)
            } else if let page {
                nativeCanvasPage = page
            }
        case .viewer(.inspect):
            if let page, let boardID = await viewerBoardID(link, page: page),
               let board = await board(boardID, pageID: page.id) {
                linkedBoard = LinkedBoard(board: board)
            }
        case .viewer:
            guard let page = page ?? shownPages.first(where: { !$0.boards.isEmpty }) else { return }
            viewModeStartBoardID = await viewerBoardID(link, page: page)
            viewModePage = page
        case .dashboard:
            break
        }
    }

    /// A board by id: a root board from the outline, or a frame nested in one (what
    /// "Copy link" makes of a selected inner board) from its page.
    private func board(_ id: String, pageID: String?) async -> Board? {
        if let board = shownPages.lazy.flatMap(\.boards).first(where: { $0.id == id }) { return board }
        guard let pageID, let client = appState.client,
              let shape = try? await client.page(fileID: file.id, pageID: pageID, revision: revision).objects[id],
              let rect = shape.selrect, rect.width > 0, rect.height > 0 else { return nil }
        return Board(id: id, pageID: pageID, name: shape.name ?? "", selrect: rect)
    }

    /// The view mode's board: its `frame-id`, or the frame at its `index` in the view
    /// mode's list (``PenpotPage/viewerFrameIDs``), nested frames counted.
    private func viewerBoardID(_ link: PenpotLink, page: PenpotPageSummary) async -> String? {
        if let frameID = link.frameID { return frameID }
        guard let index = link.index else { return nil }
        if let root = page.viewerIndex.first(where: { $0.value == index })?.key { return root }
        let frames = try? await appState.client?.page(fileID: file.id, pageID: page.id, revision: revision).viewerFrameIDs
        return frames.flatMap { index < $0.count ? $0[index] : nil }
    }

    /// The way to the file's library, with what it holds: the counts beside "Assets" where
    /// they fit, under it otherwise. A design system's counts don't fit beside it on a
    /// narrow phone (Carbon: 4,592 components, 6,466 tokens), and squeezed there they
    /// broke inside the numbers.
    private func assetsRow(_ assets: FileAssets) -> some View {
        let counts: [(icon: AppIcon, count: Int)] = [
            (.component, assets.components.count),
            (.image, assets.media.count),
            (.swatches, assets.colors.count),
            (.typography, assets.typographies.count),
            (.tokens, assets.tokens?.sets.reduce(0) { $0 + $1.tokens.count } ?? 0),
        ].filter { $0.count > 0 }
        return NavigationLink {
            FileAssetsView(fileID: file.id, teamID: teamID, revision: revision, assets: assets,
                           pages: canvasPages)
                .environment(live)
        } label: {
            PenpotCard {
                ViewThatFits(in: .horizontal) {
                    PenpotCardRow {
                        AppIcon.library.label("Assets")
                    } trailing: {
                        HStack(spacing: 10) { assetCounts(counts) }
                    }
                    PenpotCardRow {
                        // The icon centred on both lines; 8 pt is the default `Label`'s
                        // spacing (measured), so "Assets" sits where it does on one line.
                        HStack(spacing: 8) {
                            AppIcon.library.image(size: AppIcon.defaultSize)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Assets")
                                FlowLayout(spacing: 10, lineSpacing: 2) { assetCounts(counts) }
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func assetCounts(_ counts: [(icon: AppIcon, count: Int)]) -> some View {
        ForEach(counts, id: \.icon) { item in
            HStack(spacing: 3) {
                item.icon.image(size: 13)
                // Unformatted, as Penpot's assets panel shows them (`num-assets`): "4,592"
                // read as a decimal to a German eye on an English phone.
                Text(verbatim: String(item.count))
            }
            .font(.workSans(.footnote))
        }
    }

    /// The others who have the file open now, as the avatars in Penpot's workspace header.
    private func peersRow(baseURL: URL) -> some View {
        var seen = Set<String>()
        let people = live.peers.filter { seen.insert($0.profileID).inserted }
        let names = people.compactMap { live.profiles[$0.profileID]?.displayName }
        return HStack(spacing: 10) {
            HStack(spacing: -6) {
                ForEach(people.prefix(5)) { peer in
                    let profile = live.profiles[peer.profileID]
                    PenpotAvatar(photoID: profile?.photoId, baseURL: baseURL,
                                 initials: profile?.displayName, size: 26)
                        .overlay(Circle().strokeBorder(Color.penpotPage, lineWidth: 2))
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Also in this file")
                    .font(.workSans(.caption, weight: .semibold))
                    .foregroundStyle(Color.penpotIconGray)
                if !names.isEmpty {
                    Text(verbatim: names.formatted(.list(type: .and)))
                        .font(.workSans(.footnote))
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The picked boards through Penpot's exporter: a PDF with a page each, or their
    /// images. One job per page, since the exporter renders a job's boards on the page of
    /// its first one (`prepare-exports` groups by type and scale only); Penpot itself only
    /// ever exports one page's selection. The pages' PDFs are joined into one; their
    /// images come as a file per page (one board's image, or a ZIP of several). A PDF the
    /// exporter can't make (none on the server, a server before 2.19, a timeout) is drawn
    /// on the device instead.
    private func exportBoards(_ boards: [Board], format: BoardExportFormat, scale: Int) async {
        guard let client = appState.client, !boards.isEmpty else { return }
        isExporting = true
        defer { isExporting = false }
        if let teamID { await appState.resolveProfileIfNeeded(teamID: teamID) }
        let profileID = appState.profile?.id ?? UUID().uuidString.lowercased()
        let name = fileName.isEmpty ? "Penpot" : fileName
        var groups: [[Board]] = []
        for board in boards {
            if let index = groups.firstIndex(where: { $0[0].pageID == board.pageID }) {
                groups[index].append(board)
            } else {
                groups.append([board])
            }
        }
        do {
            var files: [(data: Data, filename: String)] = []
            for group in groups {
                let page = shownPages.first { $0.id == group[0].pageID }?.name ?? ""
                let jobName = groups.count > 1 && !page.isEmpty ? "\(name) – \(page)" : name
                let items = group.map { PenpotClient.ExportItem(pageID: $0.pageID, boardID: $0.id, name: $0.name) }
                files.append(try await client.exportBoards(fileID: file.id, items: items, name: jobName,
                                                           profileID: profileID, format: format, scale: scale))
            }
            if format == .pdf, files.count > 1 {
                guard let joined = BoardRenders.joined(files.map(\.data)) else { throw PenpotError.invalidResponse }
                files = [(joined, "\(name).pdf")]
            }
            exportedDocument = try Self.document(files, fallbackName: "\(name).\(format.fileExtension)")
            selectedBoards = nil
        } catch {
            if case PenpotError.unauthorized = error {
                appState.logout()
                return
            }
            if format == .pdf, !Task.isCancelled,
               let data = await localDocument(of: boards, client: client, profileID: profileID),
               let document = try? ExportedDocument.file(data: data, filename: "\(name).pdf") {
                exportedDocument = document
                selectedBoards = nil
                return
            }
            actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// The exported files, ready to share: one, or several, each under its own name
    /// (two pages may each have a "Home").
    private static func document(_ files: [(data: Data, filename: String)],
                                 fallbackName: String) throws -> ExportedDocument {
        guard files.count > 1 else {
            return try ExportedDocument.file(data: files[0].data, filename: files[0].filename,
                                             fallbackName: fallbackName)
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var used = Set<String>()
        var urls: [URL] = []
        for file in files {
            let cleaned = file.filename.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
            let url = URL(fileURLWithPath: cleaned.isEmpty ? fallbackName : cleaned)
            var filename = url.lastPathComponent
            var copy = 2
            while !used.insert(filename.lowercased()).inserted {
                filename = "\(url.deletingPathExtension().lastPathComponent) \(copy).\(url.pathExtension)"
                copy += 1
            }
            let target = folder.appendingPathComponent(filename)
            try file.data.write(to: target, options: .atomic)
            urls.append(target)
        }
        return ExportedDocument(url: urls[0], more: Array(urls.dropFirst()))
    }

    /// The boards as one PDF from the documents the device draws, at the revisions the
    /// grid shows.
    private func localDocument(of boards: [Board], client: PenpotClient, profileID: String) async -> Data? {
        var revisions: [String: Int] = [:]
        for board in boards {
            if let changed = live.revision(of: board.id) { revisions[board.id] = changed }
        }
        let renders = BoardRenders(client: client, fileID: file.id, revision: revision,
                                   profileID: profileID, teamID: teamID, boardRevisions: revisions)
        return await renders.document(of: boards)
    }

    private func exportBoard(_ board: Board, format: BoardExportFormat, scale: Int) async {
        guard let client = appState.client else { return }
        isExporting = true
        defer { isExporting = false }
        if let teamID = teamID {
            await appState.resolveProfileIfNeeded(teamID: teamID)
        }
        // profile-id is only the exporter's progress pub/sub topic (not auth-checked);
        // with wait=true any uuid works, so a cold session still exports.
        let profileID = appState.profile?.id ?? UUID().uuidString.lowercased()
        do {
            let (data, filename) = try await client.exportBoard(
                fileID: file.id, pageID: board.pageID, boardID: board.id,
                boardName: board.name, profileID: profileID, format: format, scale: scale)
            exportedDocument = try ExportedDocument.file(
                data: data, filename: filename,
                fallbackName: "\(board.name).\(format.fileExtension)")
        } catch {
            if case PenpotError.unauthorized = error {
                appState.logout()
            } else {
                actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// The round mark on a board while the grid selects: Penpot's tick on the accent when
/// it is picked, an empty ring when not.
private struct SelectionMark: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            Circle().fill(isOn ? Color.penpotAccent : Color(.systemBackground).opacity(0.85))
            Circle().strokeBorder(isOn ? Color.penpotAccent : Color.penpotIconGray, lineWidth: 1.5)
            if isOn {
                AppIcon.tick.image(size: 16)
                    .foregroundStyle(Color(.systemBackground))
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

private struct BoardThumbnailCard: View {
    let fileID: String
    let revision: Int?
    let board: Board
    let mediaID: String?
    let baseURL: URL
    let teamID: String?
    var staleMediaID: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color(.systemBackground))
                BoardImage(fileID: fileID, revision: revision, board: board,
                           mediaID: mediaID, baseURL: baseURL, teamID: teamID,
                           staleMediaID: staleMediaID)
                    .padding(8)
            }
            .frame(height: 140)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))

            Text(board.name)
                .font(.workSans(.subheadline))
                .lineLimit(1)
        }
    }
}

/// What the search's results depend on: they are searched again when it changes.
private struct SearchRun: Equatable {
    let query: String
    let version: Int
    let revision: Int?
    let pages: Int
    let live: [String: [FileSearchIndex.Entry]]
}

/// A board a link opens: `Board` isn't `Hashable`, which a navigation destination wants.
private struct LinkedBoard: Hashable {
    let board: Board
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.board.id == rhs.board.id }
    func hash(into hasher: inout Hasher) { hasher.combine(board.id) }
}
