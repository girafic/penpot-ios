import SwiftUI

/// Penpot's "no permission" page for a file (`request-access*` in `ui/static.cljs`): a
/// link led to a file of a team one isn't in. "Request access" mails the team's owner,
/// who can invite one in; asked once already (a day), it says so, as Penpot does.
struct RequestAccessView: View {
    @Environment(AppState.self) private var appState
    let fileID: String

    @State private var state = Phase.ask
    @State private var error: String?

    private enum Phase { case ask, sending, sent, alreadyRequested }

    var body: some View {
        ContentUnavailableView {
            switch state {
            case .sent:
                AppIcon.tick.label("Your request has been sent correctly!", size: emptyStateIconSize)
            case .alreadyRequested:
                AppIcon.tick.label("You have already requested access to this file.", size: emptyStateIconSize)
            case .ask, .sending:
                AppIcon.lock.label("You don't have access to this file.", size: emptyStateIconSize)
            }
        } description: {
            switch state {
            case .ask, .sending:
                VStack(spacing: 8) {
                    Text("To access this file, you can ask the team owner.")
                    Text("If the owner allows it, you're going to be invited to the team.")
                    if let error {
                        Text(error).foregroundStyle(Color.penpotDangerText)
                    }
                }
            case .sent, .alreadyRequested:
                Text("If the owner allows it, you're going to be invited to the team.")
            }
        } actions: {
            if state == .ask || state == .sending {
                PenpotPrimaryButton(title: "Request access", isBusy: state == .sending) {
                    Task { await request() }
                }
                .fixedSize()
            }
        }
        .penpotReadableWidth(.auth)
        .navigationChromeFollowsAppearance()
    }

    private func request() async {
        guard let client = appState.client else { return }
        state = .sending
        error = nil
        do {
            try await client.requestAccess(fileID: fileID)
            state = .sent
        } catch let failure as PenpotError where failure.serverErrorCode == "request-already-sent" {
            state = .alreadyRequested
        } catch PenpotError.unauthorized {
            appState.logout()
        } catch {
            state = .ask
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
