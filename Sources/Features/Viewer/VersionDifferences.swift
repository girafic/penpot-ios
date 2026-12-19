import CoreGraphics
import Foundation

/// How a board in a version is compared with the board now (``VersionCompareView``).
enum VersionCompareMode: Hashable {
    /// The version left of a divider, the board now right of it.
    case divider
    /// The board now over the version, as transparent as the slider says.
    case overlay
    /// The board now faded, every pixel that changed marked.
    case differences
}

/// The differences between two renders of a board: both drawn at one scale from their
/// top-left corner over white, as the compare view lays them out; a pixel that differs
/// is marked in `$pink-400` (the color Inspect measures in), the rest is the board now,
/// faded to a light gray so the marks stand out.
enum VersionDifferences {
    /// Long side of the image in pixels; enough for a phone's width at 3×.
    static let maxPixels: CGFloat = 2400
    /// A channel must differ by more than this (of 255): two renders of one board differ
    /// a little along edges (anti-aliasing, image scaling).
    static let threshold = 40
    static let mark: (r: UInt8, g: UInt8, b: UInt8) = (0xFF, 0x6F, 0xE0)

    static func image(before: CGPDFDocument, beforeSize: CGSize,
                      after: CGPDFDocument, afterSize: CGSize) -> CGImage? {
        let units = CGSize(width: max(beforeSize.width, afterSize.width),
                           height: max(beforeSize.height, afterSize.height))
        guard units.width > 0, units.height > 0 else { return nil }
        let k = min(maxPixels / max(units.width, units.height), 3)
        let width = max(1, Int((units.width * k).rounded())), height = max(1, Int((units.height * k).rounded()))
        guard let old = pixels(before, size: CGSize(width: beforeSize.width * k, height: beforeSize.height * k),
                               width: width, height: height),
              let new = pixels(after, size: CGSize(width: afterSize.width * k, height: afterSize.height * k),
                               width: width, height: height) else { return nil }
        return makeImage(compare(old, new), width: width, height: height)
    }

    /// RGBA bytes of the two renders → RGBA bytes of the result.
    static func compare(_ old: [UInt8], _ new: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 255, count: new.count)
        var i = 0
        while i + 3 < new.count {
            let dr = abs(Int(old[i]) - Int(new[i]))
            let dg = abs(Int(old[i + 1]) - Int(new[i + 1]))
            let db = abs(Int(old[i + 2]) - Int(new[i + 2]))
            if max(dr, dg, db) > threshold {
                out[i] = mark.r
                out[i + 1] = mark.g
                out[i + 2] = mark.b
            } else {
                // Rec. 601 luma, faded towards white to a quarter of its depth.
                let luma = (299 * Int(new[i]) + 587 * Int(new[i + 1]) + 114 * Int(new[i + 2])) / 1000
                let faded = UInt8(255 - (255 - luma) / 4)
                out[i] = faded
                out[i + 1] = faded
                out[i + 2] = faded
            }
            out[i + 3] = 255
            i += 4
        }
        return out
    }

    private static func pixels(_ document: CGPDFDocument, size: CGSize, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Top-down, as ``CGPDFDocument/drawBoard(in:rect:)`` expects.
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)
            document.drawBoard(in: ctx, rect: CGRect(origin: .zero, size: size))
            return true
        }
        return drawn ? bytes : nil
    }

    private static func makeImage(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
