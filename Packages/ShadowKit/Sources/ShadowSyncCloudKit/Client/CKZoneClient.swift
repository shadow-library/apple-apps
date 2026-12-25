import Foundation

/// The zone of a vault in the user's private database, through `CKZoneConnection`. A Debug build launched for a UI test makes no client at all
/// (`clientUnavailableInUITest`), so such a process reaches no CloudKit zone; every zone call of a Debug client also passes `UITestZoneGuard`.
/// Construct it only in builds that have the iCloud (CloudKit) and push capabilities: creating a container or a sync engine without the
/// entitlement is reported to raise an exception. CloudKit's production environment allows one sync engine per database, so one client per
/// container may be made in a process, and the clients of its other vault zones only from that one (`client(for:)`); another init throws
/// `engineAlreadyRunning` until they are all released.
public final class CKZoneClient: CloudKitZoneClient {
  private let connection: CKDatabaseConnection
  private let zones: [CloudKitConfiguration]
  private let scratchDirectory: URL
  private let zone: any CloudKitZoneClient

  /// `engineStateURL` and `scratchDirectory` must lie outside the vault directory; the state file is excluded from backups.
  public convenience init(
    configuration: CloudKitConfiguration, engineStateURL: URL, scratchDirectory: URL = FileManager.default.temporaryDirectory
  ) throws(CloudKitConfigurationError) {
    #if DEBUG
      try UITestZoneGuard.current.admitClient(for: configuration)
    #endif
    let zones = configuration.vaultZones
    let connection = try CKDatabaseConnection(containerIdentifier: configuration.containerIdentifier, zones: zones, engineStateURL: engineStateURL)
    self.init(configuration: configuration, zones: zones, connection: connection, scratchDirectory: scratchDirectory)
  }

  private init(configuration: CloudKitConfiguration, zones: [CloudKitConfiguration], connection: CKDatabaseConnection, scratchDirectory: URL) {
    self.connection = connection
    self.zones = zones
    self.scratchDirectory = scratchDirectory
    let zone = CKZoneConnection(configuration: configuration, connection: connection, scratchDirectory: scratchDirectory)
    #if DEBUG
      self.zone = Self.guarded(zone, zoneGuard: .current)
    #else
      self.zone = zone
    #endif
  }

  /// A client of another of the `vaultZones` this one's container was first opened with, over the same sync engine.
  public func client(for configuration: CloudKitConfiguration) throws(CloudKitConfigurationError) -> CKZoneClient {
    guard zones.contains(configuration) else { throw .notAVaultZone(configuration.zoneName) }
    return CKZoneClient(configuration: configuration, zones: zones, connection: connection, scratchDirectory: scratchDirectory)
  }

  #if DEBUG
    static func guarded(_ connection: any CloudKitZoneClient, zoneGuard: UITestZoneGuard) -> any CloudKitZoneClient {
      UITestGuardedZone(connection, zoneGuard: zoneGuard)
    }
  #endif

  public var configuration: CloudKitConfiguration { zone.configuration }

  public func ensureZone() async throws(CloudKitZoneError) {
    try await zone.ensureZone()
  }

  public func fetchChanges(since token: CloudKitChangeToken?) async throws(CloudKitZoneError) -> CloudKitChangeBatch {
    try await zone.fetchChanges(since: token)
  }

  public func fetch(_ names: [CloudKitRecordName]) async throws(CloudKitZoneError) -> [CloudKitRecordName: Result<CloudKitObjectRecord, CloudKitZoneError>] {
    try await zone.fetch(names)
  }

  public func save(
    _ records: [CloudKitObjectRecord], mode: CloudKitSaveMode
  ) async throws(CloudKitZoneError) -> [CloudKitRecordName: Result<CloudKitRecordSummary, CloudKitZoneError>] {
    try await zone.save(records, mode: mode)
  }

  public func delete(_ names: [CloudKitRecordName]) async throws(CloudKitZoneError) -> [CloudKitRecordName: Result<Void, CloudKitZoneError>] {
    try await zone.delete(names)
  }

  public func accountStatus() async throws(CloudKitZoneError) -> CloudKitAccountStatus {
    try await zone.accountStatus()
  }

  public func currentUserRecordName() async throws(CloudKitZoneError) -> String {
    try await zone.currentUserRecordName()
  }

  public func events() -> AsyncStream<CloudKitZoneEvent> {
    zone.events()
  }

  /// Asks the sync engine to fetch database changes now, as on foregrounding; its events follow on `events()`.
  public func refresh() async {
    await connection.refresh()
  }
}
