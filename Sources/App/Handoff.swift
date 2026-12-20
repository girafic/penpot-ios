import SwiftUI

/// Handoff: what is on screen, offered to the user's other devices as its Penpot link. A
/// Mac opens it in its browser (Penpot's editor or view mode, where one is signed in); an
/// iPhone with the app opens it in the app (``RootView``'s `onContinueUserActivity`). The
/// link goes through Apple's Handoff, to the devices signed in to the same Apple Account.
enum Handoff {
    /// The activity type, declared in the Info.plist (`NSUserActivityTypes`).
    static let activityType = "io.github.girafic.viewerforpenpot.viewing"

    /// A file in Penpot's workspace: on a page, with a board selected (Penpot's "Copy link").
    /// The hash route every server takes (2.19 redirects it).
    static func workspaceURL(server: URL?, fileID: String, teamID: String?, pageID: String? = nil,
                             boardID: String? = nil) -> URL? {
        guard let server else { return nil }
        var base = server.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        var query = teamID.map { "team-id=\($0)&" } ?? ""
        query += "file-id=\(fileID)"
        if let pageID { query += "&page-id=\(pageID)" }
        if let boardID { query += "&board-id=\(boardID)" }
        return URL(string: "\(base)/#/workspace?\(query)")
    }

    /// A page playing in Penpot's view mode, at a board.
    static func viewModeURL(server: URL?, fileID: String, pageID: String, boardID: String?) -> URL? {
        guard let server else { return nil }
        var base = server.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        let frame = boardID.map { "&frame-id=\($0)" } ?? ""
        return URL(string: "\(base)/#/view?file-id=\(fileID)&page-id=\(pageID)\(frame)&section=interactions")
    }
}

/// What the screens on the display offer, the topmost last: that one is handed off. A cover
/// closed gives way to the screen under it, which never disappeared.
@MainActor
final class HandoffOffers {
    static let shared = HandoffOffers()

    struct Offer: Equatable {
        let id: UUID
        var url: URL?
        var title: String
    }

    private(set) var offers: [Offer] = []
    private var activity: NSUserActivity?

    /// The link another device is shown.
    var current: URL? { offers.last?.url }

    func offer(_ offer: Offer) {
        if let index = offers.firstIndex(where: { $0.id == offer.id }) {
            guard offers[index] != offer else { return }
            offers[index] = offer
        } else {
            offers.append(offer)
        }
        publish()
    }

    func withdraw(_ id: UUID) {
        offers.removeAll { $0.id == id }
        publish()
    }

    private func publish() {
        guard let top = offers.last, let url = top.url else {
            activity?.invalidate()
            activity = nil
            return
        }
        guard activity?.webpageURL != url || activity?.title != top.title else { return }
        activity?.invalidate()
        let next = NSUserActivity(activityType: Handoff.activityType)
        next.title = top.title
        next.webpageURL = url
        next.isEligibleForHandoff = true
        next.isEligibleForSearch = false
        next.becomeCurrent()
        activity = next
    }
}

extension View {
    /// Offers `url` to the user's other devices while this view is on screen. Not SwiftUI's
    /// `userActivity`: its closure and tracking state hold each other, so every screen
    /// offering one stayed in memory.
    func handoff(_ url: URL?, title: String) -> some View {
        modifier(HandoffModifier(url: url, title: title))
    }
}

private struct HandoffModifier: ViewModifier {
    let url: URL?
    let title: String
    @State private var id = UUID()
    @State private var isOnScreen = false

    private var offer: HandoffOffers.Offer { .init(id: id, url: url, title: title) }

    func body(content: Content) -> some View {
        content
            .onAppear {
                isOnScreen = true
                HandoffOffers.shared.offer(offer)
            }
            .onDisappear {
                isOnScreen = false
                HandoffOffers.shared.withdraw(id)
            }
            .onChange(of: offer) { _, offer in
                if isOnScreen { HandoffOffers.shared.offer(offer) }
            }
    }
}
