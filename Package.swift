// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Threads",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Threads", path: "Sources/Threads"),
        .testTarget(name: "ThreadsTests", dependencies: ["Threads"], path: "Tests"),
    ]
)
