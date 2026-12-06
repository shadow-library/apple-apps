// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
  name: "ShadowKit",
  defaultLocalization: "en",
  platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26), .tvOS(.v26), .visionOS(.v26)],
  products: [
    .library(name: "ShadowCore", targets: ["ShadowCore"]),
    .library(name: "ShadowNetworking", targets: ["ShadowNetworking"]),
    .library(name: "ShadowKeychain", targets: ["ShadowKeychain"]),
    .library(name: "ShadowStore", targets: ["ShadowStore"]),
    .library(name: "ShadowSync", targets: ["ShadowSync"]),
    .library(name: "ShadowSyncS3", targets: ["ShadowSyncS3"]),
    .library(name: "ShadowSyncOneDrive", targets: ["ShadowSyncOneDrive"]),
    .library(name: "ShadowSyncGoogleDrive", targets: ["ShadowSyncGoogleDrive"]),
    .library(name: "ShadowSyncCloudKit", targets: ["ShadowSyncCloudKit"]),
    .library(name: "ShadowSyncRuntime", targets: ["ShadowSyncRuntime"]),
    .library(name: "ShadowText", targets: ["ShadowText"]),
    .library(name: "ShadowAI", targets: ["ShadowAI"]),
    .library(name: "ShadowJobs", targets: ["ShadowJobs"]),
    .library(name: "ShadowReading", targets: ["ShadowReading"]),
    .library(name: "ShadowDesignSystem", targets: ["ShadowDesignSystem"]),
    .library(name: "ShadowAppShell", targets: ["ShadowAppShell"]),
    .library(name: "ShadowTestSupport", targets: ["ShadowTestSupport"]),
    .library(name: "ShadowUITesting", targets: ["ShadowUITesting"]),
  ],
  dependencies: [
    .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1")
  ],
  targets: [
    .target(name: "ShadowCore", swiftSettings: swiftSettings),
    .target(name: "ShadowNetworking", dependencies: ["ShadowCore"], swiftSettings: swiftSettings),
    .target(name: "ShadowKeychain", dependencies: ["ShadowCore"], swiftSettings: swiftSettings),
    .target(name: "ShadowStore", dependencies: ["ShadowCore", .product(name: "GRDB", package: "GRDB.swift")], swiftSettings: swiftSettings),
    .target(name: "ShadowSync", dependencies: ["ShadowCore", "ShadowStore", "ShadowKeychain", .product(name: "GRDB", package: "GRDB.swift")], swiftSettings: swiftSettings),
    .target(name: "ShadowSyncS3", dependencies: ["ShadowCore", "ShadowNetworking", "ShadowSync"], swiftSettings: swiftSettings),
    .target(name: "ShadowSyncOneDrive", dependencies: ["ShadowCore", "ShadowNetworking", "ShadowSync"], swiftSettings: swiftSettings),
    .target(name: "ShadowSyncGoogleDrive", dependencies: ["ShadowCore", "ShadowNetworking", "ShadowSync"], swiftSettings: swiftSettings),
    .target(name: "ShadowSyncCloudKit", dependencies: ["ShadowCore", "ShadowSync"], swiftSettings: swiftSettings),
    .target(
      name: "ShadowSyncRuntime",
      dependencies: [
        "ShadowCore", "ShadowKeychain", "ShadowNetworking", "ShadowStore", "ShadowSync", "ShadowSyncS3", "ShadowSyncOneDrive", "ShadowSyncGoogleDrive", "ShadowSyncCloudKit",
      ],
      swiftSettings: swiftSettings
    ),
    .target(name: "ShadowText", dependencies: ["ShadowCore"], swiftSettings: swiftSettings),
    .target(name: "ShadowAI", dependencies: ["ShadowCore", "ShadowNetworking", "ShadowStore"], swiftSettings: swiftSettings),
    .target(name: "ShadowJobs", dependencies: ["ShadowCore", "ShadowStore", .product(name: "GRDB", package: "GRDB.swift")], swiftSettings: swiftSettings),
    .target(name: "ShadowReading", dependencies: ["ShadowCore"], swiftSettings: swiftSettings),
    .target(name: "ShadowDesignSystem", swiftSettings: swiftSettings + [.defaultIsolation(MainActor.self)]),
    .target(
      name: "ShadowAppShell",
      dependencies: [
        "ShadowCore", "ShadowNetworking", "ShadowKeychain", "ShadowStore", "ShadowSync", "ShadowSyncS3", "ShadowSyncCloudKit", "ShadowSyncRuntime", "ShadowAI",
        "ShadowDesignSystem",
      ],
      resources: [.process("Resources")],
      swiftSettings: swiftSettings + [.defaultIsolation(MainActor.self)]
    ),
    .target(
      name: "ShadowTestSupport", dependencies: ["ShadowCore", "ShadowNetworking", "ShadowKeychain", "ShadowStore", "ShadowSync", "ShadowSyncCloudKit", "ShadowAI", "ShadowText"],
      swiftSettings: swiftSettings),
    .target(name: "ShadowUITesting", dependencies: ["ShadowCore"], swiftSettings: swiftSettings),

    .testTarget(name: "ShadowCoreTests", dependencies: ["ShadowCore", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowNetworkingTests", dependencies: ["ShadowNetworking", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowKeychainTests", dependencies: ["ShadowKeychain", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowStoreTests", dependencies: ["ShadowStore", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowSyncTests", dependencies: ["ShadowSync", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowSyncS3Tests", dependencies: ["ShadowSyncS3", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowSyncOneDriveTests", dependencies: ["ShadowSyncOneDrive", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowSyncGoogleDriveTests", dependencies: ["ShadowSyncGoogleDrive", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowSyncCloudKitTests", dependencies: ["ShadowSyncCloudKit", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowSyncRuntimeTests", dependencies: ["ShadowSyncRuntime", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowTextTests", dependencies: ["ShadowText", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowAITests", dependencies: ["ShadowAI", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowJobsTests", dependencies: ["ShadowJobs", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowReadingTests", dependencies: ["ShadowReading"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowDesignSystemTests", dependencies: ["ShadowDesignSystem"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowAppShellTests", dependencies: ["ShadowAppShell", "ShadowTestSupport"], swiftSettings: swiftSettings),
    .testTarget(name: "ShadowUITestingTests", dependencies: ["ShadowUITesting", "ShadowCore", "ShadowDesignSystem"], swiftSettings: swiftSettings),
  ]
)
