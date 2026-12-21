import SwiftUI
import UIKit

/// Plays a page's prototype natively (``PrototypeStageView``): Penpot's clicks, delays,
/// navigation with its transitions, overlays, going back, links and shapes fixed while a
/// board scrolls, on the boards the app renders itself. Penpot's own view mode
/// (``PenpotViewModeView``) loads the whole file into a web view, which a design system's
/// size can crash on an iPhone; this needs one page. The menu still opens it.
struct PrototypePlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    /// A share link's client (``SharedLinkView``): the pages come from it, and there are
    /// no comments, which Penpot shares with a link's viewers only signed in.
    @Environment(\.shareLinkClient) private var shareLinkClient
    let fileID: String
    let teamID: String?
    let revision: Int?
    /// The file's pages: as in Penpot, every page plays, with or without interactions
    /// (the navigation buttons page through its boards).
    let pages: [CanvasPage]
    let title: String
    /// Board id → Penpot's thumbnail media id, for the board picker.
    let thumbnails: [String: String]

    @State private var selectedPageID: String
    @State private var barWidth: CGFloat?
    /// The board to start on, for the page it belongs to.
    @State private var startBoardID: String?
    @State private var model: PrototypeModel?
    @State private var loadFailed = false
    @State private var isRendering = false
    @State private var renderFailed = false
    @State private var currentBoardID: String?
    /// The stage shows its flow menu in the bottom trailing corner.
    @State private var showsFlowMenu = false
    @State private var zoom: PrototypeZoom = .fit
    @State private var isFullScreen = false
    /// Full screen keeps the prototype inside the safe area: clear of the camera housing,
    /// the rounded corners and the home indicator. Chosen in the ⋮ menu each time.
    @State private var fullScreenSafeArea = false
    @State private var showsViewMode = false
    @State private var stage = PrototypeStageHandle()
    /// Penpot's thumbnails panel: the page's boards to pick from.
    @State private var showsBoards = false
    /// "Play automatically", the app's own (Penpot has none): the next board every so many
    /// seconds, after the last the first again, for a stand or a screen nobody touches; 0
    /// is off. Not in comments mode, nor while a sheet covers the player.
    @State private var autoAdvance = 0
    /// When the presenter's panel came (``PresenterPanel``'s timer).
    @State private var presentationStart = Date()
    private static let autoAdvanceChoices = [0, 5, 10, 30, 60]

    // Comments (Penpot's comments mode)
    @State private var isCommenting = false
    @State private var threads: [CommentThread] = []
    /// Bumped when the threads change, so the stage only rebuilds its pins then.
    @State private var threadsRevision = 0
    @State private var profiles: [String: Profile] = [:]
    @State private var selectedThread: CommentThread?
    @State private var newComment: PendingComment?
    @State private var showsThreadList = false
    /// Penpot's "Show comments list" in comments mode: the threads in a sidebar beside the
    /// stage, on wide screens (the board detail and the page canvas share it).
    @AppStorage("comments.showsList") private var showsCommentsList = false
    @State private var commentError: String?
    @State private var commentsTask: Task<Void, Never>?

    /// A tap in comments mode, waiting for its text.
    private struct PendingComment: Identifiable {
        let id = UUID()
        let position: Point
        let frameID: String
    }

    init(fileID: String, teamID: String?, revision: Int?, pages: [CanvasPage],
         initialPageID: String, initialBoardID: String? = nil, title: String,
         thumbnails: [String: String] = [:]) {
        self.fileID = fileID
        self.teamID = teamID
        self.revision = revision
        self.pages = pages
        self.title = title
        self.thumbnails = thumbnails
        _selectedPageID = State(initialValue: initialPageID)
        _startBoardID = State(initialValue: initialBoardID)
    }

    @Environment(LiveFile.self) private var live: LiveFile?

    private var client: PenpotClient? { shareLinkClient ?? appState.client }
    private var isShareLink: Bool { shareLinkClient != nil }

    private var currentPageName: String {
        pages.first { $0.id == selectedPageID }?.name ?? title
    }

    /// "Done" becomes an X where the page's name doesn't fit beside it
    /// (``NavigationBarFit``).
    private var compactBar: Bool {
        guard let barWidth else { return false }
        return !NavigationBarFit.titleFits(currentPageName, chevron: pages.count > 1,
                                          leading: .text(.appLocalized("Done")),
                                          trailingIcons: isShareLink ? 1 : 2, width: barWidth)
    }

    private var showsCommentSidebar: Bool {
        isCommenting && !isFullScreen && !isShareLink && WideLayout.isWide(barWidth) && showsCommentsList
    }

    /// The presenter's panel (``PresenterPanel``): the prototype is on an external display,
    /// the phone drives it. Full screen and comments mode show what they always do.
    private var showsPresenter: Bool {
        (ExternalDisplay.shared.isConnected || Self.simulatesPresenter) && settings.prototypeOnExternalDisplay
            && settings.prototypePresenterView && !isFullScreen && !isCommenting && model != nil
    }

    /// Debug builds take `-SimulatePresenter YES`: the panel without a display, which the
    /// Simulator only adds from its menu.
    private static var simulatesPresenter: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "SimulatePresenter")
        #else
        false
        #endif
    }

    /// The threads on the board on screen, as the presenter's notes; nil for a share link.
    private var currentThreads: [CommentThread]? {
        guard !isShareLink else { return nil }
        guard let model, let id = currentBoardID, let board = model.board(id) else { return [] }
        return pins.filter { PinMath.thread($0, isOn: board, pageBoardIDs: model.rootBoardIDs) }
            .sorted { ($0.seqn ?? 0) < ($1.seqn ?? 0) }
    }

    /// The page's threads, as the comment filters let them show.
    private var pins: [CommentThread] {
        settings.commentFilters.apply(threads.filter { $0.pageId == selectedPageID },
                                      profileID: appState.profile?.id)
    }

    var body: some View {
        playerBody
            .penpotShortcuts(isActive: !isCovered, shortcuts)
            // Handoff: the board playing in Penpot's view mode on the Mac; a share link's
            // player hands over the link itself (``SharedLinkView``).
            .handoff(shareLinkClient == nil
                     ? Handoff.viewModeURL(server: appState.client?.baseURL, fileID: fileID,
                                           pageID: selectedPageID, boardID: currentBoardID)
                     : nil, title: title)
    }

    /// A sheet or another screen is over this one: the keyboard is theirs.
    private var isCovered: Bool {
        showsViewMode || showsThreadList || selectedThread != nil || newComment != nil || commentError != nil
    }

    /// Penpot's view mode shortcuts.
    private var shortcuts: [PenpotShortcut: () -> Void] {
        var actions: [PenpotShortcut: () -> Void] = [
            .zoomIn: { stage.view?.zoom(by: PenpotShortcut.zoomStep) },
            .zoomOut: { stage.view?.zoom(by: 1 / PenpotShortcut.zoomStep) },
            .resetZoom: { setZoom(.actual) },
            .zoomStyle: { setZoom(zoom == .fit ? .fill : .fit) },
            .fullScreen: { if isFullScreen { withAnimation { isFullScreen = false } } else { enterFullScreen(safeArea: false) } },
            .previousBoard: { stage.view?.step(by: -1) },
            .nextBoard: { stage.view?.step(by: 1) },
            // Penpot's interactions section: out of the comments again.
            .play: { withAnimation { isCommenting = false } },
            .cancel: {
                if isFullScreen {
                    withAnimation { isFullScreen = false }
                } else if isCommenting {
                    withAnimation { isCommenting = false }
                } else {
                    dismiss()
                }
            },
        ]
        if !isShareLink, !isFullScreen {
            actions[.comments] = { withAnimation { isCommenting = true } }
        }
        return actions
    }

    /// Also where the style is the chosen one already, but the board was zoomed since.
    private func setZoom(_ style: PrototypeZoom) {
        zoom = style
        stage.view?.zoom(to: style)
    }

    private var playerBody: some View {
        NavigationStack {
            // The board picker sits below the stage, not over it: a SwiftUI view over the
            // hosted UIKit stage doesn't get its taps.
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    stageArea
                    // As in Penpot's view mode, only in comments mode; full screen shows the
                    // prototype alone.
                    if showsCommentSidebar {
                        Divider()
                        CommentListSidebar(threads: threads, fileID: fileID, profiles: profiles, boardID: "",
                                           pageID: selectedPageID, onSelect: showThread) {
                            withAnimation { showsCommentsList = false }
                        }
                        .frame(width: WideLayout.sidebarWidth(in: barWidth))
                    } else if showsPresenter, WideLayout.isWide(barWidth), let model {
                        Divider()
                        presenterPanel(model, isSidebar: true)
                            .frame(width: WideLayout.sidebarWidth(in: barWidth))
                    }
                }
                if showsPresenter, !WideLayout.isWide(barWidth), let model {
                    Divider()
                    presenterPanel(model, isSidebar: false)
                }
                if showsBoards, let model, !model.viewerBoards.isEmpty {
                    boardStrip(model)
                        .transition(.move(edge: .bottom))
                }
            }
            .background(Color.penpotPage.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                if isCommenting && !isFullScreen {
                    Text("Tap the board to place a comment")
                        .font(.workSans(.footnote))
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(.thinMaterial)
                }
            }
            .trackingWidth($barWidth)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { DoneButton(compact: compactBar) { dismiss() } }
                ToolbarItem(placement: .principal) { pageSwitcher }
                // Where the page's name lacks room, comments are in the menu too, except
                // the way out of comments mode.
                if !isShareLink, !compactBar || isCommenting {
                    ToolbarItem(placement: .topBarTrailing) { commentsButton }
                }
                ToolbarItem(placement: .topBarTrailing) { optionsMenu }
            }
            .toolbar(isFullScreen ? .hidden : .visible, for: .navigationBar)
        }
        // Within the safe area the strip at the top is free anyway: the status bar stays.
        .statusBarHidden(isFullScreen && !fullScreenSafeArea)
        .persistentSystemOverlays(isFullScreen ? .hidden : .automatic)
        .task(id: selectedPageID) { await loadPage() }
        // Someone changed the page: the model and what changed again, in place.
        .task(id: live?.pageRevision(selectedPageID)) { await reloadLivePage() }
        .task { await loadComments() }
        // "Play automatically": counted from when the board is on screen and drawn.
        .task(id: "\(autoAdvance) \(currentBoardID ?? "") \(isRendering) \(isCommenting) \(isCovered)") {
            guard autoAdvance > 0, currentBoardID != nil, !isRendering, !isCommenting, !isCovered else { return }
            try? await Task.sleep(for: .seconds(autoAdvance))
            guard !Task.isCancelled else { return }
            stage.view?.advance()
        }
        // A slideshow or a presentation keeps the device awake.
        .onChange(of: autoAdvance > 0 || showsPresenter, initial: true) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: showsPresenter) { _, shows in if shows { presentationStart = Date() } }
        // Penpot sends no comment events: the threads again every 20 seconds.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, selectedThread == nil, newComment == nil,
                      UIApplication.shared.applicationState == .active else { continue }
                await loadComments()
            }
        }
        .onChange(of: selectedPageID) {
            // The starting board belonged to the first page; another page starts at its flow.
            startBoardID = nil
        }
        .fullScreenCover(isPresented: $showsViewMode) {
            if let baseURL = client?.baseURL {
                PenpotViewModeView(baseURL: baseURL, fileID: fileID, pages: pages,
                                   initialPageID: selectedPageID,
                                   initialFrameID: currentBoardID,
                                   initialIndex: currentBoardID.flatMap {
                                       model?.page.viewerFrameIDs.firstIndex(of: $0)
                                   } ?? 0,
                                   title: title,
                                   shareID: client?.shared?.shareID)
            }
        }
        .sheet(item: $selectedThread) { thread in
            CommentThreadSheet(fileID: fileID, thread: thread, profiles: profiles, teamID: teamID) {
                reloadComments()
            }
        }
        .sheet(item: $newComment) { pending in
            NewCommentSheet(fileID: fileID, pageID: selectedPageID, frameID: pending.frameID,
                            position: pending.position, teamID: teamID) {
                newComment = nil
                reloadComments()
            }
        }
        .sheet(isPresented: $showsThreadList) {
            CommentThreadListSheet(threads: threads, fileID: fileID, profiles: profiles, boardID: "",
                                   pageID: selectedPageID, onSelect: { thread in
                showThread(thread)
            })
        }
        .alert("Something went wrong", isPresented: Binding(get: { commentError != nil },
                                                            set: { if !$0 { commentError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(commentError ?? "")
        }
    }

    /// Full screen runs edge to edge unless it keeps the safe area; in the bar's layout the
    /// stage runs under the home indicator only.
    private var stageIgnoredEdges: Edge.Set {
        guard isFullScreen else { return .bottom }
        return fullScreenSafeArea ? [] : .all
    }

    private func enterFullScreen(safeArea: Bool) {
        fullScreenSafeArea = safeArea
        withAnimation { isFullScreen = true }
    }

    private var stageArea: some View {
            ZStack {
                Color.penpotPage.ignoresSafeArea()
                // Nothing to play where the view mode shows no board, as in Penpot.
                if let model, let renders, startBoard != nil {
                    PrototypeStage(handle: stage, zoom: zoom,
                                   onLoadingChange: { isRendering = $0 },
                                   onBoardChange: { currentBoardID = $0; renderFailed = false },
                                   onOpenURL: { openURL($0) },
                                   onRenderFailed: { renderFailed = true },
                                   isFullScreen: isFullScreen,
                                   showsNavigation: settings.prototypeNavigation,
                                   interactionsMode: settings.prototypeInteractions,
                                   presentsOnExternalDisplay: settings.prototypeOnExternalDisplay,
                                   onExitFullScreen: { withAnimation { isFullScreen = false } },
                                   onShowBoards: { withAnimation { showsBoards.toggle() } },
                                   onFlowMenuChange: { showsFlowMenu = $0 },
                                   isCommenting: isCommenting,
                                   threads: pins,
                                   threadsKey: "\(threadsRevision) \(selectedPageID) \(String(describing: settings.commentFilters))",
                                   onSelectThread: { selectedThread = $0 },
                                   onPlaceComment: { position, frameID in
                                       newComment = PendingComment(position: position, frameID: frameID)
                                   },
                                   onMoveThread: { thread, position, frameID in
                                       Task { await moveThread(thread, to: position, frameID: frameID) }
                                   })
                        .ignoresSafeArea(edges: stageIgnoredEdges)
                        .task(id: model.pageID) {
                            if let start = model.startBoard(preferred: startBoardID) {
                                stage.view?.play(model, renders: renders, from: start)
                            }
                        }
                }
                if loadFailed {
                    ErrorStateView(message: .appLocalized("Couldn't load the presentation.")) {
                        Task { await loadPage() }
                    }
                } else if model != nil, startBoard == nil {
                    // Penpot's "No boards found on the page.": every board of the page is
                    // hidden in the view mode (or there is none), whatever was played from.
                    EmptyStateView(title: "No boards on this page", icon: .board)
                } else if model != nil, !isRendering, renderFailed, currentBoardID == nil {
                    ErrorStateView(message: .appLocalized("Couldn't load the presentation.")) {
                        renderFailed = false
                        if let model, let renders, let start = model.startBoard(preferred: startBoardID) {
                            stage.view?.play(model, renders: renders, from: start)
                        }
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                // Above the flow menu, which has that corner.
                if isLoading { loadingBadge.padding(.bottom, showsFlowMenu ? 46 : 0) }
            }
    }

    private func presenterPanel(_ model: PrototypeModel, isSidebar: Bool) -> some View {
        PresenterPanel(boards: model.viewerBoards.compactMap(model.board), currentID: currentBoardID,
                       threads: currentThreads, fileID: fileID, revision: revision, teamID: teamID,
                       thumbnails: thumbnails, isSidebar: isSidebar,
                       onNext: { stage.view?.step(by: 1) },
                       onSelectThread: { selectedThread = $0 },
                       start: $presentationStart)
    }

    /// Penpot's thumbnails panel (`viewer/thumbnails.cljs`).
    private func boardStrip(_ model: PrototypeModel) -> some View {
        PrototypeBoardStrip(boards: model.viewerBoards.compactMap(model.board),
                            currentID: currentBoardID, fileID: fileID, revision: revision,
                            teamID: teamID, thumbnails: thumbnails,
                            onSelect: { stage.view?.go(to: $0) },
                            onClose: { withAnimation { showsBoards = false } })
    }

    /// Penpot's comments mode: pins on the board, a tap places a comment.
    private var commentsButton: some View {
        Button {
            withAnimation { isCommenting.toggle() }
        } label: {
            AppIcon.comments.image
                .foregroundStyle(isCommenting ? Color.penpotAccent : Color.primary)
        }
        .accessibilityLabel("Comments")
        .accessibilityAddTraits(isCommenting ? .isSelected : [])
    }

    /// The page or a board is still loading.
    private var isLoading: Bool {
        guard !loadFailed else { return false }
        guard model != nil else { return true }
        return isRendering && startBoard != nil
    }

    /// Where the page starts playing; nil only when it has no board to play at all.
    private var startBoard: String? {
        model?.startBoard(preferred: startBoardID)
    }

    /// Never over the middle of the design: a small pencil in the corner the navigation
    /// leaves free, in line with the counter and styled like its buttons.
    private var loadingBadge: some View {
        PencilLoaderView()
            .frame(width: 36)
            .frame(width: 56, height: 38)
            .background(Color.penpotPage, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.penpotSurface))
            .padding(8)
    }

    private var renders: BoardRenders? {
        guard let client else { return nil }
        // Root boards by what changed; a nested viewer frame, drawn on its own, with its page.
        var revisions: [String: Int] = [:]
        if let live, let model {
            let pageRevision = live.pageRevision(selectedPageID)
            for id in model.viewerBoards {
                revisions[id] = model.rootBoardIDs.contains(id) ? live.revision(of: id) : pageRevision
            }
        }
        return BoardRenders(client: client, fileID: fileID, revision: revision,
                            profileID: appState.profile?.id ?? UUID().uuidString.lowercased(),
                            teamID: teamID, boardRevisions: revisions,
                            pageRevision: live?.pageRevision(selectedPageID))
    }

    private func reloadLivePage() async {
        guard let client, live?.pageRevision(selectedPageID) != nil,
              model?.pageID == selectedPageID,
              let page = try? await client.page(fileID: fileID, pageID: selectedPageID),
              !Task.isCancelled else { return }
        let updated = PrototypeModel(pageID: selectedPageID, page: page)
        model = updated
        if let renders { stage.view?.update(updated, renders: renders) }
    }

    private func loadPage() async {
        guard let client else { return }
        loadFailed = false
        if model?.pageID != selectedPageID { model = nil }
        currentBoardID = nil
        do {
            let page = try await client.page(fileID: fileID, pageID: selectedPageID, revision: revision)
            guard !Task.isCancelled else { return }
            model = PrototypeModel(pageID: selectedPageID, page: page)
        } catch {
            guard !Task.isCancelled else { return }
            if case PenpotError.unauthorized = error, !isShareLink { appState.logout() }
            loadFailed = true
        }
    }

    // MARK: Comments

    private func reloadComments() {
        commentsTask?.cancel()
        commentsTask = Task { await loadComments() }
    }

    private func loadComments() async {
        guard !isShareLink, let client else { return }
        // "Only yours" and "Mentions" need the profile id.
        if let teamID { await appState.resolveProfileIfNeeded(teamID: teamID) }
        do {
            async let threadsTask = client.commentThreads(fileID: fileID)
            async let profilesTask = client.commentProfiles(fileID: fileID)
            let fetched = try await threadsTask
            let fetchedProfiles = (try? await profilesTask) ?? [:]
            guard !Task.isCancelled else { return }
            threads = fetched
            profiles = fetchedProfiles
            threadsRevision += 1
        } catch {
            guard !Task.isCancelled else { return }
            if case PenpotError.unauthorized = error { appState.logout() }
        }
    }

    /// Puts the pin where it was dropped at once, then saves it with the board it is on;
    /// on failure only this pin goes back.
    private func moveThread(_ thread: CommentThread, to position: Point, frameID: String) async {
        guard !isShareLink, let client,
              let index = threads.firstIndex(where: { $0.id == thread.id }) else { return }
        commentsTask?.cancel()
        let previous = threads[index].position
        threads[index].position = position
        threadsRevision += 1
        do {
            try await client.updateThreadPosition(id: thread.id, frameID: frameID, position: position)
            reloadComments()
        } catch {
            if let index = threads.firstIndex(where: { $0.id == thread.id }) {
                threads[index].position = previous
                threadsRevision += 1
            }
            if case PenpotError.unauthorized = error {
                appState.logout()
            } else {
                commentError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// A thread picked from the file's list: its board, when the viewer has it, with the
    /// pins showing, and the thread open.
    private func showThread(_ thread: CommentThread) {
        if thread.pageId == selectedPageID, let model,
           let boardID = model.viewerBoards.first(where: { id in
               model.board(id).map { PinMath.thread(thread, isOn: $0, pageBoardIDs: model.rootBoardIDs) } ?? false
           }) {
            stage.view?.go(to: boardID)
            withAnimation { isCommenting = true }
        }
        selectedThread = thread
    }

    // MARK: Chrome

    private var optionsMenu: some View {
        Menu {
            PenpotMenuChoices(selection: $zoom, options: [
                (value: .fit, label: Text("Fit - Scale down to fit")),
                (value: .fill, label: Text("Fill - Scale to fill")),
                (value: .actual, label: Text(1.0, format: .percent)),
            ])
            Section("Interactions") {
                PenpotMenuChoices(selection: Bindable(settings).prototypeInteractions, options: [
                    (value: PrototypeInteractionsMode.hide, label: Text("Don't show interactions")),
                    (value: PrototypeInteractionsMode.show, label: Text("Show interactions")),
                    (value: PrototypeInteractionsMode.showOnClick, label: Text("Show interactions on click")),
                ])
            }
            Divider()
            Button { enterFullScreen(safeArea: false) } label: { Text("Full screen") }
            Button { enterFullScreen(safeArea: true) } label: { Text("Full screen within safe area") }
            Button { settings.prototypeNavigation.toggle() } label: {
                PenpotMenuCheckLabel(label: Text("Navigation buttons"), isOn: settings.prototypeNavigation)
            }
            Button { withAnimation { showsBoards.toggle() } } label: {
                PenpotMenuCheckLabel(label: Text("Boards"), isOn: showsBoards)
            }
            // A display by cable or AirPlay: the prototype alone on it, or the phone mirrored.
            if ExternalDisplay.shared.isConnected {
                Button { settings.prototypeOnExternalDisplay.toggle() } label: {
                    PenpotMenuCheckLabel(label: Text("Show on external display"),
                                         isOn: settings.prototypeOnExternalDisplay)
                }
                if settings.prototypeOnExternalDisplay {
                    Button { withAnimation { settings.prototypePresenterView.toggle() } } label: {
                        PenpotMenuCheckLabel(label: Text("Presenter view"), isOn: settings.prototypePresenterView)
                    }
                }
            }
            Menu {
                PenpotMenuChoices(selection: $autoAdvance, options: Self.autoAdvanceChoices.map { seconds in
                    (value: seconds, label: seconds == 0 ? Text("Off") : Text(verbatim: autoAdvanceLabel(seconds)))
                })
            } label: {
                Text("Play automatically")
            }
            Divider()
            if !isShareLink {
                if compactBar && !isCommenting {
                    Button { withAnimation { isCommenting = true } } label: {
                        PenpotMenuCheckLabel(label: Text("Comments"), isOn: false)
                    }
                }
                if WideLayout.isWide(barWidth) {
                    // Penpot's view mode: a sidebar beside the stage, in comments mode.
                    Button {
                        withAnimation {
                            showsCommentsList.toggle()
                            if showsCommentsList { isCommenting = true }
                        }
                    } label: {
                        PenpotMenuCheckLabel(label: Text("Show comments list"), isOn: showsCommentsList)
                    }
                } else {
                    Button { showsThreadList = true } label: { Text("Comments in this file") }
                }
            }
            // With the navigation showing, the flows have their own menu at the bottom.
            if let model, !model.flows.isEmpty, !settings.prototypeNavigation {
                Section("Flow starts") {
                    ForEach(model.flows, id: \.id) { flow in
                        Button { stage.view?.start(flow) } label: {
                            Text(verbatim: flow.name ?? "")
                        }
                    }
                }
            }
            Divider()
            Button { showsViewMode = true } label: { Text("Open in Penpot’s view mode") }
        } label: {
            AppIcon.more.image
        }
        .accessibilityLabel("Prototype options")
    }

    /// "5 sec", "1 min", in the app's language.
    private func autoAdvanceLabel(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)
            .locale(locale))
    }

    private var pageSwitcher: some View {
        PageSwitcher(pages: pages, selection: $selectedPageID, fallbackTitle: title, maxWidth: titleRoom)
    }

    /// The room the page's name has once the bar is compact: the X, and ⋮ (comments' button
    /// too while placing comments).
    private var titleRoom: CGFloat? {
        guard compactBar, let barWidth else { return nil }
        return NavigationBarFit.titleRoom(leading: .icon, trailingIcons: !isShareLink && isCommenting ? 2 : 1,
                                          width: barWidth)
    }
}

/// Lets SwiftUI start playback on the UIKit stage it hosts.
@MainActor
final class PrototypeStageHandle {
    weak var view: PrototypeStageView?
}

/// Hosts ``PrototypeStageView`` in SwiftUI.
struct PrototypeStage: UIViewRepresentable {
    let handle: PrototypeStageHandle
    let zoom: PrototypeZoom
    let onLoadingChange: (Bool) -> Void
    let onBoardChange: (String) -> Void
    let onOpenURL: (URL) -> Void
    let onRenderFailed: () -> Void
    let isFullScreen: Bool
    let showsNavigation: Bool
    let interactionsMode: PrototypeInteractionsMode
    let presentsOnExternalDisplay: Bool
    let onExitFullScreen: () -> Void
    let onShowBoards: () -> Void
    let onFlowMenuChange: (Bool) -> Void
    let isCommenting: Bool
    let threads: [CommentThread]
    /// Changes when the pins do: a load, another page or other comment filters.
    let threadsKey: String
    let onSelectThread: (CommentThread) -> Void
    let onPlaceComment: (Point, String) -> Void
    let onMoveThread: (CommentThread, Point, String) -> Void

    final class Coordinator {
        var threadsKey = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PrototypeStageView {
        let view = PrototypeStageView()
        handle.view = view
        return view
    }

    static func dismantleUIView(_ view: PrototypeStageView, coordinator: Coordinator) {
        ExternalDisplay.shared.present(view, isOn: false)
    }

    func updateUIView(_ view: PrototypeStageView, context: Context) {
        handle.view = view
        view.onLoadingChange = onLoadingChange
        view.onBoardChange = onBoardChange
        view.onOpenURL = onOpenURL
        view.onRenderFailed = onRenderFailed
        view.onExitFullScreen = onExitFullScreen
        view.isFullScreen = isFullScreen
        view.showsNavigation = showsNavigation
        view.interactionsMode = interactionsMode
        view.isRightToLeft = context.environment.layoutDirection == .rightToLeft
        view.zoom = zoom
        view.onShowBoards = onShowBoards
        view.onFlowMenuChange = onFlowMenuChange
        view.onSelectThread = onSelectThread
        view.onPlaceComment = onPlaceComment
        view.onMoveThread = onMoveThread
        view.isCommenting = isCommenting
        ExternalDisplay.shared.present(view, isOn: presentsOnExternalDisplay)
        // The pins only change with the threads, not with every update of the player.
        if context.coordinator.threadsKey != threadsKey {
            context.coordinator.threadsKey = threadsKey
            view.threads = threads
        }
    }
}
