import Foundation
import OSLog
import ShadowCore
import ShadowKeychain
import ShadowSync
import ShadowSyncCloudKit

/// Works out where the vault stands on this device and, once it can, hands out what `SyncEngine` needs. Calls run one at a time.
/// A saved location is never replaced here: a different account or a different vault at the location stops sync until the user decides, and an
/// automatic provider attaches on its own only on first use, never after sync was turned off.
struct SyncMoveContext: Sendable {
  let source: SyncAttachment
  let target: SyncLocation
  let targetProvider: any StorageProvider
  let locations: SyncLocationStore
}

public actor SyncStartup {
  private static let logger = Logger(category: "SyncStartup")
  private static let keychainProbe = "keychain-probe"

  private struct CachedProvider {
    let id: Int
    let settings: SyncProviderSettings
    /// Only for a kind the owner signs in to, whose provider keeps to the account it was made for.
    let account: SyncAccountBinding?
    let provider: any StorageProvider
  }

  private let environment: SyncStartupEnvironment
  private var attachedProvider: CachedProvider?
  private var discoveryProvider: CachedProvider?
  private var providerCount = 0
  private var cachedRing: KeyRing?
  private var cachedKeyServices = SyncKeyServices()
  private var missingKeys: [KeyID: Set<ReplicaID>] = [:]
  private var isKeychainWritable = false
  private var isBusy = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  public init(_ environment: SyncStartupEnvironment) {
    self.environment = environment
  }

  public func evaluate() async throws(SyncStartupError) -> SyncStartupResult {
    await acquire()
    defer { release() }
    guard await environment.hasUnlockedSinceBoot() else { return SyncStartupResult(phase: .deviceLocked) }
    let record: SyncLocationRecord
    do {
      record = try environment.locationStore.load()
    } catch {
      let failure = await locationFailure(error)
      guard failure != .deviceLocked else { return SyncStartupResult(phase: .deviceLocked) }
      throw failure
    }
    switch record {
    case .firstUse: return environment.route == nil ? try await attachAutomatically() : SyncStartupResult(phase: .detached)
    case .turnedOff(.disconnected): return SyncStartupResult(phase: .detached)
    case .turnedOff(.unreadable): return SyncStartupResult(phase: .settingsUnreadable)
    case .turnedOff(.newerFormat): return SyncStartupResult(phase: .appUpdateRequired)
    case .attached(let location):
      guard !isMoving() else { return SyncStartupResult(phase: .moveInProgress, location: location) }
      return try await evaluate(location, known: nil)
    }
  }

  /// The attached vault's attachment, whatever a move in progress says, and the location `settings` names for it with this device's account binding;
  /// nil names the attached location itself.
  /// `makesPlace` is for a move, which may put the vault in a zone its owner deleted.
  func moveContext(to requested: SyncProviderSettings?, makesPlace: Bool = false) async throws(SyncStartupError) -> SyncMoveContext {
    guard environment.route == nil else { throw .notAttached }
    await acquire()
    defer { release() }
    guard await environment.hasUnlockedSinceBoot() else { throw .deviceLocked }
    let record: SyncLocationRecord
    do {
      record = try environment.locationStore.load()
    } catch {
      throw await locationFailure(error)
    }
    guard case .attached(let location) = record else { throw .notAttached }
    let source = try await evaluate(location, known: nil)
    guard let attachment = source.attachment else { throw .unavailable(source.phase) }
    let settings = requested ?? location.settings
    let binding: SyncAccountBinding?
    switch await environment.account(settings) {
    case .available(nil) where settings.kind.distinguishesAccounts: throw .accountUnavailable
    case .available(let account): binding = account
    case .noAccount: throw .noStorageAccount
    case .temporarilyUnavailable: throw .accountUnavailable
    }
    let target = settings == location.settings ? location : SyncLocation(settings: settings, vault: location.vault, account: binding)
    let targetProvider = try provider(for: settings, account: binding).provider
    if target != location { try await reopenIfLost(targetProvider, makesPlace: makesPlace) }
    return SyncMoveContext(source: attachment, target: target, targetProvider: targetProvider, locations: environment.locationStore)
  }

  /// An unreadable journal counts as a move in progress: running the old engine under a half-moved replica is what the journal prevents.
  private func isMoving() -> Bool {
    do {
      return try SyncMoveJournalStore(beside: environment.locationStore).load() != nil
    } catch {
      return true
    }
  }

  /// After a move saved the new location: the attached provider and the key services that hold it belong to the old one, and missing keys were named there.
  func rebound() {
    attachedProvider = nil
    cachedKeyServices = SyncKeyServices()
    missingKeys = [:]
  }

  public func discover(_ settings: SyncProviderSettings) async throws(SyncStartupError) -> VaultDiscovery {
    await acquire()
    defer { release() }
    return try await survey(settings).discovery
  }

  /// Which of `places` to use, and what it holds, in the order a storage uses them; nil when none will do.
  ///
  /// What a vault left behind stays where it was, the copy of a move given up too, and only its owner deletes such a copy, so the places may have gaps: the look ends
  /// after `VaultPlace.gap` empty ones. A device new to the vault joins it where it is in use, else where its notice leads on, and a copy that nobody synced at only
  /// when there is nothing else. A move passes over what its own vault left and takes the first empty place, never one beside another vault.
  func look(in places: [SyncProviderSettings], for purpose: VaultPlace.Purpose) async throws(SyncStartupError) -> VaultPlace? {
    await acquire()
    defer { release() }
    var own: VaultID?
    if purpose == .moving, case .attached(let location)? = try? environment.locationStore.load() { own = location.vault }
    var empty: VaultPlace?
    var used: (place: VaultPlace, use: VaultPlace.Use)?
    var gap = 0
    for settings in places where gap < VaultPlace.gap {
      let (setup, discovery) = try await survey(settings)
      let place = VaultPlace(settings: settings, discovery: discovery)
      switch (purpose, discovery) {
      case (_, .empty):
        empty = empty ?? place
        gap += 1
        continue
      case (.moving, .unrecognized): break
      case (.moving, .found(let vault)) where vault == own: break
      case (.moving, _): return place
      case (.joining, _):
        let use: VaultPlace.Use
        do {
          use = try await setup.use(of: discovery)
        } catch {
          throw .setup(error)
        }
        if used.map({ use >= $0.use }) ?? true { used = (place, use) }
      }
      gap = 0
    }
    return used?.place ?? empty
  }

  private func survey(_ settings: SyncProviderSettings) async throws(SyncStartupError) -> (setup: VaultSetup, discovery: VaultDiscovery) {
    var account: SyncAccountBinding?
    if settings.kind.needsSignIn, case .available(let binding) = await environment.account(settings) { account = binding }
    let setup = try setup(for: settings, account: account)
    do {
      if let cloudKit = setup.provider as? CloudKitStorageProvider, try await cloudKit.lookAgain() != nil { return (setup, .empty) }
    } catch {
      throw .setup(.storage(error))
    }
    do {
      return (setup, try await setup.discover())
    } catch {
      throw .setup(error)
    }
  }

  /// A zone this device knows as lost is asked for again, since another device may have made it anew. `makesPlace`: the owner agreed to keep the vault here, so one
  /// that is still gone is made anew.
  private func reopenIfLost(_ provider: any StorageProvider, makesPlace: Bool) async throws(SyncStartupError) {
    do {
      guard let cloudKit = provider as? CloudKitStorageProvider, try await cloudKit.condition() != nil else { return }
      if try await cloudKit.lookAgain() != nil, makesPlace { try await cloudKit.recreateZone() }
    } catch {
      throw .storage(error)
    }
  }

  /// The explicit "Create a vault here" or "Join the vault found here"; it also turns sync back on after `detach()`.
  /// `preparing` runs once nothing but saving the location is left.
  public func attach(
    _ settings: SyncProviderSettings, choice: VaultChoice, preparing: @Sendable () async throws(SyncStartupError) -> Void = {}
  ) async throws(SyncStartupError) -> SyncStartupResult {
    guard environment.route == nil else { throw .notAttached }
    await acquire()
    defer { release() }
    guard await environment.hasUnlockedSinceBoot() else { throw .deviceLocked }
    let record: SyncLocationRecord
    do {
      record = try environment.locationStore.load()
    } catch {
      throw await locationFailure(error)
    }
    if case .attached = record { throw .alreadyAttached }
    let binding: SyncAccountBinding?
    switch await environment.account(settings) {
    case .available(nil) where settings.kind.distinguishesAccounts: throw .accountUnavailable
    case .available(let account): binding = account
    case .noAccount: throw .noStorageAccount
    case .temporarilyUnavailable: throw .accountUnavailable
    }
    try probeKeychain()
    let setup = try setup(for: settings, account: binding)
    if case .create = choice { try await reopenIfLost(setup.provider, makesPlace: true) }
    let vault: VaultID
    do {
      switch choice {
      case .create: vault = try await setup.create().vault
      case .join(let chosen): vault = try await setup.join(chosen)
      }
    } catch {
      throw Self.failure(of: error)
    }
    try await preparing()
    return try await bind(SyncLocation(settings: settings, vault: vault, account: binding))
  }

  /// False only when the keychain refuses this build (`errSecMissingEntitlement`), so nothing can be created or joined; a locked device answers true, since
  /// attaching reports that itself.
  public func keychainUsable() async -> Bool {
    await acquire()
    defer { release() }
    do throws(SyncStartupError) {
      try probeKeychain()
    } catch {
      return error != .keychainUnavailable
    }
    return true
  }

  /// Turns sync off: forgets the location and keeps the automatic provider from attaching again. The vault's files and keys stay where they are.
  /// A move begun from that location goes with it, since its journal would hold back sync wherever the database is attached next.
  public func detach() async throws(SyncStartupError) {
    guard environment.route == nil else { throw .notAttached }
    await acquire()
    defer { release() }
    do {
      try environment.locationStore.turnOff()
    } catch {
      throw await locationFailure(error)
    }
    do throws(SyncMoveError) {
      try SyncMoveJournalStore(beside: environment.locationStore).clear()
    } catch {
      Self.logger.warning("An unfinished move was not forgotten code=\(error.code, privacy: .public)")
    }
    cachedRing = nil
    cachedKeyServices = SyncKeyServices()
    missingKeys = [:]
    attachedProvider = nil
  }

  /// The provider of the saved location, made once and kept while the location stays attached, whatever else `discover(_:)` looks at.
  func attachedStorage() -> (id: Int, provider: any StorageProvider)? {
    attachedProvider.map { ($0.id, $0.provider) }
  }

  /// Takes `SyncDownloadOutcome.missingKeys` from the latest download of `vault`, which read them from unauthenticated headers; ignored unless
  /// `vault` is the one attached here.
  public func noteMissingKeys(_ keys: [KeyID: Set<ReplicaID>], vault: VaultID) async {
    await acquire()
    defer { release() }
    guard cachedRing?.vault == vault else { return }
    missingKeys = keys
  }

  private func attachAutomatically() async throws(SyncStartupError) -> SyncStartupResult {
    guard let settings = environment.automatic else { return SyncStartupResult(phase: .detached) }
    let binding: SyncAccountBinding?
    switch await environment.account(settings) {
    case .available(nil) where settings.kind.distinguishesAccounts: return SyncStartupResult(phase: .accountUnavailable)
    case .available(let account): binding = account
    case .noAccount: return SyncStartupResult(phase: .vault(.noStorageAccount))
    case .temporarilyUnavailable: return SyncStartupResult(phase: .accountUnavailable)
    }
    if let refused = try keychainRefusal() { return SyncStartupResult(phase: refused) }
    let setup = try setup(for: settings, account: binding)
    let vault: VaultID
    do {
      switch try await setup.discover() {
      case .found(let found): vault = found
      case .empty: vault = try await setup.create().vault
      case .newerFormat: return SyncStartupResult(phase: .appUpdateRequired)
      case .unrecognized: return SyncStartupResult(phase: .vaultUnrecognized)
      }
    } catch {
      guard let phase = Self.phase(for: error) else { throw .setup(error) }
      return SyncStartupResult(phase: phase)
    }
    return try await bind(SyncLocation(settings: settings, vault: vault, account: binding))
  }

  /// Saved only after the hint names the vault, so a crash before this point leaves a vault that the next evaluation finds and joins.
  private func bind(_ location: SyncLocation) async throws(SyncStartupError) -> SyncStartupResult {
    do {
      try environment.locationStore.save(location)
    } catch {
      throw await locationFailure(error)
    }
    Self.logger.info("Attached a sync location kind=\(location.kind.rawValue, privacy: .public) vault=\(location.vault.rawValue, privacy: .private)")
    return try await evaluate(location, known: .found(location.vault))
  }

  private func evaluate(_ location: SyncLocation, known: VaultDiscovery?) async throws(SyncStartupError) -> SyncStartupResult {
    switch await environment.account(location.settings) {
    case .noAccount, .temporarilyUnavailable:
      return SyncStartupResult(phase: .accountUnavailable, location: location)
    case .available(let binding):
      if location.account == nil, location.kind.distinguishesAccounts { return SyncStartupResult(phase: .accountUnavailable, location: location) }
      if let expected = location.account, binding != expected {
        return SyncStartupResult(phase: binding == nil ? .accountUnavailable : .accountChanged, location: location)
      }
    }
    if let refused = try keychainRefusal() { return SyncStartupResult(phase: refused, location: location) }
    let cached = try provider(for: location.settings, account: location.account)
    if attachedProvider?.id != cached.id {
      attachedProvider = cached
      if discoveryProvider?.id == cached.id { discoveryProvider = nil }
    }
    let setup = setup(with: cached.provider)
    let discovery: VaultDiscovery
    do {
      if let known { discovery = known } else { discovery = try await setup.discover() }
    } catch {
      guard let phase = Self.phase(for: error) else { throw .setup(error) }
      return SyncStartupResult(phase: phase, location: location)
    }
    switch discovery {
    case .empty: return SyncStartupResult(phase: .storageRemoved, location: location)
    case .newerFormat: return SyncStartupResult(phase: .appUpdateRequired, location: location)
    case .unrecognized: return SyncStartupResult(phase: .vaultUnrecognized, location: location)
    case .found(let found) where found != location.vault:
      return SyncStartupResult(phase: .vaultMismatch(expected: location.vault, found: found), location: location)
    case .found: break
    }
    let routed = environment.route.map { $0.location(of: location) } ?? location
    if let blocked = try checkMarker(of: routed.vault) { return SyncStartupResult(phase: blocked, location: location) }
    let ring = ring(for: location.vault)
    do {
      try ring.refresh()
    } catch {
      switch error {
      case .deviceLocked: return SyncStartupResult(phase: .deviceLocked, location: location)
      case .keychainUnavailable: return SyncStartupResult(phase: .keychainUnavailable, location: location)
      case .store, .conflictingKey: throw .keyRing(error)
      }
    }
    let observation = VaultObservation(storage: .available, vault: location.vault, heldKeys: Set(ring.keyIDs), namedKeys: missingKeys)
    let provider = environment.route.map { RoutedStorageProvider(base: setup.provider, route: $0) as any StorageProvider } ?? setup.provider
    let attachment = SyncAttachment(
      location: routed, provider: provider, providerID: cached.id, ring: ring, markerStore: environment.stores.marker, keyServices: cachedKeyServices)
    return SyncStartupResult(phase: .vault(VaultStartupState(observation)), location: location, attachment: attachment)
  }

  private func keychainRefusal() throws(SyncStartupError) -> SyncPhase? {
    do throws(SyncStartupError) {
      try probeKeychain()
    } catch .deviceLocked {
      return .deviceLocked
    } catch .keychainUnavailable {
      return .keychainUnavailable
    }
    return nil
  }

  /// A build without an application identifier reads every item as missing and is refused only when it adds or deletes one (`errSecMissingEntitlement`),
  /// so the probe writes, before any provider is made: S3 would read its credentials as missing. Only a success is kept, since entitlements never change.
  private func probeKeychain() throws(SyncStartupError) {
    guard !isKeychainWritable else { return }
    let store = environment.stores.marker
    do {
      _ = try store.insertData(Data(), forKey: Self.keychainProbe)
      try store.removeValue(forKey: Self.keychainProbe)
    } catch {
      if error.isInteractionNotAllowed { throw .deviceLocked }
      if error.isMissingEntitlement { throw .keychainUnavailable }
      throw .marker(error.reason)
    }
    isKeychainWritable = true
  }

  /// The phase that keeps the vault from starting while the keychain is locked or refuses this build, nil otherwise. A marker that is not a replica id is
  /// cleared once the device is unlocked, so the next start re-mints the replica: claiming the store's id instead could give a copied database the original's id.
  private func checkMarker(of vault: VaultID) throws(SyncStartupError) -> SyncPhase? {
    let marker = DeviceMarker(store: environment.stores.marker)
    let name = DeviceMarker.itemName(vault: vault)
    let data: Data?
    do {
      data = try environment.stores.marker.data(forKey: name)
    } catch {
      if error.isInteractionNotAllowed { return .deviceLocked }
      if error.isMissingEntitlement { return .keychainUnavailable }
      throw .marker(error.reason)
    }
    guard let data, String(data: data, encoding: .utf8).flatMap(ReplicaID.init) == nil else { return nil }
    do {
      try marker.clear(vault: vault)
    } catch {
      throw .marker(error.code)
    }
    Self.logger.warning("Cleared an unreadable device marker; the replica will be re-minted")
    return nil
  }

  /// A refused file means data protection only while the device has not been unlocked since it started; afterwards it is a real failure.
  private func locationFailure(_ error: SyncLocationError) async -> SyncStartupError {
    guard case .permissionDenied = error else { return .location(error) }
    return await environment.hasUnlockedSinceBoot() ? .location(error) : .deviceLocked
  }

  private func setup(for settings: SyncProviderSettings, account: SyncAccountBinding?) throws(SyncStartupError) -> VaultSetup {
    setup(with: try provider(for: settings, account: account).provider)
  }

  private func setup(with provider: any StorageProvider) -> VaultSetup {
    VaultSetup(
      provider: provider, ringStore: environment.stores.ring, makeVaultID: environment.makeVaultID, makeKeyID: environment.makeKeyID,
      awaitConfirmation: environment.awaitVaultConfirmation)
  }

  /// One provider for the attached location and one for the latest discovery elsewhere, so looking at another location never makes a second
  /// provider for the attached one; two CloudKit providers of one container would share its index state.
  private func provider(for settings: SyncProviderSettings, account: SyncAccountBinding?) throws(SyncStartupError) -> CachedProvider {
    let account = settings.kind.needsSignIn ? account : nil
    for made in [attachedProvider, discoveryProvider] {
      if let made, made.settings == settings, made.account == account { return made }
    }
    do {
      providerCount += 1
      let made = CachedProvider(id: providerCount, settings: settings, account: account, provider: try environment.provider(settings))
      discoveryProvider = made
      return made
    } catch {
      throw .storage(error)
    }
  }

  private func ring(for vault: VaultID) -> KeyRing {
    if let cachedRing, cachedRing.vault == vault { return cachedRing }
    let ring = KeyRing(vault: vault, store: environment.stores.ring, makeKeyID: environment.makeKeyID)
    cachedRing = ring
    cachedKeyServices = SyncKeyServices()
    missingKeys = [:]
    return ring
  }

  private static func failure(of error: VaultSetupError) -> SyncStartupError {
    switch error {
    case .deviceLocked: .deviceLocked
    case .keyRing(.keychainUnavailable): .keychainUnavailable
    default: .setup(error)
    }
  }

  private static func phase(for error: VaultSetupError) -> SyncPhase? {
    switch error {
    case .deviceLocked: .deviceLocked
    case .keyRing(.keychainUnavailable): .keychainUnavailable
    case .storage(.unauthenticated): .accountUnavailable
    case .newerFormat: .appUpdateRequired
    case .unrecognized: .vaultUnrecognized
    default: nil
    }
  }

  private func acquire() async {
    while isBusy { await withCheckedContinuation { waiters.append($0) } }
    isBusy = true
  }

  private func release() {
    isBusy = false
    guard !waiters.isEmpty else { return }
    waiters.removeFirst().resume()
  }
}
