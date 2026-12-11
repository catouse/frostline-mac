// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Frostline",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "FrostlineCore", path: "Frostline",
                exclude: ["Application", "Rendering", "Resources", "Controls/SnowPanel.swift", "Controls/SnowControls.swift"],
                sources: ["Core", "Simulation", "Controls/SnowPreferences.swift"]),
        .testTarget(name: "FrostlineCoreTests", dependencies: ["FrostlineCore"], path: "Tests")
    ]
)
