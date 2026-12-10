// swift-tools-version:6.0
import PackageDescription

// The SwiftPM build is the one for this Mac and for the download from the website (scripts/build-installer.sh).
// The Mac App Store build comes from HotkeyAI.xcodeproj, which doesn't use this file: it has no Sparkle, and the
// App Store updates it.
let package = Package(
    name: "HotkeyAI",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Updates of the downloaded app (Sources/HotkeyAI/Updater.swift). Pinned: a new version is a deliberate
        // change, checked like any other (the same version as Ambitype's).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "HotkeyAI",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/HotkeyAI",
            linkerSettings: [
                // Apple Intelligence (FoundationModels) exists only on macOS 26+.
                // Weak-link it so the app still launches on macOS 14/15.
                .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "FoundationModels"])
            ]
        ),
        .testTarget(
            name: "HotkeyAITests",
            dependencies: ["HotkeyAI"],
            path: "Tests/HotkeyAITests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
