import SwiftUI
import UIKit

/// Penpot's inspect sidebar (`ui/inspect/right_sidebar.cljs`) for one shape: its "Info"
/// tab, the attribute panels in Penpot's order for its type (`attributes.cljs`
/// `type->options`), and its "Code" tab (`code.cljs`): the CSS of the shape and everything in it
/// (``InspectCSS``), its HTML or SVG (``InspectMarkup``) and "Copy all code", a page of both
/// with the fonts and images inside.
///
/// Every row copies what Penpot's copy button beside it copies (`property: value;`), a
/// section's title copies the whole section. Penpot leaves CSS property names and a few
/// titles ("Visibility", "Layout", "Font Family", …) untranslated; so does this panel.
///
/// Penpot's layers sidebar (left of the board there) is the first tab here
/// (``InspectLayerList``), or a sidebar of its own where the screen has room for both
/// (`showsLayersTab` off); the path above the tabs selects a shape's parents too. Either
/// is the way to a group, which is never under a finger by itself.
///
/// Below the panels, as in Penpot: the component's annotation, and the shape's exports
/// (`inspect/exports.cljs`), run by Penpot's exporter.
struct InspectPanel: View {
    let board: InspectBoard
    @Binding var selectedID: String
    /// Where the shape is, for its exports; none, no export section.
    var exportTarget: ExportTarget? = nil
    /// The layer list is a tab here; off where it is a sidebar beside the board.
    var showsLayersTab = true
    let onClose: () -> Void

    struct ExportTarget {
        let fileID: String
        let pageID: String
        let teamID: String?
    }

    @Environment(AppState.self) private var appState
    /// The file's library and those its shapes come from, read once per file from the
    /// outlines the app keeps: annotations, tokens, color and typography names.
    @State private var libraries: InspectLibraries?
    @State private var stylesContext = InspectStyles.Context()
    /// The Styles tab's panels folded away, as Penpot's arrows fold them.
    @State private var collapsedStyles: Set<InspectStyles.PanelKind> = []
    /// The exports edited here, by shape, as Penpot keeps them while the view mode is open
    /// (`inspect-exports-cache`); a shape not edited shows its own.
    @State private var exportsByShape: [String: [PenpotClient.ShapeExport]] = [:]
    @State private var isExporting = false
    @State private var exportedDocument: ExportedDocument?
    @State private var exportError: String?

    /// Penpot opens Inspect on Styles (`inspect-styles`, on since 2.12).
    @State private var tab: Tab = .styles
    /// The layer list's collapsed shapes, kept while another tab is open.
    @State private var collapsedLayers: Set<String> = []
    /// Penpot's "Select color space".
    @State private var colorFormat: InspectCSS.ColorFormat = .hex
    @State private var showsCopied = false
    @State private var copiedTask: Task<Void, Never>?
    /// The Code tab's markup: Penpot's HTML / SVG switch.
    @State private var markupKind: InspectMarkup.Kind = .html
    @State private var generatedCode: GeneratedCode?
    @State private var isCopyingAll = false
    /// The Code tab's sections folded away, as Penpot's arrows fold them.
    @State private var collapsedCode: Set<CodeSection> = []

    private enum CodeSection: Hashable { case css, markup }

    /// The Code tab's code for one shape and markup kind, made once rather than on every pass.
    private struct GeneratedCode {
        let key: String
        let css: String
        let markup: String
        let cssPreview: String
        let markupPreview: String
    }

    /// Penpot's layer sidebar, then its "Styles", "Computed" (the older "Info") and "Code".
    enum Tab: Hashable { case layers, styles, computed, code }

    private var shape: InspectBoard.Object { board.shape(selectedID) ?? [:] }
    private var objects: [String: InspectBoard.Object] { board.objects }

    /// The tab on screen: Styles while the layer list is a sidebar of its own.
    private var shownTab: Tab { !showsLayersTab && tab == .layers ? .styles : tab }

