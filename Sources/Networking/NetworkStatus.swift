import Foundation
import Network
import os

/// Whether the device has a way to the network at all (`NWPathMonitor`).
///
/// "Online" only means a path exists: a server may still be out of reach (a dead Wi-Fi, a
/// stopped devenv). So the offline copies (``OfflineStore``) are also used when a request
/// fails for want of a connection (``isConnectivityError(_:)``). "Offline" is certain,
/// though: then the app takes what it has kept at once, instead of waiting for requests
/// to fail, and draws nothing new (``LocalBoardRenderer``), since the fonts and images a
/// board needs come from the server.
final class NetworkStatus: @unchecked Sendable {
    static let shared = NetworkStatus()

    private let monitor = NWPathMonitor()
    private let online = OSAllocatedUnfairLock(initialState: true)

    /// Posted when a way to the network appears where there was none (``CommentOutbox``
    /// sends then).
    static let becameOnline = Notification.Name("io.github.girafic.viewerforpenpot.becameOnline")

    private init() {
        monitor.pathUpdateHandler = { [online] path in
            let isOnline = path.status == .satisfied
            let came = online.withLock { state -> Bool in
                defer { state = isOnline }
                return !state && isOnline
            }
            if came { NotificationCenter.default.post(name: Self.becameOnline, object: nil) }
        }
        monitor.start(queue: DispatchQueue(label: "io.github.girafic.viewerforpenpot.network"))
    }

    /// `true` until the monitor's first answer says otherwise.
    var isOnline: Bool {
        #if DEBUG
        if Self.simulatesOffline { return false }
        #endif
        return online.withLock { $0 }
    }

    #if DEBUG
    /// Launch with `-SimulateOffline YES` to try the offline copies in the Simulator,
    /// whose network is the Mac's: requests fail as without a connection.
    static var simulatesOffline: Bool { UserDefaults.standard.bool(forKey: "SimulateOffline") }
    #endif

    /// The request failed for want of a connection, not because of the server. A timeout
    /// counts unless `countingTimeouts` is off: the exporter times out on a heavy board,
    /// with the network fine (``BoardPreviewRenderer/outcome(of:)``).
    static func isConnectivityError(_ error: Error, countingTimeouts: Bool = true) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
             .secureConnectionFailed:
            return true
        case .timedOut:
            return countingTimeouts
        default:
            return false
        }
    }
}
