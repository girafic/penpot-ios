import CoreGraphics
import Foundation

/// Penpot's Inspect "Styles" tab (`ui/inspect/styles.cljs`, the default since Penpot 2.12:
/// the `inspect-styles` flag): for one shape, the panels its type gets (`type->panel-group`),
/// each a box of rows, with the design tokens applied to the shape.
///
/// A row is what Penpot's `properties-row*` and `color-properties-row*` show: a term, the
/// value (the token's name where a token is applied) and what tapping it copies: the token's
/// name, a library color's name, else the CSS declaration (`get-css-property`). A panel may
/// carry Penpot's CSS shorthand. Values come from ``InspectCSS``.
///
/// Rules ported as they are: a fill's or a stroke's color token counts only on the first one
/// and only when it resolves to that color; a text block's color takes the fill token as it
/// is; a color row copies `<term>: <value>;` with the term made CSS-like as Penpot does it
/// (so "font--color"); only the file's own components make a variant; the text shorthand
/// writes the stored family and size ("font:normal none 400 14/1.2 "Work Sans";").
///
/// Deliberate differences: RGBA and HSLA colors show their CSS value (Penpot's row formats
/// the opacity as a string and loses it); a library color or typography the app doesn't
/// know shows its value instead of nothing; an SVG attribute copies `name: value;` (Penpot
/// writes the keyword, `:fill: …`).
enum InspectStyles {
    typealias Object = [String: Any]

    enum PanelKind: Hashable {
        case token, variant, geometry, fill, stroke, text, contrast, shadow, blur, layout
        case flexElement, gridElement, layoutElement, visibility, svg
    }

    /// A design token applied to the shape, as the active sets resolve it.
    struct Token: Hashable {
        let name: String
        let type: String
        let resolved: String
    }

    struct Row: Hashable {
        enum Style: Hashable {
            case plain
            /// A color: its swatch beside the value.
            case color(InspectBoard.Paint)
            /// A text block's text, in its own box.
            case text
            /// A check passed or failed (``InspectContrast``'s WCAG levels).
            case verdict(Bool)
        }

        /// Penpot's term: CSS-like and English, as in Penpot.
        let term: String
        let detail: String
        /// What a tap copies; nil for rows Penpot doesn't let one copy.
        var copy: String?
        var token: Token?
        var style: Style = .plain
        /// A second line beneath the value, as a token's resolved value has.
        var note: String?
    }

    struct Panel: Hashable {
        let kind: PanelKind
        /// Penpot's CSS shorthand for the whole panel, behind its copy button.
        var shorthand: String?
        /// The rows, in groups (a fill, a stroke, a shadow, a text block each).
        var groups: [[Row]]
    }

    /// What the panels read beyond the shape: the file's tokens and library.
    struct Context {
        /// The active sets' tokens, resolved, by name.
        var tokens: [String: Token] = [:]
        /// The tokens under the file's own themes, where other ones were picked in the token
        /// view: a color token belongs to a fill when it resolves to that color there.
        var ownTokens: [String: Token]?
        var activeThemes: [String] = []
        var activeSets: [String] = []
        /// The file's own components by id (Penpot looks a variant up in the file).
        var components: [String: LibraryComponent] = [:]
        /// A library color's name: its id and file.
        var colorName: (String, String?) -> String? = { _, _ in nil }
        /// A library typography's name: its id and file.
        var typographyName: (String, String?) -> String? = { _, _ in nil }

        init() {}

