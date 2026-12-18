import SwiftUI

/// Penpot's inspect selection feedback (`ui/inspect/selection_feedback.cljs`,
/// `ui/measurements.cljs`): the selection's box in `--color-accent-tertiary`, its size
/// on a white pill at its bottom, and its distances in `--color-accent-quaternary`.
/// Penpot measures against the shape under the pointer, the board when there is none.
/// Touch has no pointer: a touch and hold picks the shape to measure against
/// (`targetID`, see ``BoardDetailView``), which gets the hover's box and size too.
///
/// Drawn in screen space, not inside the zoomed board, so lines and labels keep their
/// size under zoom, as Penpot divides them by its zoom.
struct InspectOverlay: View {
    let board: InspectBoard
    let selectedID: String
    /// The shape measured against, Penpot's hovered one; the board when nil.
    var targetID: String? = nil
    /// Canvas coordinates to this view's.
    let transform: CGAffineTransform

    @Environment(\.colorScheme) private var colorScheme

    /// `$pink-400`, the same on light and dark.
    static let distanceColor = Color(red: 0xFF / 255, green: 0x6F / 255, blue: 0xE0 / 255)
    private static let fontSize: CGFloat = 11
    private static let pillHeight: CGFloat = 16
    private static let pillWidth: CGFloat = 50

    var body: some View {
        Canvas { context, size in
            let box = board.bounds(selectedID)
            guard !box.isNull else { return }
            let screen = box.applying(transform)
            let bounds = CGRect(origin: .zero, size: size)
            let target = targetID.flatMap { $0 == selectedID ? nil : board.bounds($0) }
                .flatMap { $0.isNull ? nil : $0 }
            if let target {
                // `measurement*` with a hovered shape: its box and size, and the distances
                // between the two.
                let targetScreen = target.applying(transform)
                drawDistances(Self.distances(from: target, to: box), in: &context, bounds: bounds)
                context.stroke(Path(targetScreen), with: .color(Self.distanceColor), lineWidth: 1)
                drawSize(of: target, at: targetScreen, in: &context)
            } else if selectedID != board.boardID {
                drawDistances(Self.distances(from: board.rect, to: box), in: &context, bounds: bounds)
            }
            context.stroke(Path(screen), with: .color(.penpotAccentTertiary), lineWidth: 1)
            drawSize(of: box, at: screen, in: &context)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `size-display*`: "W x H" on a white pill, 70 % opaque, inside the box's bottom edge.
    private func drawSize(of box: CGRect, at screen: CGRect, in context: inout GraphicsContext) {
        let label = "\(InspectBoard.trim(box.width)) x \(InspectBoard.trim(box.height))"
        let width: CGFloat = label.count <= 9 ? 50 : 75
        let pill = CGRect(x: screen.midX - width / 2, y: screen.maxY - Self.pillHeight,
                          width: width, height: Self.pillHeight)
        context.fill(Path(pill), with: .color(.white.opacity(0.7)))
        context.draw(Text(verbatim: label).font(.system(size: Self.fontSize)).foregroundColor(.black),
                     at: CGPoint(x: pill.midX, y: pill.midY))
    }

    private func drawDistances(_ lines: [Distance], in context: inout GraphicsContext, bounds: CGRect) {
        for line in lines {
            let a = line.from.applying(transform), b = line.to.applying(transform)
            var path = Path()
            path.move(to: a)
            path.addLine(to: b)
            context.stroke(path, with: .color(Self.distanceColor), lineWidth: 1)
            drawPill("\(InspectBoard.trim(line.length))px",
                     at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), bounds: bounds, in: &context)
        }
    }

    /// `distance-pill*`: kept inside the view, as Penpot keeps it inside the board.
    private func drawPill(_ label: String, at center: CGPoint, bounds: CGRect, in context: inout GraphicsContext) {
        var pill = CGRect(x: center.x - Self.pillWidth / 2, y: center.y - Self.pillHeight / 2,
                          width: Self.pillWidth, height: Self.pillHeight)
        pill.origin.x = min(max(pill.minX, bounds.minX), bounds.maxX - pill.width)
        pill.origin.y = min(max(pill.minY, bounds.minY), bounds.maxY - pill.height)
        context.fill(Path(roundedRect: pill, cornerRadius: 2), with: .color(Self.distanceColor))
        context.draw(Text(verbatim: label).font(.system(size: Self.fontSize)).foregroundColor(.white),
                     at: CGPoint(x: pill.midX, y: pill.midY))
    }
}

// MARK: - Distances

extension InspectOverlay {
    /// A measured distance, in canvas coordinates.
    struct Distance: Equatable {
        let from: CGPoint
        let to: CGPoint
        var length: CGFloat { hypot(to.x - from.x, to.y - from.y) }
    }

    /// `distance-display*`: the distances between the hovered shape `from` and the
    /// selection `to`, vertical lines first. They run through the selection's middle when
    /// `from` holds it whole (a board, a parent), else through `from`'s middle.
    static func distances(from: CGRect, to: CGRect) -> [Distance] {
        let contained = from.minX <= to.minX && from.maxX >= to.maxX
            && from.minY <= to.minY && from.maxY >= to.maxY
        let fixedX = contained ? to.midX : from.midX
        let fixedY = contained ? to.midY : from.midY
        let vertical = lines(fromStart: from.minY, fromEnd: from.maxY, toStart: to.minY, toEnd: to.maxY)
            .map { Distance(from: CGPoint(x: fixedX, y: $0.start), to: CGPoint(x: fixedX, y: $0.end)) }
        let horizontal = lines(fromStart: from.minX, fromEnd: from.maxX, toStart: to.minX, toEnd: to.maxX)
            .map { Distance(from: CGPoint(x: $0.start, y: fixedY), to: CGPoint(x: $0.end, y: fixedY)) }
        // `mth/almost-zero?`
        return (vertical + horizontal).filter { $0.length >= 1e-4 }
    }

    /// `calculate-distance-lines`: on one axis, the gaps from the edges of `from` to the
    /// nearest edges of `to`, as Penpot picks them.
    static func lines(fromStart: CGFloat, fromEnd: CGFloat,
                      toStart: CGFloat, toEnd: CGFloat) -> [(start: CGFloat, end: CGFloat)] {
        let ss = toStart - fromStart, se = toEnd - fromStart
        let es = toStart - fromEnd, ee = toEnd - fromEnd
        var lines: [(start: CGFloat, end: CGFloat)] = []
        if (ss < 0 && se > 0) || (ss > 0 && ee < 0) || (ss < 0 && ss > se) {
            lines.append((fromStart, fromStart + ss))
        }
        if se < 0 && ss <= se { lines.append((fromStart, fromStart + se)) }
        if es > 0 && es <= ee { lines.append((fromEnd, fromEnd + es)) }
        if (ee > 0 && es < 0) || (ee < 0 && ss > 0) || (ee > 0 && ee < es) {
            lines.append((fromEnd, fromEnd + ee))
        }
        return lines
    }
}
