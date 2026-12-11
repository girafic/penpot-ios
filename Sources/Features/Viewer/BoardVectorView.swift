import SwiftUI
import UIKit

/// A board's vector PDF (``BoardPreviewRenderer``, kind `.vector`), drawn through a
/// `CATiledLayer`. As the board detail zooms in (`scaleEffect`, up to 6×), Core Animation
/// asks for tiles at a finer level of detail, so text and shapes stay sharp where a bitmap
/// thumbnail blurs. Photos in the design stay the bitmaps they are.
struct BoardVectorView: UIViewRepresentable {
    let document: CGPDFDocument

    func makeUIView(context: Context) -> PageView {
        let view = PageView()
        view.pageLayer.document = document
        return view
    }

    /// A new render of the board (it changed live, ``LiveFile``) replaces the document.
    func updateUIView(_ view: PageView, context: Context) {
        guard view.pageLayer.document !== document else { return }
        view.pageLayer.document = document
        view.pageLayer.setNeedsDisplay()
    }

    final class PageView: UIView {
        override class var layerClass: AnyClass { PageLayer.self }
        var pageLayer: PageLayer { layer as! PageLayer }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isOpaque = false
            backgroundColor = .clear
            isUserInteractionEnabled = false   // the detail's gestures and pins sit above
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    }

    /// Draws its own tiles, on Core Animation's background threads; `document` is set
    /// before the first draw, and again when the board is drawn anew.
    final class PageLayer: CATiledLayer {
        var document: CGPDFDocument?

        override class func fadeDuration() -> CFTimeInterval { 0.1 }

        override init() {
            super.init()
            levelsOfDetail = 1
            levelsOfDetailBias = 3   // up to 8×, past the detail's 6× zoom
            tileSize = CGSize(width: 512, height: 512)
            needsDisplayOnBoundsChange = true
        }

        override init(layer: Any) {
            super.init(layer: layer)
            document = (layer as? PageLayer)?.document
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func draw(in ctx: CGContext) {
            // The board fills the bounds, whose aspect is the board's, as the exporter's
            // page is.
            document?.drawBoard(in: ctx, rect: bounds)
        }
    }
}

extension CGPDFDocument {
    /// The board a render draws: its pages one under the other. WebKit's `createPDF` cuts
    /// a rect taller than 14,400 pt (200 in, PDF's page limit) into pages of at most that
    /// height, never a wide one. Drawing only the first page stretched it over the whole
    /// board (1.38× on a 19,853 pt one: narrow letters, a tall map) and lost the rest.
    var boardSize: CGSize {
        var size = CGSize.zero
        for index in stride(from: 1, through: numberOfPages, by: 1) {
            guard let box = page(at: index)?.getBoxRect(.mediaBox) else { continue }
            size.width = max(size.width, box.width)
            size.height += box.height
        }
        return size
    }

    /// Draws the board into `rect` of a top-down (UIKit) context, each page in its band;
    /// a band outside the clip (a tile elsewhere) is skipped.
    func drawBoard(in ctx: CGContext, rect: CGRect) {
        let size = boardSize
        guard size.width > 0, size.height > 0, rect.width > 0, rect.height > 0 else { return }
        let scaleX = rect.width / size.width, scaleY = rect.height / size.height
        let visible = ctx.boundingBoxOfClipPath
        var top: CGFloat = 0
        for index in stride(from: 1, through: numberOfPages, by: 1) {
            guard let page = page(at: index) else { continue }
            let box = page.getBoxRect(.mediaBox)
            let band = CGRect(x: rect.minX, y: rect.minY + top * scaleY,
                              width: box.width * scaleX, height: box.height * scaleY)
            top += box.height
            guard visible.isNull || visible.intersects(band) else { continue }
            // PDF space is bottom-up.
            ctx.saveGState()
            ctx.clip(to: band)
            ctx.translateBy(x: band.minX, y: band.maxY)
            ctx.scaleBy(x: scaleX, y: -scaleY)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.drawPDFPage(page)
            ctx.restoreGState()
        }
    }
}
