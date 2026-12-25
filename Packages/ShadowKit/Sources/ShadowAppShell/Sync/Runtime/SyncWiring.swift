import Foundation
import OSLog
import ShadowCore
import ShadowNetworking
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowSyncS3

#if canImport(UIKit)
  import UIKit
#elseif canImport(SystemConfiguration)
  import SystemConfiguration
#endif

/// What `SyncRuntime` needs on this device: the location file, keychain stores, providers and account checks. iCloud is offered only when the build was
/// signed with it, and then attached on its own on first use unless the app lets its owner choose; a local folder and S3 work in every build, OneDrive and
/// Google Drive in one registered with them. Make one per process: `drives` holds each drive's one session.
nonisolated struct SyncWiring: Sendable {
  private static let logger = Logger(category: "sync")
  /// The folders a vault is kept in inside the app's own folder of a drive, the same in every app and version, so every device looks in the same places. A vault is in the first
  /// one unless it came back to a drive that still holds what it left there.
  static let driveFolders = (1...99).map { number in
    guard let name = VaultFolderName(number == 1 ? "Sync" : "Sync \(number)") else { preconditionFailure("the drive folder's name is valid") }
    return name
  }

  let identity: AppIdentity
  let paths: SyncPaths
  let stores: SyncSecureStores
  let cloudKit: CloudKitAccess?
  let attachesICloudOnFirstUse: Bool
  let drives: SyncDriveAccess
  let device: ReplicaDevice
  let folders: LocalFolderAccess
  let s3Transport: any HTTPTransport
  let awaitVaultConfirmation: @Sendable () async -> Void

  init(
    identity: AppIdentity, paths: SyncPaths, stores: SyncSecureStores, cloudKit: CloudKitAccess?, attachesICloudOnFirstUse: Bool = true,
    registrations: SyncProviderRegistrations = .none, device: ReplicaDevice, folders: LocalFolderAccess = LocalFolderAccess(),
    s3Transport: any HTTPTransport = URLSessionTransport(), driveTransport: any HTTPTransport = URLSessionTransport(),
    awaitVaultConfirmation: @escaping @Sendable () async -> Void = VaultSetup.awaitConfirmationDelay
  ) {
    self.identity = identity
    self.paths = paths
    self.stores = stores
    self.cloudKit = cloudKit
    self.attachesICloudOnFirstUse = attachesICloudOnFirstUse
    drives = SyncDriveAccess(registrations: registrations, stores: stores, directory: paths.directory, transport: driveTransport)
    self.device = device
    self.folders = folders
    self.s3Transport = s3Transport
    self.awaitVaultConfirmation = awaitVaultConfirmation
  }

  @MainActor
  static func live(
    identity: AppIdentity, attachesICloudOnFirstUse: Bool = true, capabilities: SyncCapabilities = .current, info: [String: Any] = Bundle.main.infoDictionary ?? [:],
    bundleIdentifier: String? = Bundle.main.bundleIdentifier
  ) throws(VaultOpenError) -> SyncWiring {
    let paths = try SyncPaths.live(bundleIdentifier: bundleIdentifier)
    return SyncWiring(
      identity: identity, paths: paths, stores: secureStores(app: identity.id, sharedAccessGroup: capabilities.sharedKeychainGroup),
      cloudKit: capabilities.cloudKit.map { CloudKitAccess.live(configuration: $0, paths: paths) }, attachesICloudOnFirstUse: attachesICloudOnFirstUse,
      registrations: registrations(in: info, identity: identity), device: thisDevice())
  }

  /// An id that is not one is a mistake in the build's settings: a Debug build stops on it, and any other goes without that drive.
  private static func registrations(in info: [String: Any], identity: AppIdentity) -> SyncProviderRegistrations {
    let (registrations, refused) = SyncProviderRegistrations.reading(info, oneDriveRedirect: identity.oneDriveCallback)
    for error in refused {
      logger.fault("A storage registration of this build cannot be used code=\(error.code, privacy: .public)")
      assertionFailure(error.errorDescription ?? error.code)
    }
    return registrations
  }

  private static func secureStores(app: String, sharedAccessGroup: String?) -> SyncSecureStores {
    #if DEBUG
      secureStores(app: app, sharedAccessGroup: sharedAccessGroup, in: UITestMode.current)
    #else
      .keychain(app: app, sharedAccessGroup: sharedAccessGroup)
    #endif
  }

  #if DEBUG
    static func secureStores(app: String, sharedAccessGroup: String?, in mode: UITestMode?) -> SyncSecureStores {
      mode?.syncSecureStores(app: app) ?? .keychain(app: app, sharedAccessGroup: sharedAccessGroup)
    }
  #endif

  func locationStore() throws(SyncLocationError) -> SyncLocationStore {
    try SyncLocationStore(url: paths.location, outside: [paths.vaultDirectory])
  }

  func environment() throws(SyncLocationError) -> SyncStartupEnvironment {
    let firstUnlock = FirstUnlockProbe(url: paths.firstUnlock)
    return SyncStartupEnvironment(
      locationStore: try locationStore(), stores: stores, automatic: attachesICloudOnFirstUse ? cloudKit.map { .iCloud($0.settings) } : nil,
      provider: { settings throws(StorageError) in try provider(for: settings) }, account: { settings in await account(for: settings) },
      hasUnlockedSinceBoot: { firstUnlock.hasUnlockedSinceBoot() }, awaitVaultConfirmation: awaitVaultConfirmation)
  }

  /// The store must have been opened with `SyncEngine.wallClock(preferring: trustedClock)`.
  func runtime(for synced: SyncedStore, trustedClock: TrustedClock) throws(SyncLocationError) -> SyncRuntime {
    let cloudKit = cloudKit
    var environment = try environment()
    environment.route = synced.route
    environment.routedStores = synced.routedBeside
    let isPrimary = synced.route == nil
    return SyncRuntime(
      environment: environment, store: synced.store, device: device, trustedClock: trustedClock, configuration: synced.configuration,
      wallClock: SyncEngine.wallClock(preferring: trustedClock), refresh: { if isPrimary { await cloudKit?.refresh() } })
  }

  func provider(for settings: SyncProviderSettings) throws(StorageError) -> any StorageProvider {
    switch settings {
    case .iCloud(let iCloud):
      guard let cloudKit else { throw .unavailable("This build of \(identity.displayName) cannot sync with iCloud.") }
      return try cloudKit.provider(for: iCloud)
    case .localFolder(let folder):
      let resolved = try folders.resolve(folder)
      if let refreshed = resolved.refreshed { saveRefreshedBookmark(refreshed, replacing: folder) }
      return try LocalFolderProvider(root: resolved.url)
    case .s3(let s3):
      return try s3Provider(s3)
    case .oneDrive, .googleDrive:
      return try drives.provider(for: settings)
    }
  }

  func account(for settings: SyncProviderSettings) async -> SyncAccountStatus {
    switch settings {
    case .iCloud: await cloudKit?.account() ?? .noAccount
    case .localFolder, .s3: .available(nil)
    case .oneDrive, .googleDrive: drives.account(for: settings)
    }
  }

  /// Where a drive new to the vault keeps it; nil for a drive this build is not registered with.
  func driveSettings(_ kind: SyncProviderKind) -> SyncProviderSettings? {
    drives.registrations.settings(for: kind, vaultFolder: Self.driveFolders[0])
  }

  /// Every place of the storage a vault can be in, in the order they are used: iCloud's zones, the folders of a drive, and otherwise the one the settings name.
  func places(in settings: SyncProviderSettings) -> [SyncProviderSettings] {
    switch settings.kind {
    case .iCloud: cloudKit?.places.map(SyncProviderSettings.iCloud) ?? [settings]
    case .localFolder, .s3: [settings]
    case .oneDrive, .googleDrive: Self.driveFolders.compactMap { drives.registrations.settings(for: settings.kind, vaultFolder: $0) }
    }
  }

  /// This build's way to the folder of a drive that another device moved the vault to; nil when it has none, being registered under another client id or not at all.
  func driveSettings(following target: SyncProviderSettings) -> SyncProviderSettings? {
    guard drives.registrations.refusal(of: target) == nil else { return nil }
    let folder: String
    switch target {
    case .oneDrive(let drive): folder = drive.vaultFolder
    case .googleDrive(let drive): folder = drive.vaultFolder
    case .iCloud, .localFolder, .s3: return nil
    }
    return VaultFolderName(folder).flatMap { drives.registrations.settings(for: target.kind, vaultFolder: $0) }
  }

  /// Who is signed in to a drive, for the screen only: never logged, saved or put in diagnostics. Nil too while the keychain cannot say.
  func signedInAccount(_ kind: SyncProviderKind) -> StorageAccount? {
    do throws(SyncCredentialError) {
      return try drives.signedInAccount(kind)
    } catch {
      return nil
    }
  }

  var attachedKind: SyncProviderKind? { attachedLocation?.kind }

  var attachedLocation: SyncLocation? {
    do throws(SyncLocationError) {
      guard case .attached(let location) = try locationStore().load() else { return nil }
      return location
    } catch {
      return nil
    }
  }

  /// Forgets every drive's account the vault no longer has a use for (`SyncDriveAccess.signOutUnused`); what failed is logged, and returned for a screen that promised it.
  @discardableResult
  func signOutUnusedDrives() async -> (any ShadowError)? {
    guard !drives.registrations.kinds.isEmpty else { return nil }
    do {
      try await drives.signOutUnused(locations: try locationStore())
      return nil
    } catch {
      let failure = error as? any ShadowError
      Self.logger.warning("An unused storage sign-in was not forgotten code=\(failure?.code ?? "unknown", privacy: .public)")
      return failure
    }
  }

  private func s3Provider(_ settings: SyncS3Settings) throws(StorageError) -> S3StorageProvider {
    let configuration: S3Configuration
    do {
      configuration = try settings.configuration()
    } catch {
      throw .unavailable(error.localizedDescription)
    }
    let credentials: S3Credentials?
    do {
      credentials = try stores.s3Credentials.load(for: settings)
    } catch {
      Self.logger.warning("S3 credentials unreadable code=\(error.code, privacy: .public)")
      throw .unavailable(error.localizedDescription)
    }
    guard let credentials else { throw .unauthenticated }
    return s3Provider(configuration, credentials: credentials)
  }

  func s3Provider(_ configuration: S3Configuration, credentials: S3Credentials) -> S3StorageProvider {
    S3StorageProvider(configuration: configuration, credentials: credentials, transport: s3Transport)
  }

  /// Only over the attached location that still names `folder`, and never while a move is recorded: a move compares the saved location with its target.
  private func saveRefreshedBookmark(_ refreshed: SyncLocalFolderSettings, replacing folder: SyncLocalFolderSettings) {
    do {
      let store = try locationStore()
      guard case .attached(let location) = try store.load(), location.settings == .localFolder(folder) else { return }
      guard try SyncMoveJournalStore(beside: store).load() == nil else { return }
      try store.save(SyncLocation(settings: .localFolder(refreshed), vault: location.vault, account: location.account))
      Self.logger.info("Renewed the sync folder's stale bookmark")
    } catch {
      Self.logger.warning("The sync folder's renewed bookmark was not saved code=\((error as? any ShadowError)?.code ?? "unknown", privacy: .public)")
    }
  }

  @MainActor
  private static func thisDevice() -> ReplicaDevice {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    #if canImport(UIKit)
      return ReplicaDevice(name: UIDevice.current.model, platform: UIDevice.current.systemName, appVersion: version)
    #else
      let name = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"
      return ReplicaDevice(name: name, platform: "macOS", appVersion: version)
    #endif
  }
}
