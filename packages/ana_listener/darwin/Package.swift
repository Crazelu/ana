// swift-tools-version: 5.9
// Only for `swift test`: the app itself builds from ana_listener.podspec.
import PackageDescription

let package = Package(
    name: "Pipeline",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Pipeline", path: "Classes/Pipeline"),
        .testTarget(name: "PipelineTests", dependencies: ["Pipeline"], path: "Tests"),
    ]
)
