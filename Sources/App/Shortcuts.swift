import AppIntents
import Foundation
import UniformTypeIdentifiers

// Shortcuts: open a file in the app, export a board. The files are those iOS search knows
// (``FileDirectory``): every account's recent files and the files opened in the app.

/// A file of ``FileDirectory``, with the account it was found with.
struct FileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "File"
    static let defaultQuery = FileQuery()

    /// `<account id>/<file id>`, as in iOS search (``Spotlight/identifier(accountID:fileID:)``).
    let id: String
    let name: String
    let detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: detail.isEmpty ? nil : "\(detail)")
    }

    var accountID: String { Spotlight.parse(id)?.accountID ?? "" }
    var fileID: String { Spotlight.parse(id)?.fileID ?? "" }

    init(accountID: String, file: KnownFile) {
        id = Spotlight.identifier(accountID: accountID, fileID: file.id)
        name = file.name
        detail = file.detail
    }
}

struct FileQuery: EntityStringQuery {
    func entities(for identifiers: [FileEntity.ID]) async throws -> [FileEntity] {
        let all = await Self.all()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [FileEntity] {
        await Self.all().filter { $0.name.localizedStandardContains(string) || $0.detail.localizedStandardContains(string) }
    }

    /// The active account's files first, the ones opened or changed last on top.
    func suggestedEntities() async throws -> [FileEntity] { await Self.all() }

    static func all() async -> [FileEntity] {
        let activeID = SessionStore.activeAccountID
        let accounts = SessionStore.accounts.sorted { ($0.id == activeID ? 0 : 1) < ($1.id == activeID ? 0 : 1) }
        var entities: [FileEntity] = []
        for account in accounts {
            let files = await FileDirectory.shared.files(accountID: account.id).sorted {
                ($0.openedAt ?? $0.modifiedAt ?? .distantPast) > ($1.openedAt ?? $1.modifiedAt ?? .distantPast)
            }
            entities += files.map { FileEntity(accountID: account.id, file: $0) }
        }
        return entities
    }
}

/// A root board of a file, for ``ExportBoardIntent``.
struct BoardEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Board"
    static let defaultQuery = BoardQuery()

    /// `<account id>/<file id>/<page id>/<board id>`.
    let id: String
    let name: String
    let pageName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: pageName.isEmpty ? nil : "\(pageName)")
    }

    init(file: FileEntity, page: PenpotPageSummary, board: Board) {
        id = [file.accountID, file.fileID, page.id, board.id].joined(separator: "/")
        name = board.name
        pageName = page.name
    }

    var parts: (accountID: String, fileID: String, pageID: String, boardID: String)? {
        let parts = id.split(separator: "/").map(String.init)
        guard parts.count == 4 else { return nil }
        return (parts[0], parts[1], parts[2], parts[3])
    }

    /// The file's root boards, page by page: from the cached outline, else from the server.
    static func boards(of file: FileEntity) async throws -> [BoardEntity] {
        guard let account = SessionStore.accounts.first(where: { $0.id == file.accountID }) else {
            throw ShortcutError.noAccount
        }
        let outline = try await ShortcutClient.outline(account: account, fileID: file.fileID)
        return outline.pages.flatMap { page in page.boards.map { BoardEntity(file: file, page: page, board: $0) } }
    }
}

struct BoardQuery: EntityStringQuery {
    @IntentParameterDependency<ExportBoardIntent>(\.$file)
    var exportBoard

    func entities(for identifiers: [BoardEntity.ID]) async throws -> [BoardEntity] {
        var found: [BoardEntity] = []
        for id in identifiers {
            let parts = id.split(separator: "/").map(String.init)
            guard parts.count == 4,
                  let file = try await FileQuery().entities(for: [parts[0] + "/" + parts[1]]).first,
                  let board = try? await BoardEntity.boards(of: file).first(where: { $0.id == id }) else { continue }
            found.append(board)
        }
        return found
    }

    func entities(matching string: String) async throws -> [BoardEntity] {
        try await suggestedEntities().filter { $0.name.localizedStandardContains(string) }
    }

    func suggestedEntities() async throws -> [BoardEntity] {
        guard let file = exportBoard?.file else { return [] }
        return try await BoardEntity.boards(of: file)
    }
}

