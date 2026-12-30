// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Threads",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/pfinette/textkit", revision: "62bde992663789743b909109518edd43a981a9cb")],
    targets: [
        .executableTarget(name: "Threads", dependencies: [.product(name: "TextKit", package: "textkit")], path: "Sources/Threads"),
        .testTarget(name: "ThreadsTests", dependencies: ["Threads"], path: "Tests"),
    ]
)
