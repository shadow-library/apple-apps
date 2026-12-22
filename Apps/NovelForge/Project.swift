import ProjectDescription
import ProjectDescriptionHelpers

let project = Project.app(
  name: "NovelForge", displayName: "Novel Forge",
  platform: .phoneAndMac,
  category: .productivity,
  dependencies: [
    .product(.novelForgeCore), .shared(.store), .shared(.ai), .shared(.jobs), .shared(.keychain), .shared(.networking), .shared(.designSystem), .shared(.text), .shared(.sync),
    .shared(.syncRuntime), .shared(.syncCloudKit), .shared(.syncS3), .shared(.appShell), .shared(.reading),
  ],
  testDependencies: [
    .product(.novelForgeCore), .shared(.store), .shared(.keychain), .shared(.testSupport), .shared(.text), .shared(.sync), .shared(.syncRuntime), .shared(.syncCloudKit),
    .shared(.syncS3), .shared(.appShell), .shared(.reading),
  ],
  includesUITests: true,
  macUITests: true,
  accentColor: true,
  infoPlist: [
    "UTExportedTypeDeclarations": [
      [
        "UTTypeIdentifier": "com.shadow.apps.novelforge.novel",
        "UTTypeDescription": "Novel Forge Package",
        "UTTypeConformsTo": ["public.zip-archive", "public.data"],
        "UTTypeTagSpecification": ["public.filename-extension": ["shadownovel"], "public.mime-type": "application/x-shadownovel"],
      ],
      [
        "UTTypeIdentifier": "com.shadow.apps.novelforge.project",
        "UTTypeDescription": "Novel Forge Project",
        "UTTypeConformsTo": ["public.zip-archive", "public.data"],
        "UTTypeTagSpecification": ["public.filename-extension": ["novelforge"], "public.mime-type": "application/x-novelforge"],
      ],
    ]
  ],
  capabilities: [
    .iCloud(),
    .pushNotifications,
    .remoteNotificationBackgroundMode,
    .keychainSharing,
    .camera(usage: "Novel Forge uses the camera to scan the QR code that another of your devices shows when it shares its vault key."),
    .macSandbox,
    .continuedProcessing(context: "job"),
  ]
)
