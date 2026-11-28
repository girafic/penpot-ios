import SwiftUI

extension View {
    /// Names the active account under the screen's title once the app has more than one:
    /// the dashboard and the team screens look alike in every account (each has a team
    /// called "Your Penpot"), and what is done there is done as that account. The file
    /// screens leave it out; their bars are full and the file's team says enough.
    func accountSubtitle() -> some View {
        modifier(AccountSubtitleModifier())
    }
}

private struct AccountSubtitleModifier: ViewModifier {
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), let subtitle = appState.accountSubtitle {
            // The bar draws it in UIKit: its font is set in `PenpotApp.applyWorkSansChrome`.
            content.navigationSubtitle(Text(verbatim: subtitle))
        } else {
            content
        }
    }
}
