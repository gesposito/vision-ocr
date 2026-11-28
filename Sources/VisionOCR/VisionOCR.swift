// On-device OCR for PDFs with Apple's Vision framework. Nothing leaves the machine.

import AppKit
import Foundation
import PDFKit
import Vision

public struct Options: Sendable {
    /// Resolution pages are rendered at before recognition.
    public var dpi: Double = 300
    /// Recognition languages in priority order (e.g. ["it-IT", "en-US"]).
    /// Empty means Vision detects the language automatically.
    public var languages: [String] = []
    /// Vision's language correction rewrites tokens towards dictionary words, which damages
    /// codes, IDs and amounts, so it is off by default.
    public var languageCorrection = false

    public init(dpi: Double = 300, languages: [String] = [], languageCorrection: Bool = false) {
        (self.dpi, self.languages, self.languageCorrection) = (dpi, languages, languageCorrection)
    }
}

public enum OCRError: Error, CustomStringConvertible, Equatable {
    case cannotOpen(String)
    case pageOutOfRange(Int, pageCount: Int)
    case cannotRender(page: Int)
    case recognitionFailed(page: Int, String)

    public var description: String {
        switch self {
        case .cannotOpen(let path): "cannot open PDF: \(path)"
        case .pageOutOfRange(let p, let n): "page index \(p) out of range (the PDF has \(n) pages; indices are 0-based)"
        case .cannotRender(let p): "cannot render page index \(p)"
        case .recognitionFailed(let p, let why): "text recognition failed on page index \(p): \(why)"
        }
    }
}

public struct VisionOCR: Sendable {
    public var options: Options

    public init(options: Options = Options()) {
        self.options = options
    }

    /// Languages Vision can recognise on this system, for the accurate recognition level.
    public static func supportedLanguages() throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return try request.supportedRecognitionLanguages()
    }

    /// Recognises every page of the PDF at `url`.
    public func pages(of url: URL) throws -> [Page] {
        let doc = try open(url)
        return try (0..<doc.pageCount).map { i in
            let image = try render(doc, page: i)
            do {
                return Page(index: i, width: image.width, height: image.height, lines: try recognise(image))
            } catch {
                throw OCRError.recognitionFailed(page: i, "\(error)")
            }
        }
    }

    /// Measures ink in each requested box and, where asked, re-reads it enlarged.
    public func cells(_ requests: [CellRequest], in url: URL) throws -> [CellResult] {
        let doc = try open(url)
        var rendered: [Int: (image: CGImage, gray: [UInt8])] = [:]
        return try requests.map { req in
            if rendered[req.page] == nil {
                let image = try render(doc, page: req.page)
                rendered[req.page] = (image, grayscale(image))
            }
            let (image, gray) = rendered[req.page]!
            let w = image.width, h = image.height
            let x0 = max(0, Int(req.x * Double(w))), x1 = min(w, Int((req.x + req.w) * Double(w)))
            let y0 = max(0, Int(req.y * Double(h))), y1 = min(h, Int((req.y + req.h) * Double(h)))
            var dark = 0, total = 0
            if x1 > x0 && y1 > y0 {
                for y in y0..<y1 { for x in x0..<x1 { total += 1; if gray[y * w + x] < 128 { dark += 1 } } }
            }
            let ink = total > 0 ? Double(dark) / Double(total) : 0
            let words = req.ocr && total > 0 ? readCell(image, CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)) : []
            return CellResult(id: req.id, ink: ink, words: words)
        }
    }

    // MARK: - Internals

    private func open(_ url: URL) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url) else { throw OCRError.cannotOpen(url.path) }
        return doc
    }

    private func render(_ doc: PDFDocument, page index: Int) throws -> CGImage {
        guard index >= 0, index < doc.pageCount else { throw OCRError.pageOutOfRange(index, pageCount: doc.pageCount) }
        guard let page = doc.page(at: index) else { throw OCRError.cannotRender(page: index) }
        // thumbnail(of:for:) applies the page's /Rotate, so the image comes out upright.
        let dpi = CGFloat(options.dpi)
        let box = page.bounds(for: .mediaBox)
        let pts = page.rotation % 180 != 0 ? CGSize(width: box.height, height: box.width) : box.size
        let image = page.thumbnail(of: CGSize(width: pts.width * dpi / 72, height: pts.height * dpi / 72), for: .mediaBox)
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { throw OCRError.cannotRender(page: index) }
        return cg
    }

    /// 8-bit greyscale pixels; row 0 is the top of the page.
    private func grayscale(_ image: CGImage) -> [UInt8] {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 255, count: w * h)
        pixels.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return pixels
    }

    func recognise(_ image: CGImage) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        if options.languages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = options.languages
        }
        request.usesLanguageCorrection = options.languageCorrection
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])

        var lines: [Line] = []
        for obs in request.results ?? [] {
            guard let cand = obs.topCandidates(1).first else { continue }
            let text = cand.string
            var words: [Word] = []
            var idx = text.startIndex
            while idx < text.endIndex {
                while idx < text.endIndex, text[idx].isWhitespace { idx = text.index(after: idx) }
                guard idx < text.endIndex else { break }
                var end = idx
                while end < text.endIndex, !text[end].isWhitespace { end = text.index(after: end) }
                if let r = try? cand.boundingBox(for: idx..<end)?.boundingBox {
                    words.append(Word(text: String(text[idx..<end]), conf: cand.confidence,
                                      x: r.minX, y: 1 - r.maxY, w: r.width, h: r.height))
                }
                idx = end
            }
            let r = obs.boundingBox
            lines.append(Line(text: text, conf: cand.confidence, x: r.minX, y: 1 - r.maxY, w: r.width, h: r.height, words: words))
        }
        return lines.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// Re-reads one box of the page enlarged 3x onto a white margin (Vision often skips
    /// isolated characters at page scale). Word boxes are mapped back to page coordinates,
    /// so the caller can keep only what lies inside the field it cares about.
    private func readCell(_ image: CGImage, _ rect: CGRect) -> [Word] {
        guard let crop = image.cropping(to: rect) else { return [] }
        let scale: CGFloat = 3, margin: CGFloat = 40
        let bw = rect.width * scale + 2 * margin, bh = rect.height * scale + 2 * margin
        guard let ctx = CGContext(data: nil, width: Int(bw), height: Int(bh), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: bw, height: bh))
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: CGRect(x: margin, y: margin, width: rect.width * scale, height: rect.height * scale))
        guard let big = ctx.makeImage(), let lines = try? recognise(big) else { return [] }
        let pw = Double(image.width), ph = Double(image.height)
        return lines.flatMap(\.words).map { w in
            Word(text: w.text, conf: w.conf,
                 x: (Double(rect.minX) + (w.x * Double(bw) - Double(margin)) / Double(scale)) / pw,
                 y: (Double(rect.minY) + (w.y * Double(bh) - Double(margin)) / Double(scale)) / ph,
                 w: w.w * Double(bw) / Double(scale) / pw,
                 h: w.h * Double(bh) / Double(scale) / ph)
        }
    }
}
