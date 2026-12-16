// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PhotoViewer",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "PhotoViewer", targets: ["PhotoViewer"])
    ],
    targets: [
        .executableTarget(
            name: "PhotoViewer",
            path: "Sources/PhotoViewer"
        )
    ],
    swiftLanguageVersions: [.v5]
)
