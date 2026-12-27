// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
  name: "AccrueKit",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "AccrueCore", targets: ["AccrueCore"])
  ],
  dependencies: [
    .package(url: "https://github.com/shadow-library/shadow-kit.git", exact: "0.1.0"),
    .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
  ],
  targets: [
    .target(
      name: "AccrueCore",
      dependencies: [
        .product(name: "ShadowCore", package: "shadow-kit"),
        .product(name: "ShadowStore", package: "shadow-kit"),
        .product(name: "ShadowSync", package: "shadow-kit"),
        .product(name: "ShadowText", package: "shadow-kit"),
        .product(name: "ShadowAI", package: "shadow-kit"),
        .product(name: "ShadowJobs", package: "shadow-kit"),
        .product(name: "ShadowNetworking", package: "shadow-kit"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "AccrueCoreTests",
      dependencies: [
        "AccrueCore",
        .product(name: "ShadowTestSupport", package: "shadow-kit"),
      ],
      swiftSettings: swiftSettings
    ),
  ]
)
