import SwiftUI
import UIKit

/// A file or one of its boards kept at hand (``Favorites``).
struct Favorite: Codable, Identifiable, Equatable {
    var file: FileListItem
    var board: Board?
    let addedAt: Date

    var id: String { Self.id(fileID: file.id, boardID: board?.id) }

    static func id(fileID: String, boardID: String?) -> String {
        boardID.map { "\(fileID)/\($0)" } ?? fileID
    }
}

/// The files and boards someone marked to find again, the app's own: Penpot has pinned
/// projects only. On the device, for each account, newest first. Kept in Application
/// Support (`Favorites/<account id>.json`), out of backups; the user's own Log Out and
/// removing an account forget them. Names follow the file when it opens.
@MainActor @Observable
final class Favorites {
    static let shared = Favorites()

    private var lists: [String: [Favorite]] = [:]
    @ObservationIgnored private let directory: URL?

    init(directory: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("Favorites", isDirectory: true)) {
        self.directory = directory
    }

    func list(accountID: String?) -> [Favorite] {
        guard let accountID else { return [] }
        return load(accountID)
    }

    func contains(fileID: String, boardID: String? = nil, accountID: String?) -> Bool {
        let id = Favorite.id(fileID: fileID, boardID: boardID)
        return list(accountID: accountID).contains { $0.id == id }
    }

    func toggle(file: FileListItem, board: Board? = nil, accountID: String?) {
        guard let accountID else { return }
        var list = load(accountID)
        let id = Favorite.id(fileID: file.id, boardID: board?.id)
        if let index = list.firstIndex(where: { $0.id == id }) {
            list.remove(at: index)
        } else {
            list.insert(Favorite(file: file, board: board, addedAt: .now), at: 0)
        }
        save(list, accountID: accountID)
    }

    func remove(_ id: String, accountID: String?) {
        guard let accountID else { return }
        save(load(accountID).filter { $0.id != id }, accountID: accountID)
    }

    /// The file as it is now: its name, and its boards' names and places.
    func refresh(accountID: String?, fileID: String, name: String, boards: [Board]) {
        guard let accountID, !name.isEmpty else { return }
        var list = load(accountID)
        var changed = false
        for index in list.indices where list[index].file.id == fileID {
            if list[index].file.name != name {
                let old = list[index].file
                list[index].file = FileListItem(id: old.id, name: name, projectId: old.projectId, teamId: old.teamId,
                                                modifiedAt: old.modifiedAt, isShared: old.isShared, thumbnailId: old.thumbnailId)
                changed = true
            }
            if let board = list[index].board, let now = boards.first(where: { $0.id == board.id }), now != board {
                list[index].board = now
                changed = true
            }
        }
        if changed { save(list, accountID: accountID) }
    }

    func forget(accountID: String) {
        lists[accountID] = nil
        if let url = url(for: accountID) { try? FileManager.default.removeItem(at: url) }
    }

    private func url(for accountID: String) -> URL? {
        directory?.appendingPathComponent("\(accountID).json")
    }

    private func load(_ accountID: String) -> [Favorite] {
        if let list = lists[accountID] { return list }
        let list = url(for: accountID).flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([Favorite].self, from: $0) } ?? []
        lists[accountID] = list
        return list
    }

    private func save(_ list: [Favorite], accountID: String) {
        lists[accountID] = list
        guard let directory, let url = url(for: accountID) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: url, options: .atomic) }
    }
}

/// "Add to Favorites" or "Remove from Favorites", in a file's or a board's menu.
struct FavoriteMenuButton: View {
    @Environment(AppState.self) private var appState
    let file: FileListItem
    var board: Board? = nil

    var body: some View {
        let favorites = Favorites.shared
        if favorites.contains(fileID: file.id, boardID: board?.id, accountID: appState.accountID) {
            Button { favorites.toggle(file: file, board: board, accountID: appState.accountID) } label: {
                AppIcon.star.label("Remove from Favorites")
            }
        } else {
            Button { favorites.toggle(file: file, board: board, accountID: appState.accountID) } label: {
                AppIcon.star.label("Add to Favorites")
            }
        }
    }
}

/// The file info sheet's switch, beside "Available Offline".
struct FavoriteToggleBar: View {
    @Environment(AppState.self) private var appState
    let file: FileListItem

