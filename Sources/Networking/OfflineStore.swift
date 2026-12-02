import Foundation

/// Files kept on the device to open without a connection ("Available Offline", see
/// ``OfflineFiles``), one folder per server and file in Application Support (not the
/// caches, which iOS may empty), excluded from backups:
/// - `file.json`: what is kept, for whom, and how complete (``Manifest``);
/// - `outline.json`: the outline with its ETag, as ``FileOutlineCache`` keeps it;
/// - `search.json`: the file's search index, where there is one;
/// - `pages/<page id>_<revision>.json`: each page's `get-page` JSON;
/// - `renders/<id>_<revision>_v<render version>.<pdf|png>`: what ``BoardPreviewRenderer``
///   caches for the boards, the canvas' islands, the player's layers and the assets'
///   pictures.
///
/// Pages and renders carry their revision, so a file being saved anew never passes an
/// older page or picture off as the newer one.
///
/// Readers go through here only where the caches have nothing or the server can't be
/// reached: ``BoardPreviewRenderer`` for renders, ``PenpotClient`` for pages, the file
/// screen for its outline.
struct OfflineStore: Sendable {
    static let shared = OfflineStore()

    struct Manifest: Codable, Equatable, Sendable {
        var file: FileListItem
        var server: URL
        /// The accounts that keep the file; the copy goes when the last one lets go of it.
        var accounts: [String]
        /// The file's `revn` the outline and the pages are at.
        var revision: Int?
        /// Everything is in. False while it is saved, and after a save that stopped.
        var complete = false
        /// ``BoardPreviewRenderer/Key/renderVersion`` of the renders: an app that draws
        /// differently saves the file again.
        var renderVersion = BoardPreviewRenderer.Key.renderVersion
        /// When the last complete save ended (ISO 8601, for ``PenpotDate``).
        var savedAt: String?
        /// The folder's size on disk.
        var bytes: Int64 = 0
    }

    let root: URL?

    init(root: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("OfflineFiles", isDirectory: true)) {
        self.root = root
    }

    // MARK: Manifests

