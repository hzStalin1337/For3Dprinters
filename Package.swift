// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PrintPeek",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PrintPeek", targets: ["PrintPeek"])
    ],
    targets: [
        .executableTarget(
            name: "PrintPeek",
            path: "Sources/PrintPeek"
        ),
        .testTarget(
            name: "PrintPeekTests",
            dependencies: ["PrintPeek"]
        )
    ]
)
