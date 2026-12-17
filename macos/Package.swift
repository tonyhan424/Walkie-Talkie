// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalkieTalkie",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "WalkieTalkie", targets: ["WalkieTalkie"]),
        .library(name: "WalkieKit", targets: ["WalkieKit"]),
    ],
    targets: [
        // Everything except the entry point lives in WalkieKit, split into
        // Core / Services / UI / Config / App folders.
        .target(name: "WalkieKit", path: "Sources/WalkieKit"),
        .executableTarget(name: "WalkieTalkie", dependencies: ["WalkieKit"], path: "Sources/WalkieTalkie"),
        .testTarget(name: "WalkieKitTests", dependencies: ["WalkieKit"], path: "Tests/WalkieKitTests",
                    resources: [.copy("Fixtures")]),
    ]
)
