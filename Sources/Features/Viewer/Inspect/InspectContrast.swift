import CoreGraphics
import Foundation

/// A text's contrast with what lies behind it, as WCAG 2 measures it (relative luminance,
/// `(L1 + 0.05) / (L2 + 0.05)`). Penpot's Inspect has none; the Styles tab shows it under
/// the text's own panels (``InspectStyles``).
///
/// What lies behind is read from the page data, not from a render: the shapes painted
/// before the text whose outline holds the text's centre, their fills composited from the
/// first opaque one up (white where nothing is opaque, as a board without a fill exports).
/// An image or an image fill there can't be measured. Gradients count with each stop,
/// and the worst ratio is the one shown.
enum InspectContrast {
    typealias Object = [String: Any]

    struct RGB: Hashable {
        var r: Double, g: Double, b: Double

        static let white = RGB(r: 1, g: 1, b: 1)

        init(r: Double, g: Double, b: Double) {
            self.r = r
            self.g = g
            self.b = b
        }

        /// `#rgb` or `#rrggbb`.
        init?(hex: String) {
            var text = hex.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("#") { text.removeFirst() }
            if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
            guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        }

        var hex: String {
            func byte(_ v: Double) -> String {
                String(format: "%02x", Int((min(1, max(0, v)) * 255).rounded()))
            }
            return "#" + byte(r) + byte(g) + byte(b)
        }

        /// `self` with `alpha` over `below`.
        func over(_ below: RGB, alpha: Double) -> RGB {
            let a = min(1, max(0, alpha))
            return RGB(r: r * a + below.r * (1 - a), g: g * a + below.g * (1 - a), b: b * a + below.b * (1 - a))
        }

        /// WCAG 2's relative luminance.
        var luminance: Double {
            func channel(_ c: Double) -> Double {
                c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
        }
    }

    static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let (l1, l2) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
        return (l1 + 0.05) / (l2 + 0.05)
    }

    /// WCAG's large text: 24 px (18 pt), or 18.66 px (14 pt) and bold.
    static func isLarge(fontSize: Double, weight: Int) -> Bool {
        fontSize >= 24 || (fontSize >= 18.66 && weight >= 700)
    }

    /// The ratio cut (not rounded) to two places, what is shown and judged: 4.499 must not
    /// pass as 4.5. A hair added first, so 21 computed as 20.999… stays 21.
    static func cut(_ ratio: Double) -> Double {
        ((ratio + 1e-9) * 100).rounded(.down) / 100
    }

    static func format(_ ratio: Double) -> String {
        String(format: "%.2f:1", locale: Locale(identifier: "en_US_POSIX"), cut(ratio))
    }

    /// AA and AAA's least ratio.
    static func required(large: Bool) -> (aa: Double, aaa: Double) {
        large ? (3, 4.5) : (4.5, 7)
    }

    // MARK: - Behind the text

    enum Background: Equatable {
        /// What it can be: one color, or several where a gradient is involved.
        case colors([RGB])
        /// An image (or an image fill) behind the text.
        case image
    }

    /// One fill, its color(s) and its alpha.
    private struct Layer {
        let colors: [RGB]
        let alpha: Double
        var isOpaque: Bool { alpha >= 1 }
    }

    /// What lies behind shape `id`'s centre.
    static func background(behind id: String, objects: [String: Object]) -> Background {
        guard let shape = objects[id] else { return .colors([.white]) }
        let rect = InspectBoard.selrect(shape)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let order = paintOrder(root: rootBoard(of: id, objects: objects), objects: objects)
        guard let index = order.firstIndex(of: id) else { return .colors([.white]) }
        var layers: [Layer] = []
        search: for candidate in order[..<index].reversed() {
            guard let below = objects[candidate] else { continue }
            let type = below["type"] as? String
            guard type != "text", type != "group", InspectBoard.contains(below, center) else { continue }
            if type == "image" { return .image }
            let opacity = InspectBoard.number(below["opacity"]) ?? 1
            for fill in (below["fills"] as? [Any] ?? []).compactMap({ $0 as? Object }) {
                guard let paint = InspectBoard.paint(fill, prefix: "fill") else { continue }
                guard let layer = layer(paint, opacity: opacity) else { return .image }
                guard !layer.colors.isEmpty else { continue }
                layers.append(layer)
                if layer.isOpaque { break search }
            }
        }
        var results: [RGB] = [.white]
        for layer in layers.reversed() {
            var next: [RGB] = []
            for base in results {
                for color in layer.colors { next.append(color.over(base, alpha: layer.alpha)) }
            }
            // Two gradients over each other: their stops, not every combination.
            results = Array(Set(next)).sorted { $0.hex < $1.hex }.prefix(16).map { $0 }
        }
        return .colors(results)
    }

    /// A text block's fill as colors with its alpha; nil for an image.
    static func foreground(_ fill: Object, opacity: Double) -> (colors: [RGB], alpha: Double)? {
        guard let paint = InspectBoard.paint(fill, prefix: "fill"),
              let layer = layer(paint, opacity: opacity) else { return nil }
        return (layer.colors, layer.alpha)
    }

    /// The worst ratio of a text's colors over its background's.
    static func worstRatio(foreground: [RGB], alpha: Double, background: [RGB]) -> Double? {
        var worst: Double?
        for base in background {
            for color in foreground {
                let value = ratio(color.over(base, alpha: alpha), base)
                worst = min(worst ?? value, value)
            }
        }
        return worst
    }

    private static func layer(_ paint: InspectBoard.Paint, opacity: Double) -> Layer? {
        switch paint.kind {
        case .color(let hex):
            guard let color = RGB(hex: hex) else { return Layer(colors: [], alpha: 0) }
            return Layer(colors: [color], alpha: paint.opacity * opacity)
        case .linearGradient(let stops), .radialGradient(let stops):
            // A stop's own opacity counts as its color over the layers below; taking the
            // gradient's least opaque stop for all of them keeps it simple and errs low.
            let colors = stops.compactMap { RGB(hex: $0.color) }
            let alpha = (stops.map(\.opacity).min() ?? 1) * paint.opacity * opacity
            return Layer(colors: colors, alpha: alpha)
        case .image:
            return nil
        }
    }

    /// The root board holding shape `id` (the page's root for a shape outside any board).
    private static func rootBoard(of id: String, objects: [String: Object]) -> String {
        var current = id
        var seen: Set<String> = []
        while let parent = objects[current]?["parentId"] as? String, parent != PenpotSVG.rootID,
              seen.insert(parent).inserted {
            current = parent
        }
        return current
    }

    /// The subtree of `root` in paint order, the bottom first; hidden shapes left out.
    private static func paintOrder(root: String, objects: [String: Object]) -> [String] {
        var order: [String] = []
        func walk(_ id: String) {
            guard let shape = objects[id], shape["hidden"] as? Bool != true else { return }
            order.append(id)
            for child in (shape["shapes"] as? [Any] ?? []).compactMap({ $0 as? String }) { walk(child) }
        }
        walk(root)
        return order
    }
}
