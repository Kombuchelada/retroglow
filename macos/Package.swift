// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Retroglow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "RetroglowApp", targets: ["RetroglowApp"]),
        .executable(name: "RetroglowPictures", targets: ["RetroglowPictures"]),
    ],
    targets: [
        // Everything but the views: what the engine says and is told, the engine as a
        // process, and the state the window shows.
        .target(name: "RetroglowKit"),
        // The window's contents.
        .target(name: "RetroglowUI", dependencies: ["RetroglowKit"]),
        .executableTarget(name: "RetroglowApp", dependencies: ["RetroglowKit", "RetroglowUI"]),
        // Draws the window's contents into pictures, for the documentation and the site.
        .executableTarget(name: "RetroglowPictures", dependencies: ["RetroglowKit", "RetroglowUI"]),
        .testTarget(name: "RetroglowKitTests", dependencies: ["RetroglowKit"]),
    ]
)
