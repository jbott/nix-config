// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ac-awake",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "ac-awake", targets: ["ACAwake"])],
    targets: [
        .target(name: "ACAwakeIPC"),
        .executableTarget(name: "ACAwake", dependencies: ["ACAwakeIPC"]),
        .testTarget(name: "ACAwakeTests", dependencies: ["ACAwake", "ACAwakeIPC"]),
    ]
)