    func manifest(server: URL, fileID: String) -> Manifest? {
        guard let url = directory(server: server, fileID: fileID)?.appendingPathComponent("file.json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Manifest.self, from: data)
    }

    /// Every file kept, for every account.
    func manifests() -> [Manifest] {
        guard let root,
              let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        else { return [] }
        return folders.compactMap { folder in
            (try? Data(contentsOf: folder.appendingPathComponent("file.json")))
                .flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        }
    }

    func write(_ manifest: Manifest) {
        guard let data = try? JSONEncoder().encode(manifest) else { return }
        write(data, to: "file.json", server: manifest.server, fileID: manifest.file.id)
    }

    /// The file's folder and everything in it.
    func remove(server: URL, fileID: String) {
        if let folder = directory(server: server, fileID: fileID) {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// The folder's size on disk.
    func size(server: URL, fileID: String) -> Int64 {
        guard let folder = directory(server: server, fileID: fileID),
              let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    // MARK: Outline and search

    func outline(server: URL, fileID: String) -> FileOutlineCache.Entry? {
        read("outline.json", server: server, fileID: fileID)
            .flatMap { try? JSONDecoder().decode(FileOutlineCache.Entry.self, from: $0) }
    }

    func store(outline: FileOutlineCache.Entry, server: URL, fileID: String) {
        guard let data = try? JSONEncoder().encode(outline) else { return }
        write(data, to: "outline.json", server: server, fileID: fileID)
    }

    func search(server: URL, fileID: String) -> FileSearchIndex? {
        read("search.json", server: server, fileID: fileID)
            .flatMap { try? JSONDecoder().decode(FileSearchIndex.self, from: $0) }
    }

    func store(search: FileSearchIndex, server: URL, fileID: String) {
        guard let data = try? JSONEncoder().encode(search) else { return }
        write(data, to: "search.json", server: server, fileID: fileID)
    }

    // MARK: Pages

    /// Whether anything of the file is kept.
    func contains(server: URL, fileID: String) -> Bool {
        guard let folder = directory(server: server, fileID: fileID) else { return false }
        return FileManager.default.fileExists(atPath: folder.path)
    }

    /// A page's `get-page` JSON as kept at `revision`; with no revision, the newest kept.
    func page(server: URL, fileID: String, pageID: String, revision: Int?) -> Data? {
        guard let folder = directory(server: server, fileID: fileID)?.appendingPathComponent("pages") else { return nil }
        if let revision {
            return try? Data(contentsOf: folder.appendingPathComponent("\(pageID)_\(revision).json"))
        }
        return newest(in: folder, id: pageID, ext: "json")
    }

    func store(pageJSON: Data, server: URL, fileID: String, pageID: String, revision: Int) {
        write(pageJSON, to: "pages/\(pageID)_\(revision).json", server: server, fileID: fileID)
    }

    // MARK: Renders

    /// What ``BoardPreviewRenderer`` caches under `key`, kept at the key's revision and
    /// drawn by this app's renderer (``BoardPreviewRenderer/Key/renderVersion``); with
    /// `anyRevision`, else the newest kept, however drawn (offline, an older picture
    /// beats none).
    func render(for key: BoardPreviewRenderer.Key, anyRevision: Bool = false) -> Data? {
        guard let server = URL(string: key.server),
              let folder = directory(server: server, fileID: key.fileID)?.appendingPathComponent("renders")
        else { return nil }
        let ext = key.kind.fileExtension
        if let data = try? Data(contentsOf: folder.appendingPathComponent(Self.renderName(key))) {
            return data
        }
        return anyRevision ? newest(in: folder, id: key.boardID, ext: ext) : nil
    }

    func store(render data: Data, for key: BoardPreviewRenderer.Key) {
        guard let server = URL(string: key.server) else { return }
        write(data, to: "renders/\(Self.renderName(key))", server: server, fileID: key.fileID)
    }

    /// Drops the pages and renders of any other revision than `revision`, the pages not
    /// among `pageIDs`, and renders an older app drew.
    func keepOnly(revision: Int, pageIDs: Set<String>, server: URL, fileID: String) {
        guard let folder = directory(server: server, fileID: fileID) else { return }
        let manager = FileManager.default
        let pages = folder.appendingPathComponent("pages")
        for name in (try? manager.contentsOfDirectory(atPath: pages.path)) ?? [] {
            let parts = Self.parts(of: name)
            if parts.revision != revision || !pageIDs.contains(parts.id) {
                try? manager.removeItem(at: pages.appendingPathComponent(name))
            }
        }
        let renders = folder.appendingPathComponent("renders")
        for name in (try? manager.contentsOfDirectory(atPath: renders.path)) ?? [] {
            let parts = Self.parts(of: name)
            if parts.revision != revision || parts.version != BoardPreviewRenderer.Key.renderVersion {
                try? manager.removeItem(at: renders.appendingPathComponent(name))
            }
        }
    }

    private static func renderName(_ key: BoardPreviewRenderer.Key) -> String {
        "\(key.boardID)_\(key.revision)_v\(BoardPreviewRenderer.Key.renderVersion).\(key.kind.fileExtension)"
    }

    /// `<id>_<revision>[_v<version>].<ext>`; ids have no underscore (UUIDs, with
    /// prefixes such as `island-`).
    static func parts(of name: String) -> (id: String, revision: Int?, version: Int?) {
        let fields = (name as NSString).deletingPathExtension.split(separator: "_").map(String.init)
        guard fields.count >= 2 else { return (fields.first ?? name, nil, nil) }
        let version = fields.count >= 3 && fields[2].hasPrefix("v") ? Int(fields[2].dropFirst()) : nil
        return (fields[0], Int(fields[1]), version)
    }

    /// The file of `id` at the highest revision in `folder`.
    private func newest(in folder: URL, id: String, ext: String) -> Data? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        let newest = names
            .filter { $0.hasSuffix(".\(ext)") }
            .map { ($0, Self.parts(of: $0)) }
            .filter { $0.1.id == id }
            .max { ($0.1.revision ?? -1) < ($1.1.revision ?? -1) }
        return newest.flatMap { try? Data(contentsOf: folder.appendingPathComponent($0.0)) }
    }

    // MARK: Files

    private func directory(server: URL, fileID: String) -> URL? {
        let host = server.host ?? "server"
        let port = server.port.map { "_\($0)" } ?? ""
        return root?.appendingPathComponent("\(host)\(port)_\(fileID)", isDirectory: true)
    }

    private func read(_ name: String, server: URL, fileID: String) -> Data? {
        guard let url = directory(server: server, fileID: fileID)?.appendingPathComponent(name) else { return nil }
        return try? Data(contentsOf: url)
    }

    private func write(_ data: Data, to name: String, server: URL, fileID: String) {
        guard let root, let url = directory(server: server, fileID: fileID)?.appendingPathComponent(name) else { return }
        let manager = FileManager.default
        if !manager.fileExists(atPath: root.path) {
            try? manager.createDirectory(at: root, withIntermediateDirectories: true)
            // Copies of what the server holds: not worth a backup.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var excluded = root
            try? excluded.setResourceValues(values)
        }
        try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
