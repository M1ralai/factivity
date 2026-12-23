// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Akvaryum",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AquariumCore"),
        .target(name: "ProcessReader", dependencies: ["AquariumCore"]),
        .target(name: "Fishing", dependencies: ["AquariumCore", "ProcessReader"]),
        .executableTarget(name: "Akvaryum", dependencies: ["AquariumCore", "ProcessReader", "Fishing"]),
        .testTarget(name: "AquariumCoreTests", dependencies: ["AquariumCore"]),
        .testTarget(name: "ProcessReaderTests", dependencies: ["ProcessReader"]),
        .testTarget(name: "FishingTests", dependencies: ["Fishing"]),
    ],
    swiftLanguageModes: [.v5]
)
