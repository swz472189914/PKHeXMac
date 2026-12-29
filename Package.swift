// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PKHeXMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PKHeXMac", targets: ["PKHeXMac"])],
    targets: [
        .executableTarget(name: "PKHeXMac"),
        .testTarget(name: "PKHeXMacTests", dependencies: ["PKHeXMac"])
    ],
    swiftLanguageModes: [.v5]
)
