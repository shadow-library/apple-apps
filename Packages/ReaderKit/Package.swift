// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
  name: "ReaderKit",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "ReaderCore", targets: ["ReaderCore"])
  ],
  dependencies: [
    .package(url: "https://github.com/shadow-library/shadow-kit.git", exact: "0.2.4"),
    .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
  ],
  targets: [
    .target(
      name: "ReaderCore",
      dependencies: [
        .product(name: "ShadowCore", package: "shadow-kit"),
        .product(name: "ShadowNetworking", package: "shadow-kit"),
        .product(name: "ShadowKeychain", package: "shadow-kit"),
        .product(name: "ShadowStore", package: "shadow-kit"),
        .product(name: "ShadowSync", package: "shadow-kit"),
        .product(name: "ShadowSyncS3", package: "shadow-kit"),
        .product(name: "ShadowReading", package: "shadow-kit"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "ReaderCoreTests",
      dependencies: [
        "ReaderCore",
        .product(name: "ShadowSyncS3", package: "shadow-kit"),
        .product(name: "ShadowTestSupport", package: "shadow-kit"),
      ],
      swiftSettings: swiftSettings
    ),
  ]
)
