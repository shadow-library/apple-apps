import ProjectDescription
import ProjectDescriptionHelpers

let project = Project.app(
  name: "Folio",
  displayName: "Shadow Folio",
  platform: .phoneAndMac,
  category: .productivity,
  dependencies: [
    .product(.folioCore), .shared(.core), .shared(.store), .shared(.sync), .shared(.syncRuntime), .shared(.designSystem), .shared(.appShell),
  ],
  testDependencies: [
    .product(.folioCore), .shared(.core), .shared(.store), .shared(.sync), .shared(.syncRuntime), .shared(.testSupport), .shared(.appShell),
  ],
  includesUITests: true,
  macUITests: true,
  accentColor: true,
  multipleWindows: true,
  infoPlist: [
    "UTExportedTypeDeclarations": [
      [
        "UTTypeIdentifier": "com.shadow.apps.folio.database-item",
        "UTTypeDescription": "Shadow Folio View or Property",
        "UTTypeConformsTo": ["public.data"],
      ],
      [
        "UTTypeIdentifier": "com.shadow.apps.folio.backup",
        "UTTypeDescription": "Shadow Folio Backup",
        "UTTypeConformsTo": ["public.zip-archive", "public.data"],
        "UTTypeTagSpecification": ["public.filename-extension": ["foliobackup"], "public.mime-type": "application/x-foliobackup"],
      ],
      [
        "UTTypeIdentifier": "com.shadow.apps.folio.pages",
        "UTTypeDescription": "Shadow Folio Pages",
        "UTTypeConformsTo": ["public.zip-archive", "public.data"],
        "UTTypeTagSpecification": ["public.filename-extension": ["foliopages"], "public.mime-type": "application/x-foliopages"],
      ],
      [
        "UTTypeIdentifier": "com.shadow.apps.folio.blocks",
        "UTTypeDescription": "Shadow Folio Blocks",
        "UTTypeConformsTo": ["public.data"],
      ],
      [
        "UTTypeIdentifier": "com.shadow.apps.folio.page",
        "UTTypeDescription": "Shadow Folio Page",
        "UTTypeConformsTo": ["public.data"],
      ],
      [
        "UTTypeIdentifier": "com.shadow.apps.folio.rows",
        "UTTypeDescription": "Shadow Folio Rows",
        "UTTypeConformsTo": ["public.data"],
      ],
      [
        "UTTypeIdentifier": "com.shadow.apps.folio.template-item",
        "UTTypeDescription": "Shadow Folio Template or Question",
        "UTTypeConformsTo": ["public.data"],
      ],
    ],
    "CFBundleDocumentTypes": [
      [
        "CFBundleTypeName": "Shadow Folio Backup",
        "CFBundleTypeRole": "Viewer",
        "LSHandlerRank": "Owner",
        "LSItemContentTypes": ["com.shadow.apps.folio.backup"],
      ],
      [
        "CFBundleTypeName": "Shadow Folio Pages",
        "CFBundleTypeRole": "Viewer",
        "LSHandlerRank": "Owner",
        "LSItemContentTypes": ["com.shadow.apps.folio.pages"],
      ],
    ],
    "LSSupportsOpeningDocumentsInPlace": true,
  ].merging(CloudClients.folio) { $1 },
  capabilities: [
    .iCloud(),
    .pushNotifications,
    .remoteNotificationBackgroundMode,
    .backgroundRefresh,
    .keychainSharing,
    .camera(usage: "Shadow Folio uses the camera to scan the QR code that another of your devices shows when it shares its workspace key."),
    .macSandbox,
    .macPrinting,
  ]
)
