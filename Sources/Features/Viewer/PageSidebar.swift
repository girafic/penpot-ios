import SwiftUI

/// The page canvas' left sidebar on wide screens, as Penpot's workspace has it: the file's
/// pages, then the page's boards (Penpot's layers, the root boards only). A page opens its
/// canvas, a board is fitted into the view.
struct PageSidebar: View {
    let pages: [CanvasPage]
    @Binding var pageID: String
    let boards: [Board]
    /// Draws a board dragged into another app.
    let renders: @MainActor () -> BoardRenders?
    let onBoard: (Board) -> Void

    /// Penpot's rows are 32 px with 12 px text; a finger gets a little more.
    private static let rowHeight: CGFloat = 36

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if pages.count > 1 {
                    sectionTitle("Pages")
                    ForEach(pages) { page in
                        row(page.name, icon: .document, isSelected: page.id == pageID) { pageID = page.id }
                    }
                }
                if !boards.isEmpty {
                    sectionTitle("Boards")
                        .padding(.top, pages.count > 1 ? 12 : 0)
                    ForEach(boards) { board in
                        row(board.name, icon: board.titleIcon == .component ? .component : .board, isSelected: false) {
                            onBoard(board)
                        }
                        .draggableBoard(board, renders: renders)
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .background(Color.penpotPage)
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.workSans(.caption, weight: .semibold))
            .textCase(.uppercase)
            .kerning(0.5)
            .foregroundStyle(Color.penpotIconGray)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
    }

    private func row(_ name: String, icon: AppIcon, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon.image(size: 14)
                    .frame(width: 20)
                Text(verbatim: name)
                    .font(.workSans(.footnote, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(name.contains("/") ? .head : .tail)
                Spacer(minLength: 8)
            }
            .foregroundStyle(isSelected ? Color.penpotAccent : Color.penpotForegroundSecondary)
            .padding(.horizontal, 12)
            .frame(height: Self.rowHeight)
            .background(isSelected ? Color.penpotSurfacePressed : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
