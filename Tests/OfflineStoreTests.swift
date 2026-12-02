import XCTest
@testable import PenpotiOS

/// Files kept offline: what is kept per revision, what a save leaves behind, and where the
/// client takes a page from.
final class OfflineStoreTests: XCTestCase {

    /// Answers every request with `failure` or a 200 carrying `body`, and counts requests.
    private final class StubProtocol: URLProtocol {
        nonisolated(unsafe) static var failure: URLError?
        nonisolated(unsafe) static var body = Data()
        nonisolated(unsafe) static var requests = 0

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.requests += 1
            if let failure = Self.failure {
                client?.urlProtocol(self, didFailWithError: failure)
                return
            }
            let http = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.body)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private var root: URL!
    private var store: OfflineStore!
    private let server = URL(string: "https://penpot.test")!
    private let file = FileListItem(id: "file-1", name: "Café", projectId: "project-1", teamId: "team-1",
                                    modifiedAt: nil, isShared: false, thumbnailId: nil)

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("OfflineStoreTests-\(UUID().uuidString)")
        store = OfflineStore(root: root)
        StubProtocol.failure = nil
        StubProtocol.body = Data()
        StubProtocol.requests = 0
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    private func key(_ boardID: String, revision: Int, kind: BoardPreviewRenderer.Kind = .vector) -> BoardPreviewRenderer.Key {
        .init(server: server.absoluteString, fileID: file.id, boardID: boardID, revision: revision, kind: kind)
    }

    func testManifestRoundTripsAndIsListed() {
        var manifest = OfflineStore.Manifest(file: file, server: server, accounts: ["a"])
        manifest.revision = 12
        store.write(manifest)
        XCTAssertEqual(store.manifest(server: server, fileID: file.id), manifest)
        XCTAssertEqual(store.manifests(), [manifest])
        XCTAssertTrue(store.contains(server: server, fileID: file.id))
        // Copies of what the server holds stay out of backups.
        XCTAssertEqual(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)

        store.remove(server: server, fileID: file.id)
        XCTAssertNil(store.manifest(server: server, fileID: file.id))
        XCTAssertFalse(store.contains(server: server, fileID: file.id))
    }

    func testARenderIsFoundAtItsRevisionAndOfflineAtTheNewestKept() {
        store.store(render: Data("r3".utf8), for: key("board-1", revision: 3))
        store.store(render: Data("r5".utf8), for: key("board-1", revision: 5))
        store.store(render: Data("preview".utf8), for: key("board-1", revision: 5, kind: .preview))

        XCTAssertEqual(store.render(for: key("board-1", revision: 3)), Data("r3".utf8))
        XCTAssertEqual(store.render(for: key("board-1", revision: 5, kind: .preview)), Data("preview".utf8))
        // Online, another revision is drawn anew, never passed off as the kept one.
        XCTAssertNil(store.render(for: key("board-1", revision: 7)))
        // Offline, an older picture beats none.
        XCTAssertEqual(store.render(for: key("board-1", revision: 7), anyRevision: true), Data("r5".utf8))
        XCTAssertNil(store.render(for: key("board-2", revision: 7), anyRevision: true))
    }

    func testPagesAreKeptPerRevision() {
        store.store(pageJSON: Data("old".utf8), server: server, fileID: file.id, pageID: "page-1", revision: 3)
        store.store(pageJSON: Data("new".utf8), server: server, fileID: file.id, pageID: "page-1", revision: 4)
        XCTAssertEqual(store.page(server: server, fileID: file.id, pageID: "page-1", revision: 3), Data("old".utf8))
        XCTAssertEqual(store.page(server: server, fileID: file.id, pageID: "page-1", revision: nil), Data("new".utf8))
        XCTAssertNil(store.page(server: server, fileID: file.id, pageID: "page-1", revision: 9))
    }

