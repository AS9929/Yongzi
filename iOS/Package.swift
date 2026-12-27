// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YongziCore",
    platforms: [.macOS(.v12), .iOS(.v15)],
    products: [.library(name: "YongziCore", targets: ["YongziCore"])],
    targets: [
        .target(name: "YongziCore"),
        .executableTarget(name: "yongzi-native", dependencies: ["YongziCore"]),
    ]
)
