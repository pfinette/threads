// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Threads",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/pfinette/textkit", revision: "f95a804f5579ebb82042d86abdf20fe0506b484a")],
    targets: [
        .executableTarget(name: "Threads", dependencies: [.product(name: "TextKit", package: "textkit")], path: "Sources/Threads"),
        .testTarget(name: "ThreadsTests", dependencies: ["Threads"], path: "Tests"),
    ]
)
