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
    .package(path: "../ShadowKit"),
    .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
  ],
  targets: [
    .target(
      name: "ReaderCore",
      dependencies: [
        .product(name: "ShadowCore", package: "ShadowKit"),
        .product(name: "ShadowNetworking", package: "ShadowKit"),
        .product(name: "ShadowKeychain", package: "ShadowKit"),
        .product(name: "ShadowStore", package: "ShadowKit"),
        .product(name: "ShadowSync", package: "ShadowKit"),
        .product(name: "ShadowSyncS3", package: "ShadowKit"),
        .product(name: "ShadowReading", package: "ShadowKit"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "ReaderCoreTests",
      dependencies: [
        "ReaderCore",
        .product(name: "ShadowSyncS3", package: "ShadowKit"),
        .product(name: "ShadowTestSupport", package: "ShadowKit"),
      ],
      swiftSettings: swiftSettings
    ),
  ]
)
