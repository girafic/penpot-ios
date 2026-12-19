import SwiftUI

/// Penpot's "Preview version" (`enter-preview`, `data/workspace/versions.cljs`): a version
/// of the file, read-only. Its pages' boards are drawn from the version
/// (`get-file-snapshot`, Penpot ≥ 2.16), the ones changed or deleted since are marked, the
/// ones added since follow, and a board opens the comparison with the file now
/// (``VersionCompareView``). Penpot's banner, "Previewing version: …" with Exit and
/// Restore, sits at the bottom.
struct VersionPreviewView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let fileID: String
    let teamID: String?
    let snapshot: FileSnapshot
    /// What the banner calls the version, as Penpot's does: its name, or "Autosaved" and
    /// the date.
    let title: Text
    /// The file's revision now: the renders of "now".
    let revision: Int?
    /// Boards that changed live since the file screen loaded (``LiveFile``).
    var liveRevision: (String) -> Int? = { _ in nil }
    let canRestore: Bool
    let onRestore: () -> Void

    @State private var phase: Phase = .loading
    @State private var version: FileVersion?
    @State private var pageID = ""
    /// The version's pages read so far (``FileVersion/summary(_:)``): a page is read when
    /// it is shown.
    @State private var summaries: [String: PenpotPageSummary] = [:]
    /// Pages that couldn't be read, with the reason.
    @State private var pageErrors: [String: String] = [:]
    /// Each page compared with the page now; none where that failed.
    @State private var comparisons: [String: VersionComparison] = [:]
    @State private var confirmsRestore = false

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 16)]

    private enum Phase {
        case loading
        case ready
        case failed(String)
        /// The server predates `get-file-snapshot` (Penpot 2.16).
        case unsupported
    }

    /// A board of the version, or one added since.
    struct Target: Hashable {
        let boardID: String
    }

    var body: some View {
        NavigationStack {
            content
                .penpotPageBackground()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        PageSwitcher(pages: canvasPages, selection: $pageID)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { banner }
                .navigationDestination(for: Target.self) { target in
                    compareView(target.boardID)
                }
                .alert("Restore this version?", isPresented: $confirmsRestore) {
                    Button("Restore", role: .destructive) {
                        onRestore()
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The file's current content will be replaced by this version. Penpot saves an automatic backup of the current state first, so you can restore it from this list.")
                }
        }
        .task { await load() }
        .task(id: "\(version?.id ?? "")/\(pageID)") { await open(pageID) }
    }

    private var canvasPages: [CanvasPage] {
        version?.pages.map { CanvasPage(id: $0.id, name: $0.name) } ?? []
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Previewing version: \(title)")
                .font(.workSans(.subheadline))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                Button("Exit") { dismiss() }
                    .buttonStyle(.penpot(.secondary, size: .compact, fullWidth: true,
                                         besidePrimary: canRestore))
                if canRestore {
                    Button("Restore") { confirmsRestore = true }
                        .buttonStyle(.penpot(.primary, size: .compact, fullWidth: true))
                }
            }
        }
        .penpotReadableWidth(.form)
        .padding(16)
        .background(.bar)
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            LoadingView()
        case .failed(let message):
            ErrorStateView(message: message) { Task { await load() } }
        case .unsupported:
            EmptyStateView(title: "Preview unavailable", icon: .history,
                           description: "This Penpot server can't show earlier versions (requires Penpot 2.16 or later).")
        case .ready:
            if let page = summaries[pageID] {
                if !page.boards.isEmpty || !(comparisons[pageID]?.added.isEmpty ?? true) {
                    grid(page)
                } else {
                    EmptyStateView(title: "No boards on this page", icon: .board, description: nil)
                }
            } else if let message = pageErrors[pageID] {
                ErrorStateView(message: message) {
                    pageErrors[pageID] = nil
                    Task { await open(pageID) }
                }
            } else {
                LoadingView()
            }
        }
    }

    private func grid(_ page: PenpotPageSummary) -> some View {
        let comparison = comparisons[page.id]
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(page.boards) { board in
                        NavigationLink(value: Target(boardID: board.id)) {
                            VersionBoardCard(board: board, fileID: fileID, teamID: teamID, revision: nil,
                                             version: version, change: comparison?.changes[board.id])
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let added = comparison?.added, !added.isEmpty {
                    Text("Boards added since this version")
                        .font(.workSans(.headline))
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(added) { board in
                            NavigationLink(value: Target(boardID: board.id)) {
                                VersionBoardCard(board: board, fileID: fileID, teamID: teamID,
                                                 revision: liveRevision(board.id) ?? revision,
                                                 version: nil, change: .added)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func compareView(_ boardID: String) -> some View {
        if let client = appState.client, let version {
            let comparison = comparisons[pageID]
            let before = summaries[pageID]?.boards.first { $0.id == boardID }
            let after = comparison?.current[boardID]
            let profileID = appState.profile?.id ?? UUID().uuidString.lowercased()
            VersionCompareView(
                name: before?.name ?? after?.name ?? "",
                before: before, after: after,
                change: before == nil ? .added : comparison?.changes[boardID],
                versionRenders: BoardRenders(client: client, fileID: fileID, revision: nil, profileID: profileID,
                                             teamID: teamID, version: version),
                currentRenders: BoardRenders(client: client, fileID: fileID, revision: revision, profileID: profileID,
                                             teamID: teamID,
                                             boardRevisions: liveRevision(boardID).map { [boardID: $0] } ?? [:]))
        }
    }

    private func load() async {
        guard let client = appState.client else { return }
        phase = .loading
        do {
            let loaded = try await client.fileVersion(fileID: fileID, snapshotID: snapshot.id)
            version = loaded
            summaries = [:]
            pageErrors = [:]
            comparisons = [:]
            if !loaded.pages.contains(where: { $0.id == pageID }) {
                pageID = loaded.pages.first?.id ?? ""
            }
            phase = .ready
        } catch let error as PenpotError where error.isUnknownCommand {
            phase = .unsupported
        } catch {
            if case PenpotError.unauthorized = error {
                appState.logout()
                return
            }
            phase = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Reads the version's page, then compares it with the page now.
    private func open(_ pageID: String) async {
        guard let version, !pageID.isEmpty else { return }
        if summaries[pageID] == nil {
            do {
                let summary = try await Task.detached(priority: .userInitiated) {
                    try version.summary(pageID)
                }.value
                guard let summary else { return }
                summaries[pageID] = summary
            } catch {
                pageErrors[pageID] = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                return
            }
        }
        await compare(pageID)
    }

    /// The page now (`get-page`) against the version's. A page deleted since has every
    /// board deleted; where the page can't be had, the boards go unmarked.
    private func compare(_ pageID: String) async {
        guard let version, !pageID.isEmpty, comparisons[pageID] == nil, let client = appState.client else { return }
        let json: Data?
        do {
            json = try await client.pageJSON(fileID: fileID, pageID: pageID)
        } catch let error as PenpotError where error.serverErrorCode == "object-not-found" {
            json = nil
        } catch {
            return
        }
        if let comparison = try? await Task.detached(priority: .userInitiated, operation: {
            try VersionComparison(version: version, pageID: pageID, currentJSON: json)
        }).value {
            comparisons[pageID] = comparison
        }
    }
}

/// A board in the version's grid: the version's picture (or, added since, the one of now),
/// marked where it changed or was deleted since.
private struct VersionBoardCard: View {
    @Environment(AppState.self) private var appState
    let board: Board
    let fileID: String
    let teamID: String?
    let revision: Int?
    let version: FileVersion?
    let change: VersionComparison.Change?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Color(.systemBackground))
                    if let baseURL = appState.client?.baseURL {
                        BoardImage(fileID: fileID, revision: revision, board: board, mediaID: nil,
                                   baseURL: baseURL, teamID: teamID, version: version)
                            .padding(8)
                    }
                }
                .frame(height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(borderColor, lineWidth: change == .changed ? 2 : 1))
                badge
            }
            Text(board.name)
                .font(.workSans(.subheadline))
                .lineLimit(1)
        }
    }

    private var borderColor: Color {
        switch change {
        case .changed: .penpotAccent
        default: Color(.separator)
        }
    }

    @ViewBuilder
    private var badge: some View {
        switch change {
        case .changed:
            label("Changed", color: .penpotAccent)
        case .deleted:
            label("Deleted", color: .penpotDanger)
        default:
            EmptyView()
        }
    }

    private func label(_ text: LocalizedStringKey, color: Color) -> some View {
        Text(text)
            .font(.workSans(.caption))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color, in: RoundedRectangle(cornerRadius: 4))
            .padding(6)
    }
}

/// Where the compared boards go: as wide as a phone's screen, a tall one scrolling; on a wide
/// screen the whole board in view, in the middle, where the full width would blow a phone's
/// board up to a few times its size.
struct VersionCompareLayout: Equatable {
    static let inset: CGFloat = 16
    /// On a wide screen, a board that would get narrower than this to show whole (a long
    /// page, a phone in landscape) scrolls instead, as wide as a phone's screen.
    static let minimumWholeWidth: CGFloat = 200
    static let scrollingWidth: CGFloat = 360

    /// Points per board unit.
    let scale: CGFloat
    /// The boards' place in the view, before any scrolling.
    let frame: CGRect
    /// The divider's handle: the middle of what shows of the boards.
    let handleY: CGFloat

    /// - Parameter boards: the larger width and height of the two boards.
    init(boards: CGSize, in view: CGSize) {
        let available = CGSize(width: max(1, view.width - Self.inset * 2),
                               height: max(1, view.height - Self.inset * 2))
        var width = available.width
        let isWide = WideLayout.isWide(view.width)
        if isWide, boards.width > 0, boards.height > 0 {
            let whole = available.height * boards.width / boards.height
            width = min(width, whole >= Self.minimumWholeWidth ? whole : Self.scrollingWidth)
        }
        scale = boards.width > 0 ? width / boards.width : 1
        let height = boards.height * scale
        let top = isWide ? max(0, available.height - height) / 2 : 0
        frame = CGRect(x: (view.width - width) / 2, y: Self.inset + top, width: width, height: height)
        handleY = frame.minY + min(height, available.height) / 2
    }
}

/// A board of a version beside the board now: both drawn to one scale from their top-left
/// corner, the version left of a divider and the board now right of it. Drag the handle
/// (or tap the board) to move it. A board deleted or added since shows alone.
struct VersionCompareView: View {
    let name: String
    /// The board in the version; nil when it was added since.
    let before: Board?
    /// The board now; nil when it was deleted since.
    let after: Board?
    let change: VersionComparison.Change?
    let versionRenders: BoardRenders
    let currentRenders: BoardRenders

    @State private var beforeDocument: CGPDFDocument?
    @State private var afterDocument: CGPDFDocument?
    @State private var isLoading = true
    /// Where the divider is, a fraction of the width.
    @State private var split: CGFloat = 0.5
    @State private var mode: VersionCompareMode = .divider
    /// How much of the board now shows over the version (``VersionCompareMode/overlay``).
    @State private var overlayOpacity: Double = 0.5
    /// The changed pixels marked (``VersionCompareMode/differences``), drawn once asked for.
    @State private var differences: CGImage?
    @State private var differencesFailed = false

    private var comparesBoth: Bool { before != nil && after != nil }

    var body: some View {
        Group {
            if isLoading {
                LoadingView()
            } else if beforeDocument == nil && afterDocument == nil {
                EmptyStateView(title: "Preview unavailable", icon: .image, description: nil)
            } else {
                GeometryReader { geometry in
                    comparison(in: geometry.size)
                }
            }
        }
        .penpotPageBackground()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if comparesBoth && beforeDocument != nil && afterDocument != nil {
                    PenpotSegmentedPicker(selection: $mode, segments: [
                        (.divider, Text("Divider")),
                        (.overlay, Text("Overlay")),
                        (.differences, Text("Differences")),
                    ])
                    if mode == .overlay {
                        HStack(spacing: 10) {
                            Text("This version")
                            Slider(value: $overlayOpacity, in: 0...1)
                                .tint(Color.penpotAccent)
                                .accessibilityLabel(Text("Opacity of the current version"))
                            Text("Current version")
                        }
                        .font(.workSans(.caption))
                        .foregroundStyle(.secondary)
                    }
                }
                if let caption {
                    Text(mode == .differences && comparesBoth ? "Changed pixels are marked in pink" : caption)
                        .font(.workSans(.subheadline))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .penpotReadableWidth(.form)
            .padding(12)
            .background(.bar)
        }
        .task {
            if let before { beforeDocument = await versionRenders.vector(of: before, exporterFallback: false) }
            if let after { afterDocument = await currentRenders.vector(of: after) }
            isLoading = false
        }
        .task(id: mode) {
            guard mode == .differences, differences == nil, let before, let after,
                  let beforeDocument, let afterDocument else { return }
            let image = await Task.detached(priority: .userInitiated) {
                VersionDifferences.image(before: beforeDocument,
                                         beforeSize: CGSize(width: before.selrect.width, height: before.selrect.height),
                                         after: afterDocument,
                                         afterSize: CGSize(width: after.selrect.width, height: after.selrect.height))
            }.value
            differences = image
            differencesFailed = image == nil
        }
    }

    private var caption: LocalizedStringKey? {
        switch change {
        case .changed: "Changed since this version"
        case .unchanged: "No changes since this version"
        case .deleted: "Deleted since this version"
        case .added: "Added since this version"
        case nil: nil
        }
    }

    private func comparison(in size: CGSize) -> some View {
        let units = CGSize(width: max(before?.selrect.width ?? 0, after?.selrect.width ?? 0),
                           height: max(before?.selrect.height ?? 0, after?.selrect.height ?? 0))
        let layout = VersionCompareLayout(boards: units, in: size)
        let (scale, width, height) = (layout.scale, layout.frame.width, layout.frame.height)
        let divider = comparesBoth ? split * width : (before != nil ? width : 0)
        let slides = comparesBoth && mode == .divider
        return ScrollView {
            ZStack(alignment: .topLeading) {
                if comparesBoth && mode == .differences {
                    if let differences {
                        Image(decorative: differences, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: width, height: height)
                    } else if differencesFailed {
                        EmptyStateView(title: "Preview unavailable", icon: .image, description: nil)
                            .frame(width: width, height: min(height, 240))
                    } else {
                        PencilLoaderView()
                            .frame(width: 36)
                            .frame(width: width, height: min(height, 240))
                    }
                } else if comparesBoth && mode == .overlay, let before, let beforeDocument,
                          let after, let afterDocument {
                    BoardVectorView(document: beforeDocument)
                        .background(Color(.systemBackground))
                        .frame(width: before.selrect.width * scale, height: before.selrect.height * scale)
                    BoardVectorView(document: afterDocument)
                        .background(Color(.systemBackground))
                        .frame(width: after.selrect.width * scale, height: after.selrect.height * scale)
                        .opacity(overlayOpacity)
                } else {
                    sideBySide(divider: divider, scale: scale)
                }
                if slides {
                    Rectangle()
                        .fill(Color.penpotAccent)
                        .frame(width: 2, height: height)
                        .offset(x: divider - 1)
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
            // A white board on a white page needs its outline.
            .overlay(Rectangle().stroke(Color(.separator), lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                guard slides else { return }
                withAnimation(.easeOut(duration: 0.2)) { split = min(1, max(0, location.x / width)) }
            }
            .padding(.top, layout.frame.minY)
            .padding(.bottom, VersionCompareLayout.inset)
            .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .top) {
            if comparesBoth && mode != .differences {
                HStack {
                    pill("This version")
                    Spacer()
                    pill("Current version")
                }
                .padding(.horizontal, 8)
                // Over a narrow board they reach past its edges rather than wrap.
                .frame(width: max(width, 280))
                .padding(.top, layout.frame.minY - 8)
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if slides {
                handle
                    .position(x: layout.frame.minX + divider, y: layout.handleY)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("compare")).onChanged { value in
                        split = min(1, max(0, (value.location.x - layout.frame.minX) / width))
                    })
            }
        }
        .coordinateSpace(name: "compare")
    }

    /// The version left of the divider, the board now right of it.
    @ViewBuilder
    private func sideBySide(divider: CGFloat, scale: CGFloat) -> some View {
        if let before, let beforeDocument {
            BoardVectorView(document: beforeDocument)
                .background(Color(.systemBackground))
                .frame(width: before.selrect.width * scale, height: before.selrect.height * scale)
                .mask(alignment: .topLeading) {
                    Rectangle().frame(width: min(divider, before.selrect.width * scale))
                }
        }
        if let after, let afterDocument {
            let afterWidth = after.selrect.width * scale
            BoardVectorView(document: afterDocument)
                .background(Color(.systemBackground))
                .frame(width: afterWidth, height: after.selrect.height * scale)
                .mask(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: min(divider, afterWidth))
                        Rectangle()
                    }
                }
        }
    }

    private var handle: some View {
        ZStack {
            Circle().fill(Color.penpotAccent)
            HStack(spacing: 0) {
                AppIcon.chevronRight.image(size: 12).scaleEffect(x: -1)
                AppIcon.chevronRight.image(size: 12)
            }
            .foregroundStyle(.white)
        }
        .frame(width: 36, height: 36)
        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
        .frame(width: 48, height: 48)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("Compare")
        .accessibilityValue(Text(Double(split), format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: split = min(1, split + 0.1)
            case .decrement: split = max(0, split - 0.1)
            @unknown default: break
            }
        }
    }

    private func pill(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.workSans(.caption))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}