    private var tabSegments: [(Tab, Text)] {
        let tabs: [(Tab, Text)] = [(.layers, Text("Layers")), (.styles, Text("Styles")),
                                   (.computed, Text("Computed")), (.code, Text("Code"))]
        return showsLayersTab ? tabs : Array(tabs.dropFirst())
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            PenpotSegmentedPicker(selection: Binding(get: { shownTab }, set: { tab = $0 }), segments: tabSegments)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            if shownTab == .layers {
                // Keeps its place while the selection changes.
                InspectLayerList(board: board, selectedID: $selectedID, collapsed: $collapsedLayers) {
                    withAnimation(.easeOut(duration: 0.18)) { tab = .styles }
                }
            } else {
                ScrollView {
                    Group {
                        switch shownTab {
                        case .code: code
                        case .computed: info
                        default: styles
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                // Another tab or shape starts at its top.
                .id("\(shownTab)|\(selectedID)")
            }
        }
        .background(Color.penpotPage)
        .task(id: exportTarget?.fileID) {
            guard let fileID = exportTarget?.fileID, let server = appState.client?.baseURL else { return }
            let libraries = InspectLibraries(fileID: fileID, server: server)
            self.libraries = libraries
            stylesContext = libraries.stylesContext(themes: TokenThemeChoices.shared.themes(for: fileID))
        }
        // Themes picked in the token view resolve the applied tokens here too.
        .onChange(of: exportTarget.flatMap { TokenThemeChoices.shared.themes(for: $0.fileID) }) { _, themes in
            if let libraries { stylesContext = libraries.stylesContext(themes: themes) }
        }
        .fileExportPresentation(isExporting: $isExporting, document: $exportedDocument)
        .alert("Something went wrong", isPresented: Binding(get: { exportError != nil },
                                                            set: { if !$0 { exportError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
        .overlay(alignment: .bottom) {
            if showsCopied {
                Text("Copied to clipboard")
                    .font(.workSans(.footnote, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.penpotSurface))
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .accessibilityAddTraits(.isStaticText)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text(verbatim: board.name(selectedID))
                    .font(.workSans(.headline, weight: .semibold))
                    .lineLimit(1)
                typeName(selectedID)
                    .font(.workSans(.caption, weight: .medium))
                    .foregroundStyle(Color.penpotIconGray)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if shownTab == .styles || shownTab == .computed { colorSpaceMenu }
                Button(action: onClose) { AppIcon.closeFilled.image(size: 16) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.penpotIconGray)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Close")
            }
            breadcrumb
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// Penpot's "Select color space": HEX, RGBA, HSLA.
    private var colorSpaceMenu: some View {
        Menu {
            PenpotMenuChoices(selection: $colorFormat, options: InspectCSS.ColorFormat.allCases.map {
                ($0, Text(verbatim: $0.rawValue.uppercased()))
            })
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: colorFormat.rawValue.uppercased())
                    .font(.workSans(.caption, weight: .semibold))
                AppIcon.chevronDown.image(size: 12)
            }
            .foregroundStyle(Color.penpotIconGray)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Select color space")
    }

    /// The board down to the shape's parent, each a tap away.
    @ViewBuilder
    private var breadcrumb: some View {
        let path = board.path(to: selectedID)
        if path.count > 1 {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(path.enumerated()), id: \.element) { index, id in
                            if index > 0 {
                                AppIcon.chevronRight.image(size: 10)
                                    .foregroundStyle(.tertiary)
                            }
                            Button { selectedID = id } label: {
                                Text(verbatim: board.name(id))
                                    .font(.workSans(.caption, weight: id == selectedID ? .semibold : .regular))
                                    .foregroundStyle(id == selectedID ? Color.primary : Color.penpotAccent)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                            .disabled(id == selectedID)
                            .id(id)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(selectedID, anchor: .trailing) }
                .onChange(of: selectedID) { _, id in proxy.scrollTo(id, anchor: .trailing) }
            }
        }
    }

    /// Penpot's names for what is selected (`inspect.tabs.code.selected.*`).
    private func typeName(_ id: String) -> Text {
        let shape = board.shape(id) ?? [:]
        switch board.type(id) {
        case "frame":
            return shape["mainInstance"] as? Bool == true ? Text("Component") : Text("Board")
        case "group": return shape["maskedGroup"] as? Bool == true ? Text("Mask") : Text("Group")
        case "rect": return Text("Rectangle")
        case "circle": return Text("Circle")
        case "text": return Text("Text")
        case "image": return Text("Image")
        case "svg-raw", "svgRaw": return Text(verbatim: "SVG")
        default: return Text("Path")
        }
    }

    // MARK: - Info

    private var type: String { board.type(selectedID) }

    /// Penpot's panels for the shape's type, in its order (``InspectCSS/panels(forType:)``),
    /// then the component's annotation and the exports. Penpot shows no panel for images,
    /// boolean groups and imported SVG, only their exports; they get their size and
    /// position here too.
    @ViewBuilder
    private var info: some View {
        let panels = InspectCSS.panels(forType: type)
        VStack(spacing: 16) {
            // Penpot's empty state, while the board itself is selected.
            if selectedID == board.boardID {
                Text("Select a shape, board or group to inspect their properties and code")
                    .font(.workSans(.footnote))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(panels.isEmpty ? ["geometry"] : panels, id: \.self) { panel in
                switch panel {
                case "visibility": cssSection(Text(verbatim: "Visibility"), InspectCSS.visibilityProperties)
                case "geometry": cssSection(Text("Size and position"), InspectCSS.geometryProperties)
                case "fill": fills
                case "stroke": strokes
                case "shadow": shadows
                case "blur": blurs
                case "layout": cssSection(Text(verbatim: "Layout"), InspectCSS.layoutProperties)
                case "layout-element":
                    if let parentLayout {
                        cssSection(Text(verbatim: parentLayout == "grid" ? "Grid element" : "Flex element"),
                                   InspectCSS.layoutElementProperties)
                    }
                case "text": typography
                default: EmptyView()
                }
            }
            annotationSection
            exportSection
        }
    }

    // MARK: - Styles

    /// Penpot's Styles tab (`styles.cljs`): a box per panel, folding with Penpot's arrow, its
    /// CSS shorthand behind a copy button; then the exports.
    private var styles: some View {
        let panels = InspectStyles.panels(selectedID, objects: objects, context: stylesContext,
                                          format: colorFormat, server: appState.client?.baseURL)
        return VStack(spacing: 16) {
            ForEach(panels, id: \.kind) { panel in
                stylePanel(panel)
            }
            exportSection
        }
    }

    private func stylePanel(_ panel: InspectStyles.Panel) -> some View {
        let collapsed = collapsedStyles.contains(panel.kind)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        if collapsed { collapsedStyles.remove(panel.kind) } else { collapsedStyles.insert(panel.kind) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        (collapsed ? AppIcon.chevronRight : AppIcon.chevronDown).image(size: 12)
                            .foregroundStyle(Color.penpotIconGray)
                            .frame(width: 16, height: 24)
                        sectionTitle(styleTitle(panel.kind))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(collapsed ? Text("Collapsed") : Text("Expanded"))
                if let shorthand = panel.shorthand, !shorthand.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button { copy(shorthand) } label: { AppIcon.copy.image(size: 14) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.penpotIconGray)
                        .frame(width: 32, height: 24)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Copy CSS shorthand to clipboard")
                }
            }
            if !collapsed {
                ForEach(Array(panel.groups.enumerated()), id: \.offset) { _, rows in
                    PenpotCard {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            if index > 0 { PenpotCardDivider() }
                            styleRow(row)
                        }
                    }
                }
            }
        }
    }

    /// `style-box*`'s titles (`panel->title`).
    private func styleTitle(_ kind: InspectStyles.PanelKind) -> Text {
        switch kind {
        case .token: Text("Token Sets & Themes")
        case .variant: Text("Variant Properties")
        case .geometry: Text("Size and position")
        case .fill: Text("Fill")
        case .stroke: Text("Stroke")
        case .text: Text("Text")
        case .contrast: Text("Contrast")
        case .blur: Text("Blur")
        case .shadow: Text("Shadow")
        case .layout: Text("Layout")
        case .visibility: Text("Visibility")
        // English in Penpot too.
        case .flexElement: Text(verbatim: "Flex Element")
        case .gridElement: Text(verbatim: "Grid Element")
        case .layoutElement: Text(verbatim: "Layout Element")
        case .svg: Text(verbatim: "SVG")
        }
    }

    /// `properties-row*` / `color-properties-row*`: a token's name in the accent color with
    /// what it resolves to beneath (Penpot's tooltip), a color's swatch.
    @ViewBuilder
    private func styleRow(_ row: InspectStyles.Row) -> some View {
        let label = Group {
            if row.style == .text {
                Text(verbatim: row.detail)
                    .font(.workSans(.footnote))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
            } else {
                PenpotCardRow(showsChevron: false) {
                    Text(verbatim: row.term)
                        .font(.workSans(.footnote))
                        .foregroundStyle(.secondary)
                } trailing: {
                    HStack(spacing: 6) {
                        if case .color(let paint) = row.style { Swatch(paint: paint) }
                        if case .verdict(let passes) = row.style {
                            (passes ? AppIcon.tick : AppIcon.closeFilled).image(size: 14)
                                .foregroundStyle(passes ? Color.penpotAccent : Color.penpotDangerText)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(verbatim: row.detail)
                                .font(.workSans(.footnote, weight: row.token == nil ? .regular : .medium))
                                .foregroundStyle(row.token == nil ? Color.primary : Color.penpotAccent)
                                .multilineTextAlignment(.trailing)
                            if let token = row.token {
                                Text(verbatim: token.resolved)
                                    .font(.workSans(.caption))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing)
                                    .accessibilityLabel(Text("Resolved value: \(token.resolved)"))
                            }
                            if let note = row.note {
                                Text(verbatim: note)
                                    .font(.workSans(.caption))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }
            }
        }
        if let text = row.copy {
            Button { copy(text) } label: { label }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Copy to clipboard"))
        } else {
            label
        }
    }

    // MARK: - Annotation and exports

    /// `annotation*`: what the designer noted on the component the shape is a copy or the
    /// main of, its title copying it.
    @ViewBuilder
    private var annotationSection: some View {
        if let annotation = libraries?.annotation(of: shape) {
            section(Text("Annotation"), copy: annotation) {
                Text(verbatim: annotation)
                    .font(.workSans(.footnote))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
            }
        }
    }

    private var exportRows: [PenpotClient.ShapeExport] {
        exportsByShape[selectedID] ?? PenpotClient.ShapeExport.of(shape)
    }

    private func setExportRows(_ rows: [PenpotClient.ShapeExport]) {
        exportsByShape[selectedID] = rows
    }

    /// `exports`: the shape's exports, each a format, a scale (bitmaps) and a suffix; "+"
    /// adds one, the button runs them all, one file or a ZIP.
    @ViewBuilder
    private var exportSection: some View {
        if exportTarget != nil {
            let rows = exportRows
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionTitle(Text("Export"))
                    Button { setExportRows(rows + [.default]) } label: { AppIcon.add.image(size: 16) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.penpotIconGray)
                        .frame(width: 32, height: 24)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Add export")
                }
                if !rows.isEmpty {
                    PenpotCard {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, export in
                            if index > 0 { PenpotCardDivider() }
                            exportRow(index, export)
                        }
                    }
                    Button { Task { await runExport(rows) } } label: {
                        Text(isExporting ? "Exporting…" : "Export 1 element")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.penpot(.secondary))
                    .disabled(isExporting)
                }
            }
        }
    }

    private func exportRow(_ index: Int, _ export: PenpotClient.ShapeExport) -> some View {
        HStack(spacing: 12) {
            PenpotMenuPicker(title: "Format", selection: exportBinding(index, \.format),
                             options: BoardExportFormat.allCases.map { ($0, Text(verbatim: $0.displayName)) },
                             prominent: true)
                .font(.workSans(.footnote))
                .fixedSize()
            if export.format.supportsScale {
                PenpotMenuPicker(title: "Scale", selection: exportBinding(index, \.scale),
                                 options: export.scaleOptions.map { ($0, Text(verbatim: "\(InspectBoard.trim($0))x")) },
                                 prominent: true)
                    .font(.workSans(.footnote))
                    .fixedSize()
            }
            TextField("Suffix", text: exportBinding(index, \.suffix))
                .font(.workSans(.footnote))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
            Button {
                var rows = exportRows
                guard rows.indices.contains(index) else { return }
                rows.remove(at: index)
                setExportRows(rows)
            } label: { AppIcon.remove.image(size: 16) }
                .buttonStyle(.plain)
                .foregroundStyle(Color.penpotIconGray)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
                .accessibilityLabel("Remove export")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func exportBinding<Value>(_ index: Int,
                                      _ keyPath: WritableKeyPath<PenpotClient.ShapeExport, Value>) -> Binding<Value> {
        Binding(get: { exportRows[index][keyPath: keyPath] },
                set: { value in
                    var rows = exportRows
                    guard rows.indices.contains(index) else { return }
                    rows[index][keyPath: keyPath] = value
                    setExportRows(rows)
                })
    }

    /// Penpot's exporter draws the shape; one export is its file, several a ZIP.
    private func runExport(_ exports: [PenpotClient.ShapeExport]) async {
        guard let target = exportTarget, let client = appState.client, !exports.isEmpty else { return }
        isExporting = true
        defer { isExporting = false }
        if let teamID = target.teamID { await appState.resolveProfileIfNeeded(teamID: teamID) }
        // Only the exporter's progress topic, not checked: any uuid will do.
        let profileID = appState.profile?.id ?? UUID().uuidString.lowercased()
        let name = board.name(selectedID)
        do {
            let (data, filename) = try await client.exportShape(
                fileID: target.fileID, pageID: target.pageID, objectID: selectedID, name: name,
                exports: exports, profileID: profileID)
            exportedDocument = try ExportedDocument.file(data: data, filename: filename, fallbackName: name)
        } catch {
            if case PenpotError.unauthorized = error {
                appState.logout()
            } else {
                exportError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// The layout of the shape's parent board, if it has one: the shape is its element.
    private var parentLayout: String? {
        guard let parent = shape["parentId"] as? String, parent != selectedID,
              shape["layoutItemAbsolute"] as? Bool != true,
              let layout = objects[parent]?["layout"] as? String, !layout.isEmpty else { return nil }
        return layout
    }

    /// A panel of CSS rows, left out when the shape has none of its properties.
    @ViewBuilder
    private func cssSection(_ title: Text, _ properties: [String]) -> some View {
        let rows = properties.compactMap { property -> (String, String)? in
            InspectCSS.value(property, shape: shape, objects: objects, format: colorFormat).map { (property, $0) }
        }
        if !rows.isEmpty {
            section(title, copy: InspectCSS.declarations(properties, shape: shape, objects: objects, format: colorFormat)) {
                ForEach(Array(rows.enumerated()), id: \.element.0) { index, row in
                    if index > 0 { PenpotCardDivider() }
                    valueRow(Text(verbatim: InspectCSS.humanized(row.0)), row.1,
                             copy: InspectCSS.declaration(row.0, shape: shape, objects: objects, format: colorFormat) ?? row.1)
                }
            }
        }
    }

    @ViewBuilder
    private var fills: some View {
        let fills = board.fills(selectedID)
        if !fills.isEmpty {
            section(Text("Fill"), copy: InspectCSS.declarations(["background"], shape: shape, objects: objects,
                                                                 format: colorFormat)) {
                ForEach(Array(fills.enumerated()), id: \.offset) { index, fill in
                    if index > 0 { PenpotCardDivider() }
                    // `fill-block`: a "Background" row copying the fill as CSS.
                    paintRows(fill.paint, copy: InspectCSS.declarations(
                        ["background", "background-color", "background-image"],
                        shape: ["fills": [fill.raw]], objects: objects, format: colorFormat))
                }
            }
        }
    }

    @ViewBuilder
    private var strokes: some View {
        let strokes = board.strokes(selectedID)
        if !strokes.isEmpty {
            section(Text("Stroke"), copy: InspectCSS.declarations(["border"], shape: shape, objects: objects,
                                                                   format: colorFormat)) {
                ForEach(Array(strokes.enumerated()), id: \.offset) { index, stroke in
                    if index > 0 { PenpotCardDivider() }
                    paintRows(stroke.paint, copy: InspectCSS.declaration("border-color", shape: stroke.raw,
                                                                         objects: objects, format: colorFormat))
                    // `stroke-block`: style and width, or each side's width where they differ.
                    ForEach(InspectCSS.strokeProperties(stroke.raw), id: \.self) { property in
                        if let value = InspectCSS.value(property, shape: stroke.raw, objects: objects) {
                            PenpotCardDivider()
                            valueRow(Text(verbatim: InspectCSS.humanized(property)), value,
                                     copy: InspectCSS.declaration(property, shape: stroke.raw, objects: objects) ?? value)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var shadows: some View {
        let shadows = board.shadows(selectedID)
        if !shadows.isEmpty {
            section(Text("Shadow"), copy: InspectCSS.declarations(["box-shadow"], shape: shape, objects: objects,
                                                                   format: colorFormat)) {
                ForEach(Array(shadows.enumerated()), id: \.offset) { index, shadow in
                    if index > 0 { PenpotCardDivider() }
                    let values = [shadow.offsetX, shadow.offsetY, shadow.blur, shadow.spread]
                        .map { "\(InspectBoard.trim($0))px" }.joined(separator: " ")
                    valueRow(shadow.inner ? Text("Inner shadow") : Text("Drop shadow"), values,
                             copy: InspectCSS.declarations(["box-shadow"], shape: shape, objects: objects,
                                                           format: colorFormat))
                    PenpotCardDivider()
                    paintRows(shadow.paint)
                }
            }
        }
    }

    @ViewBuilder
    private var blurs: some View {
        let blurs = board.blurs(selectedID)
        if blurs.layer != nil || blurs.background != nil {
            section(Text("Blur"), copy: InspectCSS.declarations(["filter", "backdrop-filter"], shape: shape, objects: objects)) {
                if let layer = blurs.layer {
                    valueRow(Text("Layer blur"), "\(InspectBoard.trim(layer))px", copy: "filter: blur(\(InspectBoard.trim(layer))px);")
                }
                if let background = blurs.background {
                    if blurs.layer != nil { PenpotCardDivider() }
                    valueRow(Text("Background blur"), "\(InspectBoard.trim(background))px",
                             copy: "backdrop-filter: blur(\(InspectBoard.trim(background))px);")
                }
            }
        }
    }

    /// `text-block`: one card per stretch of the text in one style, then its text.
    @ViewBuilder
    private var typography: some View {
        let runs = board.textRuns(selectedID)
        if !runs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle(Text("Typography"))
                ForEach(runs) { run in
                    PenpotCard { typographyRows(run) }
                }
            }
        }
    }

    @ViewBuilder
    private func typographyRows(_ run: InspectBoard.TextRun) -> some View {
        valueRow(Text(verbatim: "Font Family"), run.fontName, copy: "font-family: \"\(run.fontFamily)\";")
        PenpotCardDivider()
        valueRow(Text(verbatim: "Font Style"), run.fontStyle, copy: "font-style: \(run.fontStyle);")
        PenpotCardDivider()
        valueRow(Text(verbatim: "Font Size"), "\(InspectBoard.trim(run.fontSize))px",
                 copy: "font-size: \(InspectBoard.trim(run.fontSize))px;")
        PenpotCardDivider()
        valueRow(Text(verbatim: "Font Weight"), run.fontWeight, copy: "font-weight: \(run.fontWeight);")
        PenpotCardDivider()
        valueRow(Text(verbatim: "Line Height"), InspectBoard.trim(run.lineHeight),
                 copy: "line-height: \(InspectBoard.trim(run.lineHeight));")
        PenpotCardDivider()
        valueRow(Text(verbatim: "Letter Spacing"), "\(InspectBoard.trim(run.letterSpacing))px",
                 copy: "letter-spacing: \(InspectBoard.trim(run.letterSpacing))px;")
        if run.textDecoration != "none" {
            PenpotCardDivider()
            valueRow(Text(verbatim: "Text Decoration"), decorationName(run.textDecoration),
                     copy: "text-decoration: \(run.textDecoration);")
        }
        if run.textTransform != "none" {
            PenpotCardDivider()
            valueRow(Text(verbatim: "Text Transform"), transformName(run.textTransform),
                     copy: "text-transform: \(run.textTransform);")
        }
        if run.listStyleType == "disc" {
            PenpotCardDivider()
            valueRow(Text(verbatim: "List Style"), Text("Disc"), copy: "list-style-type: disc;")
        }
        ForEach(Array(run.fills.enumerated()), id: \.offset) { _, paint in
            PenpotCardDivider()
            paintRows(paint)
        }
        PenpotCardDivider()
        Button { copy(run.text) } label: {
            Text(verbatim: run.text)
                .font(.workSans(.footnote))
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Copy to clipboard"))
    }

    private func decorationName(_ value: String) -> LocalizedStringKey {
        switch value {
        case "underline": "Underline"
        case "line-through": "Strikethrough"
        default: "None"
        }
    }

    private func transformName(_ value: String) -> LocalizedStringKey {
        switch value {
        case "uppercase": "Upper Case"
        case "lowercase": "Lower Case"
        case "capitalize": "Capitalize"
        default: "None"
        }
    }

    // MARK: - Code

    private var codeKey: String { "\(board.generation)|\(selectedID)|\(markupKind)" }

    private var code: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { Task { await copyAllCode() } } label: {
                // Penpot doesn't translate it either.
                Text(verbatim: "Copy all code")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.penpot(.secondary))
            .disabled(isCopyingAll)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    collapseButton(.css, title: "CSS") {
                        sectionTitle(Text(verbatim: "CSS"))
                    }
                    copyButton(generatedCode?.css)
                }
                if !collapsedCode.contains(.css) { codeBlock(generatedCode?.cssPreview) }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    collapseButton(.markup, title: markupKind == .svg ? "SVG" : "HTML") { EmptyView() }
                    PenpotSegmentedPicker(selection: $markupKind, segments: [(.html, Text(verbatim: "HTML")),
                                                                            (.svg, Text(verbatim: "SVG"))])
                        .frame(width: 150)
                    Spacer()
                    copyButton(generatedCode?.markup)
                }
                if !collapsedCode.contains(.markup) { codeBlock(generatedCode?.markupPreview) }
            }
        }
        .task(id: codeKey) { generateCode() }
    }

    /// Penpot's arrow before a code section: right when folded, down when open.
    private func collapseButton<Label: View>(_ section: CodeSection, title: String,
                                            @ViewBuilder label: () -> Label) -> some View {
        let collapsed = collapsedCode.contains(section)
        return Button {
            withAnimation(.easeOut(duration: 0.18)) {
                if collapsed { collapsedCode.remove(section) } else { collapsedCode.insert(section) }
            }
        } label: {
            HStack(spacing: 8) {
                (collapsed ? AppIcon.chevronRight : AppIcon.chevronDown).image(size: 12)
                    .foregroundStyle(Color.penpotIconGray)
                    .frame(width: 24, height: 32)
                label()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(collapsed ? Text("Collapsed") : Text("Expanded"))
    }

    private func copyButton(_ text: String?) -> some View {
        Button { copy(text ?? "") } label: { AppIcon.copy.image }
            .buttonStyle(.penpot(.ghost, size: .compact))
            .accessibilityLabel("Copy to clipboard")
            .disabled(text?.isEmpty ?? true)
    }

    @ViewBuilder
    private func codeBlock(_ code: String?) -> some View {
        Group {
            if let code {
                // Lines keep their indentation: the block scrolls sideways instead of wrapping.
                ScrollView(.horizontal) {
                    Text(verbatim: code)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(14)
                }
                .scrollIndicators(.hidden)
            } else {
                PencilLoaderView()
                    .frame(width: 72)
                    .frame(maxWidth: .infinity)
                    .padding(14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.penpotSurface))
    }

    /// The CSS of the shape's subtree and its markup, as Penpot's code view makes them.
    private func generateCode() {
        let key = codeKey
        guard generatedCode?.key != key else { return }
        let server = appState.client?.baseURL
        let css = InspectCSS.stylesheet([selectedID], objects: objects, prelude: false, server: server)
        let markup = markupKind == .svg
            ? InspectMarkup.svg(selectedID, board: board)
            : InspectMarkup.html(selectedID, board: board, server: server)
        generatedCode = GeneratedCode(key: key, css: css, markup: markup,
                                      cssPreview: InspectMarkup.preview(css),
                                      markupPreview: InspectMarkup.preview(markup))
    }

    /// Penpot's "Copy all code": a page with the fonts, Penpot's base styles and the shape's
    /// CSS in its head, the markup in its body, images and fonts inside as data URIs (their
    /// URLs need a session or a CORS header a page elsewhere doesn't get).
    private func copyAllCode() async {
        isCopyingAll = true
        defer { isCopyingAll = false }
        let server = appState.client?.baseURL
        let fonts = board.page.fonts(of: [selectedID])
        var fontCSS = fonts.css
        for url in fonts.googleStylesheets {
            if let (data, response) = try? await URLSession.shared.data(from: url),
               (response as? HTTPURLResponse)?.statusCode == 200, let css = String(data: data, encoding: .utf8) {
                fontCSS += (fontCSS.isEmpty ? "" : "\n") + css
            }
        }
        let style = fontCSS + "\n" + InspectCSS.stylesheet([selectedID], objects: objects, server: server)
        let markup = markupKind == .svg
            ? InspectMarkup.svg(selectedID, board: board)
            : InspectMarkup.html(selectedID, board: board, server: server)
        let page = await InspectMarkup.embeddingResources(InspectMarkup.page(style: style, markup: markup))
        copy(page)
    }

    // MARK: - Rows

    private func section<Rows: View>(_ title: Text, copy declarations: String,
                                     @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle(title)
                if !declarations.isEmpty {
                    Button { copy(declarations) } label: { AppIcon.copy.image(size: 14) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.penpotIconGray)
                        .accessibilityLabel("Copy to clipboard")
                }
            }
            PenpotCard { rows() }
        }
    }

    private func sectionTitle(_ title: Text) -> some View {
        title
            .font(.workSans(.caption, weight: .semibold))
            .textCase(.uppercase)
            .kerning(0.5)
            .foregroundStyle(Color.penpotIconGray)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func valueRow(_ label: Text, _ value: String, copy text: String) -> some View {
        valueRow(label, Text(verbatim: value), copy: text)
    }

    private func valueRow(_ label: Text, _ value: LocalizedStringKey, copy text: String) -> some View {
        valueRow(label, Text(value), copy: text)
    }

    private func valueRow(_ label: Text, _ value: Text, swatch: InspectBoard.Paint? = nil,
                          copy text: String) -> some View {
        Button { copy(text) } label: {
            PenpotCardRow(showsChevron: false) {
                label.font(.workSans(.footnote))
                    .foregroundStyle(.secondary)
            } trailing: {
                HStack(spacing: 6) {
                    if let swatch { Swatch(paint: swatch) }
                    value.font(.workSans(.footnote))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Copy to clipboard"))
    }

    /// Penpot's `color-row`: a swatch and the color in the chosen color space (the hex with
    /// the opacity beside it), a gradient's stops. `copy` is what its copy button copies.
    @ViewBuilder
    private func paintRows(_ paint: InspectBoard.Paint, copy: String? = nil) -> some View {
        switch paint.kind {
        case .color(let hex):
            valueRow(Text("Color"), Text(verbatim: colorText(hex, opacity: paint.opacity)),
                     swatch: paint, copy: copy ?? InspectCSS.color(hex, opacity: paint.opacity, format: colorFormat))
        case .linearGradient(let stops), .radialGradient(let stops):
            let isLinear = if case .linearGradient = paint.kind { true } else { false }
            valueRow(isLinear ? Text("Linear gradient") : Text("Radial gradient"), Text(verbatim: ""),
                     swatch: paint, copy: copy ?? "")
            ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                PenpotCardDivider()
                valueRow(Text(verbatim: "\(InspectBoard.trim(stop.offset * 100))%"),
                         Text(verbatim: colorText(stop.color, opacity: stop.opacity)),
                         swatch: .init(kind: .color(stop.color), opacity: stop.opacity),
                         copy: InspectCSS.color(stop.color, opacity: stop.opacity, format: colorFormat))
            }
        case .image(let name, let width, let height):
            valueRow(Text("Image"), Text(verbatim: "\(name) \(InspectBoard.trim(width)) x \(InspectBoard.trim(height))"),
                     copy: copy ?? name)
        }
    }

    /// HEX: the color and its opacity apart, as Penpot shows them; RGBA, HSLA: the CSS value.
    private func colorText(_ hex: String, opacity: Double) -> String {
        colorFormat == .hex
            ? "\(hex.uppercased())  \(InspectBoard.trim(opacity * 100))%"
            : InspectCSS.color(hex, opacity: opacity, format: colorFormat)
    }

    private func copy(_ text: String) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeOut(duration: 0.2)) { showsCopied = true }
        copiedTask?.cancel()
        copiedTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { showsCopied = false }
        }
    }
}

/// A fill's color as a small rounded square; a gradient as itself.
private struct Swatch: View {
    let paint: InspectBoard.Paint

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(fill)
            .frame(width: 16, height: 16)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(.separator)))
            .accessibilityHidden(true)
    }

    private var fill: AnyShapeStyle {
        switch paint.kind {
        case .color(let hex):
            AnyShapeStyle(Color(uiColor: UIColor(penpotHex: hex) ?? .clear).opacity(paint.opacity))
        case .linearGradient(let stops), .radialGradient(let stops):
            AnyShapeStyle(LinearGradient(stops: stops.map {
                .init(color: Color(uiColor: UIColor(penpotHex: $0.color) ?? .clear).opacity($0.opacity),
                      location: $0.offset)
            }, startPoint: .leading, endPoint: .trailing))
        case .image:
            AnyShapeStyle(Color.penpotIconGray)
        }
    }
}