extension BoardExportFormat: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Format"
    // Literals, as App Intents' metadata wants them; the names of ``displayName``.
    static let caseDisplayRepresentations: [BoardExportFormat: DisplayRepresentation] = [
        .png: "PNG", .jpeg: "JPG", .webp: "WebP", .svg: "SVG", .pdf: "PDF",
    ]
}

/// Opens a file in the app, with the account it was found with.
struct OpenFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Open File"
    static let description = IntentDescription("Opens a Penpot file in the app.")
    static let openAppWhenRun = true

    @Parameter(title: "File")
    var file: FileEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$file)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await AppState.current?.openKnownFile(accountID: file.accountID, fileID: file.fileID)
        return .result()
    }
}

/// Exports a board through Penpot's exporter, as the app's export sheet does, and hands
/// the file to the shortcut.
struct ExportBoardIntent: AppIntent {
    static let title: LocalizedStringResource = "Export Board"
    static let description = IntentDescription("Exports a board as an image or PDF. Penpot's exporter draws it on the server.")

    @Parameter(title: "File")
    var file: FileEntity

    @Parameter(title: "Board")
    var board: BoardEntity

    @Parameter(title: "Format", default: .png)
    var format: BoardExportFormat

    @Parameter(title: "Scale", default: 1, inclusiveRange: (1, 4))
    var scale: Int

    static var parameterSummary: some ParameterSummary {
        // The file first: the boards to pick from are its boards.
        Summary("From \(\.$file), export \(\.$board) as \(\.$format)") {
            \.$scale
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let parts = board.parts, parts.fileID == file.fileID,
              let account = SessionStore.accounts.first(where: { $0.id == parts.accountID }) else {
            throw ShortcutError.boardNotInFile
        }
        guard let profileID = account.profileID else { throw ShortcutError.signedOut }
        let client = try ShortcutClient.client(for: account)
        let (data, filename) = try await client.exportBoard(
            fileID: parts.fileID, pageID: parts.pageID, boardID: parts.boardID, boardName: board.name,
            profileID: profileID, format: format, scale: scale)
        return .result(value: IntentFile(data: data, filename: filename, type: format.utType))
    }
}

struct ViewerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenFileIntent(),
                    phrases: ["Open a file in \(.applicationName)"],
                    shortTitle: "Open File", systemImageName: "doc")
        AppShortcut(intent: ExportBoardIntent(),
                    phrases: ["Export a board with \(.applicationName)"],
                    shortTitle: "Export Board", systemImageName: "square.and.arrow.up")
    }
}

enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case noAccount, signedOut, boardNotInFile

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noAccount: "This account is no longer in the app."
        case .signedOut: "Sign in to this account in the app first."
        case .boardNotInFile: "The board is not in this file."
        }
    }
}

/// Requests for Shortcuts, which run without the app's screens: with the account a file
/// was found with, also when another account is the active one.
enum ShortcutClient {
    /// Only the active account's session cookie is in the shared storage (``SessionStore``):
    /// another account's goes in by hand, from the Keychain.
    static func client(for account: StoredAccount) throws -> PenpotClient {
        if account.id == SessionStore.activeAccountID, SessionStore.sessionCookieValue(for: account.server) != nil {
            return PenpotClient(baseURL: account.server)
        }
        guard let token = SessionStore.token(for: account.id) else { throw ShortcutError.signedOut }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.httpAdditionalHeaders = ["Cookie": "\(SessionStore.cookieName)=\(token)"]
        return PenpotClient(baseURL: account.server, session: URLSession(configuration: configuration))
    }

    /// The file's outline as the file screen keeps it (``FileOutlineCache``), else loaded.
    static func outline(account: StoredAccount, fileID: String) async throws -> FileOutline {
        if let entry = FileOutlineCache.shared.entry(server: account.server, fileID: fileID) {
            return entry.outline
        }
        if let kept = OfflineStore.shared.outline(server: account.server, fileID: fileID) {
            return kept.outline
        }
        switch try await client(for: account).fileOutline(id: fileID) {
        case .loaded(let outline, let etag):
            if let etag {
                FileOutlineCache.shared.store(.init(etag: etag, outline: outline), server: account.server, fileID: fileID)
            }
            return outline
        case .notModified:
            throw ShortcutError.boardNotInFile
        }
    }
}
