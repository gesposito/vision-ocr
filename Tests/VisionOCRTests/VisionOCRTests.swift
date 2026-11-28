// Tests run on a synthetic PDF drawn at test time, so the repo ships no scanned documents.

import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import VisionOCR

/// Draws an A4 page with known content and returns the PDF's URL.
/// Positions are in PDF points with the origin at the bottom-left (595 x 842).
func makeFixture() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("vision-ocr-fixture-\(UUID().uuidString).pdf")
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    let ctx = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
    ctx.beginPDFPage(nil)

    func text(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attrs = [kCTFontAttributeName: font] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, s as CFString, attrs))
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
    }
    text("INVOICE 2026-0042", x: 60, y: 760, size: 28)
    text("Total due 1.255,00", x: 60, y: 700, size: 22)
    text("2026", x: 300, y: 600, size: 14)

    ctx.setLineWidth(2)
    ctx.setStrokeColor(gray: 0, alpha: 1)
    // A ticked box at (60, 500) and an empty one at (120, 500), both 20 x 20 pt.
    ctx.stroke(CGRect(x: 60, y: 500, width: 20, height: 20))
    ctx.move(to: CGPoint(x: 62, y: 502)); ctx.addLine(to: CGPoint(x: 78, y: 518))
    ctx.move(to: CGPoint(x: 62, y: 518)); ctx.addLine(to: CGPoint(x: 78, y: 502))
    ctx.strokePath()
    ctx.stroke(CGRect(x: 120, y: 500, width: 20, height: 20))

    ctx.endPDFPage()
    ctx.closePDF()
    return url
}

/// Normalised top-left coordinates of a PDF-point rectangle on the fixture page.
func norm(x: Double, y: Double, w: Double, h: Double) -> (x: Double, y: Double, w: Double, h: Double) {
    (x / 595, 1 - (y + h) / 842, w / 595, h / 842)
}

@Test func recognisesTextWithPositions() throws {
    let url = try makeFixture()
    defer { try? FileManager.default.removeItem(at: url) }
    let pages = try VisionOCR(options: Options(languages: ["en-US"])).pages(of: url)

    #expect(pages.count == 1)
    #expect(pages[0].width == 2479 || pages[0].width == 2480)  // 595 pt at 300 dpi
    let total = try #require(pages[0].lines.first { $0.text.contains("1.255,00") })
    // Drawn at x = 60 pt (0.10), baseline 700 pt: the box top sits around y = 0.15.
    #expect(abs(total.x - 60.0 / 595) < 0.02)
    #expect(total.y > 0.13 && total.y < 0.18)
    #expect(total.words.map(\.text).contains("1.255,00"))
    // Language correction stays off by default, so the code survives verbatim.
    #expect(pages[0].lines.contains { $0.text.contains("2026-0042") })
    // Lines are sorted top to bottom.
    #expect(pages[0].lines.map(\.y) == pages[0].lines.map(\.y).sorted())
}

@Test func measuresInkAndRereadsCells() throws {
    let url = try makeFixture()
    defer { try? FileManager.default.removeItem(at: url) }
    let ticked = norm(x: 63, y: 503, w: 14, h: 14)  // inside the border, so only the X counts
    let empty = norm(x: 123, y: 503, w: 14, h: 14)
    let year = norm(x: 296, y: 594, w: 42, h: 22)
    let results = try VisionOCR().cells([
        CellRequest(id: "ticked", page: 0, x: ticked.x, y: ticked.y, w: ticked.w, h: ticked.h, ocr: false),
        CellRequest(id: "empty", page: 0, x: empty.x, y: empty.y, w: empty.w, h: empty.h, ocr: false),
        CellRequest(id: "year", page: 0, x: year.x, y: year.y, w: year.w, h: year.h, ocr: true),
    ], in: url)

    let byID = Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) })
    #expect(try #require(byID["ticked"]).ink > 0.05)
    #expect(try #require(byID["empty"]).ink < 0.01)
    let words = try #require(byID["year"]).words
    #expect(words.map(\.text) == ["2026"])
    // Re-read boxes come back in page coordinates, inside the requested cell.
    let w = try #require(words.first)
    #expect(w.x >= year.x - 0.005 && w.x + w.w <= year.x + year.w + 0.005)
}

@Test func reportsBadInput() throws {
    let url = try makeFixture()
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(throws: OCRError.pageOutOfRange(3, pageCount: 1)) {
        try VisionOCR().cells([CellRequest(id: "x", page: 3, x: 0, y: 0, w: 0.1, h: 0.1, ocr: false)], in: url)
    }
    #expect(throws: OCRError.cannotOpen("/nonexistent.pdf")) {
        try VisionOCR().pages(of: URL(fileURLWithPath: "/nonexistent.pdf"))
    }
}

@Test func listsSupportedLanguages() throws {
    let languages = try VisionOCR.supportedLanguages()
    #expect(languages.contains("en-US"))
}
