// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnugRecon",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "snug-recon", targets: ["snug-recon"]),
        .library(name: "SnugMesh", targets: ["SnugMesh"]),
    ],
    targets: [
        .target(name: "SnugMesh"),
        .executableTarget(name: "snug-recon", dependencies: ["SnugMesh"]),
        .testTarget(name: "SnugMeshTests", dependencies: ["SnugMesh"]),
    ]
)
