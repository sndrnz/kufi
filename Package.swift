// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Kufi",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Kufi", targets: ["Kufi"]),
    ],
    targets: [
        // Pure logic: message format, ntfy event parsing, channel handling. No AppKit.
        .target(name: "KufiCore"),
        // The menu bar app itself.
        .executableTarget(name: "Kufi", dependencies: ["KufiCore"]),
        .testTarget(name: "KufiCoreTests", dependencies: ["KufiCore"]),
    ]
)
