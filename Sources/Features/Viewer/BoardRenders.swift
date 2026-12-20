import UIKit

/// Fetches a board's pictures for the native board views: Penpot's own thumbnail, a
/// preview, and the vector PDF. PDFs are rendered on the device (``LocalBoardRenderer``);
/// the exporter (``BoardPreviewRenderer``'s queue) is only the fallback when that fails.
struct BoardRenders: Sendable {
    let client: PenpotClient
    let fileID: String
    /// The file's `revn`, keying the renders.
    let revision: Int?
    /// Only the exporter's progress topic, not auth-checked (see `exportBoard`).
    let profileID: String
    /// For text in the team's own fonts (`get-font-variants`).
    var teamID: String? = nil
    /// Boards that changed live (``LiveFile``), with the revision they changed at: only
    /// those are drawn again, the rest keep the renders of ``revision``.
    var boardRevisions: [String: Int] = [:]
    /// The revision the page last changed at live: its islands are drawn at that one.
    var pageRevision: Int? = nil
    /// A version of the file (``FileVersion``): its boards are drawn from its pages, cached
    /// apart from the file's own, never by the exporter (which draws the file as it is).
    var version: FileVersion? = nil

    /// The name the renders are cached under: a version's apart from the file's.
    var cacheFileID: String { version.map { "\(fileID)@\($0.id)" } ?? fileID }

    /// The revision a board, an island or a board's prototype layer is drawn at.
    func revision(for id: String) -> Int {
        // A version never changes.
        if version != nil { return 0 }
        if id.hasPrefix(PenpotSVG.islandPrefix) { return pageRevision ?? revision ?? 0 }
        let boardID = PenpotSVG.Page.layer(id)?.board ?? id
        return boardRevisions[boardID] ?? revision ?? 0
    }

    func key(for board: Board, kind: BoardPreviewRenderer.Kind) -> BoardPreviewRenderer.Key {
        .init(server: client.baseURL.absoluteString, fileID: cacheFileID, boardID: board.id,
              revision: revision(for: board.id), kind: kind)
    }

    /// Penpot's thumbnail when the board has one, else a preview drawn from its PDF.
    func picture(of board: Board, mediaID: String?) async -> UIImage? {
        if let mediaID,
           let image = await RemoteImageLoader.shared.image(mediaID: mediaID, baseURL: client.baseURL) {
            return image
        }
        return await preview(of: board)
    }

    /// A ``BoardPreviewRenderer/targetPixels`` bitmap of the board, drawn from its PDF and
    /// cached; the exporter's PNG if there is no PDF.
    func preview(of board: Board) async -> UIImage? {
        let renderer = BoardPreviewRenderer.shared
        let key = key(for: board, kind: .preview)
        if let cached = await renderer.cachedImage(for: key) { return cached }
        if let document = await vector(of: board, exporterFallback: false),
           let image = await Self.rasterize(document) {
            if let png = image.pngData() { await renderer.store(png, for: key) }
            return image
        }
        // The exporter needs a session: a share link's boards are drawn on the device only.
        // It draws the file as it is, never a version.
        guard client.shared == nil, version == nil else { return nil }
        let (client, fileID, profileID) = (client, fileID, profileID)
        let scale = BoardPreviewRenderer.scale(width: board.selrect.width, height: board.selrect.height)
        return await renderer.image(for: key) {
            try await client.renderBoardPreview(fileID: fileID, pageID: board.pageID,
                                                boardID: board.id, boardName: board.name,
                                                profileID: profileID, scale: scale)
        }
    }

    /// The board as a vector PDF: rendered on the device, else by the exporter.
    func vector(of board: Board, exporterFallback: Bool = true) async -> CGPDFDocument? {
        if let data = try? await LocalBoardRenderer.shared.pdf(of: board, using: self),
           let document = Self.document(data) {
            return document
        }
        // A caller that went away doesn't want the exporter's version either.
        guard exporterFallback, client.shared == nil, version == nil, !Task.isCancelled else { return nil }
        let (client, fileID, profileID) = (client, fileID, profileID)
        let data = await BoardPreviewRenderer.shared.pdf(for: key(for: board, kind: .vector)) {
            try await client.exportBoard(fileID: fileID, pageID: board.pageID, boardID: board.id,
                                         boardName: board.name, profileID: profileID,
                                         format: .pdf, scale: 1).data
        }
        return data.flatMap(Self.document)
    }

