import SwiftUI

/// Options for exporting boards: format (PNG/SVG/PDF) and — for bitmaps — a pixel
/// density. Several boards become one PDF with a page each, or a ZIP of their images, as
/// in Penpot. Options-only by design: Export dismisses and hands the choice back, and the
/// caller runs the download through the shared export overlay + share sheet (no sheet
/// presented from inside a sheet).
struct ExportBoardSheet: View {
    @Environment(\.dismiss) private var dismiss
    let boards: [Board]
    let onExport: (BoardExportFormat, Int) -> Void

    init(boards: [Board], onExport: @escaping (BoardExportFormat, Int) -> Void) {
        self.boards = boards
        self.onExport = onExport
    }

    init(board: Board, onExport: @escaping (BoardExportFormat, Int) -> Void) {
        self.init(boards: [board], onExport: onExport)
    }

    @State private var format: BoardExportFormat = .png
    @State private var scale = 1

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        PenpotSegmentedPicker(
                            selection: $format,
                            segments: BoardExportFormat.allCases.map { ($0, Text(verbatim: $0.displayName)) })
                        if format.supportsScale {
                            PenpotSegmentedPicker(
                                selection: $scale,
                                segments: [1, 2, 3].map { ($0, Text(verbatim: "\($0)x")) })
                        }
                        // e.g. "1920 × 1080 px" — numbers only, deliberately not localized.
                        if boards.count == 1, format.supportsScale, let pixelSummary {
                            Text(verbatim: pixelSummary)
                                .font(.workSans(.caption))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else if boards.count > 1 {
                            Text(format == .pdf ? "One PDF with a page for each board."
                                                : "A ZIP archive with a file for each board.")
                                .font(.workSans(.caption))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .penpotPageBackground()
            .navigationTitle(boards.count == 1 ? "Export board" : "Export boards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Export") {
                        dismiss()
                        onExport(format, scale)
                    }
                }
            }
        }
        .penpotSheetDetents([.medium], centeredHeight: 250)
    }

    private var pixelSummary: String? {
        guard let board = boards.first else { return nil }
        let width = Int(board.selrect.width) * scale
        let height = Int(board.selrect.height) * scale
        return "\(width) × \(height) px"
    }
}
