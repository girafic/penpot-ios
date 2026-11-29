import SwiftUI
import UIKit

/// The layer list of Penpot's view-mode Inspect (`inspect/left_sidebar.cljs`, its rows the
/// workspace's `layer_item.cljs` read-only): the board and everything in it, the topmost
/// layer first, every shape expanded until someone collapses it.
///
/// Penpot shows it beside the inspect sidebar; a phone has room for one of them, so it is
/// the panel's first tab. A tap selects a shape, as a tap on the board does, and the
/// board shows the selection; a tap on the selected one goes on to its Info. A shape
/// picked on the board is scrolled to, its parents opened.
struct InspectLayerList: View {
    let board: InspectBoard
    @Binding var selectedID: String
    /// The shapes collapsed: the panel keeps them while another tab is open.
    @Binding var collapsed: Set<String>
    /// The selected shape was tapped again: show its Info.
    let onShowInfo: () -> Void

    /// Penpot's rows are 32 px with 12 px text; a finger gets a little more.
    private static let rowHeight: CGFloat = 36
    /// The toggle's width, and each level's indentation (Penpot: 24 px both).
    private static let step: CGFloat = 22
    private static let iconSize: CGFloat = 14

    var body: some View {
        let rows = board.layerRows(collapsed: collapsed)
        let inside = Self.rowsInside(selectedID, rows: rows, boardID: board.boardID)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        rowView(row, isInsideSelection: inside.contains(row.id))
                            .id(row.id)
                    }
                }
                .padding(.vertical, 4)
            }
            .onAppear { reveal(selectedID, proxy: proxy) }
            .onChange(of: selectedID) { _, id in reveal(id, proxy: proxy) }
        }
    }

    /// The rows below the selected shape: Penpot's `parent-selected`, a shade lighter. Not
    /// for the board, which the app selects where Penpot selects nothing.
    private static func rowsInside(_ id: String, rows: [InspectBoard.LayerRow], boardID: String) -> Set<String> {
        guard id != boardID, let index = rows.firstIndex(where: { $0.id == id }) else { return [] }
        let depth = rows[index].depth
        return Set(rows[(index + 1)...].prefix { $0.depth > depth }.map(\.id))
    }

    private func rowView(_ row: InspectBoard.LayerRow, isInsideSelection: Bool) -> some View {
        let isSelected = row.id == selectedID
        // `type-comp` wins over `selected` in Penpot's rules, as it comes later.
        let color: Color = row.isComponent ? .penpotAccentSecondary
            : isSelected ? .penpotAccent : .penpotForegroundSecondary
        let name = board.name(row.id)
        return HStack(spacing: 0) {
            if row.depth > 0 {
                Color.clear.frame(width: CGFloat(row.depth - 1) * Self.step)
                if row.hasChildren {
                    Button { toggle(row) } label: {
                        AppIcon.chevronRight.image(size: 12)
                            .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                            .frame(width: Self.step, height: Self.rowHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(color)
                } else {
                    Color.clear.frame(width: Self.step)
                }
            }
            Group {
                if let icon = board.layerIcon(row.id) {
                    icon.image(size: Self.iconSize)
                } else {
                    Color.clear
                }
            }
            .frame(width: 20, height: Self.iconSize)
            .foregroundStyle(color)
            .opacity(row.isHidden ? 0.7 : 1)
            Text(verbatim: name)
                .font(.workSans(.footnote))
                .foregroundStyle(color)
                .lineLimit(1)
                // A name with a path ("Button / Primary") keeps its end, as in Penpot.
                .truncationMode(name.contains("/") ? .head : .tail)
                .opacity(row.isHidden ? 0.7 : 1)
                .padding(.leading, 6)
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 12)
        .frame(height: Self.rowHeight)
        .background(isSelected ? Color.penpotSurfacePressed
                     : isInsideSelection ? Color.penpotSurface : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { select(row) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(row.hasChildren && row.depth > 0
                            ? (row.isExpanded ? Text("Expanded") : Text("Collapsed")) : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select(row) }
        .accessibilityActions {
            if row.hasChildren && row.depth > 0 {
                Button(row.isExpanded ? "Collapse" : "Expand") { toggle(row) }
            }
        }
    }

    private func select(_ row: InspectBoard.LayerRow) {
        if row.id == selectedID {
            onShowInfo()
        } else {
            selectedID = row.id
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func toggle(_ row: InspectBoard.LayerRow) {
        withAnimation(.easeOut(duration: 0.15)) {
            if collapsed.contains(row.id) { collapsed.remove(row.id) } else { collapsed.insert(row.id) }
        }
    }

    /// Opens the shape's parents and scrolls it into view, only as far as needed (Penpot's
    /// `scroll-into-view-if-needed!`).
    private func reveal(_ id: String, proxy: ScrollViewProxy) {
        let parents = board.path(to: id).dropLast()
        if !collapsed.isDisjoint(with: parents) { collapsed.subtract(parents) }
        // The rows of the parents just opened exist only after this update.
        Task { @MainActor in
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id) }
        }
    }
}
