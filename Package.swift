// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClipShelf",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "ClipShelf")
    ],
    swiftLanguageModes: [.v5]
)
