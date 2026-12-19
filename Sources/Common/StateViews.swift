import SwiftUI

// These states stand in for a page's scroll view while it loads, fails or is empty, so each
// keeps the navigation bar following a live light/dark switch itself
// (`navigationChromeFollowsAppearance`). Their texts are short: on a wide screen they keep the
// sign-in form's width instead of one line across the page.

struct LoadingView: View {
    var message: LocalizedStringKey = "Loading…"

    var body: some View {
        VStack(spacing: 16) {
            // Penpot's animated pencil — the same loader the web app shows.
            PencilLoaderView()
                .frame(width: 100)
            Text(message)
                .font(.workSans(.callout))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationChromeFollowsAppearance()
    }
}

/// Size for the large glyph shown in `ContentUnavailableView`-style empty/error states.
let emptyStateIconSize: CGFloat = 48

struct ErrorStateView: View {
    let message: String
    var retry: (() -> Void)?
    var alternative: Alternative?

    /// Another way to what failed, beside trying again.
    struct Alternative {
        let title: LocalizedStringKey
        /// Trying again would most likely fail the same way, so this is the button to take.
        var isPreferred = false
        let action: () -> Void
    }

    var body: some View {
        ContentUnavailableView {
            AppIcon.warning.label("Something went wrong", size: emptyStateIconSize)
        } description: {
            Text(message)
        } actions: {
            let prefersAlternative = alternative?.isPreferred == true
            if let alternative, prefersAlternative {
                Button(alternative.title, action: alternative.action)
                    .buttonStyle(.penpot(.primary, size: .compact))
            }
            if let retry {
                Button("Try Again", action: retry)
                    .buttonStyle(.penpot(prefersAlternative ? .secondary : .primary, size: .compact,
                                         besidePrimary: prefersAlternative))
            }
            if let alternative, !prefersAlternative {
                Button(alternative.title, action: alternative.action)
                    .buttonStyle(.penpot(.secondary, size: .compact, besidePrimary: retry != nil))
            }
        }
        .penpotReadableWidth(.auth)
        .navigationChromeFollowsAppearance()
    }
}

struct EmptyStateView<Actions: View>: View {
    let title: LocalizedStringKey
    let icon: AppIcon
    let description: LocalizedStringKey?
    private let actions: Actions

    init(title: LocalizedStringKey, icon: AppIcon,
         description: LocalizedStringKey? = nil,
         @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.icon = icon
        self.description = description
        self.actions = actions()
    }

    var body: some View {
        ContentUnavailableView {
            icon.label(title, size: emptyStateIconSize)
        } description: {
            if let description { Text(description) }
        } actions: {
            actions
        }
        .penpotReadableWidth(.auth)
        .navigationChromeFollowsAppearance()
    }
}

extension EmptyStateView where Actions == EmptyView {
    init(title: LocalizedStringKey, icon: AppIcon, description: LocalizedStringKey? = nil) {
        self.init(title: title, icon: icon, description: description) { EmptyView() }
    }
}
