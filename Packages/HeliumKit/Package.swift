// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HeliumKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "HeliumKit", targets: ["HeliumSong", "HeliumSound", "HeliumStage", "HeliumAgent", "HeliumTalk"]),
        // All that the helper needs, without the sound and the pictures.
        .library(name: "HeliumAgent", targets: ["HeliumAgent"]),
        .executable(name: "helium-lab", targets: ["HeliumLab"]),
    ],
    targets: [
        // The song: tracks, notes and the list of steps, and the names of the looks it can have. Knows nothing about sound or pictures.
        .target(name: "HeliumSong"),

        // The instruments and the mixer, in C++. Optimised in debug builds too, so sound never drops out while developing.
        .target(name: "HeliumDSP", cxxSettings: [.unsafeFlags(["-O2"])]),
        .target(name: "HeliumSound", dependencies: ["HeliumSong", "HeliumDSP"], resources: [.copy("Tones")]),

        // The 3D stage. `HeliumStageTypes` holds the structs that Swift and the shaders share.
        .target(name: "HeliumStageTypes"),
        .target(name: "HeliumStage", dependencies: ["HeliumSong", "HeliumStageTypes"], exclude: ["Shaders/Shared.h", "Shaders/Finish.h"], resources: [.process("Shaders")]),

        // The tools agents play with, and the way their calls reach the app.
        .target(name: "HeliumAgent", dependencies: ["HeliumSong"]),

        // Hearing the person, and handing what they say to an agent that Helium starts.
        .target(name: "HeliumTalk", dependencies: ["HeliumSong", "HeliumAgent"]),

        // Draws frames and renders sound to files, for looking and listening without the app.
        .executableTarget(name: "HeliumLab", dependencies: ["HeliumSong", "HeliumSound", "HeliumStage", "HeliumTalk"]),

        .testTarget(name: "HeliumSongTests", dependencies: ["HeliumSong"]),
        .testTarget(name: "HeliumSoundTests", dependencies: ["HeliumSound", "HeliumDSP"], resources: [.copy("Files")]),
        .testTarget(name: "HeliumStageTests", dependencies: ["HeliumStage"]),
        .testTarget(name: "HeliumAgentTests", dependencies: ["HeliumAgent", "HeliumSound"]),
        .testTarget(name: "HeliumTalkTests", dependencies: ["HeliumTalk"]),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx20
)
