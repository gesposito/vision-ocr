// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "vision-ocr",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "vision-ocr", targets: ["vision-ocr"]),
        .library(name: "VisionOCR", targets: ["VisionOCR"]),
    ],
    targets: [
        .target(name: "VisionOCR"),
        .executableTarget(name: "vision-ocr", dependencies: ["VisionOCR"]),
        .testTarget(name: "VisionOCRTests", dependencies: ["VisionOCR"]),
    ]
)
