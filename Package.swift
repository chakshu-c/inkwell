// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Inkwell",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Inkwell", targets: ["Inkwell"]),
        .library(name: "InkwellCore", targets: ["InkwellCore"]),
        .library(name: "InkwellUI", targets: ["InkwellUI"]),
    ],
    targets: [
        // The timer, the study log and the totals. No windows, so it can be tested quickly.
        .target(name: "InkwellCore"),
        // Everything you see: overlay, graph, settings, menu bar.
        .target(name: "InkwellUI", dependencies: ["InkwellCore"]),
        // Just starts the app.
        .executableTarget(name: "Inkwell", dependencies: ["InkwellUI"]),
        .testTarget(name: "InkwellCoreTests", dependencies: ["InkwellCore"]),
        .testTarget(name: "InkwellUITests", dependencies: ["InkwellUI"]),
    ]
)
