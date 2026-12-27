# Privacy manifests

Every app that uses an API on Apple's required-reason list ships `Apps/<App>/Resources/PrivacyInfo.xcprivacy`. The app target's `Resources` buildable
folder copies it to the bundle root (`<App>.app/PrivacyInfo.xcprivacy` on iOS, `<App>.app/Contents/Resources/PrivacyInfo.xcprivacy` on the Mac).
Catalog declares only UserDefaults, for the appearance it remembers.

The five manifests (Novel Forge, Accrue, Reader, Folio, Catalog) set `NSPrivacyTracking` to false with no tracking domains and leave `NSPrivacyCollectedDataTypes` empty: the developer collects
nothing. Writing and model requests go only to the provider the owner configured, under the owner's key, and the vault syncs only to a location the
owner chose. Reader asks only the catalogs the owner added for their static files (`api.github.com` for one kept in a GitHub repository), with a generic user agent
and language, no device details and, for a private catalog, that catalog's own token or a signature made with its S3 keys; a catalog is the owner's choice of source, not a tracking
domain, so it adds none either. Folio reaches only the storage the owner syncs with, Microsoft and Google included, where the files are encrypted before they
leave the device; bookmarks are typed by the owner and fetch nothing. The App Privacy answers in App Store Connect are the owner's to give and must agree with
these files.

## What links into each app

ShadowKit, NovelForgeKit, AccrueKit, ReaderKit and FolioKit link statically into the app binary, so their API use is the app's and is declared in the app's manifest.
GRDB also links statically; its own `PrivacyInfo.xcprivacy` (declaring no API and no data) arrives in the app as `GRDB_GRDB.bundle`, and its sources
call no listed API. SQLite is the system `libsqlite3`, outside the app binary.

## Declared reasons

| Category | Reason | Apps | Why |
| --- | --- | --- | --- |
| UserDefaults | CA92.1 | Accrue, Catalog, Folio, Novel Forge, Reader | Device-local settings under `com.shadow.apps.<app>.*` and the shell's `.ai.*`/`.sync.*` keys, read and written by the app alone; no App Group suite |
| FileTimestamp | 3B52.1 | Accrue, Folio, Novel Forge, Reader | `LocalFolderProvider` reads entry kind and size (`lstat`) and the age of its own stale temporary files (`.modificationDate`) inside the folder the owner picked through `LocalFolderAccess`; Folio's `FileCollector` reads when a file that the owner picked for an import was made and last changed |
| FileTimestamp | C617.1 | Folio | `SafetyBackups` reads when a file that a stopped backup left in the app's own container was last written, to remove it once it is stale; `ImportFiles` does the same with files the system left in the app's own inbox, and `ImportFile` with what a stopped import left in the app's temporary directory |
| DiskSpace | E174.1 | Reader | `VolumeStorageSpace` reads `volumeAvailableCapacityForImportantUsage` of the volume holding catalog downloads, so an update that would not fit is not started and the owner is told why; the value never leaves the device |

No app uses a SystemBootTime or ActiveKeyboards API, and only Reader a DiskSpace one; elapsed time comes from `ContinuousClock` (Novel Forge's chat trace through
`SystemMonotonicTimeSource`). In the other three apps no listed FileTimestamp API touches files in the app container, so only Folio declares C617.1.

Looked at and not on Apple's list: `ContinuousClock` (Swift runtime), `attributesOfItem` read for `.size` and `.protectionKey` (`VaultBlobs`,
`VaultFiles`), `resourceValues` for `.fileSizeKey`, `.isExcludedFromBackupKey` and `.canonicalPathKey`, and `CKRecord.modificationDate` (a server
record's metadata, not a file's). The reason codes are the ones Xcode's own `.xcprivacy` schema allows (`DVTCorePlistStructDefs`) and Apple's
`NSPrivacyAccessedAPIType` reference describes.

## Evidence

`swift Scripts/check-privacy-manifests.swift --evidence` prints every call site with its line and the apps that link it. The files:

