// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SplatViewer",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SplatViewer",
            path: "Sources/SplatViewer",
            resources: [.process("Shaders.metal"), .process("Effects.metal"), .process("TexelSplat.metal"), .process("Deferred.metal"), .process("Triangles.metal"), .copy("Assets")]
        )
    ]
)
