import Foundation

/// File version-history commands (Penpot ≥ 2.4). Request params are kebab-case; responses
/// camelCase. Mutation response bodies changed shape between server versions — they are
/// treated as opaque, and callers refetch the list after every mutation, exactly like the
/// web UI does. Missing edit rights surface as 404 `object-not-found` (never 403); a 404
/// *without* a `code` means the server predates the command (see
/// ``PenpotError/isUnknownCommand``).
extension PenpotClient {

    /// Lenient `create-file-snapshot` response: newer servers return a full snapshot map,
    /// 2.7 returns `{id, label}`, and only `id` is relied upon. Never throws — an empty
    /// or null body just yields a nil id.
    struct SnapshotRef: Decodable {
        let id: String?

        private enum CodingKeys: String, CodingKey { case id }

        init(from decoder: Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            id = try? container?.decodeIfPresent(String.self, forKey: .id)
        }
    }

    /// All snapshots of a file, newest first (`get-file-snapshots`). The server's SQL
    /// UNION doesn't guarantee a global order, so rows are sorted here.
    func fileSnapshots(fileID: String) async throws -> [FileSnapshot] {
        try await query("get-file-snapshots", params: ["file-id": fileID], as: [FileSnapshot].self)
            .sorted { $0.sortKey > $1.sortKey }
    }

    /// A version's content for a read-only preview (`get-file-snapshot`, Penpot ≥ 2.16): the
    /// file as it was, its pointers materialized by the server, as Penpot's own "Preview
    /// version" loads it. Older servers don't know the command
    /// (``PenpotError/isUnknownCommand``). A version of a big file is as big as the file.
    func fileVersion(fileID: String, snapshotID: String) async throws -> FileVersion {
        // Downloaded to a file and mapped from there (``FileVersion``): held in memory,
        // a design system's version alone took hundreds of MB. One at a time: what an
        // earlier preview left (the app ended before it closed) goes first.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("versions", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(snapshotID)-\(UUID().uuidString).json")
        let request = try queryRequest("get-file-snapshot", params: ["file-id": fileID, "id": snapshotID])
        try await transportDownload(for: request, to: file)
        return try await Task.detached(priority: .userInitiated) {
            do {
                let data = try Data(contentsOf: file, options: .alwaysMapped)
                return try FileVersion(snapshotID: snapshotID, data: data, file: file)
            } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
        }.value
    }

    /// Saves the file's current state as a named version (`create-file-snapshot`).
    ///
    /// 2.7.x stamps freshly created user snapshots with a future `deleted-at`; only a
    /// follow-up `update-file-snapshot` makes them permanent — so one is sent with the
    /// same label whenever the response carried an id. Harmless on newer servers.
    @discardableResult
    func createFileSnapshot(fileID: String, label: String) async throws -> SnapshotRef {
        let ref = try await mutation("create-file-snapshot",
                                     params: ["file-id": fileID, "label": label],
                                     as: SnapshotRef.self)
        if let id = ref.id {
            try? await updateFileSnapshot(fileID: fileID, id: id, label: label)
        }
        return ref
    }

    /// Renames a version (`update-file-snapshot`). This is also the "pin" operation: on a
    /// system autosave the server flips `created-by` to `"user"` and clears the expiry,
    /// making it a permanent version.
    func updateFileSnapshot(fileID: String, id: String, label: String) async throws {
        try await snapshotMutation("update-file-snapshot", fileID: fileID, params: ["id": id, "label": label])
    }

    /// Replaces the file's content with the snapshot (`restore-file-snapshot`). The
    /// server first saves a system backup of the *current* state, then bumps `revn` and
    /// soft-deletes all thumbnails (they regenerate). Concurrency conflicts surface as
    /// HTTP 500 with code `file-modified`/`file-locked` — retryable, not fatal.
    func restoreFileSnapshot(fileID: String, id: String) async throws {
        _ = try await mutation("restore-file-snapshot",
                               params: ["file-id": fileID, "id": id],
                               as: EmptyResponse.self)
    }

    /// Soft-deletes a version (`delete-file-snapshot`). System autosaves can't be
    /// deleted — the server answers 400 `system-snapshots-cant-be-deleted`.
    func deleteFileSnapshot(fileID: String, id: String) async throws {
        try await snapshotMutation("delete-file-snapshot", fileID: fileID, params: ["id": id])
    }

    /// Penpot 2.20 wants the snapshot's file with `update-file-snapshot` and
    /// `delete-file-snapshot` (`file-id`, required). Older servers' schemas for both are
    /// open (2.19 closes only a few, such as `create-file`'s), so they ignore it. Should a
    /// server refuse the field all the same, the call goes once more without it.
    private func snapshotMutation(_ command: String, fileID: String, params: [String: Any]) async throws {
        var withFile = params
        withFile["file-id"] = fileID
        do {
            _ = try await mutation(command, params: withFile, as: EmptyResponse.self)
        } catch PenpotError.server(let status, let body) where status == 400 && Self.rejectsFileIDField(body) {
            _ = try await mutation(command, params: params, as: EmptyResponse.self)
        }
    }

    /// A server refusing `file-id`: a `params-validation` whose explanation names it.
    static func rejectsFileIDField(_ body: String?) -> Bool {
        guard let body else { return false }
        return body.contains("params-validation") && body.contains("file-id")
    }
}