    func testAFinishedSaveKeepsOnlyItsRevisionAndPages() throws {
        store.store(pageJSON: Data(), server: server, fileID: file.id, pageID: "page-1", revision: 3)
        store.store(pageJSON: Data(), server: server, fileID: file.id, pageID: "page-1", revision: 4)
        store.store(pageJSON: Data(), server: server, fileID: file.id, pageID: "page-gone", revision: 4)
        store.store(render: Data(), for: key("board-1", revision: 3))
        store.store(render: Data(), for: key("board-1", revision: 4))
        store.store(render: Data(), for: key("island-abc", revision: 4, kind: .preview))
        // Drawn by an older app: the renderer has changed since.
        let renders = root.appendingPathComponent("penpot.test_file-1/renders")
        try Data().write(to: renders.appendingPathComponent("fixed-board-1_4_v1.pdf"))

        store.keepOnly(revision: 4, pageIDs: ["page-1"], server: server, fileID: file.id)

        let pages = try FileManager.default.contentsOfDirectory(
            atPath: root.appendingPathComponent("penpot.test_file-1/pages").path)
        XCTAssertEqual(pages, ["page-1_4.json"])
        let version = BoardPreviewRenderer.Key.renderVersion
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: renders.path)),
                       ["board-1_4_v\(version).pdf", "island-abc_4_v\(version).png"])
    }

    func testFileNamesSplitIntoIdRevisionAndVersion() {
        XCTAssertEqual(OfflineStore.parts(of: "fixed-0a1b-2c_17_v6.pdf").id, "fixed-0a1b-2c")
        XCTAssertEqual(OfflineStore.parts(of: "fixed-0a1b-2c_17_v6.pdf").revision, 17)
        XCTAssertEqual(OfflineStore.parts(of: "fixed-0a1b-2c_17_v6.pdf").version, 6)
        XCTAssertEqual(OfflineStore.parts(of: "page-1_4.json").revision, 4)
        XCTAssertNil(OfflineStore.parts(of: "page-1_4.json").version)
    }

    // MARK: The client

    private func client() -> PenpotClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return PenpotClient(baseURL: server, session: URLSession(configuration: configuration), offline: store)
    }

    func testAPageKeptAtTheShownRevisionNeedsNoRequest() async throws {
        store.store(pageJSON: Data("kept".utf8), server: server, fileID: file.id, pageID: "page-1", revision: 4)
        let json = try await client().pageJSON(fileID: file.id, pageID: "page-1", revision: 4)
        XCTAssertEqual(json, Data("kept".utf8))
        XCTAssertEqual(StubProtocol.requests, 0)
    }

    func testAPageOfAnotherRevisionComesFromTheServer() async throws {
        store.store(pageJSON: Data("kept".utf8), server: server, fileID: file.id, pageID: "page-1", revision: 4)
        StubProtocol.body = Data("fresh".utf8)
        let json = try await client().pageJSON(fileID: file.id, pageID: "page-1", revision: 5)
        XCTAssertEqual(json, Data("fresh".utf8))
        XCTAssertEqual(StubProtocol.requests, 1)
    }

    func testWithoutAConnectionTheKeptPageAnswers() async throws {
        store.store(pageJSON: Data("kept".utf8), server: server, fileID: file.id, pageID: "page-1", revision: 4)
        StubProtocol.failure = URLError(.cannotConnectToHost)
        let json = try await client().pageJSON(fileID: file.id, pageID: "page-1", revision: 5)
        XCTAssertEqual(json, Data("kept".utf8))
    }

    func testWithoutAConnectionAFileNotKeptFails() async {
        StubProtocol.failure = URLError(.cannotConnectToHost)
        do {
            _ = try await client().pageJSON(fileID: file.id, pageID: "page-1", revision: 5)
            XCTFail("expected the connection error")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .cannotConnectToHost)
        }
    }

    func testAServerErrorIsNotAnsweredFromTheCopy() async {
        store.store(pageJSON: Data("kept".utf8), server: server, fileID: file.id, pageID: "page-1", revision: 4)
        StubProtocol.failure = URLError(.badServerResponse)
        do {
            _ = try await client().pageJSON(fileID: file.id, pageID: "page-1", revision: 5)
            XCTFail("expected the server's error")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
        }
    }
}
