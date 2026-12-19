import Foundation
import Observation

/// A comment written without a connection, waiting to be sent.
struct PendingComment: Codable, Identifiable, Equatable {
    enum Target: Codable, Equatable {
        /// A new thread on a board, where the comment was placed.
        case thread(pageID: String, frameID: String, position: Point)
        /// A reply to a thread.
        case reply(threadID: String)
    }

    let id: UUID
    let accountID: String
    let fileID: String
    let target: Target
    /// The wire format, mentions as `@[Name](id)`.
    let content: String
    let createdAt: Date
    /// Why the server refused it (a thread deleted meanwhile, …): it waits for the user then.
    var failure: String?

    var threadID: String? {
        if case .reply(let id) = target { return id }
        return nil
    }
}

/// The comments written without a connection (Penpot's web app loses them): kept on the
/// device, per account, and sent in the order they were written once the server can be
/// reached (``send(client:accountID:)``: at launch, when the network comes back, when the
/// app comes to the front, and every half minute while some wait). New threads show as
/// pins on their board, replies under their thread, all of a file in its thread list;
/// each can be sent at once or deleted. The user's own Log Out deletes the account's.
///
/// Kept in Application Support (`CommentOutbox.json`), out of backups.
@MainActor @Observable
final class CommentOutbox {
    static let shared = CommentOutbox()

    private(set) var items: [PendingComment] = []
    /// Raised whenever comments went to the server, so open boards fetch their threads.
    private(set) var sentRevision = 0
    @ObservationIgnored private let url: URL?
    @ObservationIgnored private var isSending = false

    init(url: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("CommentOutbox.json")) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let stored = try? JSONDecoder().decode([PendingComment].self, from: data) {
            items = stored
        }
    }

    func add(accountID: String, fileID: String, target: PendingComment.Target, content: String) {
        items.append(PendingComment(id: UUID(), accountID: accountID, fileID: fileID, target: target,
                                    content: content, createdAt: Date()))
        save()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func forget(accountID: String) {
        items.removeAll { $0.accountID == accountID }
        save()
    }

    func items(accountID: String?, fileID: String) -> [PendingComment] {
        items.filter { $0.accountID == accountID && $0.fileID == fileID }
    }

    /// New threads waiting on board `frameID` of page `pageID`.
    func threads(accountID: String?, fileID: String, pageID: String, frameID: String? = nil) -> [PendingComment] {
        items(accountID: accountID, fileID: fileID).filter {
            guard case .thread(let page, let frame, _) = $0.target else { return false }
            return page == pageID && (frameID == nil || frame == frameID)
        }
    }

    func replies(accountID: String?, threadID: String) -> [PendingComment] {
        items.filter { $0.accountID == accountID && $0.threadID == threadID }
    }

    func hasWaiting(accountID: String?) -> Bool {
        items.contains { $0.accountID == accountID && $0.failure == nil }
    }

    /// Sends the account's comments, the oldest first. A missing connection stops it (the
    /// rest wait for the next try); a refusal keeps that comment with its reason and goes
    /// on. `only` sends that one comment, refused before or not.
    func send(client: PenpotClient, accountID: String, only: UUID? = nil) async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        let queue = items.filter { $0.accountID == accountID && (only == nil ? $0.failure == nil : $0.id == only) }
            .sorted { $0.createdAt < $1.createdAt }
        var sent = false
        for item in queue {
            do {
                switch item.target {
                case .thread(let pageID, let frameID, let position):
                    try await client.createCommentThread(fileID: item.fileID, pageID: pageID, frameID: frameID,
                                                         position: position, content: item.content)
                case .reply(let threadID):
                    try await client.createComment(threadID: threadID, content: item.content)
                }
                items.removeAll { $0.id == item.id }
                sent = true
            } catch where NetworkStatus.isConnectivityError(error) {
                break
            } catch PenpotError.unauthorized {
                break
            } catch {
                if let index = items.firstIndex(where: { $0.id == item.id }) {
                    items[index].failure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
        save()
        if sent { sentRevision += 1 }
    }

    private func save() {
        guard let url else { return }
        if items.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard let data = try? JSONEncoder().encode(items) else { return }
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = url
        try? excluded.setResourceValues(values)
    }
}

import SwiftUI

/// A comment in ``CommentOutbox``: what was written, that it waits (or why the server
/// refused it), and a menu to send it at once or delete it.
struct PendingCommentRow: View {
    @Environment(AppState.self) private var appState
    let item: PendingComment

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AppIcon.noConnection.image(size: 14)
                    .foregroundStyle(item.failure == nil ? Color.penpotIconGray : Color.penpotDangerText)
                Text(item.failure == nil ? "Not sent yet" : "Couldn't be sent")
                    .font(.workSans(.caption, weight: .semibold))
                    .foregroundStyle(item.failure == nil ? Color.penpotIconGray : Color.penpotDangerText)
                Spacer(minLength: 8)
                Menu {
                    Button {
                        guard let client = appState.client else { return }
                        Task { await CommentOutbox.shared.send(client: client, accountID: item.accountID, only: item.id) }
                    } label: {
                        AppIcon.send.label("Send now")
                    }
                    Button(role: .destructive) {
                        CommentOutbox.shared.remove(item.id)
                    } label: {
                        AppIcon.delete.destructiveLabel("Delete")
                    }
                } label: {
                    AppIcon.moreInline.image(size: 16)
                        .foregroundStyle(Color.penpotIconGray)
                        .frame(width: 32, height: 24)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Options")
            }
            Text(CommentMention.attributedString(from: item.content))
                .font(.workSans(.subheadline))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let failure = item.failure {
                Text(failure)
                    .font(.workSans(.caption))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A new thread in ``CommentOutbox``, on its board: a pin like a thread's, grayed, with
/// the no-connection glyph.
struct PendingPinView: View {
    let item: PendingComment

    var body: some View {
        ZStack {
            Circle()
                .fill(item.failure == nil ? Color.penpotIconGray : Color.penpotDangerText)
                .frame(width: 28, height: 28)
                .overlay(Circle().stroke(.white, style: StrokeStyle(lineWidth: 2, dash: [3, 2])))
                .shadow(radius: 2)
            AppIcon.noConnection.image(size: 14)
                .foregroundStyle(.white)
        }
        .accessibilityElement()
        .accessibilityLabel(Text(item.failure == nil ? "Not sent yet" : "Couldn't be sent"))
    }
}
