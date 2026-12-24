// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HeliumKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "HeliumKit", targets: ["HeliumSong", "HeliumSound", "HeliumStage"]),
        .executable(name: "helium-lab", targets: ["HeliumLab"]),
    ],
    targets: [
        // The song: tracks, notes and the list of steps. Knows nothing about sound or pictures.
        .target(name: "HeliumSong"),

        // The instruments and the mixer, in C++. Optimised in debug builds too, so sound never drops out while developing.
        .target(name: "HeliumDSP", cxxSettings: [.unsafeFlags(["-O2"])]),
        .target(name: "HeliumSound", dependencies: ["HeliumSong", "HeliumDSP"]),

        // The 3D stage. `HeliumStageTypes` holds the structs that Swift and the shaders share.
        .target(name: "HeliumStageTypes"),
        .target(name: "HeliumStage", dependencies: ["HeliumSong", "HeliumStageTypes"], resources: [.process("Shaders")]),

        // Draws frames and renders sound to files, for looking and listening without the app.
        .executableTarget(name: "HeliumLab", dependencies: ["HeliumSong", "HeliumSound", "HeliumStage"]),

        .testTarget(name: "HeliumSongTests", dependencies: ["HeliumSong"]),
        .testTarget(name: "HeliumSoundTests", dependencies: ["HeliumSound", "HeliumDSP"]),
        .testTarget(name: "HeliumStageTests", dependencies: ["HeliumStage"]),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx20
)
