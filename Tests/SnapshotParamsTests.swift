import XCTest
@testable import PenpotiOS

/// Penpot 2.20 requires the snapshot's `file-id` with `update-file-snapshot` and
/// `delete-file-snapshot`; older servers ignore it (their schemas for both are open). The
/// app sends it, and once more without it should a server refuse the field.
final class SnapshotParamsTests: XCTestCase {

    /// Records each request's JSON body; refuses `file-id` like a closed schema when asked to.
    private final class StubProtocol: URLProtocol {
        nonisolated(unsafe) static var refusesFileID = false
        nonisolated(unsafe) static var bodies: [[String: Any]] = []

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            var data = request.httpBody ?? Data()
            if data.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buffer, maxLength: buffer.count)
                    if read <= 0 { break }
                    data.append(buffer, count: read)
                }
                stream.close()
            }
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            Self.bodies.append(body)
            let refused = Self.refusesFileID && body["file-id"] != nil
            let status = refused ? 400 : 200
            let answer = refused
                ? #"{"type":"validation","code":"params-validation","explain":"{:file-id [\"disallowed key\"]}"}"#
                : "null"
            let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(answer.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private func client() -> PenpotClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return PenpotClient(baseURL: URL(string: "https://penpot.test")!, session: URLSession(configuration: configuration))
    }

    override func setUp() {
        super.setUp()
        StubProtocol.refusesFileID = false
        StubProtocol.bodies = []
    }

    func testA220ServerGetsTheFileID() async throws {
        try await client().updateFileSnapshot(fileID: "file-1", id: "snap-1", label: "Pinned")
        XCTAssertEqual(StubProtocol.bodies.count, 1)
        XCTAssertEqual(StubProtocol.bodies[0]["file-id"] as? String, "file-1")
        XCTAssertEqual(StubProtocol.bodies[0]["id"] as? String, "snap-1")
        XCTAssertEqual(StubProtocol.bodies[0]["label"] as? String, "Pinned")
    }

    func testARefusingServerGetsTheCallAgainWithoutIt() async throws {
        StubProtocol.refusesFileID = true
        try await client().deleteFileSnapshot(fileID: "file-1", id: "snap-1")
        XCTAssertEqual(StubProtocol.bodies.count, 2)
        XCTAssertEqual(StubProtocol.bodies[0]["file-id"] as? String, "file-1")
        XCTAssertNil(StubProtocol.bodies[1]["file-id"])
        XCTAssertEqual(StubProtocol.bodies[1]["id"] as? String, "snap-1")
    }

    func testOnlyARefusedFileIDIsRetried() {
        XCTAssertTrue(PenpotClient.rejectsFileIDField(#"{"code":"params-validation","explain":"{:file-id [\"disallowed key\"]}"}"#))
        XCTAssertFalse(PenpotClient.rejectsFileIDField(#"{"code":"params-validation","explain":"{:label [\"should be a string\"]}"}"#))
        XCTAssertFalse(PenpotClient.rejectsFileIDField(#"{"code":"system-snapshots-cant-be-deleted"}"#))
        XCTAssertFalse(PenpotClient.rejectsFileIDField(nil))
    }
}
