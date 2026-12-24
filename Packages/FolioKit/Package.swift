// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
  name: "FolioKit",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "FolioCore", targets: ["FolioCore"])
  ],
  dependencies: [
    .package(path: "../ShadowKit"),
    .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
  ],
  targets: [
    .target(
      name: "FolioCore",
      dependencies: [
        .product(name: "ShadowCore", package: "ShadowKit"),
        .product(name: "ShadowStore", package: "ShadowKit"),
        .product(name: "ShadowSync", package: "ShadowKit"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "FolioCoreTests",
      dependencies: [
        "FolioCore",
        .product(name: "ShadowCore", package: "ShadowKit"),
        .product(name: "ShadowStore", package: "ShadowKit"),
        .product(name: "ShadowSync", package: "ShadowKit"),
        .product(name: "ShadowSyncRuntime", package: "ShadowKit"),
        .product(name: "GRDB", package: "GRDB.swift"),
        .product(name: "ShadowTestSupport", package: "ShadowKit"),
      ],
      swiftSettings: swiftSettings
    ),
  ]
)
