// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MacOSCaptureHost", platforms: [.macOS("27.0")],
    dependencies: [.package(name: "HDXLVoiceProcessing", path: "../..")],
    targets: [
        .executableTarget(
            name: "MacOSCaptureHost",
            dependencies: [
                .product(name: "HDXLVoiceProcessing", package: "HDXLVoiceProcessing"),
                .product(name: "HDXLVoiceProcessingAudio", package: "HDXLVoiceProcessing"),
            ]),
        .testTarget(
            name: "MacOSCaptureHostTests",
            dependencies: [
                "MacOSCaptureHost",
                .product(name: "HDXLVoiceProcessing", package: "HDXLVoiceProcessing"),
                .product(name: "HDXLVoiceProcessingAudio", package: "HDXLVoiceProcessing"),
            ]),
    ], swiftLanguageModes: [.v6])
