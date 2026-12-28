// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
  name: "NovelForgeKit",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "NovelForgeCore", targets: ["NovelForgeCore"]),
    .executable(name: "nf-eval", targets: ["NovelForgeEval"]),
  ],
  dependencies: [
    .package(url: "https://github.com/shadow-library/shadow-kit.git", exact: "0.2.4"),
    .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
  ],
  targets: [
    .target(
      name: "NovelForgeCore",
      dependencies: [
        .product(name: "ShadowCore", package: "shadow-kit"),
        .product(name: "ShadowStore", package: "shadow-kit"),
        .product(name: "ShadowText", package: "shadow-kit"),
        .product(name: "ShadowReading", package: "shadow-kit"),
        .product(name: "ShadowAI", package: "shadow-kit"),
        .product(name: "ShadowJobs", package: "shadow-kit"),
        .product(name: "ShadowSync", package: "shadow-kit"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: swiftSettings
    ),
    .executableTarget(
      name: "NovelForgeEval",
      dependencies: [
        "NovelForgeCore",
        .product(name: "ShadowCore", package: "shadow-kit"),
        .product(name: "ShadowStore", package: "shadow-kit"),
        .product(name: "ShadowAI", package: "shadow-kit"),
        .product(name: "ShadowJobs", package: "shadow-kit"),
        .product(name: "ShadowNetworking", package: "shadow-kit"),
      ],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "NovelForgeCoreTests",
      dependencies: [
        "NovelForgeCore",
        "NovelForgeEval",
        .product(name: "ShadowText", package: "shadow-kit"),
        .product(name: "ShadowReading", package: "shadow-kit"),
        .product(name: "ShadowTestSupport", package: "shadow-kit"),
      ],
      swiftSettings: swiftSettings
    ),
  ]
)