    /// The boards as one PDF, a page each, drawn on the device: what the exporter's
    /// "Export boards as PDF" makes, for where the exporter can't (none on a self-hosted
    /// server, a server before 2.19, a timeout). Nil when a board can't be drawn: a PDF
    /// missing pages would pass for the whole selection.
    func document(of boards: [Board]) async -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for board in boards {
            guard !Task.isCancelled, let document = await vector(of: board, exporterFallback: false),
                  Self.append(document, to: context) else {
                context.closePDF()
                return nil
            }
        }
        context.closePDF()
        return data as Data
    }

    /// PDFs one after the other in one document, every page on its own box.
    static func joined(_ pdfs: [Data]) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for pdf in pdfs {
            guard let document = Self.document(pdf), append(document, to: context) else {
                context.closePDF()
                return nil
            }
        }
        context.closePDF()
        return data as Data
    }

    /// Draws every page of `document` into a PDF context, each on its own box.
    static func append(_ document: CGPDFDocument, to context: CGContext) -> Bool {
        guard document.numberOfPages > 0 else { return false }
        for index in 1...document.numberOfPages {
            guard let page = document.page(at: index) else { return false }
            var box = page.getBoxRect(.mediaBox)
            context.beginPage(mediaBox: &box)
            context.drawPDFPage(page)
            context.endPage()
        }
        return true
    }

    private static func document(_ data: Data) -> CGPDFDocument? {
        CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)
    }

    /// A document drawn on the device (an asset's sample) as a cached bitmap whose long
    /// side is `pixels`; `id` names it in the cache, beside the file's boards.
    func picture(of drawing: @autoclosure () -> PenpotSVG.Drawing, id: String, name: String,
                 pixels: Double = BoardPreviewRenderer.targetPixels) async -> UIImage? {
        let renderer = BoardPreviewRenderer.shared
        let key = BoardPreviewRenderer.Key(server: client.baseURL.absoluteString, fileID: fileID, boardID: id,
                                           revision: revision ?? 0, kind: .preview)
        if let cached = await renderer.cachedImage(for: key) { return cached }
        var vectorKey = key
        vectorKey.kind = .vector
        guard let data = try? await LocalBoardRenderer.shared.pdf(of: drawing(), name: name, server: client.baseURL,
                                                                    key: vectorKey),
              let document = Self.document(data),
              let image = await Self.rasterize(document, pixels: pixels) else { return nil }
        if let png = image.pngData() { await renderer.store(png, for: key) }
        return image
    }

    /// A render as a PDF file.
    static func data(of document: CGPDFDocument) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        let isComplete = append(document, to: context)
        context.closePDF()
        return isComplete ? data as Data : nil
    }

    /// A render as a picture at twice its size, smaller where that gets too big.
    static func image(of document: CGPDFDocument) async -> UIImage? {
        let board = document.boardSize
        return await rasterize(document, pixels: max(board.width, board.height) * pictureScale(for: board))
    }

    /// 2x, as Penpot's own preset for a sharp picture, up to 40 megapixels.
    static func pictureScale(for size: CGSize) -> Double {
        guard size.width > 0, size.height > 0 else { return 1 }
        return min(2, (40_000_000 / (size.width * size.height)).squareRoot())
    }

    /// Draws a render (all its pages, ``CGPDFDocument/drawBoard(in:rect:)``) into a bitmap
    /// whose long side is `pixels`.
    private static func rasterize(_ document: CGPDFDocument,
                                  pixels: Double = BoardPreviewRenderer.targetPixels) async -> UIImage? {
        let board = document.boardSize
        guard board.width > 0, board.height > 0 else { return nil }
        let scale = pixels / max(board.width, board.height)
        let size = CGSize(width: (board.width * scale).rounded(), height: (board.height * scale).rounded())
        return await Task.detached(priority: .utility) {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                document.drawBoard(in: context.cgContext, rect: CGRect(origin: .zero, size: size))
            }
        }.value
    }
}
