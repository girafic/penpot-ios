import SwiftUI

/// Keynote's presenter display for the player, the app's own (Penpot's view mode has none):
/// while the prototype shows on an external display, the phone keeps its stage to drive
/// it and adds the time of day, the time since the presentation began, the board that comes
/// next and the board's comments as notes. Beside the stage on a wide screen, under it on a
/// phone.
struct PresenterPanel: View {
    @Environment(AppState.self) private var appState
    @Environment(\.shareLinkClient) private var shareLinkClient
    /// The viewer's boards in order, and the one on screen.
    let boards: [Board]
    let currentID: String?
    /// The threads on the board on screen; nil where there are no comments (a share link).
    let threads: [CommentThread]?
    let fileID: String
    let revision: Int?
    let teamID: String?
    let thumbnails: [String: String]
    let isSidebar: Bool
    let onNext: () -> Void
    let onSelectThread: (CommentThread) -> Void

    /// When the presentation began: the panel came, or the timer was reset. The player
    /// keeps it, so it outlasts the panel moving between the side and the bottom.
    @Binding var start: Date

    private var next: Board? {
        guard let index = boards.firstIndex(where: { $0.id == currentID }),
              boards.indices.contains(index + 1) else { return nil }
        return boards[index + 1]
    }

    var body: some View {
        if isSidebar {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    clock
                    nextBoard(side: 120)
                    if let threads { notes(threads) }
                }
                .padding(16)
            }
            .background(Color.penpotSurface)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    nextBoard(side: 64)
                    Spacer(minLength: 8)
                    clock
                }
                if let threads {
                    ScrollView { notes(threads) }
                        .frame(maxHeight: 120)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.penpotSurface, ignoresSafeAreaEdges: .bottom)
        }
    }

    /// The time of day, large, and under it the time since the start with a way back to 0.
    private var clock: some View {
        VStack(alignment: isSidebar ? .leading : .trailing, spacing: 2) {
            TimelineView(.everyMinute) { context in
                Text(context.date, style: .time)
                    .font(.workSans(.title2, weight: .semibold))
                    .monospacedDigit()
            }
            HStack(spacing: 6) {
                Text(timerInterval: start...Date.distantFuture, countsDown: false)
                    .font(.workSans(.subheadline))
                    .monospacedDigit()
                    .foregroundStyle(Color.penpotForegroundSecondary)
                Button { start = Date() } label: {
                    AppIcon.restore.image(size: 14)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.penpotForegroundSecondary)
                .accessibilityLabel("Reset timer")
            }
        }
    }

    @ViewBuilder
    private func nextBoard(side: CGFloat) -> some View {
        let layout = isSidebar ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                               : AnyLayout(HStackLayout(spacing: 10))
        if let next {
            Button(action: onNext) {
                layout {
                    preview(next)
                        .frame(width: side, height: side)
                        .background(Color.penpotPage, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next board")
                            .font(.workSans(.caption, weight: .semibold))
                            .foregroundStyle(Color.penpotIconGray)
                        Text(verbatim: next.name)
                            .font(.workSans(.subheadline))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Text("Last board")
                .font(.workSans(.caption, weight: .semibold))
                .foregroundStyle(Color.penpotIconGray)
        }
    }

    @ViewBuilder
    private func preview(_ board: Board) -> some View {
        if let baseURL = (shareLinkClient ?? appState.client)?.baseURL {
            BoardImage(fileID: fileID, revision: revision, board: board,
                       mediaID: thumbnails[board.id], baseURL: baseURL, teamID: teamID)
                .padding(4)
        }
    }

    /// The board's comments as the presenter's notes: each thread's first comment.
    private func notes(_ threads: [CommentThread]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Comments")
                .font(.workSans(.caption, weight: .semibold))
                .foregroundStyle(Color.penpotIconGray)
            if threads.isEmpty {
                Text("No comments on this board")
                    .font(.workSans(.footnote))
                    .foregroundStyle(Color.penpotForegroundSecondary)
            }
            ForEach(threads) { thread in
                Button { onSelectThread(thread) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let seqn = thread.seqn {
                            Text(verbatim: "\(seqn)")
                                .font(.workSans(.caption, weight: .semibold))
                                .foregroundStyle(Color.penpotAccent)
                        }
                        Text(CommentMention.attributedString(from: thread.content ?? ""))
                            .font(.workSans(.footnote))
                            .lineLimit(isSidebar ? 6 : 3)
                            .multilineTextAlignment(.leading)
                            .opacity(thread.isResolved == true ? 0.5 : 1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
