// vision-ocr: on-device OCR for PDFs (Apple Vision) that prints JSON with word positions.

import Foundation
import VisionOCR

let version = "0.1.0"

let usage = """
    usage: vision-ocr <command> [options] [file.pdf]

    commands:
      pages <file.pdf>        Recognise every page; print lines and words with their positions.
      cells <file.pdf>        Read a JSON array of boxes from stdin; print the ink in each box and,
                              for boxes with "ocr": true, the words found when re-reading it enlarged.
      languages               List the recognition languages Vision supports on this Mac.

    options:
      --languages <list>      Comma-separated languages in priority order, e.g. it-IT,en-US.
                              Default: automatic detection.
      --dpi <n>               Resolution pages are rendered at (default 300).
      --language-correction   Let Vision correct words against its language model. Off by default:
                              it "fixes" codes, IDs and amounts into dictionary words.
      -h, --help              Show this help.
      --version               Show the version.

    Coordinates are normalised to 0...1 with the origin at the top-left; page indices are 0-based.
    Exit status: 0 on success, 1 on errors, 2 on usage errors.
    """

func exit(_ code: Int32, _ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func emit<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    FileHandle.standardOutput.write(try encoder.encode(value))
    FileHandle.standardOutput.write(Data("\n".utf8))
}

var options = Options()
var positionals: [String] = []
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    switch arg {
    case "-h", "--help":
        print(usage)
        exit(0)
    case "--version":
        print(version)
        exit(0)
    case "--languages":
        guard let list = args.popFirst() else { exit(2, "--languages needs a value\n\n\(usage)") }
        options.languages = list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    case "--dpi":
        guard let value = args.popFirst(), let dpi = Double(value), dpi >= 36, dpi <= 1200 else {
            exit(2, "--dpi needs a number between 36 and 1200")
        }
        options.dpi = dpi
    case "--language-correction":
        options.languageCorrection = true
    case _ where arg.hasPrefix("-"):
        exit(2, "unknown option: \(arg)\n\n\(usage)")
    default:
        positionals.append(arg)
    }
}

let ocr = VisionOCR(options: options)
do {
    switch (positionals.first, positionals.count) {
    case ("languages", 1):
        try emit(VisionOCR.supportedLanguages())
    case ("pages", 2):
        try emit(ocr.pages(of: URL(fileURLWithPath: positionals[1])))
    case ("cells", 2):
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let requests: [CellRequest]
        do {
            requests = try JSONDecoder().decode([CellRequest].self, from: input)
        } catch {
            exit(2, "cells: stdin must be a JSON array of {id, page, x, y, w, h, ocr}: \(error)")
        }
        try emit(ocr.cells(requests, in: URL(fileURLWithPath: positionals[1])))
    default:
        exit(2, usage)
    }
} catch {
    exit(1, "vision-ocr: \(error)")
}
