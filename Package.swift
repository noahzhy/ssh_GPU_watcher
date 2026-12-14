// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "sshWatcher",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "sshWatcher", targets: ["sshWatcher"])
    ],
    targets: [
        .executableTarget(name: "sshWatcher", path: "Sources")
    ]
)
