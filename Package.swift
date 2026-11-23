// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SplatViewer",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SplatViewer",
            path: "Sources/SplatViewer",
            // The shader is compiled at runtime from source, so the project
            // builds with only the Command Line Tools (no Xcode `metal` tool).
            resources: [.copy("Shaders.metal")]
        )
    ]
)
