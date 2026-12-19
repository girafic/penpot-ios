import SwiftUI

/// The per-file thread list opened from a board or the page canvas — web-sidebar parity:
/// filtered thread previews split into the current board (or page) and the rest of the
/// file. Picking a thread dismisses and hands it back so the view can jump to its pin.
struct CommentThreadListSheet: View {
    @Environment(\.dismiss) private var dismiss

    let threads: [CommentThread]
    /// The file's comments waiting in ``CommentOutbox``, listed first.
    var fileID: String? = nil
    /// Comment-author profiles of the file, for rows whose thread lacks joined owner fields.
    let profiles: [String: Profile]
    let boardID: String
    /// Set from the page canvas: the split is by page instead of by board.
    var pageID: String? = nil
    /// Which threads are on the board, when more than its own (``PinMath/thread(_:isOn:pageBoardIDs:)``).
    var belongsToBoard: ((CommentThread) -> Bool)? = nil
    /// Called with the picked thread after the sheet dismisses.
    var onSelect: (CommentThread) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            CommentThreadList(threads: threads, fileID: fileID, profiles: profiles, boardID: boardID,
                              pageID: pageID, belongsToBoard: belongsToBoard) { thread in
                dismiss()
                onSelect(thread)
            }
            .penpotPageBackground()
            .navigationTitle("Comments in this file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    CommentFilterMenu()
                }
            }
        }
    }
}

/// The same list as a sidebar beside the board on a wide screen, as Penpot's view mode
/// shows it with "Show comments list" (`viewer/comments.cljs`, `comments-sidebar*`):
/// its title, the filter and a way to close it above the threads.
struct CommentListSidebar: View {
    let threads: [CommentThread]
    var fileID: String? = nil
    let profiles: [String: Profile]
    let boardID: String
    var pageID: String? = nil
    var belongsToBoard: ((CommentThread) -> Bool)? = nil
    let onSelect: (CommentThread) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Comments")
                    .font(.workSans(.headline, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                CommentFilterMenu()
                Button(action: onClose) { AppIcon.closeFilled.image(size: 16) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.penpotIconGray)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Close")
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 4)
            CommentThreadList(threads: threads, fileID: fileID, profiles: profiles, boardID: boardID,
                              pageID: pageID, belongsToBoard: belongsToBoard, onSelect: onSelect)
        }
        .background(Color.penpotPage)
    }
}

/// The threads of the sheet and the sidebar, the waiting comments first.
struct CommentThreadList: View {
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings

    let threads: [CommentThread]
    var fileID: String? = nil
    let profiles: [String: Profile]
    let boardID: String
    var pageID: String? = nil
    var belongsToBoard: ((CommentThread) -> Bool)? = nil
    let onSelect: (CommentThread) -> Void

    private var filtered: [CommentThread] {
        settings.commentFilters.apply(threads, profileID: appState.profile?.id)
            .sorted { ($0.seqn ?? 0) < ($1.seqn ?? 0) }
    }

    private func isCurrent(_ thread: CommentThread) -> Bool {
        if let pageID { return thread.pageId == pageID }
        if let belongsToBoard { return belongsToBoard(thread) }
        return thread.frameId == boardID
    }

    private var currentBoard: [CommentThread] { filtered.filter(isCurrent) }
    private var otherBoards: [CommentThread] { filtered.filter { !isCurrent($0) } }
    private var pending: [PendingComment] {
        fileID.map { CommentOutbox.shared.items(accountID: appState.accountID, fileID: $0) } ?? []
    }

    var body: some View {
        if filtered.isEmpty && pending.isEmpty {
            EmptyStateView(title: "No comments match the filters", icon: .comments) {
                if settings.commentFilters.isNarrowing || !settings.showResolvedComments {
                    Button("Reset filters") {
                        settings.commentFilterMode = .all
                        settings.showResolvedComments = true
                    }
                    .buttonStyle(.penpot(.secondary, size: .compact))
                }
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if !pending.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionTitle("Not sent yet")
                            PenpotCard {
                                ForEach(Array(pending.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { PenpotCardDivider() }
                                    PendingCommentRow(item: item)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                }
                            }
                        }
                    }
                    if !currentBoard.isEmpty {
                        section(pageID == nil ? "This board" : "This page", threads: currentBoard)
                    }
                    if !otherBoards.isEmpty {
                        section(pageID == nil ? "Other boards" : "Other pages", threads: otherBoards)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private func section(_ title: LocalizedStringKey, threads: [CommentThread]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(title)
            PenpotCard { rows(threads) }
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.workSans(.caption, weight: .semibold))
            .textCase(.uppercase)
            .kerning(0.5)
            .foregroundStyle(Color.penpotIconGray)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func rows(_ threads: [CommentThread]) -> some View {
        ForEach(Array(threads.enumerated()), id: \.element.id) { index, thread in
            Button {
                onSelect(thread)
            } label: {
                CommentThreadRow(thread: thread, baseURL: appState.client?.baseURL,
                                 fallbackProfile: profiles[thread.ownerId ?? ""])
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if index < threads.count - 1 {
                PenpotCardDivider()
            }
        }
    }
}
