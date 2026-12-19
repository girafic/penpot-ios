import CoreGraphics
import Foundation
import SwiftUI

/// The boards' layout grids and the page's ruler guides, which Penpot's workspace shows
/// together ("Show guides", `:display-guides`). The grids follow `common/geom/grid.cljc`
/// and `viewport/frame_grid.cljs`, the guides `viewport/guides.cljs`; both are drawn one
/// screen pixel wide whatever the zoom, as Penpot draws them `1 / zoom` wide.
enum LayoutGuides {
    typealias Object = [String: Any]

    /// A ruler guide: a line across the page, or across one board (`frame-id`).
    struct Guide: Equatable {
        enum Axis: Equatable { case x, y }
        let axis: Axis
        /// Canvas coordinates: Penpot moves a board's guides with it.
        let position: Double
        let frameID: String?
        /// The guide's own color (Penpot ≥ 2.12), else Penpot's `new-danger`.
        let color: String?
    }

    /// What one grid draws, in canvas coordinates.
    enum Mark: Equatable {
        /// A column or row with a gutter beside it, filled.
        case area(CGRect)
        /// A line: a square grid's, or columns and rows that meet without a gutter.
        case line(CGPoint, CGPoint)
    }

    struct Drawing: Equatable {
        let marks: [Mark]
        let color: String
        let opacity: Double
        /// The board's rect cut by the boards around it that clip their content.
        let clip: CGRect
    }

    /// `default-guide-color`, at `guide-opacity`.
    static let guideColor = "#FF3277"
    static let guideOpacity = 0.7

    // MARK: - Guides

    /// The page's `guides` (older files kept them in `options`).
    static func guides(page: Object) -> [Guide] {
        let map = page["guides"] as? Object ?? (page["options"] as? Object)?["guides"] as? Object ?? [:]
        return map.values.compactMap { value -> Guide? in
            guard let guide = value as? Object, let position = InspectBoard.number(guide["position"]) else { return nil }
            let axis: Guide.Axis = guide["axis"] as? String == "y" ? .y : .x
            let frame = guide["frameId"] as? String
            return Guide(axis: axis, position: position,
                         frameID: frame == PenpotSVG.rootID ? nil : frame,
                         color: guide["color"] as? String)
        }
        .sorted { ($0.axis == .x ? 0 : 1, $0.position) < ($1.axis == .x ? 0 : 1, $1.position) }
    }

    /// The guides that cross board `boardID`, each as the line drawn: within its own
    /// board (one inside this one), or across this board for a guide of the whole page.
    static func guideLines(_ guides: [Guide], boardID: String, objects: [String: Object]) -> [(Guide, CGPoint, CGPoint)] {
        guard let board = objects[boardID] else { return [] }
        let boardRect = InspectBoard.selrect(board)
        let frames = Set(subtree(boardID, objects: objects))
        return guides.compactMap { guide in
            let rect: CGRect
            if let frameID = guide.frameID {
                guard frames.contains(frameID), let frame = objects[frameID] else { return nil }
                rect = InspectBoard.selrect(frame)
            } else {
                rect = boardRect
            }
            switch guide.axis {
            case .x:
                guard guide.position >= rect.minX, guide.position <= rect.maxX else { return nil }
                return (guide, CGPoint(x: guide.position, y: rect.minY), CGPoint(x: guide.position, y: rect.maxY))
            case .y:
                guard guide.position >= rect.minY, guide.position <= rect.maxY else { return nil }
                return (guide, CGPoint(x: rect.minX, y: guide.position), CGPoint(x: rect.maxX, y: guide.position))
            }
        }
    }

    // MARK: - Grids

