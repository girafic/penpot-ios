import SwiftUI

extension EnvironmentValues {
    /// The client of a share link's screens (``SharedLinkView``): they play and draw the
    /// file from it instead of from the account's client.
    @Entry var shareLinkClient: PenpotClient? = nil
}

/// What a share link opens, for anyone who has it: the prototype of the pages it shares,
/// in the app's own player, signed in or not. Penpot hands a share link's file out
/// without a session (``PenpotClient/sharedFile(server:fileID:shareID:)``). An account
/// that can open the file itself takes the usual way instead (``AppState/open(_:)``).
///
/// As in Penpot's view mode, a link's viewers outside the team get no comments: Penpot
/// lets them comment only signed in, and only where the link allows it. Its view mode
/// stays in the player's menu, with the share link.
struct SharedLinkView: View {
    @Environment(\.dismiss) private var dismiss
    let link: PenpotLink

    @State private var client: PenpotClient?
    @State private var start: Start?
    @State private var errorMessage: String?

    /// The page and the board the link names, of the pages it shares.
    private struct Start {
        let pageID: String
        let boardID: String?
    }

    var body: some View {
        linkBody
            // Handoff: the share link itself, which opens for anyone.
            .handoff(link.url, title: client?.shared?.name ?? link.serverLabel)
    }

    @ViewBuilder
    private var linkBody: some View {
        if let client, let file = client.shared, let start {
            PrototypePlayerView(fileID: file.fileID, teamID: file.teamID, revision: file.revision,
                                pages: file.pages, initialPageID: start.pageID,
                                initialBoardID: start.boardID, title: file.name)
                .environment(\.shareLinkClient, client)
        } else {
            NavigationStack {
                Group {
                    if let errorMessage {
                        ErrorStateView(message: errorMessage) { Task { await load() } }
                    } else {
                        LoadingView(message: "Loading file…")
                    }
                }
                .penpotPageBackground()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { DoneButton { dismiss() } }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard let fileID = link.fileID, let shareID = link.shareID else { return }
        errorMessage = nil
        do {
            let client = try await PenpotClient.sharedFile(server: link.server, fileID: fileID, shareID: shareID)
            guard let file = client.shared else { return }
            // A link whose pages are gone shares nothing any more.
            guard let page = file.pages.first(where: { $0.id == link.pageID }) ?? file.pages.first else {
                errorMessage = .appLocalized("This share link no longer works.")
                return
            }
            let boardID = page.id == link.pageID ? await startBoard(on: page.id, in: file, client: client) : nil
            start = Start(pageID: page.id, boardID: boardID)
            self.client = client
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// The view mode's board the link names: its `frame-id`, or the frame at its `index`
    /// in the view mode's list (``PenpotPage/viewerFrameIDs``).
    private func startBoard(on pageID: String, in file: SharedFile, client: PenpotClient) async -> String? {
        if let frameID = link.frameID { return frameID }
        guard let index = link.index,
              let frames = try? await client.page(fileID: file.fileID, pageID: pageID).viewerFrameIDs,
              frames.indices.contains(index) else { return nil }
        return frames[index]
    }

    /// Penpot answers a link it no longer has (deleted, or its file) with "not found".
    private static func message(for error: Error) -> String {
        if case PenpotError.server(let status, _) = error, status == 404 {
            return .appLocalized("This share link no longer works.")
        }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
