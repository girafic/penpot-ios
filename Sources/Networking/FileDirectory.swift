import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// A file the app knows of for an account: one of Penpot's recent files of a team (the ten
/// last changed per project, `get-team-recent-files`), or one opened in the app.
struct KnownFile: Codable, Hashable, Sendable {
    let id: String
    var name: String
    var teamID: String
    var teamName: String
    var projectID: String?
    var projectName: String?
    var modifiedAt: Date?
    /// When it was last opened in the app. Such a file stays known after it left the
    /// recent ones (up to ``FileDirectory/openedLimit``).
    var openedAt: Date?

    /// "Project · Team": what tells files of one name apart.
    var detail: String {
        [projectName, teamName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The files iOS search (Spotlight) finds and Shortcuts picks from (``FileEntity``), for
/// each account: every team's recent files and the files opened in the app.
///
/// The dashboard refreshes it (two requests per team, at most every
/// ``refreshInterval``); opening a file adds it. Kept in Application Support, out of
/// backups, one JSON per account; the Spotlight items are the same files, in the
/// account's domain. The user's own Log Out and removing an account forget both.
actor FileDirectory {
    static let shared = FileDirectory()

    /// Each refresh costs two requests per team.
    static let refreshInterval: TimeInterval = 30 * 60
    /// Files opened in the app, beyond the recent ones, that stay known.
    static let openedLimit = 50

    private struct Stored: Codable {
        var refreshedAt: Date?
        var files: [KnownFile] = []
    }

    private let directory: URL?
    private let indexesSpotlight: Bool
    private var loaded: [String: Stored] = [:]

    init(directory: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("FileDirectory", isDirectory: true),
         indexesSpotlight: Bool = true) {
        self.directory = directory
        self.indexesSpotlight = indexesSpotlight
    }

    func files(accountID: String) -> [KnownFile] { load(accountID).files }

    func file(accountID: String, fileID: String) -> KnownFile? {
        load(accountID).files.first { $0.id == fileID }
    }

    /// Reads every team's projects and recent files again, unless that happened less than
    /// ``refreshInterval`` ago. A team that can't be read keeps the files it had.
    func refresh(client: PenpotClient, accountID: String, teams: [Team], force: Bool = false) async {
        if !force, let refreshedAt = load(accountID).refreshedAt,
           Date().timeIntervalSince(refreshedAt) < Self.refreshInterval { return }
        var recent: [KnownFile] = []
        var readTeams: Set<String> = []
        for team in teams {
            async let projects = client.projects(teamID: team.id)
            async let files = client.recentFiles(teamID: team.id)
            guard let projects = try? await projects, let files = try? await files else { continue }
            readTeams.insert(team.id)
            let projectNames = Dictionary(projects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            recent += files.map { file in
                let project = file.projectId.flatMap { projectNames[$0] }
                return KnownFile(id: file.id, name: file.name, teamID: team.id, teamName: team.displayName,
                                 projectID: file.projectId, projectName: project.map(Self.projectName),
                                 modifiedAt: file.modifiedAt.flatMap(Self.date))
            }
        }
        var stored = load(accountID)
        let previous = stored.files
        stored.files = Self.merge(previous: previous, recent: recent, teams: Set(teams.map(\.id)),
                                  readTeams: readTeams)
        if readTeams.count == teams.count { stored.refreshedAt = Date() }
        save(stored, accountID: accountID, previous: previous)
    }

    /// The recent files, each keeping when it was opened, then the files opened in the app
    /// that aren't among them (the latest ``openedLimit``), then the files of teams that
    /// couldn't be read. Files of teams the account left go.
    static func merge(previous: [KnownFile], recent: [KnownFile], teams: Set<String>,
                      readTeams: Set<String>) -> [KnownFile] {
        let before = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen: Set<String> = []
        var merged: [KnownFile] = []
        for var file in recent where seen.insert(file.id).inserted {
            file.openedAt = before[file.id]?.openedAt
            merged.append(file)
        }
        let opened = previous
            .filter { $0.openedAt != nil && readTeams.contains($0.teamID) && !seen.contains($0.id) }
            .sorted { $0.openedAt! > $1.openedAt! }
            .prefix(openedLimit)
        merged += opened
        seen.formUnion(opened.map(\.id))
        merged += previous.filter { teams.contains($0.teamID) && !readTeams.contains($0.teamID) && !seen.contains($0.id) }
        return merged
    }

    /// A file opened in the app. One it doesn't know yet gets its project's and team's
    /// names from the server.
    func noteOpened(client: PenpotClient, accountID: String, fileID: String, name: String,
                    teamID: String?, projectID: String?) async {
        let now = Date()
        if var known = file(accountID: accountID, fileID: fileID) {
            known.openedAt = now
            if !name.isEmpty { known.name = name }
            put(known, accountID: accountID)
            return
        }
        guard !name.isEmpty else { return }
        let project = try? await projectID.asyncMap { try await client.project(id: $0) }
        guard let teamID = teamID ?? project?.teamId,
              let team = try? await client.teams().first(where: { $0.id == teamID }) else { return }
        put(KnownFile(id: fileID, name: name, teamID: teamID, teamName: team.displayName,
                      projectID: projectID, projectName: project.map(Self.projectName), openedAt: now),
            accountID: accountID)
    }

    /// A file that is gone (deleted, or no longer readable for the account).
    func remove(accountID: String, fileID: String) {
        var stored = load(accountID)
        let previous = stored.files
        stored.files.removeAll { $0.id == fileID }
        guard stored.files.count != previous.count else { return }
        save(stored, accountID: accountID, previous: previous)
    }

    /// Everything of an account: its user logged out, or it was removed.
    func forget(accountID: String) {
        loaded[accountID] = nil
        if let url = fileURL(accountID) { try? FileManager.default.removeItem(at: url) }
        if indexesSpotlight { Spotlight.remove(accountID: accountID) }
    }

    // MARK: Storage

    private func put(_ file: KnownFile, accountID: String) {
        var stored = load(accountID)
        let previous = stored.files
        stored.files.removeAll { $0.id == file.id }
        stored.files.append(file)
        save(stored, accountID: accountID, previous: previous)
    }

    private func load(_ accountID: String) -> Stored {
        if let stored = loaded[accountID] { return stored }
        let stored = fileURL(accountID).flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
        loaded[accountID] = stored
        return stored
    }

    private func save(_ stored: Stored, accountID: String, previous: [KnownFile]) {
        loaded[accountID] = stored
        if let directory, let url = fileURL(accountID), let data = try? JSONEncoder().encode(stored) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var excluded = directory
            try? excluded.setResourceValues(values)
            try? data.write(to: url, options: .atomic)
        }
        guard indexesSpotlight else { return }
        // All of them, not only what changed: iOS may have emptied the index since (search
        // switched off and on for the app), and a few hundred items are quickly indexed.
        let ids = Set(stored.files.map(\.id))
        Spotlight.index(stored.files, accountID: accountID,
                        removing: previous.map(\.id).filter { !ids.contains($0) })
    }

    private func fileURL(_ accountID: String) -> URL? {
        // Account ids are the app's own UUIDs; anything else stays out of the path.
        guard accountID.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return nil }
        return directory?.appendingPathComponent("\(accountID).json")
    }

    private static func projectName(_ project: Project) -> String {
        project.isDefaultProject ? .appLocalized("Drafts") : project.name
    }

    private static func date(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}

/// The app's files in iOS search: one item per known file (``FileDirectory``), in its
/// account's domain. A tap opens the file with that account (``AppState/openKnownFile(accountID:fileID:)``).
enum Spotlight {
    static func identifier(accountID: String, fileID: String) -> String { "\(accountID)/\(fileID)" }

    static func parse(_ identifier: String) -> (accountID: String, fileID: String)? {
        let parts = identifier.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (String(parts[0]), String(parts[1]))
    }

    static func item(for file: KnownFile, accountID: String) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .content)
        attributes.title = file.name
        attributes.displayName = file.name
        attributes.contentDescription = file.detail
        attributes.contentModificationDate = file.modifiedAt
        attributes.keywords = [file.projectName, file.teamName, "Penpot"].compactMap { $0 }.filter { !$0.isEmpty }
        let item = CSSearchableItem(uniqueIdentifier: identifier(accountID: accountID, fileID: file.id),
                                    domainIdentifier: accountID, attributeSet: attributes)
        item.expirationDate = .distantFuture
        return item
    }

    static func index(_ files: [KnownFile], accountID: String, removing removed: [String]) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let index = CSSearchableIndex.default()
        if !removed.isEmpty {
            index.deleteSearchableItems(withIdentifiers: removed.map { identifier(accountID: accountID, fileID: $0) })
        }
        if !files.isEmpty {
            index.indexSearchableItems(files.map { item(for: $0, accountID: accountID) })
        }
    }

    static func remove(accountID: String) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [accountID])
    }
}

private extension Optional {
    func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
        switch self {
        case .some(let value): try await transform(value)
        case .none: nil
        }
    }
}
