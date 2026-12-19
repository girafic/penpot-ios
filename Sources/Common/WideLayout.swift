import SwiftUI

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
}