| Category | Files | Linked by |
| --- | --- | --- |
| DiskSpace | `Apps/Reader/Sources/App/DeviceServices.swift` | Reader |
| FileTimestamp | `Tuist/.build/checkouts/shadow-kit/Sources/ShadowSync/Storage/LocalFolderProvider.swift` | Accrue, Folio, Novel Forge, Reader |
| FileTimestamp | `Packages/FolioKit/Sources/FolioCore/Backup/SafetyBackups.swift`, `Packages/FolioKit/Sources/FolioCore/Import/Files/FileCollector.swift`, `Packages/FolioKit/Sources/FolioCore/Import/Files/ImportFile.swift`, `Apps/Folio/Sources/Transfer/Import/Reading/ImportFiles.swift` | Folio |
| UserDefaults | `Tuist/.build/checkouts/shadow-kit/Sources/ShadowAppShell/AI/AIServices.swift`, `Tuist/.build/checkouts/shadow-kit/Sources/ShadowAppShell/Sync/Keys/RecoveryPhraseRecord.swift` | Accrue, Folio, Novel Forge, Reader |
| UserDefaults | `Apps/Accrue/Sources/`: `AI/AccrueConsent.swift`, `Ask/AskView.swift`, `Data/AccrueDeviceDefaults.swift`, `Data/AccrueVaultDeletion.swift`, `Money/AccrueRates.swift`, `Money/ExpensesView.swift`, `Onboarding/AccrueWelcome.swift`, `Reminders/ReminderDeviceSetting.swift`, `Reminders/RemindersSettingsView.swift`, `Settings/SettingsView.swift`, `Shared/AccrueScreenContext.swift`, `UITest/AccrueUITestMode.swift` | Accrue |
| UserDefaults | `Apps/Catalog/Sources/CatalogModel.swift` | Catalog |
| UserDefaults | `Apps/Folio/Sources/`: `App/FolioRootView.swift`, `App/FolioServices.swift`, `App/FolioUITestMode.swift`, `Database/ViewMemory.swift`, `Library/Icons/RecentIcons.swift`, `Library/Sidebar/WorkspaceList.swift`, `Library/Tags/TagScreen.swift`, `Library/WorkspaceLibrary.swift`, `Onboarding/OnboardingAnswer.swift`, `Page/PagePlaces.swift`, `Search/RecentSearches.swift`, `Search/SearchScreen.swift`, `Settings/AppAppearance.swift`, `Settings/Deletion/WorkspaceDeletion.swift`, `Settings/FolioSettingsScene.swift`, `Settings/Pages/GeneralPage.swift`, `Templates/Logic/TemplateChoice.swift`, `Transfer/Backups/AutomaticBackups.swift`, `Transfer/Backups/RestoreSheet.swift`, `Transfer/Export/ExportChoices.swift`, `Transfer/Export/ExportModel.swift` | Folio |
| UserDefaults | `Apps/NovelForge/Sources/`: `Chapters/Finalize/FinalizeButton.swift`, `Shared/AIServices+NovelForge.swift`, `Worker/WorkerModel.swift`, `Worker/WorkerRecordAccess.swift` | Novel Forge |
| UserDefaults | `Apps/Reader/Sources/`: `App/LibraryLocationModel.swift`, `App/ReaderDevice.swift`, `App/ReaderServices.swift`, `Library/LibraryContext.swift`, `Reader/ReaderPreferences.swift`, `Search/RecentSearches.swift` | Reader |

## The guard

`mise run privacy:check` (also the last step of `mise run lint`, so CI runs it) reads each app's `dependencies:` in `Project.swift`, follows
`.shared`/`.product` modules through the packages' targets (`swift package dump-package`), scans the app's `Sources` and every linked module for the
listed APIs, skipping line and block comments, and fails when:

- an app uses a category its manifest does not declare, or uses one and has no manifest;
- a dependency names a module that no package under `Packages/` defines (only a product of a package outside `Packages/` counts as third-party);
- a manifest declares a category nothing linked uses;
- a manifest is not a property-list dictionary, lacks one of the four top-level keys, declares a category twice or without a reason, or gives a
  reason Apple does not define for that category.

It checks categories, not which reason applies; choosing the reason stays a reading of Apple's text against the call site. It reads source, so a
call it has no pattern for escapes it, and `getattrlist` counts as FileTimestamp only: a call that reads volume capacity also needs DiskSpace.
Modules from third-party packages are out of scope and must ship their own manifest.
