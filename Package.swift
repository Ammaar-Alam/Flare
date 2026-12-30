// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Flare",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "Flare"),
        .testTarget(name: "FlareTests", dependencies: ["Flare"])
    ],
    swiftLanguageModes: [.v5]
)
