import Foundation

/// A recognised word. The box is normalised to 0...1 with the origin at the top-left of the page.
public struct Word: Codable, Equatable, Sendable {
    public let text: String
    public let conf: Float
    public let x, y, w, h: Double

    public init(text: String, conf: Float, x: Double, y: Double, w: Double, h: Double) {
        (self.text, self.conf, self.x, self.y, self.w, self.h) = (text, conf, x, y, w, h)
    }
}

/// A line of text as Vision groups it, with its words. Same coordinate system as ``Word``.
public struct Line: Codable, Equatable, Sendable {
    public let text: String
    public let conf: Float
    public let x, y, w, h: Double
    public let words: [Word]

    public init(text: String, conf: Float, x: Double, y: Double, w: Double, h: Double, words: [Word]) {
        (self.text, self.conf, self.x, self.y, self.w, self.h, self.words) = (text, conf, x, y, w, h, words)
    }
}

/// One rendered page: pixel size at the chosen resolution and the lines found on it,
/// sorted top-to-bottom, then left-to-right.
public struct Page: Codable, Equatable, Sendable {
    public let index, width, height: Int
    public let lines: [Line]
}

/// A box to inspect on a page (0-based page index, normalised coordinates).
/// `ocr: true` also re-reads the box enlarged.
public struct CellRequest: Codable, Equatable, Sendable {
    public let id: String
    public let page: Int
    public let x, y, w, h: Double
    public let ocr: Bool

    public init(id: String, page: Int, x: Double, y: Double, w: Double, h: Double, ocr: Bool) {
        (self.id, self.page, self.x, self.y, self.w, self.h, self.ocr) = (id, page, x, y, w, h, ocr)
    }
}

/// `ink` is the share of pixels darker than 50% grey inside the box (0...1). `words` holds
/// what the enlarged re-read found (empty unless requested), mapped back to page coordinates.
public struct CellResult: Codable, Equatable, Sendable {
    public let id: String
    public let ink: Double
    public let words: [Word]
}
