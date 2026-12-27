// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "SourceRules",
  platforms: [.macOS(.v26)],
  dependencies: [.package(url: "https://github.com/shadow-library/shadow-kit.git", exact: "0.1.0")],
  targets: [
    .testTarget(name: "SourceRulesTests", dependencies: [.product(name: "ShadowSourceRules", package: "shadow-kit")])
  ]
)
