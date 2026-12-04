// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SSHelf",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "SSHelf", targets: ["SSHelf"]),
        .library(name: "SSHConfigKit", targets: ["SSHConfigKit"]),
    ],
    targets: [
        .target(name: "SSHConfigKit"),
        .executableTarget(name: "SSHelf", dependencies: ["SSHConfigKit"]),
        .testTarget(name: "SSHConfigKitTests", dependencies: ["SSHConfigKit"]),
    ]
)