    var body: some View {
        let favorites = Favorites.shared
        Toggle(isOn: Binding(
            get: { favorites.contains(fileID: file.id, accountID: appState.accountID) },
            set: { _ in favorites.toggle(file: file, accountID: appState.accountID) })) {
            HStack(spacing: 12) {
                AppIcon.star.image
                    .foregroundStyle(Color.penpotIconGray)
                Text("Favorite")
                    .font(.workSans(.subheadline, weight: .medium))
            }
        }
        .toggleStyle(.penpot)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// Dashboard → Favorites: the files and boards kept at hand. A board opens in its file.
struct FavoritesView: View {
    @Environment(AppState.self) private var appState
    /// Penpot's own thumbnails (media ids by board id) of the files whose favorite boards
    /// the app never drew: where Penpot has one, the file's grid shows that instead.
    @State private var thumbnails: [String: [String: String]] = [:]

    private var favorites: [Favorite] { Favorites.shared.list(accountID: appState.accountID) }

    var body: some View {
        content
            .penpotPageBackground()
            .navigationTitle("Favorites")
            .accountSubtitle()
            .task(id: boardsByFile) { await loadThumbnails() }
    }

    /// The favorite boards' ids by their file's.
    private var boardsByFile: [String: Set<String>] {
        favorites.reduce(into: [:]) { files, favorite in
            if let board = favorite.board { files[favorite.file.id, default: []].insert(board.id) }
        }
    }

    /// One request per file, however many of its boards are favorites.
    private func loadThumbnails() async {
        guard let client = appState.client else { return }
        for (fileID, boards) in boardsByFile {
            let drawn = await BoardPreviewRenderer.shared.cachedPreviews(fileID: fileID)
            guard !boards.isSubset(of: drawn.keys),
                  let media = try? await client.objectThumbnails(fileID: fileID) else { continue }
            thumbnails[fileID] = media
        }
    }

    @ViewBuilder
    private var content: some View {
        if favorites.isEmpty {
            EmptyStateView(title: "No favorites", icon: .star,
                           description: "Touch and hold a file or a board and choose Add to Favorites.")
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(favorites) { favorite in
                        NavigationLink {
                            destination(favorite)
                        } label: {
                            if let board = favorite.board {
                                FavoriteBoardRow(file: favorite.file, board: board,
                                                 mediaID: thumbnails[favorite.file.id]?[board.id],
                                                 baseURL: appState.client?.baseURL)
                            } else {
                                FileRowView(file: favorite.file, baseURL: appState.client?.baseURL)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu { FavoriteMenuButton(file: favorite.file, board: favorite.board) }
                        .penpotSwipeActions(id: favorite.id) {
                            PenpotSwipeAction("Remove", icon: .delete, isDestructive: true) {
                                withAnimation { Favorites.shared.remove(favorite.id, accountID: appState.accountID) }
                            }
                        }
                    }
                }
                .penpotReadableWidth(.list)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    /// A board opens in its file, as a link to it does: going back leads to the file.
    @ViewBuilder
    private func destination(_ favorite: Favorite) -> some View {
        if let board = favorite.board, let server = appState.client?.baseURL,
           let link = Self.link(server: server, file: favorite.file, board: board) {
            FileViewerView(file: favorite.file, link: link)
        } else {
            FileViewerView(file: favorite.file)
        }
    }

    static func link(server: URL, file: FileListItem, board: Board) -> PenpotLink? {
        var query = "file-id=\(file.id)&page-id=\(board.pageID)&board-id=\(board.id)"
        if let teamID = file.teamId { query = "team-id=\(teamID)&" + query }
        return URL(string: "\(server.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/#/workspace?\(query)")
            .flatMap(PenpotLink.init(url:))
    }
}

/// A board among the favorites: the newest picture the app drew of it, else Penpot's
/// thumbnail, its name and file.
private struct FavoriteBoardRow: View {
    let file: FileListItem
    let board: Board
    let mediaID: String?
    let baseURL: URL?
    @State private var picture: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.penpotSurface)
                if let picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .padding(4)
                } else if let mediaID, let baseURL {
                    RemoteImage(mediaID: mediaID, baseURL: baseURL) { glyph }
                        .padding(4)
                } else {
                    glyph
                }
            }
            .frame(width: 72, height: 54)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: board.name)
                    .font(.workSans(.subheadline))
                    .lineLimit(1)
                Text(verbatim: file.name)
                    .font(.workSans(.caption))
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .task(id: board.id) {
            let url = await BoardPreviewRenderer.shared.cachedPreviews(fileID: file.id)[board.id]
            picture = url.flatMap { UIImage(contentsOfFile: $0.path) }
        }
    }

    private var glyph: some View {
        AppIcon.board.image
            .foregroundStyle(Color.penpotIconGray)
    }
}
