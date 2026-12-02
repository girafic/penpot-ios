import SwiftUI

/// Subviews in a row that wraps between them, never inside one: each keeps its ideal
/// size. Lines start at the leading edge.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(subviews, width: proposal.width ?? .infinity)
        let width = frames.map(\.maxX).max() ?? 0
        let height = frames.map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    /// Each subview's frame: on the current line while it fits, else on the next one.
    /// Items on a line are centred vertically on that line.
    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var line: [Int] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0

        func closeLine() {
            for index in line {
                frames[index].origin.y = y + (lineHeight - frames[index].height) / 2
            }
            y += lineHeight + lineSpacing
            line = []
            x = 0
            lineHeight = 0
        }

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if !line.isEmpty, x + spacing + size.width > width {
                closeLine()
            }
            if !line.isEmpty { x += spacing }
            frames.append(CGRect(origin: CGPoint(x: x, y: 0), size: size))
            line.append(frames.count - 1)
            x += size.width
            lineHeight = max(lineHeight, size.height)
        }
        if !line.isEmpty { closeLine() }
        return frames
    }
}
