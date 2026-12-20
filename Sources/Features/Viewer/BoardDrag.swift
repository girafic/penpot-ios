import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Dragging a board out of the app: into Mail, Notes, Files or a presentation, as a picture
/// or, where the other app prefers it, as a vector PDF. Both are drawn on the device
/// (``BoardRenders``), so it works for a file kept offline too.
@MainActor
enum BoardDrag {
    static func provider(for board: Board, using renders: BoardRenders) -> NSItemProvider {
        // From the lift on: dropped in another app's full screen, this one goes to the
        // background, where its web views don't draw.
        let document = Task { await renders.vector(of: board) }
        let provider = NSItemProvider()
        provider.suggestedName = fileName(for: board.name)
        // The first one is what Files and Mail take.
        register(.png, on: provider) {
            guard let document = await document.value else { return nil }
            return await BoardRenders.image(of: document)?.pngData()
        }
        register(.pdf, on: provider) {
            await document.value.flatMap(BoardRenders.data(of:))
        }
        return provider
    }

    private static func register(_ type: UTType, on provider: NSItemProvider,
                                 load: @escaping @MainActor () async -> Data?) {
        provider.registerDataRepresentation(for: type, visibility: .all) { completion in
            let progress = Progress(totalUnitCount: 1)
            let task = Task { @MainActor in
                let data = await load()
                progress.completedUnitCount = 1
                completion(data, data == nil ? CocoaError(.fileReadUnknown) : nil)
            }
            progress.cancellationHandler = { task.cancel() }
            return progress
        }
    }

    /// Slashes in a board's name ("Icon / Home") would be folders.
    static func fileName(for name: String) -> String {
        let cleaned = name.split(whereSeparator: { "/\\:".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " - ")
        return cleaned.isEmpty ? "Penpot" : cleaned
    }
}

extension View {
    /// Lets the board be dragged into another app; `renders` is nil without a connection to
    /// a server (nobody signed in).
    @ViewBuilder
    func draggableBoard(_ board: Board, renders: @escaping @MainActor () -> BoardRenders?) -> some View {
        onDrag { renders().map { BoardDrag.provider(for: board, using: $0) } ?? NSItemProvider() }
    }
}