        /// The context of a file's library: its tokens resolved against the active sets, or
        /// against the sets of `themes` where those were picked in the token view.
        init(assets: FileAssets?, themes: [String]? = nil,
             colorName: @escaping (String, String?) -> String? = { _, _ in nil },
             typographyName: @escaping (String, String?) -> String? = { _, _ in nil }) {
            self.colorName = colorName
            self.typographyName = typographyName
            components = Dictionary((assets?.components ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guard let own = assets?.tokens else { return }
            let library = themes.map(own.activating) ?? own
            activeThemes = library.activeThemes.compactMap { id in library.themes.first { $0.id == id }?.name }
            activeSets = library.sets.filter(library.isActive).map(\.name)
            tokens = Self.resolved(library)
            if themes != nil { ownTokens = Self.resolved(own) }
        }

        private static func resolved(_ library: TokenLibrary) -> [String: Token] {
            let resolver = library.resolver(selecting: nil)
            var tokens: [String: Token] = [:]
            for token in resolver.tokens.values {
                tokens[token.name] = Token(name: token.name, type: token.type, resolved: resolver.resolve(token) ?? token.value)
            }
            return tokens
        }
    }

    /// The Styles tab of the shape `id`.
    static func panels(_ id: String, objects: [String: Object], context: Context,
                       format: InspectCSS.ColorFormat, server: URL?) -> [Panel] {
        guard let shape = objects[id] else { return [] }
        let writer = Writer(objects: objects, context: context, format: format, server: server)
        var panels: [Panel] = []
        if !context.activeThemes.isEmpty || !context.activeSets.isEmpty {
            var rows: [Row] = []
            if !context.activeThemes.isEmpty {
                rows.append(Row(term: String(localized: "Active themes"), detail: context.activeThemes.joined(separator: ", ")))
            }
            if !context.activeSets.isEmpty {
                rows.append(Row(term: String(localized: "Active sets"), detail: context.activeSets.joined(separator: ", ")))
            }
            panels.append(Panel(kind: .token, groups: [rows]))
        }
        for kind in writer.panelGroup(shape) {
            if let panel = writer.panel(kind, shape: shape) { panels.append(panel) }
        }
        return panels
    }

    /// `layout-element-properties`.
    static let layoutElementProperties = [
        "margin-block-start", "margin-block-end", "margin-inline-start", "margin-inline-end",
        "max-block-size", "min-block-size", "max-inline-size", "min-inline-size",
        "align-self", "justify-self", "flex-shrink", "flex", "grid-column", "grid-row",
    ]

    /// Penpot's `css-term` of a color row: spaces and capitals become dashes ("Font Color" →
    /// "font--color", as Penpot writes it).
    static func cssTerm(_ term: String) -> String {
        var text = term.replacingOccurrences(of: " ", with: "-")
        text = text.unicodeScalars.reduce(into: "") { out, scalar in
            if CharacterSet.uppercaseLetters.contains(scalar), scalar.isASCII { out += "-" }
            out.unicodeScalars.append(scalar)
        }
        text = text.lowercased()
        if text.hasPrefix("-") { text.removeFirst() }
        return text
    }
}

// MARK: - Panels

private struct Writer {
    typealias Object = [String: Any]
    typealias Row = InspectStyles.Row
    typealias Panel = InspectStyles.Panel

    let objects: [String: Object]
    let context: InspectStyles.Context
    let format: InspectCSS.ColorFormat
    let server: URL?

    /// `type->panel-group` for `get-shape-type`.
    func panelGroup(_ shape: Object) -> [InspectStyles.PanelKind] {
        let component = (shape["componentId"] as? String).flatMap { context.components[$0] }
        if shape["isVariantContainer"] as? Bool == true || component?.variantId != nil {
            return [.variant, .geometry, .fill, .stroke, .shadow, .blur, .layout, .layoutElement]
        }
        switch shape["type"] as? String {
        case "frame": return [.visibility, .geometry, .fill, .stroke, .shadow, .blur, .layout, .layoutElement]
        case "group": return [.visibility, .geometry, .svg, .layoutElement]
        case "rect", "circle", "path": return [.visibility, .geometry, .fill, .stroke, .shadow, .blur, .svg, .layoutElement]
        case "text": return [.visibility, .geometry, .text, .contrast, .shadow, .blur, .stroke, .layoutElement]
        default: return []
        }
    }

    func panel(_ kind: InspectStyles.PanelKind, shape: Object) -> Panel? {
        switch kind {
        case .variant: return variant(shape)
        case .geometry: return properties(.geometry, shape: shape, ["width", "height", "left", "top",
                                                                    "border-start-start-radius", "border-start-end-radius",
                                                                    "border-end-start-radius", "border-end-end-radius",
                                                                    "transform"],
                                          shorthand: hasRadius(shape) ? declaration("border-radius", shape) : nil)
        case .visibility: return visibility(shape)
        case .fill: return fill(shape)
        case .stroke: return stroke(shape)
        case .text: return text(shape)
        case .contrast: return contrast(shape)
        case .shadow: return shadow(shape)
        case .blur: return blur(shape)
        case .layout: return layout(shape)
        case .layoutElement, .flexElement, .gridElement: return layoutElement(shape)
        case .svg: return svg(shape)
        case .token: return nil
        }
    }

    // MARK: Values

    private func value(_ property: String, _ item: Object) -> String? {
        InspectCSS.value(property, shape: item, objects: objects, format: format, server: server)
    }

    private func declaration(_ property: String, _ item: Object) -> String? {
        InspectCSS.declaration(property, shape: item, objects: objects, format: format, server: server)
    }

