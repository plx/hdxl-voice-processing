// swift-tools-version: 6.4
// Copied to the root of the source archive. Only the three public products ship.
import PackageDescription

let package = Package(
    name: "HDXLVoiceProcessing",
    platforms: [.macOS("27.0"), .iOS("27.0"), .watchOS("27.0")],
    products: [
        .library(name: "HDXLVoiceProcessing", targets: ["HDXLVoiceProcessing"]),
        .library(name: "HDXLVoiceProcessingAudio", targets: ["HDXLVoiceProcessingAudio"]),
        .library(
            name: "HDXLVoiceProcessingVisualization", targets: ["HDXLVoiceProcessingVisualization"]),
    ],
    targets: [
        .target(name: "HDXLVoiceProcessing"),
        .target(name: "HDXLVoiceProcessingAudio", dependencies: ["HDXLVoiceProcessing"]),
        .target(name: "HDXLVoiceProcessingVisualization", dependencies: ["HDXLVoiceProcessing"]),
    ],
    swiftLanguageModes: [.v6]
)