    /// The grids shown on board `boardID` and the boards inside it (`frame-grid*`: every
    /// board with a grid on display, not rotated ones).
    static func grids(boardID: String, objects: [String: Object]) -> [Drawing] {
        var drawings: [Drawing] = []
        for id in subtree(boardID, objects: objects) {
            guard let frame = objects[id], frame["type"] as? String == "frame",
                  !isRotated(frame) else { continue }
            let rect = InspectBoard.selrect(frame)
            let clip = clipArea(id, rect: rect, objects: objects)
            for grid in (frame["grids"] as? [Any] ?? []).compactMap({ $0 as? Object })
            where grid["display"] as? Bool == true {
                if let drawing = drawing(grid, frame: rect, clip: clip) { drawings.append(drawing) }
            }
        }
        return drawings
    }

    static func drawing(_ grid: Object, frame: CGRect, clip: CGRect) -> Drawing? {
        let params = grid["params"] as? Object ?? [:]
        let colorObject = params["color"] as? Object ?? [:]
        // Old files: `{:color {:value "#…" :opacity …}}`.
        let color = colorObject["color"] as? String ?? colorObject["value"] as? String ?? "#DE4762"
        let opacity = InspectBoard.number(colorObject["opacity"]) ?? 0.1
        let marks: [Mark]
        switch grid["type"] as? String {
        case "square":
            guard let size = InspectBoard.number(params["size"]), size > 0 else { return nil }
            marks = squareLines(frame: frame, size: size)
        case "column":
            marks = layoutMarks(frame: frame, params: params, column: true)
        case "row":
            marks = layoutMarks(frame: frame, params: params, column: false)
        default:
            return nil
        }
        guard !marks.isEmpty else { return nil }
        return Drawing(marks: marks, color: color, opacity: opacity, clip: clip)
    }

    /// `square-grid*`: a pattern of cells from the board's corner, each its top and left
    /// edge.
    static func squareLines(frame: CGRect, size: Double) -> [Mark] {
        // A grid finer than this is a gray wash at any zoom the board detail allows.
        guard frame.width / size <= 2000, frame.height / size <= 2000 else { return [] }
        var marks: [Mark] = []
        var x = frame.minX
        while x < frame.maxX {
            marks.append(.line(CGPoint(x: x, y: frame.minY), CGPoint(x: x, y: frame.maxY)))
            x += size
        }
        var y = frame.minY
        while y < frame.maxY {
            marks.append(.line(CGPoint(x: frame.minX, y: y), CGPoint(x: frame.maxX, y: y)))
            y += size
        }
        return marks
    }

