import ProjectDescription
import ProjectDescriptionHelpers

let project = Project.app(
  name: "Reader",
  displayName: "Shadow Reader",
  platform: .phoneAndMac,
  category: .books,
  dependencies: [
    .product(.readerCore), .shared(.core), .shared(.networking), .shared(.keychain), .shared(.store), .shared(.sync), .shared(.syncS3), .shared(.syncRuntime), .shared(.reading),
    .shared(.designSystem), .shared(.appShell),
  ],
  testDependencies: [
    .product(.readerCore), .shared(.core), .shared(.networking), .shared(.store), .shared(.sync), .shared(.syncS3), .shared(.syncRuntime), .shared(.keychain),
    .shared(.reading), .shared(.testSupport), .shared(.appShell),
  ],
  includesUITests: true,
  macUITests: true,
  accentColor: true,
  infoPlist: [
    "UTImportedTypeDeclarations": [
      [
        "UTTypeIdentifier": "com.shadow.apps.novelforge.novel",
        "UTTypeDescription": "Novel Forge Package",
        "UTTypeConformsTo": ["public.zip-archive", "public.data"],
        "UTTypeTagSpecification": ["public.filename-extension": ["shadownovel"], "public.mime-type": "application/x-shadownovel"],
      ]
    ],
    "CFBundleDocumentTypes": [
      [
        "CFBundleTypeName": "Novel Forge Package",
        "CFBundleTypeRole": "Viewer",
        "LSHandlerRank": "Default",
        "LSItemContentTypes": ["com.shadow.apps.novelforge.novel"],
      ]
    ],
    "LSSupportsOpeningDocumentsInPlace": true,
    // The share sheet's Save Image stops an app that does not say why.
    "NSPhotoLibraryAddUsageDescription": "Shadow Reader saves a novel’s picture to your photos when you ask it to.",
  ],
  capabilities: [
    .iCloud(),
    .pushNotifications,
    .remoteNotificationBackgroundMode,
    .keychainSharing,
    .macSandbox,
  ]
)
