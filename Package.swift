// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Threads",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/pfinette/textkit", revision: "200d5dafad8b50a09871061a4092a19a279fd9bc")],
    targets: [
        .executableTarget(name: "Threads", dependencies: [.product(name: "TextKit", package: "textkit")], path: "Sources/Threads"),
        .testTarget(name: "ThreadsTests", dependencies: ["Threads"], path: "Tests"),
    ]
)
