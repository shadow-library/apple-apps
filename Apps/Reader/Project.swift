import ProjectDescription
import ProjectDescriptionHelpers

let project = Project.app(
  name: "Reader",
  displayName: "Shadow Reader",
  platform: .phoneAndMac,
  category: .books,
  dependencies: [
    .product(.readerCore), .shared(.core), .shared(.store), .shared(.sync), .shared(.syncRuntime), .shared(.reading), .shared(.designSystem), .shared(.appShell),
  ],
  testDependencies: [
    .product(.readerCore), .shared(.core), .shared(.store), .shared(.sync), .shared(.syncRuntime), .shared(.keychain), .shared(.testSupport), .shared(.appShell),
  ],
  includesUITests: true,
  macUITests: true,
  accentColor: true,
  capabilities: [
    .iCloud(),
    .pushNotifications,
    .remoteNotificationBackgroundMode,
    .keychainSharing,
    .macSandbox,
  ]
)
