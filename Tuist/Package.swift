// swift-tools-version: 6.2

import PackageDescription

#if TUIST
  import ProjectDescription
  import ProjectDescriptionHelpers

  let libraryTargets = [
    "ShadowCore", "ShadowNetworking", "ShadowKeychain", "ShadowStore", "ShadowSync", "ShadowSyncS3", "ShadowSyncOneDrive", "ShadowSyncGoogleDrive", "ShadowSyncCloudKit",
    "ShadowSyncRuntime", "ShadowText", "ShadowAI", "ShadowJobs", "ShadowReading",
    "ShadowDesignSystem", "ShadowAppShell", "ShadowTestSupport", "ShadowUITesting", "NovelForgeCore", "AccrueCore", "ReaderCore", "FolioCore",
  ]

  let targetSettings: [String: SettingsDictionary] = ["NovelForgeCore": .novelForgeCore, "ShadowUITesting": .uiTesting]

  let packageSettings = PackageSettings(
    productTypes: [:],
    baseSettings: .shadowPackages,
    targetSettings: Dictionary(
      uniqueKeysWithValues: libraryTargets.map { target in
        let bundleId: SettingsDictionary = ["PRODUCT_BUNDLE_IDENTIFIER": .string("com.shadow.library.\(target.lowercased())")]
        return (target, Settings.settings(base: bundleId.merging(targetSettings[target] ?? [:]) { $1 }))
      }
    )
  )
#endif

let package = Package(
  name: "ShadowLibraryDependencies",
  dependencies: [
    .package(url: "https://github.com/shadow-library/shadow-kit.git", exact: "0.1.0"),
    .package(path: "../Packages/NovelForgeKit"),
    .package(path: "../Packages/AccrueKit"),
    .package(path: "../Packages/ReaderKit"),
    .package(path: "../Packages/FolioKit"),
  ]
)
