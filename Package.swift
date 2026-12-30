// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Threads",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/pfinette/textkit", exact: "2026.12.30")],
    targets: [
        .executableTarget(name: "Threads", dependencies: [.product(name: "TextKit", package: "textkit")], path: "Sources/Threads"),
        .testTarget(name: "ThreadsTests", dependencies: ["Threads"], path: "Tests"),
    ]
)