    /// `layout-grid*`: filled columns or rows where there is a gutter between them, else
    /// the lines between them.
    static func layoutMarks(frame: CGRect, params: Object, column: Bool) -> [Mark] {
        let start = column ? frame.minX : frame.minY
        let total = column ? frame.width : frame.height
        guard let grid = generic(start: start, total: total, params: params), grid.count > 0,
              grid.count <= 2000 else { return [] }
        let gutter = abs(grid.gutter) > 1e-4
        var marks: [Mark] = []
        for index in 0..<grid.count {
            let position = grid.position(index)
            let area = column
                ? CGRect(x: position, y: frame.minY, width: grid.itemLength, height: frame.height)
                : CGRect(x: frame.minX, y: position, width: frame.width, height: grid.itemLength)
            if gutter {
                marks.append(.area(area))
            } else if column {
                if index == 0 { marks.append(.line(CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.minX, y: area.maxY))) }
                marks.append(.line(CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY)))
            } else {
                if index == 0 { marks.append(.line(CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY))) }
                marks.append(.line(CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY)))
            }
        }
        return marks
    }

    struct Generic {
        let count: Int
        let itemLength: Double
        let gutter: Double
        let offset: Double
        let start: Double

        func position(_ index: Int) -> Double { offset + start + (itemLength + gutter) * Double(index) }
    }

    /// `calculate-generic-grid`.
    static func generic(start: Double, total: Double, params: Object) -> Generic? {
        let margin = InspectBoard.number(params["margin"]) ?? 0
        var gutter = InspectBoard.number(params["gutter"]) ?? 0
        let given = InspectBoard.number(params["itemLength"])
        let size: Double
        if let count = InspectBoard.number(params["size"]) {
            size = count
        } else {
            // `calculate-size`, with `calculate-default-item-length`'s twelve items.
            let length = given ?? (total - (margin + (margin - gutter)) - gutter * 12) / 12
            size = ((total - (margin + (margin - gutter))) / (length + gutter)).rounded(.down)
        }
        guard size.isFinite, size >= 1 else { return nil }
        let parts = total / size
        let itemLength = given ?? (parts - gutter + gutter / size - (margin * 2) / size)
        let type = params["type"] as? String ?? "stretch"
        let offset: Double
        switch type {
        case "right": offset = total - itemLength * size - gutter * (size - 1) - margin
        case "center": offset = (total - itemLength * size - gutter * (size - 1)) / 2
        default: offset = margin
        }
        if type == "stretch" {
            let stretched = (total - itemLength * size - margin * 2) / (size - 1)
            gutter = stretched.isFinite ? max(0, gutter, stretched) : max(0, gutter)
        }
        guard itemLength.isFinite else { return nil }
        return Generic(count: Int(size), itemLength: itemLength, gutter: gutter, offset: offset, start: start)
    }

    // MARK: - Helpers

    /// `boardID` and every board inside it, the board first.
    private static func subtree(_ boardID: String, objects: [String: Object]) -> [String] {
        var ids: [String] = []
        func walk(_ id: String) {
            guard let shape = objects[id], shape["hidden"] as? Bool != true else { return }
            if shape["type"] as? String == "frame" { ids.append(id) }
            for child in (shape["shapes"] as? [Any] ?? []).compactMap({ $0 as? String }) { walk(child) }
        }
        walk(boardID)
        return ids
    }

    /// `frame-clip-area`: the board's rect cut by every board around it that clips its
    /// content (the page's root doesn't).
    private static func clipArea(_ id: String, rect: CGRect, objects: [String: Object]) -> CGRect {
        var clip = rect
        var current = objects[id]?["parentId"] as? String
        var seen: Set<String> = []
        while let parentID = current, parentID != PenpotSVG.rootID, seen.insert(parentID).inserted,
              let parent = objects[parentID] {
            if parent["type"] as? String == "frame", parent["showContent"] as? Bool != true {
                clip = clip.intersection(InspectBoard.selrect(parent))
            }
            current = parent["parentId"] as? String
        }
        return clip
    }

    /// `rotated-frame?`.
    private static func isRotated(_ frame: Object) -> Bool {
        let rotation = InspectBoard.number(frame["rotation"]) ?? 0
        return abs(rotation.truncatingRemainder(dividingBy: 360)) > 1e-4
    }
}

/// The grids and guides over the board detail, in screen space like ``InspectOverlay``.
struct LayoutGuidesOverlay: View {
    let drawings: [LayoutGuides.Drawing]
    let guides: [(LayoutGuides.Guide, CGPoint, CGPoint)]
    /// Canvas coordinates to this view's.
    let transform: CGAffineTransform

    var body: some View {
        Canvas { context, _ in
            for drawing in drawings {
                let color = Color(uiColor: UIColor(penpotHex: drawing.color) ?? .systemPink).opacity(drawing.opacity)
                var clipped = context
                clipped.clip(to: Path(drawing.clip.applying(transform)))
                var lines = Path()
                for mark in drawing.marks {
                    switch mark {
                    case .area(let rect):
                        clipped.fill(Path(rect.applying(transform)), with: .color(color))
                    case .line(let from, let to):
                        lines.move(to: from.applying(transform))
                        lines.addLine(to: to.applying(transform))
                    }
                }
                clipped.stroke(lines, with: .color(color), lineWidth: 1)
            }
            for (guide, from, to) in guides {
                var line = Path()
                line.move(to: from.applying(transform))
                line.addLine(to: to.applying(transform))
                let color = UIColor(penpotHex: guide.color ?? LayoutGuides.guideColor) ?? .systemPink
                context.stroke(line, with: .color(Color(uiColor: color).opacity(LayoutGuides.guideOpacity)), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
