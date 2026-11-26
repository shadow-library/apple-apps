// swift-tools-version: 6.2

import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
  name: "UITestReport",
  platforms: [.macOS(.v26)],
  products: [
    .executable(name: "uitest-report", targets: ["UITestReportTool"])
  ],
  targets: [
    .target(name: "UITestReportCore", swiftSettings: swiftSettings),
    .executableTarget(name: "UITestReportTool", dependencies: ["UITestReportCore"], swiftSettings: swiftSettings),
    .testTarget(name: "UITestReportCoreTests", dependencies: ["UITestReportCore"], resources: [.copy("Fixtures")], swiftSettings: swiftSettings),
  ]
)
