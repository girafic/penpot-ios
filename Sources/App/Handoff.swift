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

extension View {
    /// Offers `url` to the user's other devices while this view is on screen.
    func handoff(_ url: URL?, title: String) -> some View {
        userActivity(Handoff.activityType, isActive: url != nil) { activity in
            activity.title = title
            activity.webpageURL = url
            activity.isEligibleForHandoff = true
            activity.isEligibleForSearch = false
        }
    }
}
