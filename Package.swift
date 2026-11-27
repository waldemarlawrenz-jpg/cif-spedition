// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CIFSpedition",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CIFSpedition",
            path: "Sources/CIFSpedition"
        )
    ]
)
