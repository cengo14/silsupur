// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "SilSupur",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "SilSupur", path: "Sources/SilSupur", swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
