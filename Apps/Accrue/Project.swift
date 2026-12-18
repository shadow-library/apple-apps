import ProjectDescription
import ProjectDescriptionHelpers

let project = Project.app(
  name: "Accrue",
  displayName: "Shadow Accrue",
  platform: .phoneAndMac,
  category: .finance,
  dependencies: [
    .product(.accrueCore), .shared(.core), .shared(.store), .shared(.ai), .shared(.jobs), .shared(.sync), .shared(.syncRuntime), .shared(.designSystem), .shared(.appShell),
  ],
  testDependencies: [
    .product(.accrueCore), .shared(.core), .shared(.store), .shared(.ai), .shared(.sync), .shared(.syncRuntime), .shared(.keychain), .shared(.testSupport),
    .shared(.appShell),
  ],
  includesUITests: true,
  macUITests: true,
  accentColor: true,
  capabilities: [
    .iCloud(),
    .pushNotifications,
    .remoteNotificationBackgroundMode,
    .keychainSharing,
    .camera(usage: "Shadow Accrue uses the camera to photograph receipts and to scan the QR code that another of your devices shows when it shares its vault key."),
    .macSandbox,
  ]
)
