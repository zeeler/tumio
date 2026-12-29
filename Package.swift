// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Tumio",
    platforms: [
        .macOS("15.0")
    ],
    targets: [
        .executableTarget(
            name: "Tumio",
            path: "Sources/Tumio"
        )
    ]
)
