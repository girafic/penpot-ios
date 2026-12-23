import SwiftUI
import UIKit

/// Full-screen board with zoom/pan and comment pins overlaid at their canvas positions.
/// Toggle "add" mode to drop a new comment by tapping the board.
///
/// The board shows its thumbnail at once and is replaced by its vector PDF from the
/// exporter as soon as that arrives, so text stays sharp when zoomed in.
///
/// Its Inspect mode is Penpot's (``InspectPanel``): a tap picks the shape under the finger;
/// a touch and hold measures from it to the shape under the finger, Penpot's hover.
/// On a wide screen (an iPad, the iPhone Duo's inner one, landscape) the board has
/// sidebars as in Penpot's view mode: on the left the page's boards, or the layers while
/// inspecting (`inspect/left_sidebar.cljs`) where there is room for both sidebars; on
/// the right the inspect panel, or the comments list (Penpot's "Show comments list").
struct BoardDetailView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    let fileID: String
    let board: Board
    let mediaID: String?
    let baseURL: URL
    /// The file's `revn`, for the exporter-rendered preview when there's no `mediaID`.
    var revision: Int? = nil
    var teamID: String? = nil
    var pages: [CanvasPage] = []
    /// The root boards of this board's page, to tell threads on boards nested in this one
    /// from threads on its neighbours (see ``PinMath/thread(_:isOn:pageBoardIDs:)``).
    var pageBoardIDs: Set<String> = []
    /// The page's boards, for the column of boards on a wide screen, with their thumbnails.
    var pageBoards: [Board] = []
    var thumbnails: [String: String] = [:]
    /// A shape to open on in the Inspect mode: what the file's search found in the board.
    var inspectShapeID: String? = nil
    /// The file, for keeping the board among the favorites.
    var favoriteFile: FileListItem? = nil
    @State private var openedInspect = false

    @Environment(LiveFile.self) private var live: LiveFile?
    /// The board on screen: the one opened, until another is picked in the column.
    @State private var shownBoardID: String?
    @State private var pageWidth: CGFloat?
    @State private var pageHeight: CGFloat = 0

    @State private var inspecting = false
    @State private var inspectBoard: InspectBoard?
    @State private var inspectSelection = ""
    /// The shape the selection is measured against, Penpot's hovered one: picked by a
    /// touch and hold, kept after the finger lifts until the selection changes.
    @State private var measureTargetID: String?
    @State private var inspectTouch: InspectTouch?
    @State private var showMeasureHint = false
    /// A mouse or trackpad pointer is over the board: it measures by hovering.
    @State private var hasPointer = false
    /// How often the measuring hint showed; it stops after three, or once someone measured.
    @AppStorage("inspect.measureHints") private var measureHints = 0
    /// Penpot's "Show guides": the boards' layout grids and the page's guides.
    @AppStorage("board.showsGuides") private var showsGuides = false
    /// The board on its way to the print panel (``BoardPrinting``).
    @State private var printJob: BoardPrintJob?
    /// Penpot's "Show comments list": the threads in a sidebar, on wide screens (the page
    /// canvas and the player share it).
    @AppStorage("comments.showsList") private var showsCommentsList = false
    /// The layer sidebar's collapsed shapes.
    @State private var collapsedLayers: Set<String> = []
    /// The grids and guides of ``inspectBoard``, worked out once per load.
    @State private var layoutGrids: [LayoutGuides.Drawing] = []
    @State private var layoutGuideLines: [(LayoutGuides.Guide, CGPoint, CGPoint)] = []

    /// A finger on the board in the Inspect mode, from touch-down to lift.
    private struct InspectTouch {
        let start: CGPoint
        /// What was measured against before this touch: a pinch takes the hold back.
        let earlierTargetID: String?
        /// Moved too far to be a tap or a hold before the hold began, or a second finger
        /// joined: it pans the zoomed board.
        var moved = false
        /// The board's offset the pan counts from.
        var panOrigin: CGSize?
        var measuring = false
    }
    private static let measureHold: Duration = .milliseconds(350)
    private static let tapSlop: CGFloat = 10

    @State private var threads: [CommentThread] = []
    @State private var profiles: [String: Profile] = [:]
    @State private var selectedThread: CommentThread? = nil
    /// A comment written without a connection, its pin tapped (``CommentOutbox``).
    @State private var pendingSelection: PendingComment?
    @State private var newCommentPosition: Point? = nil
    @State private var addMode = false
    @State private var showCanvas = false
    @State private var showViewMode = false
    @State private var showThreadList = false
    /// Last known viewport size, captured from the GeometryReader so a thread-list jump
    /// can compute the pin-centering transform outside the reader's scope.
    @State private var viewportSize: CGSize = .zero

    /// Transient state of the pin being moved. Lives in `@GestureState` so the
    /// system resets it even when the gesture is cancelled (backgrounding, an
    /// incoming cover) — a pin can never get stuck in the picked-up style.
    private struct PinDrag {
        let threadID: String
        var location: CGPoint?
    }
    @GestureState private var pinDrag: PinDrag? = nil

    // In-flight thread reload; cancelled when a pin move lands so a stale
    // snapshot can't overwrite the fresh position.
    @State private var loadTask: Task<Void, Never>? = nil
    @State private var moveError: String? = nil
    @State private var showMoveHint = false

    /// The board as a vector PDF; `nil` until the exporter delivered it.
    @State private var vectorDocument: CGPDFDocument?
    @State private var isLoadingVector = false

    // Zoom / pan state.
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    /// The drag under way: where it started, and the board's offset then.
    @State private var pan: (start: CGPoint, offset: CGSize)?

    /// The board on screen, with its latest name and geometry when it changed live.
    private var current: Board {
        let id = shownBoardID ?? board.id
        let shown = pageBoards.first { $0.id == id } ?? board
        return live?.board(id) ?? shown
    }

    /// The render revision of the board on screen: the file's, or the one it changed at live.
    private var currentRevision: Int? {
        live?.revision(of: current.id) ?? revision
    }

    private var currentMediaID: String? {
        // A board that changed live is drawn here: Penpot's thumbnail shows the old one.
        if live?.revision(of: current.id) != nil { return nil }
        return current.id == board.id ? (mediaID ?? thumbnails[board.id]) : thumbnails[current.id]
    }

    private var openThreads: [CommentThread] {
        settings.commentFilters.apply(threads.filter(isOnBoard), profileID: appState.profile?.id)
    }

    private func isOnBoard(_ thread: CommentThread) -> Bool {
        PinMath.thread(thread, isOn: current, pageBoardIDs: pageBoardIDs)
    }

    /// Wide enough for a sidebar: an iPad, the iPhone Duo's inner screen, landscape.
    private var isWide: Bool { WideLayout.isWide(pageWidth) }
    private static let sidebarWidth = WideLayout.sidebarWidth
    private static let boardColumnWidth: CGFloat = 200
    /// What the board keeps at least beside the sidebars.
    private static let minimumBoardWidth: CGFloat = 360

    private var rightSidebarWidth: CGFloat { WideLayout.sidebarWidth(in: pageWidth) }
    private var showsCommentSidebar: Bool { isWide && showsCommentsList && !inspecting }
    private var hasRightSidebar: Bool { isWide && (inspecting || showsCommentSidebar) }
    /// Inspecting with room for both of Penpot's sidebars: the layers on the left, the
    /// panel's other tabs on the right.
    private var showsLayerSidebar: Bool {
        inspecting && (pageWidth ?? 0) - 2 * Self.sidebarWidth >= Self.minimumBoardWidth
    }
    private var showsBoardColumn: Bool {
        guard isWide, pageBoards.count > 1, !showsLayerSidebar else { return false }
        let right = hasRightSidebar ? rightSidebarWidth : 0
        return (pageWidth ?? 0) - Self.boardColumnWidth - right >= Self.minimumBoardWidth
    }

    /// The board's name doesn't fit beside the back button and three icons: the icons go
    /// into the ⋮ menu (``NavigationBarFit``).
    private var compactBar: Bool {
        guard let width = pageWidth, width > 0 else { return false }
        return !NavigationBarFit.titleFits(current.name, leading: .back, trailingIcons: 3, width: width)
    }

    /// The pages the player and the live canvas switch between: the file's, or at least
    /// this board's.
    private var playerPages: [CanvasPage] {
        pages.isEmpty ? [CanvasPage(id: current.pageID, name: current.name)] : pages
    }

    var body: some View {
        boardBody
            .penpotShortcuts(isActive: !isCovered, shortcuts)
            .boardPrinting($printJob)
            // Handoff: the board, selected in Penpot's editor on the Mac.
            .handoff(Handoff.workspaceURL(server: baseURL, fileID: fileID, teamID: teamID, pageID: current.pageID,
                                          boardID: current.id), title: current.name)
    }

    /// A sheet or another screen is over this one: the keyboard is theirs.
    private var isCovered: Bool {
        showCanvas || showViewMode || showThreadList || selectedThread != nil || pendingSelection != nil
            || newCommentPosition != nil || moveError != nil || printJob != nil
    }

    /// Penpot's view mode shortcuts.
    private var shortcuts: [PenpotShortcut: () -> Void] {
        var actions: [PenpotShortcut: () -> Void] = [
            .zoomIn: { withAnimation(.easeOut(duration: 0.15)) { zoom(by: PenpotShortcut.zoomStep) } },
            .zoomOut: { withAnimation(.easeOut(duration: 0.15)) { zoom(by: 1 / PenpotShortcut.zoomStep) } },
            .resetZoom: { withAnimation(.easeOut(duration: 0.15)) { zoom(by: 0) } },
            .play: { showViewMode = true },
            .inspect: { withAnimation { toggleInspecting() } },
            .comments: { if isWide { toggleCommentsList() } else { showThreadList = true } },
            .guides: { showsGuides.toggle() },
            .print: printBoard,
        ]
        if pageBoards.count > 1 {
            actions[.previousBoard] = { step(by: -1) }
            actions[.nextBoard] = { step(by: 1) }
        }
        if addMode {
            actions[.cancel] = { withAnimation { addMode = false } }
        } else if inspecting {
            actions[.cancel] = { withAnimation { inspecting = false } }
        }
        return actions
    }

    /// The page's board before or after this one.
    private func step(by offset: Int) {
        guard let index = pageBoards.firstIndex(where: { $0.id == current.id }),
              pageBoards.indices.contains(index + offset) else { return }
        show(pageBoards[index + offset])
    }

    /// Zooms between the fitted board and its largest, around a point given from the middle
    /// of the view, which keeps its place.
    private func zoom(by factor: CGFloat, around anchor: CGSize = .zero) {
        let target = min(max(scale * factor, 1), Self.maximumScale)
        offset = CGSize(width: anchor.width + (offset.width - anchor.width) * target / scale,
                        height: anchor.height + (offset.height - anchor.height) * target / scale)
        scale = target
        lastScale = target
        offset = clamped(offset)
    }

    private static let maximumScale: CGFloat = 6

    @ViewBuilder
    private var boardBody: some View {
        Group {
            if isWide {
                HStack(spacing: 0) {
                    if showsLayerSidebar {
                        layerSidebar
                            .frame(width: Self.sidebarWidth)
                        Divider()
                    } else if showsBoardColumn {
                        boardColumn
                            .frame(width: Self.boardColumnWidth)
                        Divider()
                    }
                    boardArea
                    if inspecting {
                        Divider()
                        inspectPanel
                            .frame(width: rightSidebarWidth)
                    } else if showsCommentSidebar {
                        Divider()
                        commentSidebar
                            .frame(width: rightSidebarWidth)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    boardArea
                    if inspecting {
                        Divider()
                        // The board keeps the larger part, the panel scrolls.
                        inspectPanel
                            .frame(height: max(240, pageHeight * 0.45))
                    }
                }
            }
        }
        .trackingWidth($pageWidth)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = $0 }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // As in Penpot, every board plays, starting here; a page without
            // interactions pages through its boards. Three buttons leave the board's name
            // room; the thread list (with its filter), Inspect and the live canvas are in
            // the menu. Where even that is too long, all of it is, except the way out of
            // placing a comment.
            if !compactBar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showViewMode = true } label: {
                        AppIcon.play.image
                    }
                    .accessibilityLabel("Play prototype")
                }
            }
            if !compactBar || addMode {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation { toggleAddMode() }
                    } label: {
                        (addMode ? AppIcon.closeFilled : AppIcon.addComment).image
                    }
                    .accessibilityLabel(addMode ? "Cancel" : "New Comment")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if compactBar {
                        Button { showViewMode = true } label: {
                            AppIcon.play.label("Play prototype")
                        }
                        if !addMode {
                            Button { withAnimation { toggleAddMode() } } label: {
                                AppIcon.addComment.label("New Comment")
                            }
                        }
                    }
                    Button { withAnimation { toggleInspecting() } } label: {
                        if inspecting {
                            PenpotMenuCheckLabel(label: Text("Inspect"), isOn: true)
                        } else {
                            AppIcon.code.label("Inspect")
                        }
                    }
                    Button { showsGuides.toggle() } label: {
                        AppIcon.layoutGuides.label(showsGuides ? "Hide guides" : "Show guides")
                    }
                    if isWide {
                        // Penpot's view mode: a sidebar beside the board.
                        Button { toggleCommentsList() } label: {
                            PenpotMenuCheckLabel(label: Text("Show comments list"), isOn: showsCommentsList)
                        }
                    } else {
                        Button { showThreadList = true } label: {
                            AppIcon.comments.label("Comments in this file")
                        }
                    }
                    Button { showCanvas = true } label: {
                        AppIcon.expand.label("Open live canvas")
                    }
                    Button(action: printBoard) {
                        AppIcon.printer.label("Print…")
                    }
                    if let favoriteFile {
                        FavoriteMenuButton(file: favoriteFile, board: current)
                    }
                } label: {
                    AppIcon.more.image
                }
                .accessibilityLabel("Options")
            }
        }
        .fullScreenCover(isPresented: $showCanvas) {
            PenpotCanvasView(baseURL: baseURL, fileID: fileID, teamID: teamID,
                             pages: playerPages,
                             initialPageID: current.pageID, title: current.name,
                             nativeView: .board)
        }
        .fullScreenCover(isPresented: $showViewMode) {
            PrototypePlayerView(fileID: fileID, teamID: teamID, revision: revision,
                                pages: playerPages,
                                initialPageID: current.pageID,
                                initialBoardID: current.id,
                                title: current.name, thumbnails: thumbnails)
        }
        .safeAreaInset(edge: .top) {
            if addMode {
                Text("Tap the board to place a comment")
                    .font(.workSans(.footnote))
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(.thinMaterial)
            } else if showMoveHint {
                Text("Touch and hold a pin to move it")
                    .font(.workSans(.footnote))
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(.thinMaterial)
            }
        }
        .onChange(of: inspectSelection) { _, selection in
            measureTargetID = nil
            if inspecting, selection != current.id { offerMeasureHint() }
        }
        .onChange(of: inspecting) { _, isOn in
            if !isOn { measureTargetID = nil; showMeasureHint = false }
        }
        .task { await load() }
        .onAppear {
            guard let inspectShapeID, !openedInspect else { return }
            openedInspect = true
            inspecting = true
            inspectSelection = inspectShapeID
        }
        .task(id: "\(current.id)|\(currentRevision ?? 0)") { await loadVector() }
        .task(id: "\(current.id)|\(currentRevision ?? 0)|\(inspecting || showsGuides)") { await loadInspectBoard() }
        // Penpot sends no comment events, so threads are fetched again while the board is open.
        .task { await pollComments() }
        .penpotRefreshable { await load() }
        .sheet(item: $selectedThread) { thread in
            CommentThreadSheet(fileID: fileID, thread: thread, profiles: profiles,
                               teamID: teamID) {
                reload()
            }
        }
        .sheet(isPresented: $showThreadList) {
            CommentThreadListSheet(threads: threads, fileID: fileID, profiles: profiles, boardID: current.id,
                                   belongsToBoard: isOnBoard) { thread in
                focusThread(thread)
            }
        }
        .sheet(isPresented: Binding(get: { newCommentPosition != nil },
                                    set: { if !$0 { newCommentPosition = nil } })) {
            if let position = newCommentPosition {
                NewCommentSheet(fileID: fileID,
                                pageID: current.pageID,
                                frameID: current.id,
                                position: position,
                                teamID: teamID,
                                onQueued: { newCommentPosition = nil }) {
                    newCommentPosition = nil
                    reload()
                    withAnimation { showMoveHint = true }
                    Task {
                        try? await Task.sleep(for: .seconds(4))
                        withAnimation { showMoveHint = false }
                    }
                }
            }
        }
        .alert("Something went wrong", isPresented: moveErrorAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(moveError ?? "")
        }
        .alert(pendingSelection?.failure == nil ? "Not sent yet" : "Couldn't be sent",
               isPresented: Binding(get: { pendingSelection != nil }, set: { if !$0 { pendingSelection = nil } }),
               presenting: pendingSelection) { item in
            Button("Send now") {
                guard let client = appState.client else { return }
                Task { await CommentOutbox.shared.send(client: client, accountID: item.accountID, only: item.id) }
            }
            Button("Delete", role: .destructive) { CommentOutbox.shared.remove(item.id) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(verbatim: [String(CommentMention.attributedString(from: item.content).characters), item.failure]
                .compactMap { $0 }.joined(separator: "\n\n"))
        }
        // Waiting comments went out: they are threads now.
        .onChange(of: CommentOutbox.shared.sentRevision) { reload() }
    }

    /// The board, zoomable, with its pins, or the inspect selection over it.
    private var boardArea: some View {
        GeometryReader { geo in
            let fitted = PinMath.fittedSize(selrect: current.selrect, in: geo.size)
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                    .background(ScrollPan { distance in
                        offset = clamped(CGSize(width: offset.width + distance.width,
                                                height: offset.height + distance.height))
                    } onZoom: { zoom(by: $0, around: $1) })
                boardLayer(fitted: fitted)
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(zoomAndPan, including: addMode || inspecting ? .subviews : .all)
                if showsGuides {
                    LayoutGuidesOverlay(drawings: layoutGrids, guides: layoutGuideLines,
                                        transform: canvasTransform(fitted: fitted, in: geo.size))
                }
                if inspecting, let inspectBoard {
                    InspectOverlay(board: inspectBoard, selectedID: inspectSelection,
                                   targetID: measureTargetID,
                                   transform: canvasTransform(fitted: fitted, in: geo.size))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .coordinateSpace(name: Self.boardArea)
            // Beside the board too: above the inspect panel it is too narrow for two fingers.
            .simultaneousGesture(magnify, including: inspecting ? .all : .subviews)
            .overlay(alignment: .top) {
                // Over the board, not above it: a board moving when the hint goes would put
                // another layer under a finger that is measuring.
                if showMeasureHint && inspecting {
                    Text("Touch and hold another layer to measure the distance to it")
                        .font(.workSans(.footnote))
                        .multilineTextAlignment(.center)
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(.thinMaterial)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isLoadingVector {
                    PencilLoaderView()
                        .frame(width: 36)
                        .padding(16)
                }
            }
            .onAppear { viewportSize = geo.size }
            .onChange(of: geo.size) { _, newSize in
                viewportSize = newSize
                offset = clamped(offset)
            }
            // A zoomed board ends where its column does: neither drawn over a sidebar nor
            // taking its taps. Under the bars it goes on.
            .clipShape(ColumnShape(insets: geo.safeAreaInsets))
            .contentShape(Rectangle())
        }
        // The board pans and zooms by gesture, so the page has no scroll view; the inspect
        // panel's comes after this one.
        .navigationChromeFollowsAppearance()
    }

    @ViewBuilder
    private var inspectPanel: some View {
        if let inspectBoard {
            InspectPanel(board: inspectBoard, selectedID: $inspectSelection,
                         exportTarget: .init(fileID: fileID, pageID: current.pageID, teamID: teamID),
                         showsLayersTab: !showsLayerSidebar) {
                withAnimation { inspecting = false }
            }
        } else {
            ZStack {
                Color.penpotPage
                PencilLoaderView().frame(width: 44)
            }
        }
    }

    /// Penpot's left sidebar of the view mode's Inspect: the board's layers.
    @ViewBuilder
    private var layerSidebar: some View {
        if let inspectBoard {
            // The panel beside it shows the selection, so a second tap has nothing to open.
            InspectLayerList(board: inspectBoard, selectedID: $inspectSelection, collapsed: $collapsedLayers) {}
                .background(Color.penpotPage)
        } else {
            Color.penpotPage
        }
    }

    /// Penpot's comments sidebar: the file's threads, this board's first.
    private var commentSidebar: some View {
        CommentListSidebar(threads: threads, fileID: fileID, profiles: profiles, boardID: current.id,
                           belongsToBoard: isOnBoard, onSelect: focusThread) {
            withAnimation { showsCommentsList = false }
        }
    }

    /// The page's boards, a tap away (wide screens only).
    private var boardColumn: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(pageBoards) { item in
                        let isCurrent = item.id == current.id
                        Button { show(item) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                BoardImage(fileID: fileID,
                                           revision: live?.revision(of: item.id) ?? revision,
                                           board: live?.board(item.id) ?? item,
                                           mediaID: live?.revision(of: item.id) == nil ? thumbnails[item.id] : nil,
                                           baseURL: baseURL, teamID: teamID,
                                           staleMediaID: thumbnails[item.id])
                                    .frame(height: 96)
                                    .frame(maxWidth: .infinity)
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(.systemBackground)))
                                    .overlay(RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(isCurrent ? Color.penpotAccent : Color(.separator),
                                                      lineWidth: isCurrent ? 2 : 1))
                                Text(verbatim: (live?.board(item.id) ?? item).name)
                                    .font(.workSans(.caption, weight: isCurrent ? .semibold : .regular))
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        .draggableBoard(live?.board(item.id) ?? item) { renders(of: item) }
                        .id(item.id)
                    }
                }
                .padding(12)
            }
            .background(Color.penpotPage)
            .onAppear { proxy.scrollTo(current.id, anchor: .center) }
        }
    }

    private func show(_ item: Board) {
        guard item.id != current.id else { return }
        vectorDocument = nil
        scale = 1; lastScale = 1; offset = .zero; pan = nil
        addMode = false
        shownBoardID = item.id
        inspectSelection = item.id
    }

    private func toggleAddMode() {
        addMode.toggle()
        if addMode { inspecting = false }
    }

    /// The comments list and the inspect panel share the right sidebar.
    private func toggleCommentsList() {
        withAnimation {
            showsCommentsList.toggle()
            if showsCommentsList { inspecting = false }
        }
    }

    private func toggleInspecting() {
        inspecting.toggle()
        if inspecting {
            addMode = false
            inspectSelection = current.id
        }
    }

    /// Canvas coordinates to the board area's: fitted into it, then zoomed and panned
    /// around its centre like the board layer.
    private func canvasTransform(fitted: CGSize, in size: CGSize) -> CGAffineTransform {
        let rect = current.selrect
        guard rect.width > 0 else { return .identity }
        let k = fitted.width / rect.width * scale
        let tx = size.width / 2 + offset.width - rect.x * k - fitted.width / 2 * scale
        let ty = size.height / 2 + offset.height - rect.y * k - fitted.height / 2 * scale
        return CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: tx, ty: ty)
    }

    /// New threads waiting in ``CommentOutbox`` placed on this board (a nested frame's
    /// too: their position is inside it).
    private var pendingThreads: [PendingComment] {
        let rect = current.selrect
        return CommentOutbox.shared.threads(accountID: appState.accountID, fileID: fileID, pageID: current.pageID)
            .filter { item in
                guard case .thread(_, let frameID, let position) = item.target else { return false }
                return frameID == current.id
                    || (position.x >= rect.x && position.x <= rect.x + rect.width
                        && position.y >= rect.y && position.y <= rect.y + rect.height)
            }
    }

    private var moveErrorAlert: Binding<Bool> {
        Binding(get: { moveError != nil }, set: { if !$0 { moveError = nil } })
    }

    @ViewBuilder
    private func boardLayer(fitted: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            BoardImage(fileID: fileID, revision: currentRevision, board: current,
                       mediaID: currentMediaID, baseURL: baseURL, rendersMissingPreview: false,
                       teamID: teamID)
                .frame(width: fitted.width, height: fitted.height)
                .opacity(vectorDocument == nil ? 1 : 0)
            if let vectorDocument {
                BoardVectorView(document: vectorDocument)
                    .frame(width: fitted.width, height: fitted.height)
                    .transition(.opacity)
            }

            // Comments written without a connection, waiting to be sent.
            ForEach(inspecting ? [] : pendingThreads) { item in
                if case .thread(_, _, let position) = item.target {
                    let norm = PinMath.normalized(position: position, in: current.selrect)
                    PendingPinView(item: item)
                        .position(x: norm.x * fitted.width, y: norm.y * fitted.height)
                        .onTapGesture { pendingSelection = item }
                }
            }

            // Penpot's inspect shows no comments.
            ForEach(inspecting ? [] : openThreads) { thread in
                if let position = thread.position {
                    let norm = PinMath.normalized(position: position, in: current.selrect)
                    let restingPoint = CGPoint(x: norm.x * fitted.width, y: norm.y * fitted.height)
                    let isDragged = pinDrag?.threadID == thread.id
                    CommentPinView(thread: thread)
                        .scaleEffect(isDragged ? 1.3 : 1)
                        .shadow(radius: isDragged ? 6 : 0)
                        .position(isDragged ? (pinDrag?.location ?? restingPoint) : restingPoint)
                        .onTapGesture { selectedThread = thread }
                        .gesture(movePinGesture(thread: thread, fitted: fitted))
                        .animation(.easeOut(duration: 0.15), value: isDragged)
                }
            }
        }
        .frame(width: fitted.width, height: fitted.height)
        .contentShape(Rectangle())
        .coordinateSpace(name: Self.boardSpace)
        .gesture(placeCommentGesture(fitted: fitted), including: addMode ? .all : .subviews)
        .gesture(inspectGesture(fitted: fitted), including: inspecting ? .all : .subviews)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let location): hover(at: location, fitted: fitted)
            case .ended: hover(at: nil, fitted: fitted)
            }
        }
    }

    /// A pointer does what it does in Penpot: it measures from the selection to the shape
    /// it is over, and to the board again once it is gone.
    private func hover(at location: CGPoint?, fitted: CGSize) {
        guard inspecting, inspectTouch == nil else { return }
        guard let location else {
            hasPointer = false
            measureTargetID = nil
            return
        }
        hasPointer = true
        if showMeasureHint { withAnimation { showMeasureHint = false } }
        measure(at: canvasPoint(location, fitted: fitted), byTouch: false)
    }

    /// Inspect: a tap picks the innermost shape under it (``InspectBoard/shape(at:)``), as a
    /// click does in Penpot. A touch and hold measures from the selection to the shape under
    /// the finger, Penpot's hover, and sliding on measures to the shapes it passes; the last
    /// one stays measured after the finger lifts. A finger that moves before the hold pans
    /// the zoomed board. One drag gesture tells them apart, so the hold can start where the
    /// finger is: a sequenced `LongPressGesture` learns the place only once the finger moves.
    /// It counts in the board area's space: the board's own is zoomed (a finger's way would
    /// be shorter there) and moves under a panning finger.
    private func inspectGesture(fitted: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.boardArea))
            .onChanged { value in
                // A touch whose end never arrived (a cancelled gesture) has another start.
                if inspectTouch?.start != value.startLocation {
                    inspectTouch = InspectTouch(start: value.startLocation, earlierTargetID: measureTargetID)
                    let start = value.startLocation
                    Task { @MainActor in
                        try? await Task.sleep(for: Self.measureHold)
                        guard let touch = inspectTouch, touch.start == start,
                              !touch.moved, !touch.measuring else { return }
                        inspectTouch?.measuring = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        measure(at: canvasPoint(inArea: start, fitted: fitted))
                    }
                }
                guard let touch = inspectTouch else { return }
                if touch.measuring {
                    measure(at: canvasPoint(inArea: value.location, fitted: fitted))
                } else if touch.moved
                            || hypot(value.translation.width, value.translation.height) > Self.tapSlop {
                    inspectTouch?.moved = true
                    let origin = touch.panOrigin ?? CGSize(width: offset.width - value.translation.width,
                                                           height: offset.height - value.translation.height)
                    inspectTouch?.panOrigin = origin
                    offset = clamped(CGSize(width: origin.width + value.translation.width,
                                            height: origin.height + value.translation.height))
                }
            }
            .onEnded { value in
                defer { inspectTouch = nil }
                guard let touch = inspectTouch, !touch.measuring, !touch.moved,
                      let point = canvasPoint(inArea: value.location, fitted: fitted) else { return }
                let picked = inspectBoard?.shape(at: point) ?? current.id
                if picked == inspectSelection { measureTargetID = nil }
                inspectSelection = picked
                UISelectionFeedbackGenerator().selectionChanged()
            }
    }

    /// A second finger makes a pinch of an inspecting touch: it neither taps nor measures,
    /// not even where two fingers rested long enough for the hold.
    private func endInspectTouch() {
        guard let touch = inspectTouch, !touch.moved else { return }
        if touch.measuring { measureTargetID = touch.earlierTargetID }
        inspectTouch?.measuring = false
        inspectTouch?.moved = true
    }

    /// Measures against the shape at `point` on the canvas; the selection itself or the board
    /// measure against the board, as without a hovered shape.
    private func measure(at point: CGPoint?, byTouch: Bool = true) {
        guard let inspectBoard, let point else { return }
        let picked = inspectBoard.shape(at: point)
        let target = picked == inspectSelection || picked == current.id ? nil : picked
        guard target != measureTargetID else { return }
        measureTargetID = target
        // A pointer needs no hint, and no tap under a finger that isn't there.
        guard byTouch else { return }
        if target != nil {
            measureHints = Self.measureHintLimit
            withAnimation { showMeasureHint = false }
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// A point on the fitted board in canvas coordinates.
    private func canvasPoint(_ location: CGPoint, fitted: CGSize) -> CGPoint? {
        guard fitted.width > 0, fitted.height > 0 else { return nil }
        let rect = current.selrect
        return CGPoint(x: rect.x + location.x / fitted.width * rect.width,
                       y: rect.y + location.y / fitted.height * rect.height)
    }

    /// A point in the board area in canvas coordinates.
    private func canvasPoint(inArea location: CGPoint, fitted: CGSize) -> CGPoint? {
        guard fitted.width > 0, fitted.height > 0 else { return nil }
        return location.applying(canvasTransform(fitted: fitted, in: viewportSize).inverted())
    }

    private static let measureHintLimit = 3

    /// Says how to measure when a layer is picked, the first three times, until someone did.
    private func offerMeasureHint() {
        guard measureHints < Self.measureHintLimit, !showMeasureHint, !addMode, !showMoveHint, !hasPointer else { return }
        measureHints += 1
        withAnimation { showMeasureHint = true }
        Task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation { showMeasureHint = false }
        }
    }

    private static let boardSpace = "board"
    private static let boardArea = "boardArea"

    /// Touch and hold a pin to pick it up, drag it to a new spot, release to save.
    /// The hold gate is deliberate: a plain drag would claim any pan or pinch that
    /// happens to start on a pin (child gestures beat the ancestor's zoomAndPan)
    /// and silently persist an accidental move.
    private func movePinGesture(thread: CommentThread, fitted: CGSize) -> some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0,
                                           coordinateSpace: .named(Self.boardSpace)))
            .updating($pinDrag) { value, state, _ in
                switch value {
                case .first(true):
                    if state == nil {
                        state = PinDrag(threadID: thread.id, location: nil)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                case .second(true, let drag):
                    // Clamp the live position to the board so the preview always
                    // matches what release will persist.
                    let location = drag.map { Self.clamp($0.location, to: fitted) }
                    state = PinDrag(threadID: thread.id,
                                    location: location ?? state?.location)
                default:
                    break
                }
            }
            .onEnded { value in
                guard case .second(true, let drag?) = value,
                      fitted.width > 0, fitted.height > 0 else { return }
                let clamped = Self.clamp(drag.location, to: fitted)
                let norm = CGPoint(x: clamped.x / fitted.width,
                                   y: clamped.y / fitted.height)
                let position = PinMath.canvasPosition(normalized: norm, in: current.selrect)
                Task { await moveThread(thread, to: position) }
            }
    }

    private static func clamp(_ point: CGPoint, to size: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), size.width),
                y: min(max(point.y, 0), size.height))
    }

    /// Optimistically repositions the pin, then persists it. On failure only this
    /// pin's position is reverted (a whole-array snapshot would clobber changes
    /// that landed while the request was in flight) and the error is surfaced.
    private func moveThread(_ thread: CommentThread, to position: Point) async {
        guard let client = appState.client else { return }
        // A fetch started before the move still carries the old position — cancel
        // it so its stale snapshot can't land after the optimistic write.
        loadTask?.cancel()
        guard let index = threads.firstIndex(where: { $0.id == thread.id }) else { return }
        let previousPosition = threads[index].position
        threads[index].position = position
        do {
            try await client.updateThreadPosition(id: thread.id, frameID: current.id, position: position)
        } catch {
            if let index = threads.firstIndex(where: { $0.id == thread.id }) {
                threads[index].position = previousPosition
            }
            if case PenpotError.unauthorized = error {
                appState.logout()
            } else {
                moveError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func placeCommentGesture(fitted: CGSize) -> some Gesture {
        SpatialTapGesture(coordinateSpace: .local).onEnded { value in
            let norm = CGPoint(x: value.location.x / fitted.width,
                               y: value.location.y / fitted.height)
            newCommentPosition = PinMath.canvasPosition(normalized: norm, in: current.selrect)
            addMode = false
        }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                endInspectTouch()
                scale = min(max(lastScale * value.magnification, 1), Self.maximumScale)
                offset = clamped(offset)
            }
            .onEnded { _ in lastScale = scale }
    }

    private var zoomAndPan: some Gesture {
        let drag = DragGesture()
            .onChanged { value in
                if pan?.start != value.startLocation { pan = (value.startLocation, offset) }
                let from = pan?.offset ?? offset
                offset = clamped(CGSize(width: from.width + value.translation.width,
                                        height: from.height + value.translation.height))
            }
            .onEnded { _ in pan = nil }
        return magnify.simultaneously(with: drag)
    }

    /// The offset as far as the board on screen may move at its zoom.
    private func clamped(_ offset: CGSize) -> CGSize {
        PinMath.clampedOffset(offset, fitted: PinMath.fittedSize(selrect: current.selrect, in: viewportSize),
                              scale: scale, in: viewportSize)
    }

    /// Zooms/pans the board so `thread`'s pin lands at screen center, or as near to it as
    /// the board's edge allows, then opens the thread — closing the sheet leaves the board
    /// there. Threads on other boards (from the file-wide list) just open.
    private func focusThread(_ thread: CommentThread) {
        defer { selectedThread = thread }
        guard isOnBoard(thread), let position = thread.position,
              viewportSize.width > 0, viewportSize.height > 0 else { return }
        let fitted = PinMath.fittedSize(selrect: current.selrect, in: viewportSize)
        let norm = PinMath.normalized(position: position, in: current.selrect)
        let targetScale = max(scale, 2)
        // The layer scales around its center, so the pin's offset from that center —
        // scaled — is what the translation must cancel out.
        let pinOffset = CGSize(width: (norm.x - 0.5) * fitted.width * targetScale,
                               height: (norm.y - 0.5) * fitted.height * targetScale)
        withAnimation(.easeInOut(duration: 0.3)) {
            scale = targetScale
            lastScale = targetScale
            offset = clamped(CGSize(width: -pinOffset.width, height: -pinOffset.height))
            pan = nil
        }
    }

    private func load() async {
        guard let client = appState.client else { return }
        // "Only yours"/"Mentions" need the profile id, which a cold session restore may
        // not have yet (get-profile is Cloudflare-blocked; recovered via team members).
        if let teamID {
            await appState.resolveProfileIfNeeded(teamID: teamID)
        }
        do {
            async let threadsTask = client.commentThreads(fileID: fileID)
            async let profilesTask = client.commentProfiles(fileID: fileID)
            let fetchedThreads = try await threadsTask
            let fetchedProfiles = (try? await profilesTask) ?? [:]
            guard !Task.isCancelled else { return }
            threads = fetchedThreads
            profiles = fetchedProfiles
        } catch {
            guard !Task.isCancelled else { return }
            if case PenpotError.unauthorized = error { appState.logout() }
        }
    }

    /// The board on screen, as it is now, to the print panel.
    private func printBoard() {
        guard let renders = renders(of: current) else { return }
        printJob = BoardPrintJob(name: current.name, boards: [(current, renders)])
    }

    private func renders(of board: Board) -> BoardRenders? {
        guard let client = appState.client else { return nil }
        return BoardRenders(client: client, fileID: fileID, revision: live?.revision(of: board.id) ?? revision,
                            profileID: appState.profile?.id ?? UUID().uuidString.lowercased(), teamID: teamID)
    }

    /// Fetches the board's vector PDF through the shared exporter queue (cached per file
    /// revision). Without it the thumbnail simply stays.
    private func loadVector() async {
        guard let client = appState.client else { return }
        let renders = BoardRenders(client: client, fileID: fileID, revision: currentRevision,
                                   profileID: appState.profile?.id ?? UUID().uuidString.lowercased(),
                                   teamID: teamID)
        isLoadingVector = true
        defer { isLoadingVector = false }
        guard let document = await renders.vector(of: current) else { return }
        withAnimation(.easeOut(duration: 0.2)) { vectorDocument = document }
    }

    /// The page data of the board on screen, for the Inspect mode and the guides: the same
    /// the board is drawn from.
    private func loadInspectBoard() async {
        guard inspecting || showsGuides, let client = appState.client else { return }
        let renders = BoardRenders(client: client, fileID: fileID, revision: currentRevision,
                                   profileID: appState.profile?.id ?? UUID().uuidString.lowercased(),
                                   teamID: teamID)
        guard let page = await LocalBoardRenderer.shared.page(of: current, using: renders),
              !Task.isCancelled, let model = InspectBoard(page: page, boardID: current.id) else { return }
        inspectBoard = model
        layoutGrids = LayoutGuides.grids(boardID: model.boardID, objects: model.objects)
        layoutGuideLines = LayoutGuides.guideLines(page.guides, boardID: model.boardID, objects: model.objects)
        // A shape gone in the new data leaves the board selected.
        if model.shape(inspectSelection) == nil || inspectSelection.isEmpty { inspectSelection = current.id }
    }

    /// Fetches the threads again every 20 seconds while the board is on screen.
    private func pollComments() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, selectedThread == nil, newCommentPosition == nil,
                  UIApplication.shared.applicationState == .active else { continue }
            await load()
        }
    }

    /// Reloads threads, superseding any fetch still in flight.
    private func reload() {
        loadTask?.cancel()
        loadTask = Task { await load() }
    }
}

/// A column's rectangle, reaching under the bars and the notch where it touches them.
private struct ColumnShape: SwiftUI.Shape {
    let insets: EdgeInsets

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - insets.leading, y: rect.minY - insets.top,
                    width: rect.width + insets.leading + insets.trailing,
                    height: rect.height + insets.top + insets.bottom))
    }
}
