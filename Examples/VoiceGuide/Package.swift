// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "VoiceGuide",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    dependencies: [.package(name: "HDXLVoiceProcessing", path: "../..")],
    targets: [
        .executableTarget(
            name: "VoiceGuide",
            dependencies: [
                .product(name: "HDXLVoiceProcessing", package: "HDXLVoiceProcessing"),
                .product(name: "HDXLVoiceProcessingAudio", package: "HDXLVoiceProcessing"),
                .product(name: "HDXLVoiceProcessingVisualization", package: "HDXLVoiceProcessing"),
            ])
    ],
    swiftLanguageModes: [.v6]
)
