import Foundation
import ReaderCore
import ShadowAppShell
import ShadowNetworking

/// Where the app's services reach the world: the network for catalogs, the keychain for their credentials, the network and power state, notifications and
/// the volume's free space. A UI test replaces each with something in the process (`ReaderUITestMode.seams`).
struct ReaderSeams {
  var transport: any HTTPStreamingTransport
  var downloads: any DownloadTransport
  var credentials: any CatalogCredentialStore
  var conditions: any DeviceConditionsProvider
  var notifier: any UpdateNotifier
  var space: (any StorageSpace)?
  var coverDisk: CoverDiskCache?
  /// Daily update checks run on scene activation only where nothing but the owner drives the app.
  var schedulesUpdates: Bool
  var importer: (ReaderStores) -> any NovelImporting

  static func live() -> ReaderSeams {
    #if DEBUG
      if let mode = ReaderUITestMode.current { return mode.seams }
    #endif
    let isHosted = VaultDirectory.isHostedByTests
    return ReaderSeams(
      transport: CatalogClient.defaultTransport(), downloads: CatalogDownloader.defaultTransport(), credentials: KeychainCatalogCredentials(),
      conditions: NetworkConditions(), notifier: isHosted ? NoUpdateNotifier() : LocalUpdateNotifier(), space: VolumeStorageSpace(), coverDisk: .standard,
      schedulesUpdates: !isHosted, importer: { ReaderNovelImporter(stores: $0) })
  }
}
