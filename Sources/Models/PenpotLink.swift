import Foundation

/// A link into Penpot, as the web app, its "Copy link" and its emails make them: which
/// server, and there which team, file, page, boards, comment or view.
///
/// Penpot routed by hash until 2.19 (`/#/workspace?team-id=…`, emails still do) and by
/// query string since (`/?screen=workspace&team-id=…`); Penpot 1 put ids in the path
/// (`/#/workspace/<project-id>/<file-id>?page-id=…`, `/#/view/<file-id>?…`). All of them
/// read the same here. Routes: `app.main.ui.routes` (`legacy-routes` for the hash ones);
/// `board-id` comes from "Copy link" with boards selected (`copy-link-to-clipboard`, one
/// per board), `comment-id` from the comment emails (`format-comment-url`).
struct PenpotLink: Hashable, Sendable {
    /// The Penpot instance: scheme, host, port and any path it is served under.
    let server: URL
    let destination: Destination
    var teamID: String?
    var projectID: String?
    var fileID: String?
    var pageID: String?
    /// Boards "Copy link" selected; root boards or nested ones.
    var boardIDs: [String] = []
    var commentID: String?
    /// The view mode's board: its frame id (≥ 1.19.2), or its index in the view mode's
    /// frame list (``PenpotPage/viewerFrameIDs``).
    var frameID: String?
    var index: Int?
    /// A share link's id: the view mode a share link opens, for people outside the team too.
    var shareID: String?
    /// The link as it came, to hand to a browser.
    let url: URL

    enum Destination: Hashable, Sendable {
        /// The editor: a file, maybe a page, boards or a comment in it.
        case workspace
        /// The view mode, with the section it opens in.
        case viewer(Section)
        /// The dashboard: a team, maybe a project.
        case dashboard
    }

    enum Section: String, Hashable, Sendable {
        case interactions, comments, inspect
    }

    init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }

        // The route and its parameters: in the fragment (`#/workspace?…`), or in the query
        // with `screen` naming the route.
        let path: [String]
        let items: [URLQueryItem]
        if let fragment = components.fragment, fragment.hasPrefix("/"),
           let route = URLComponents(string: fragment) {
            path = route.path.split(separator: "/").map(String.init)
            items = route.queryItems ?? []
        } else if let screen = components.queryItems?.first(where: { $0.name == "screen" })?.value {
            path = screen.split(separator: "-", maxSplits: 1).map(String.init)
            items = components.queryItems ?? []
        } else {
            return nil
        }

        func value(_ name: String) -> String? {
            items.last { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }

        var team: String?, project: String?, file: String?, page: String?, index: Int?
        let destination: Destination
        switch path.first {
        case "workspace":
            destination = .workspace
            // Penpot 1: /workspace/<project-id>/<file-id>
            if path.count >= 3 { project = path[1]; file = path[2] }
        case "view", "viewer":
            destination = .viewer(value("section").flatMap(Section.init(rawValue:)) ?? .interactions)
            // Penpot 1: /view/<file-id>[/<page-id>/<index>]
            if path.count >= 2 { file = path[1] }
            if path.count >= 4 { page = path[2]; index = Int(path[3]) }
        case "dashboard":
            destination = .dashboard
            // Penpot 1: /dashboard/team/<team-id>/projects/<project-id>
            if path.count >= 3, path[1] == "team" { team = path[2] }
            if path.count >= 5, path[3] == "projects" { project = path[4] }
        default:
            return nil
        }
        file = value("file-id") ?? file
        // The editor and the view mode show a file: without one the link leads nowhere.
        if destination != .dashboard, file == nil { return nil }

        self.destination = destination
        teamID = value("team-id") ?? team
        projectID = value("project-id") ?? project
        fileID = file
        pageID = value("page-id") ?? page
        boardIDs = items.filter { $0.name == "board-id" }.compactMap(\.value).filter { !$0.isEmpty }
        commentID = value("comment-id")
        frameID = value("frame-id")
        self.index = value("index").flatMap(Int.init) ?? index
        shareID = value("share-id")

        // The server: everything before the route, without a trailing slash.
        components.fragment = nil
        components.query = nil
        if components.path.hasSuffix("/") { components.path.removeLast() }
        guard let server = components.url else { return nil }
        self.server = server
        self.url = url
    }

    /// A link handed to the app itself: `viewerforpenpot://open?url=<Penpot link>`, as
    /// Shortcuts and other apps can send it.
    init?(appURL: URL) {
        guard appURL.scheme?.lowercased() == Self.appScheme,
              let value = URLComponents(url: appURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value,
              let url = URL(string: value) else { return nil }
        self.init(url: url)
    }

    /// The first Penpot link in some text: a message, a mail, a pasted line.
    init?(text: String) {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..., in: text)
        for match in detector?.matches(in: text, range: range) ?? [] {
            if let url = match.url, let link = PenpotLink(url: url) {
                self = link
                return
            }
        }
        // A bare `design.penpot.app/#/…` has no scheme the detector insists on.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(" "), let url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed),
              let link = PenpotLink(url: url) else { return nil }
        self = link
    }

    static let appScheme = "viewerforpenpot"

    /// The link as the app takes it (``init(appURL:)``), for the share extension: the Penpot
    /// link goes in whole, its own `&`, `=` and `#` encoded so the query keeps them.
    var appURL: URL? {
        guard let value = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
            return nil
        }
        return URL(string: "\(Self.appScheme)://open?url=\(value)")
    }

    /// The server as people write it, for messages.
    var serverLabel: String {
        guard let host = server.host else { return server.absoluteString }
        return server.port.map { "\(host):\($0)" } ?? host
    }
}

extension PenpotLink: Identifiable {
    var id: URL { url }
}
