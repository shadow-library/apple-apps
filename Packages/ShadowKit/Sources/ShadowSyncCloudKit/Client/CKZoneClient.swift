import Foundation

/// The zone of a vault in the user's private database, through `CKZoneConnection`. A Debug build launched for a UI test makes no client at all
/// (`clientUnavailableInUITest`), so such a process reaches no CloudKit zone; every zone call of a Debug client also passes `UITestZoneGuard`.
/// Construct it only in builds that have the iCloud (CloudKit) and push capabilities: creating a container or a sync engine without the
/// entitlement is reported to raise an exception. CloudKit's production environment allows one sync engine per database, so one client per
/// container may live in a process; another init throws `engineAlreadyRunning` until the first is released.
public final class CKZoneClient: CloudKitZoneClient {
  private let connection: CKZoneConnection
  private let zone: any CloudKitZoneClient

  /// `engineStateURL` and `scratchDirectory` must lie outside the vault directory; the state file is excluded from backups.
  public init(
    configuration: CloudKitConfiguration, engineStateURL: URL, scratchDirectory: URL = FileManager.default.temporaryDirectory
  ) throws(CloudKitConfigurationError) {
    #if DEBUG
      let zoneGuard = UITestZoneGuard.current
      try zoneGuard.admitClient(for: configuration)
    #endif
    connection = try CKZoneConnection(configuration: configuration, engineStateURL: engineStateURL, scratchDirectory: scratchDirectory)
    #if DEBUG
      zone = Self.guarded(connection, zoneGuard: zoneGuard)
    #else
      zone = connection
    #endif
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
