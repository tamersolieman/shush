// swift-tools-version: 6.2
import PackageDescription

// Release 0 of the writing assistant: a separate go / no-go test app.
// Nothing here is part of the Shush app.
let package = Package(
    name: "ShushSpike",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "SpikeCore", path: "Sources/SpikeCore"),
        .executableTarget(name: "ShushSpike", dependencies: ["SpikeCore"], path: "Sources/ShushSpike"),
        .testTarget(name: "SpikeCoreTests", dependencies: ["SpikeCore"], path: "Tests/SpikeCoreTests"),
    ]
)
