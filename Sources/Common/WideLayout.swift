import SwiftUI
import UIKit

/// Sidebars on wide screens (an iPad window, the iPhone Duo's inner screen, landscape),
/// decided by the width a screen has, never by the device: Penpot's web layout, the
/// navigation on the left and the details on the right.
enum WideLayout {
    /// From here a screen has sidebars.
    static let minimumWidth: CGFloat = 600
    /// Penpot's sidebars are 318 px wide (`right-sidebar-default-width`, `left-…`).
    static let sidebarWidth: CGFloat = 318
    /// A sidebar takes at most this share of the width.
    static let sidebarShare: CGFloat = 0.45

    static func isWide(_ width: CGFloat?) -> Bool { (width ?? 0) >= minimumWidth }

    /// A sidebar's width on a screen this wide.
    static func sidebarWidth(in width: CGFloat?) -> CGFloat {
        min(sidebarWidth, (width ?? 0) * sidebarShare)
    }

    /// The app's window on an iPad, and the screen it is on.
    @MainActor
    private static var padWindow: (window: CGSize, screen: CGSize)? {
        guard UIDevice.current.userInterfaceIdiom == .pad,
              let scene = UIApplication.shared.connectedScenes.lazy.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.session.role == .windowApplication }),
              let window = scene.windows.first else { return nil }
        return (window.bounds.size, scene.screen.bounds.size)
    }

    /// The window is smaller than the iPad's screen: iPadOS puts its close, minimize and
    /// resize buttons into the first bar, before its items.
    @MainActor
    static var hasWindowControls: Bool {
        guard let pad = padWindow else { return false }
        return pad.window.width < pad.screen.width || pad.window.height < pad.screen.height
    }

    /// A sheet opens as a window in the middle, not from the bottom edge.
    @MainActor
    static var centersSheets: Bool { (padWindow?.window.width ?? 0) >= minimumWidth }
}

/// The widest a column of content gets on a wide screen, centred there; on a phone it is
/// the screen's width anyway. Penpot's own widths where it has one.
enum ReadableWidth: CGFloat {
    /// Penpot's sign-in and sign-up forms (`.auth-content`, 412 px); also the message of an
    /// empty or failed page.
    case auth = 412
    /// Penpot's settings forms (`$sz-500`); also tabs, sliders and a bar's buttons, which a
    /// wide screen would put a hand's width apart.
    case form = 500
    /// A column of cards Penpot has no page for (the team's menu, the inbox): Penpot's
    /// `$sz-712`, between its forms and its tables.
    case list = 712
    /// Penpot's team tables: members, invitations, fonts (`$sz-1000`).
    case table = 1000
}

extension View {
    /// A sheet's heights where it comes from the bottom edge. In the middle of an iPad's
    /// window half the height is too little for a list in a small window and too much for a
    /// few controls in a large one: there it takes `centeredHeight`, or the system's size.
    func penpotSheetDetents(_ detents: Set<PresentationDetent>, centeredHeight: CGFloat? = nil) -> some View {
        presentationDetents(WideLayout.centersSheets ? [centeredHeight.map { .height($0) } ?? .large] : detents)
    }

    /// Keeps a screen's column of cards or fields at a readable width, centred, while its
    /// scroll view still spans the screen.
    func penpotReadableWidth(_ width: ReadableWidth) -> some View {
        frame(maxWidth: width.rawValue)
            .frame(maxWidth: .infinity)
    }
}
