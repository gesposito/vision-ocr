# vision-ocr

Command-line OCR for PDFs on macOS, built on Apple's Vision framework. It prints JSON with the **position of every line and word**, so scripts can find fields on forms, invoices and statements by layout, not just read their text.

- **On-device.** Recognition runs locally through Vision. The tool makes no network requests, so documents never leave your Mac.
- **Positions, not just text.** Every word has a bounding box, normalised to the page.
- **Cells mode.** Full-page OCR tends to miss checkboxes and isolated single characters. `cells` measures the ink inside boxes you specify and re-reads them enlarged.
- **Raw output.** Vision's language correction is off by default, so codes, IDs and amounts come back as printed instead of being "corrected" into words.
- **No dependencies.** It uses only system frameworks (Vision, PDFKit, AppKit). There is no UI.

Similar tools: [macos-vision-ocr](https://github.com/bytefer/macos-vision-ocr) also wraps Vision for the command line. Use vision-ocr when you need word-level positions or the cells mode.

## Install

Requires macOS 13 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/gesposito/vision-ocr && cd vision-ocr
make install                        # release build to ~/.local/bin/vision-ocr
make install PREFIX=/opt/homebrew   # or anywhere else on your PATH
```

## Usage

```sh
vision-ocr pages scan.pdf                          # every page, automatic language detection
vision-ocr pages --languages it-IT,en-US scan.pdf  # pin languages (faster, more reproducible)
vision-ocr languages                               # what Vision supports on this Mac
```

| Option | |
| --- | --- |
| `--languages <list>` | Comma-separated recognition languages in priority order. Default: automatic detection. |
| `--dpi <n>` | Resolution pages are rendered at (default 300). |
| `--language-correction` | Let Vision correct words against its language model. Off by default. |

Exit status: `0` on success, `1` on errors (unreadable PDF, page out of range), `2` on usage errors.

### `pages`

```jsonc
[
  {
    "index": 0, "width": 2480, "height": 3508,   // rendered size in pixels
    "lines": [
      {
        "text": "Total due 1.255,00", "conf": 1,
        "x": 0.1, "y": 0.152, "w": 0.31, "h": 0.022,  // 0...1, origin top-left
        "words": [ { "text": "Total", "conf": 1, "x": 0.1, "y": 0.152, "w": 0.07, "h": 0.022 }, … ]
      }
    ]
  }
]
```

Lines are sorted top to bottom, then left to right. Words are split on whitespace and each gets its own box. Page indices are 0-based.

### `cells`

Pass a JSON array of boxes on stdin. Each box uses the same coordinates as `pages`:

```sh
echo '[{"id":"tick","page":0,"x":0.105,"y":0.371,"w":0.024,"h":0.017,"ocr":false},
       {"id":"qty", "page":0,"x":0.497,"y":0.268,"w":0.071,"h":0.026,"ocr":true}]' \
  | vision-ocr cells form.pdf
```

```jsonc
[
  { "id": "tick", "ink": 0.163, "words": [] },
  { "id": "qty",  "ink": 0.081, "words": [ { "text": "47", "conf": 1, "x": 0.51, … } ] }
]
```

- **`ink`** is the share of pixels darker than 50% grey inside the box. Draw the box just inside a checkbox's border, so only the mark is counted. On typical scans an X measures around 0.15 and an empty box under 0.04. Calibrate the threshold on your own documents.
- **`ocr: true`** crops the box, enlarges it 3× onto a white margin and recognises it again. The word boxes come back in page coordinates, so you can keep only what falls inside your field.
- **Single characters** are hard for any OCR engine. A reliable approach is to request the same field several times with slightly shifted boxes, then take the majority reading.

## As a Swift library

The package also exports a `VisionOCR` library:

```swift
.package(url: "https://github.com/gesposito/vision-ocr", from: "0.1.0")
```

```swift
import VisionOCR

let ocr = VisionOCR(options: Options(languages: ["en-US"]))
let pages = try ocr.pages(of: URL(fileURLWithPath: "scan.pdf"))
```

## Development

```sh
make test   # Swift Testing; draws a synthetic PDF, so no real documents are needed
```

The first run takes about a minute while Vision loads its models.

## License

MIT. See [LICENSE](LICENSE).

This project is not affiliated with or endorsed by Apple. "Vision" refers to the Apple framework it uses.
