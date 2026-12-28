// swift-tools-version: 6.2

import PackageDescription

/// UI targets default to MainActor isolation; service targets stay nonisolated
/// and opt in explicitly so heavy work never lands on the main thread by accident.
let uiSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let serviceSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "WavetileTVKit",
    platforms: [.iOS("26.1"), .tvOS("26.1")],
    products: [
        .library(name: "WavetileTVKit", targets: ["Features"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jellyfin/jellyfin-sdk-swift.git", from: "3.4.0"),
        // The SDK's HTTP layer; JellyfinKit adds a request hook (`ServerIdentityCheck`).
        .package(url: "https://github.com/kean/Get", from: "2.1.6"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21"),
        .package(url: "https://github.com/kean/Nuke.git", from: "13.2.3"),
    ],
    targets: [
        .target(
            name: "JellyfinKit",
            dependencies: [
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
                .product(name: "Get", package: "Get"),
            ],
            swiftSettings: serviceSettings
        ),
        .target(
            name: "VideoLibrary",
            dependencies: ["JellyfinKit"],
            swiftSettings: serviceSettings
        ),
        .target(
            name: "VideoPlayback",
            dependencies: ["JellyfinKit", "VideoLibrary"],
            swiftSettings: serviceSettings
        ),
        .target(
            name: "VideoDownloads",
            dependencies: ["JellyfinKit", "VideoLibrary", "VideoPlayback", .product(name: "Get", package: "Get")],
            swiftSettings: serviceSettings
        ),
        .target(
            name: "DesignSystem",
            dependencies: [
                .product(name: "NukeUI", package: "Nuke"),
                .product(name: "Nuke", package: "Nuke"),
            ],
            resources: [.process("Resources")],
            swiftSettings: uiSettings
        ),
        .target(
            name: "Features",
            dependencies: ["JellyfinKit", "VideoLibrary", "VideoPlayback", "VideoDownloads", "DesignSystem", .product(name: "ZIPFoundation", package: "ZIPFoundation", condition: .when(platforms: [.iOS]))],
            swiftSettings: uiSettings
        ),
        .testTarget(
            name: "JellyfinKitTests",
            dependencies: ["JellyfinKit"],
            swiftSettings: serviceSettings
        ),
        .testTarget(
            name: "VideoLibraryTests",
            dependencies: ["VideoLibrary", "JellyfinKit"],
            swiftSettings: serviceSettings
        ),
        .testTarget(
            name: "VideoPlaybackTests",
            dependencies: ["VideoPlayback", "VideoLibrary", "JellyfinKit"],
            swiftSettings: serviceSettings
        ),
        .testTarget(
            name: "VideoDownloadsTests",
            dependencies: ["VideoDownloads", "VideoLibrary", "JellyfinKit"],
            swiftSettings: serviceSettings
        ),
        .testTarget(
            name: "FeaturesTests",
            dependencies: ["Features", "DesignSystem", "JellyfinKit"],
            swiftSettings: uiSettings
        ),
    ]
)
