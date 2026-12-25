// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpecPin",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SpecPin", targets: ["SpecPin"])
    ],
    targets: [
        .target(name: "SpecPin"),
        .testTarget(
            name: "SpecPinTests",
            dependencies: ["SpecPin"],
            resources: [.copy("Fixtures")]
        )
    ]
)
