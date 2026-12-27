// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "YongziCore",
    platforms: [.macOS(.v12), .iOS(.v16)],
    products: [.library(name: "YongziCore", targets: ["YongziCore"])],
    targets: [
        .systemLibrary(name: "CArchive"),
        .target(name: "YongziCore", dependencies: ["CArchive"]),
        .executableTarget(name: "yongzi-native", dependencies: ["YongziCore"]),
    ]
)