    private func appliedTokens(_ shape: Object) -> [String: String] {
        (shape["appliedTokens"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
    }

    /// The token applied to the shape's attribute `attribute` (the `applied-tokens` key).
    private func token(_ attribute: String?, _ shape: Object) -> InspectStyles.Token? {
        guard let attribute, let name = appliedTokens(shape)[attribute] else { return nil }
        return context.tokens[name]
    }

    /// A row of `get-css-value`, its token taking over what is shown and copied.
    private func row(_ property: String, _ shape: Object, token attribute: String?) -> Row? {
        guard let value = value(property, shape) else { return nil }
        let token = token(attribute, shape)
        return Row(term: InspectCSS.humanized(property), detail: token?.name ?? value,
                   copy: token?.name ?? declaration(property, shape), token: token)
    }

    /// The `applied-tokens` key of a CSS property: its camel case, the sides and corners
    /// mapped to Penpot's attributes.
    private static let tokenAttributes: [String: String] = [
        "border-start-start-radius": "r1", "border-start-end-radius": "r2",
        "border-end-start-radius": "r3", "border-end-end-radius": "r4",
        "padding-block-start": "p1", "padding-inline-end": "p2", "padding-block-end": "p3", "padding-inline-start": "p4",
        "margin-block-start": "m1", "margin-inline-end": "m2", "margin-block-end": "m3", "margin-inline-start": "m4",
        "max-block-size": "layoutItemMaxH", "min-block-size": "layoutItemMinH",
        "max-inline-size": "layoutItemMaxW", "min-inline-size": "layoutItemMinW",
    ]

    private static func tokenAttribute(_ property: String) -> String {
        tokenAttributes[property] ?? InspectCSS.camel(property)
    }

    private func properties(_ kind: InspectStyles.PanelKind, shape: Object, _ properties: [String],
                            shorthand: String?) -> Panel {
        let rows = properties.compactMap { row($0, shape, token: Self.tokenAttribute($0)) }
        return Panel(kind: kind, shorthand: shorthand, groups: [rows])
    }

    private func hasRadius(_ shape: Object) -> Bool {
        ["r1", "r2", "r3", "r4"].contains { key in shape[key].map { InspectBoard.number($0) != 0 } ?? false }
    }

    // MARK: Variant

    /// `variants-panel*`: a variant container lists each property with the values its
    /// variants take; a variant its own values ("--" for none).
    private func variant(_ shape: Object) -> Panel {
        var rows: [Row] = []
        if shape["isVariantContainer"] as? Bool == true {
            let children = (shape["shapes"] as? [Any] ?? []).compactMap { $0 as? String }
            let components = children.reversed().compactMap { child -> LibraryComponent? in
                (objects[child]?["componentId"] as? String).flatMap { context.components[$0] }
            }
            var order: [String] = []
            var values: [String: [String]] = [:]
            for property in components.flatMap({ $0.variantProperties ?? [] }) {
                if values[property.name] == nil { order.append(property.name) }
                if !(values[property.name] ?? []).contains(property.value) { values[property.name, default: []].append(property.value) }
            }
            rows = order.map { Row(term: $0, detail: (values[$0] ?? []).joined(separator: ", ")) }
        } else if let component = (shape["componentId"] as? String).flatMap({ context.components[$0] }) {
            rows = (component.variantProperties ?? []).map { property in
                let blank = property.value.trimmingCharacters(in: .whitespaces).isEmpty
                return Row(term: property.name, detail: blank ? "--" : property.value)
            }
        }
        return Panel(kind: .variant, groups: [rows])
    }

    // MARK: Visibility

    private func visibility(_ shape: Object) -> Panel? {
        let type = shape["type"] as? String
        guard type != "text", type != "group",
              shape["opacity"] != nil || shape["blendMode"] != nil || shape["visibility"] != nil else { return nil }
        return properties(.visibility, shape: shape, ["opacity", "blend-mode"], shorthand: nil)
    }

    // MARK: Colors

    /// `fill->color` / `stroke->color`: the paint of a fill, a stroke or a shadow's color.
    private struct Color {
        var hex: String?
        var opacity: Double
        var gradient: Object?
        var image: Object?
        var refID: String?
        var refFile: String?

        init(_ item: Object, prefix: String) {
            hex = item[prefix + "Color"] as? String
            opacity = InspectBoard.number(item[prefix + "Opacity"]) ?? 1
            gradient = item[prefix + "ColorGradient"] as? Object
            image = item[prefix + "Image"] as? Object
            refID = item[prefix + "ColorRefId"] as? String
            refFile = item[prefix + "ColorRefFile"] as? String
        }

        /// A shadow's `{:color :opacity :gradient …}`.
        init(shadowColor item: Object) {
            hex = item["color"] as? String
            opacity = InspectBoard.number(item["opacity"]) ?? 1
            gradient = item["gradient"] as? Object
            image = item["image"] as? Object
            refID = item["refId"] as? String
            refFile = item["refFile"] as? String
        }

        var paint: InspectBoard.Paint? {
            var item: Object = ["fillOpacity": opacity]
            item["fillColor"] = hex
            item["fillColorGradient"] = gradient
            item["fillImage"] = image
            return InspectBoard.paint(item, prefix: "fill")
        }
    }

    /// `color-properties-row*`: the value in the color space (Penpot's HEX shows the stored
    /// hex and the opacity), a gradient's or an image's kind, a library color's name.
    private func colorRow(_ term: String, _ color: Color, token: InspectStyles.Token?, size: CGSize?) -> Row? {
        let name = color.refID.flatMap { context.colorName($0, color.refFile) }
        let detail: String
        let css: String
        if let gradient = color.gradient {
            detail = gradient["type"] as? String == "radial" ? String(localized: "Radial gradient") : String(localized: "Linear gradient")
            css = InspectCSS.gradient(gradient, size: size)
        } else if let image = color.image {
            detail = String(localized: "Image")
            let id = image["id"] as? String ?? ""
            let base = server.map { $0.absoluteString.hasSuffix("/") ? String($0.absoluteString.dropLast()) : $0.absoluteString } ?? ""
            css = "url(\(base)/assets/by-file-media-id/\(id)) no-repeat center center / cover"
        } else if let hex = color.hex {
            detail = format == .hex
                ? "\(hex) \(InspectCSS.formatNumber(color.opacity * 100))%"
                : InspectCSS.color(hex, opacity: color.opacity, format: format)
            css = InspectCSS.color(hex, opacity: color.opacity, format: format)
        } else {
            return nil
        }
        let copy = token?.name ?? name ?? "\(InspectStyles.cssTerm(term)): \(css);"
        return Row(term: term, detail: token?.name ?? name ?? detail, copy: copy, token: token,
                   style: color.paint.map(Row.Style.color) ?? .plain)
    }

    /// `has-token?`: the token is the fill's when it resolves to its color (under the file's
    /// own themes, whatever theme the values are shown under).
    private func sameColor(_ token: InspectStyles.Token?, _ color: Color) -> Bool {
        guard let token, let hex = color.hex else { return false }
        let own = context.ownTokens?[token.name] ?? token
        return own.resolved.lowercased() == hex.lowercased()
    }

    private func size(_ shape: Object) -> CGSize? {
        guard let selrect = shape["selrect"] as? Object else { return nil }
        return CGSize(width: InspectBoard.number(selrect["width"]) ?? 0, height: InspectBoard.number(selrect["height"]) ?? 0)
    }

    // MARK: Fill

    private func fill(_ shape: Object) -> Panel? {
        let type = shape["type"] as? String
        let fills = (shape["fills"] as? [Any] ?? []).compactMap { $0 as? Object }
        guard type != "text", type != "group", !fills.isEmpty else { return nil }
        let fillToken = token("fill", shape)
        var rows: [Row] = []
        var shorthand: [String] = []
        for (index, fill) in fills.enumerated() {
            let color = Color(fill, prefix: "fill")
            let token = index == 0 && sameColor(fillToken, color) ? fillToken : nil
            if let row = colorRow("Background", color, token: token, size: size(shape)) { rows.append(row) }
            // `generate-fill-shorthand`.
            if let hex = color.hex, color.gradient == nil, color.image == nil {
                shorthand.append("background-color: \(InspectCSS.color(hex, opacity: color.opacity, format: format));")
            } else if let gradient = color.gradient {
                shorthand.append("background-image: \(InspectCSS.gradient(gradient, size: size(shape)));")
            } else if let image = color.image {
                let base = server.map { $0.absoluteString.hasSuffix("/") ? String($0.absoluteString.dropLast()) : $0.absoluteString } ?? ""
                shorthand.append("background-image: url('\(base)/assets/by-file-media-id/\(image["id"] as? String ?? "")');")
            } else {
                shorthand.append("background-color: ;")
            }
        }
        return Panel(kind: .fill, shorthand: shorthand.joined(separator: " "), groups: [rows])
    }

    // MARK: Stroke

    /// `stroke-property-token-name`: widths are stored per side; `border-width` takes the
    /// token all four sides share, or the old `strokeWidth`.
    private func strokeToken(_ property: String, _ shape: Object) -> InspectStyles.Token? {
        let applied = appliedTokens(shape)
        let sides = ["border-block-start-width": "strokeWidthTop", "border-inline-end-width": "strokeWidthRight",
                     "border-block-end-width": "strokeWidthBottom", "border-inline-start-width": "strokeWidthLeft"]
        let name: String?
        if let side = sides[property] {
            name = applied[side]
        } else if property == "border-width" {
            let all = ["strokeWidthTop", "strokeWidthRight", "strokeWidthBottom", "strokeWidthLeft"].map { applied[$0] }
            name = all.allSatisfy({ $0 != nil && $0 == all[0] }) ? all[0] : applied["strokeWidth"]
        } else {
            let mapped = ["border-style": "strokeStyle", "border-color": "strokeColor"][property]
            name = applied[mapped ?? InspectCSS.camel(property)]
        }
        return name.flatMap { context.tokens[$0] }
    }

    private func stroke(_ shape: Object) -> Panel? {
        let strokes = (shape["strokes"] as? [Any] ?? []).compactMap { $0 as? Object }
        guard !strokes.isEmpty else { return nil }
        var groups: [[Row]] = []
        for (index, stroke) in strokes.enumerated() {
            let perSide = InspectCSS.perSideWidths(stroke) != nil
            let properties = perSide
                ? ["border-color", "border-style", "border-block-start-width", "border-inline-end-width",
                   "border-block-end-width", "border-inline-start-width"]
                : ["border-color", "border-style", "border-width"]
            var rows: [Row] = []
            let color = Color(stroke, prefix: "stroke")
            for property in properties {
                let token = index == 0 ? strokeToken(property, shape) : nil
                if property == "border-color" {
                    let colorToken = index == 0 && sameColor(token, color) ? token : nil
                    if let row = colorRow(InspectCSS.humanized(property), color, token: colorToken, size: size(shape)) {
                        rows.append(row)
                    }
                } else {
                    let value = self.value(property, stroke) ?? ""
                    rows.append(Row(term: InspectCSS.humanized(property), detail: token?.name ?? (value.isEmpty ? "-" : value),
                                    copy: token?.name ?? declaration(property, stroke) ?? "", token: token))
                }
            }
            groups.append(rows)
        }
        return Panel(kind: .stroke, shorthand: strokes.count >= 1 ? strokeShorthand(shape, strokes) : nil, groups: groups)
    }

    /// `generate-stroke-shorthand`.
    private func strokeShorthand(_ shape: Object, _ strokes: [Object]) -> String {
        strokes.map { stroke -> String in
            let color = Color(stroke, prefix: "stroke")
            let width = InspectCSS.js(InspectBoard.number(stroke["strokeWidth"]) ?? 0)
            let style = stroke["strokeStyle"] as? String ?? ""
            var value: String
            if let hex = color.hex, color.gradient == nil {
                value = "border: \(width)px \(style) \(InspectCSS.color(hex, opacity: color.opacity, format: format));"
            } else if let gradient = color.gradient {
                value = "border-image: \(InspectCSS.gradient(gradient, size: size(shape))) 100 / \(width)px;"
            } else if let image = color.image {
                let base = server.map { $0.absoluteString.hasSuffix("/") ? String($0.absoluteString.dropLast()) : $0.absoluteString } ?? ""
                value = "border-image: url(\(base)/assets/by-file-media-id/\(image["id"] as? String ?? "")) 100 / \(width)px;"
            } else {
                value = ""
            }
            if let sides = InspectCSS.perSideWidths(stroke) {
                let text = sides.map { InspectCSS.js($0 ?? 0) }
                value += " border-block-start-width: \(text[0])px; border-inline-end-width: \(text[1])px;"
                    + " border-block-end-width: \(text[2])px; border-inline-start-width: \(text[3])px;"
            }
            return value
        }.joined(separator: " ")
    }

    // MARK: Text

    /// `content->text+styles` with Penpot's default text attributes under each run.
    private struct TextBlock {
        var style: [String: Any]
        var text: String
    }

    private static let defaultTextAttributes: [String: Any] = [
        "fontId": "sourcesanspro", "fontFamily": "sourcesanspro", "fontVariantId": "regular",
        "fontSize": "14", "fontWeight": "400", "fontStyle": "normal", "lineHeight": "1.2",
        "letterSpacing": "0", "textTransform": "none", "textAlign": "left", "textDecoration": "none",
        "textDirection": "ltr", "fills": [["fillColor": "#000000", "fillOpacity": 1] as [String: Any]],
    ]

    private static let textAttributes: Set<String> = [
        "typographyRefId", "typographyRefFile", "fontId", "fontFamily", "fontVariantId", "fontSize",
        "fontWeight", "fontStyle", "lineHeight", "letterSpacing", "textDecoration", "textTransform",
        "fills", "fillColor", "fillOpacity", "fillColorRefId", "fillColorRefFile", "fillColorGradient",
        "textAlign", "textDirection", "listStyleType", "verticalAlign",
    ]

    private func textBlocks(_ shape: Object) -> [TextBlock] {
        guard let content = shape["content"] as? Object else { return [] }
        var blocks: [TextBlock] = []
        func signature(_ style: [String: Any]) -> String {
            let data = try? JSONSerialization.data(withJSONObject: style, options: [.sortedKeys])
            return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
        func walk(_ node: Object, inherited: [String: Any]) {
            var style = inherited
            for (key, value) in node where Self.textAttributes.contains(key) { style[key] = value }
            if node["text"] is String {
                let text = node["text"] as? String ?? ""
                if let last = blocks.last, signature(last.style) == signature(style) {
                    blocks[blocks.count - 1].text += text
                } else {
                    blocks.append(TextBlock(style: style, text: text))
                }
            } else {
                for child in (node["children"] as? [Any] ?? []).compactMap({ $0 as? Object }) {
                    walk(child, inherited: style)
                }
            }
            // A paragraph ends in a line break.
            if node["type"] as? String == "paragraph", !blocks.isEmpty { blocks[blocks.count - 1].text += "\n" }
        }
        walk(content, inherited: [:])
        return blocks.compactMap { block in
            guard !block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return TextBlock(style: Self.defaultTextAttributes.merging(block.style) { $1 }, text: block.text)
        }
    }

    private func text(_ shape: Object) -> Panel? {
        guard shape["content"] != nil else { return nil }
        let blocks = textBlocks(shape)
        var shorthand = ""
        var groups: [[Row]] = []
        for block in blocks {
            let style = block.style
            func string(_ key: String) -> String? {
                style[key] as? String ?? InspectBoard.number(style[key]).map(InspectCSS.js)
            }
            var rows: [Row] = []
            for fill in (style["fills"] as? [Any] ?? []).compactMap({ $0 as? Object }) {
                if let row = colorRow("Font Color", Color(fill, prefix: "fill"), token: token("fill", shape), size: size(shape)) {
                    rows.append(row)
                }
            }
            let typographyToken = token("typography", shape)
            if typographyToken == nil, let refID = style["typographyRefId"] as? String,
               let name = context.typographyName(refID, style["typographyRefFile"] as? String) {
                rows.append(Row(term: "Typography", detail: name, copy: name))
            }
            if style["typographyRefId"] == nil, let typographyToken {
                rows.append(Row(term: "Typography", detail: typographyToken.name, copy: typographyToken.name, token: typographyToken))
            }
            let family = Self.fontName(fontID: string("fontId") ?? "sourcesanspro", family: string("fontFamily") ?? "sourcesanspro")
            rows.append(tokenRow("Font Family", family, "font-family: \"\(family)\";", token("fontFamily", shape)))
            let fontStyle = string("fontStyle") ?? "normal"
            rows.append(Row(term: "Font Style", detail: fontStyle, copy: "font-style: \(fontStyle);"))
            let fontSize = InspectCSS.pixels(Double(string("fontSize") ?? "") ?? 14)
            rows.append(tokenRow("Font Size", fontSize, "font-size: \(fontSize);", token("fontSize", shape)))
            let weight = string("fontWeight") ?? "400"
            rows.append(tokenRow("Font Weight", weight, "font-weight: \(weight);", token("fontWeight", shape)))
            let lineHeight = string("lineHeight") ?? "1.2"
            rows.append(tokenRow("Line Height", lineHeight, "line-height: \(lineHeight);", token("lineHeight", shape)))
            let spacing = InspectCSS.pixels(Double(string("letterSpacing") ?? "") ?? 0)
            rows.append(tokenRow("Letter Spacing", spacing, "letter-spacing: \(spacing);", token("letterSpacing", shape)))
            let decoration = string("textDecoration") ?? "none"
            rows.append(tokenRow("Text Decoration", decoration, "text-decoration: \(decoration);", token("textDecoration", shape)))
            let transform = string("textTransform") ?? "none"
            rows.append(tokenRow("Text Transform", transform, "text-transform: \(transform);", token("textCase", shape)))
            if string("listStyleType") == "disc" {
                rows.append(Row(term: "List Style", detail: "disc", copy: "list-style-type: disc;"))
            }
            let text = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            rows.append(Row(term: "", detail: text, copy: transform == "uppercase" ? text.uppercased() : text, style: .text))
            groups.append(rows)
            // `generate-typography-shorthand`: the stored family and size.
            shorthand += "font:\(fontStyle) \(transform) \(weight) \(string("fontSize") ?? "14")/\(lineHeight) \"\(string("fontFamily") ?? "sourcesanspro")\";"
        }
        return Panel(kind: .text, shorthand: shorthand, groups: groups)
    }

    /// The app's own: each text block's color against what lies behind the text
    /// (``InspectContrast``), with the WCAG 2 levels it reaches.
    private func contrast(_ shape: Object) -> Panel? {
        guard let id = shape["id"] as? String, shape["content"] != nil else { return nil }
        let background = InspectContrast.background(behind: id, objects: objects)
        let opacity = InspectBoard.number(shape["opacity"]) ?? 1
        var groups: [[Row]] = []
        var seen: Set<String> = []
        for block in textBlocks(shape) {
            let style = block.style
            guard let fill = (style["fills"] as? [Any] ?? []).compactMap({ $0 as? Object }).first,
                  let foreground = InspectContrast.foreground(fill, opacity: opacity) else { continue }
            let size = InspectBoard.number(style["fontSize"]) ?? 14
            let weight = Int(InspectBoard.number(style["fontWeight"]) ?? 400)
            let large = InspectContrast.isLarge(fontSize: size, weight: weight)
            let key = "\(foreground.colors.map(\.hex))|\(foreground.alpha)|\(large)"
            guard seen.insert(key).inserted else { continue }
            var rows: [Row] = []
            if let row = colorRow("Font Color", Color(fill, prefix: "fill"), token: nil, size: nil) {
                rows.append(row)
            }
            switch background {
            case .image:
                rows.append(Row(term: String(localized: "Background"), detail: String(localized: "Image"),
                                note: String(localized: "An image lies behind the text: its contrast can't be measured.")))
            case .colors(let colors):
                if colors.count == 1, let color = colors.first {
                    rows.append(Row(term: String(localized: "Background"), detail: color.hex, copy: color.hex,
                                    style: .color(InspectBoard.Paint(kind: .color(color.hex), opacity: 1))))
                } else {
                    rows.append(Row(term: String(localized: "Background"),
                                    detail: colors.map(\.hex).joined(separator: ", ")))
                }
                guard let ratio = InspectContrast.worstRatio(foreground: foreground.colors, alpha: foreground.alpha,
                                                             background: colors) else { break }
                let text = InspectContrast.format(ratio)
                let needed = InspectContrast.required(large: large)
                rows.append(Row(term: String(localized: "Contrast ratio"), detail: text, copy: text,
                                note: large ? String(localized: "Large text") : nil))
                for (level, least) in [("AA", needed.aa), ("AAA", needed.aaa)] {
                    let passes = InspectContrast.cut(ratio) >= least
                    rows.append(Row(term: "WCAG \(level)",
                                    detail: passes ? String(localized: "Passes") : String(localized: "Fails"),
                                    style: .verdict(passes),
                                    note: String(localized: "At least \(InspectContrast.format(least))")))
                }
            }
            groups.append(rows)
        }
        return groups.isEmpty ? nil : Panel(kind: .contrast, groups: groups)
    }

    private func tokenRow(_ term: String, _ value: String, _ copy: String, _ token: InspectStyles.Token?) -> Row {
        Row(term: term, detail: token?.name ?? value, copy: token?.name ?? copy, token: token)
    }

    /// `fonts/get-font-data`'s name: Penpot's own font by its name, others by their family.
    static func fontName(fontID: String, family: String) -> String {
        fontID == "sourcesanspro" || family == "sourcesanspro" ? "Source Sans Pro" : family
    }

    // MARK: Shadow

    private func shadow(_ shape: Object) -> Panel? {
        let shadows = (shape["shadow"] as? [Any] ?? []).compactMap { $0 as? Object }
        guard !shadows.isEmpty else { return nil }
        let composite = token("shadow", shape)
        var groups: [[Row]] = []
        for shadow in shadows {
            var rows: [Row] = []
            if let composite {
                rows.append(Row(term: "Shadow", detail: composite.name, copy: composite.name, token: composite))
            }
            if let color = (shadow["color"] as? Object).flatMap({ colorRow("Shadow Color", Color(shadowColor: $0), token: nil, size: nil) }) {
                rows.append(color)
            }
            let numbers = ["offsetX", "offsetY", "blur", "spread"].map { (InspectBoard.number(shadow[$0]).map(InspectCSS.js) ?? "") + "px" }
            let style = shadow["style"] as? String ?? "drop-shadow"
            // `css/shadow->css`: in hex, whatever the color space.
            let css = InspectCSS.value("box-shadow", shape: ["shadow": [shadow]], objects: objects, format: .hex, server: server) ?? ""
            rows.append(Row(term: InspectCSS.humanized(style), detail: numbers.joined(separator: " "), copy: "box-shadow: \(css);"))
            groups.append(rows)
        }
        let all = InspectCSS.value("box-shadow", shape: ["shadow": shadows], objects: objects, format: .hex, server: server) ?? ""
        return Panel(kind: .shadow, shorthand: "box-shadow: \(all);", groups: groups)
    }

    // MARK: Blur

    private func blur(_ shape: Object) -> Panel? {
        var rows: [Row] = []
        for (property, key) in [("filter", "blur"), ("backdrop-filter", "backgroundBlur")] {
            guard let blur = shape[key] as? Object, let raw = InspectBoard.number(blur["value"]) else { continue }
            let detail = "blur(\(InspectCSS.pixels(raw)))"
            rows.append(Row(term: InspectCSS.humanized(property), detail: detail, copy: "\(property): \(detail);"))
        }
        return rows.isEmpty ? nil : Panel(kind: .blur, groups: [rows])
    }

    // MARK: Layout

    private func layout(_ shape: Object) -> Panel? {
        guard InspectCSS.isAnyLayout(shape) else { return nil }
        var shorthand: [String] = []
        if shape["layout"] as? String == "grid" {
            shorthand.append("grid: \(value("grid-template-rows", shape) ?? "") / \(value("grid-template-columns", shape) ?? "");")
        }
        let padding = shape["layoutPadding"] as? Object ?? [:]
        if ["p1", "p2", "p3", "p4"].contains(where: { padding[$0].map { InspectBoard.number($0) != 0 } ?? false }),
           let declaration = declaration("padding", shape) {
            shorthand.append(declaration)
        }
        return properties(.layout, shape: shape, ["display", "flex-direction", "flex-wrap", "grid-template-rows",
                                                  "grid-template-columns", "align-items", "align-content",
                                                  "justify-items", "justify-content", "row-gap", "column-gap", "gap",
                                                  "padding-inline-start", "padding-inline-end",
                                                  "padding-block-start", "padding-block-end"],
                          shorthand: shorthand.isEmpty ? nil : shorthand.joined(separator: " "))
    }

    private func layoutElement(_ shape: Object) -> Panel? {
        guard let parent = (shape["parentId"] as? String).flatMap({ objects[$0] }), InspectCSS.isAnyLayout(parent)
        else { return nil }
        let rows = InspectStyles.layoutElementProperties.compactMap { row($0, shape, token: Self.tokenAttribute($0)) }
        guard !rows.isEmpty else { return nil }
        let kind: InspectStyles.PanelKind = parent["layout"] as? String == "flex" ? .flexElement : .gridElement
        // `generate-layout-element-shorthand`.
        var shorthand = ""
        let margin = shape["layoutItemMargin"] as? Object ?? [:]
        if ["m1", "m2", "m3", "m4"].contains(where: { margin[$0].map { InspectBoard.number($0) != 0 } ?? false }) {
            shorthand = declaration("margin", shape) ?? ""
        }
        let flex = kind == .flexElement
        shorthand += " flex: \(flex ? value("flex", shape) ?? "0" : "") 0 \(flex ? value("flex-shrink", shape) ?? "0" : "");"
        return Panel(kind: kind, shorthand: shorthand, groups: [rows])
    }

    // MARK: SVG

    private func svg(_ shape: Object) -> Panel? {
        guard let attributes = shape["svgAttrs"] as? Object, !attributes.isEmpty else { return nil }
        var rows: [Row] = []
        for key in attributes.keys.sorted() {
            let value = attributes[key]
            if let nested = value as? Object {
                for subKey in nested.keys.sorted() {
                    let text = Self.text(nested[subKey])
                    rows.append(Row(term: subKey, detail: text, copy: "\(subKey): \(text);"))
                }
            } else {
                let text = Self.text(value)
                rows.append(Row(term: key, detail: text, copy: "\(key): \(text);"))
            }
        }
        return Panel(kind: .svg, groups: [rows])
    }

    private static func text(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let number = InspectBoard.number(value) { return InspectCSS.js(number) }
        return value.map { "\($0)" } ?? ""
    }
}
