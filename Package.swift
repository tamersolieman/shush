// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Shush",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Runs Cohere Transcribe as CoreML on the Neural Engine. Apple's
        // SpeechTranscriber remains the default and needs no dependency at all.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.15.6")
    ],
    targets: [
        // The C interface of TinyASR, which hears Arabic. `make tinyasr` builds the library.
        .systemLibrary(name: "CTinyASR", path: "Sources/CTinyASR"),
        // The dictionary is its own target so it can be tested directly, and because its
        // behaviour is a cross-platform contract: the Windows app reimplements this logic in
        // C#, and both sides run the same vectors in shared/dictionary-test-vectors.json.
        .target(
            name: "ShushDictionary",
            path: "Sources/ShushDictionary",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "Shush",
            dependencies: [
                "ShushDictionary",
                "CTinyASR",
                .product(name: "FluidAudio", package: "FluidAudio"),
            ],
            path: "Sources/Shush",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .unsafeFlags(["-L\(Context.packageDirectory)/.tinyasr/lib"])
            ]
        ),
        .testTarget(
            name: "ShushDictionaryTests",
            dependencies: ["ShushDictionary"],
            path: "Tests/ShushDictionaryTests",
            resources: [.copy("dictionary-test-vectors.json")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ShushSyncTests",
            dependencies: ["Shush"],
            path: "Tests/ShushSyncTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
