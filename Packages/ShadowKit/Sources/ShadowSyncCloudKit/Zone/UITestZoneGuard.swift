#if DEBUG
  import CloudKit
  import Foundation
  import ShadowCore

  /// Debug builds only: a process given any `-ShadowUITest*` argument, whether or not its options parse, or any process of the `test.…` bundle (which
  /// names the development container), a test host included, reaches only zones named `uitest-…`, so it can never open the owner's `vault-default` or another
  /// zone of theirs.
  struct UITestZoneGuard: Sendable {
    @TaskLocal static var process = UITestProcess.current

    static var current: UITestZoneGuard { UITestZoneGuard(process) }

    let isEnforced: Bool

    init(_ process: UITestProcess) {
      isEnforced = process.reachesOnlyUITestZones
    }

    func admits(_ zoneName: String) -> Bool {
      !isEnforced || zoneName.hasPrefix(UITestLaunchOptions.zonePrefix)
    }

    func admit(_ configuration: CloudKitConfiguration) throws(CloudKitConfigurationError) {
      guard admits(configuration.zoneName) else { throw .zoneOutsideUITest(configuration.zoneName) }
    }

    /// Until UI tests sync through CloudKit, no client is made at all: making its sync engine already saves a subscription in the private database.
    func admitClient(for configuration: CloudKitConfiguration) throws(CloudKitConfigurationError) {
      try admit(configuration)
      guard !isEnforced else { throw .clientUnavailableInUITest }
    }

    /// The sync engine fetches whatever its scope names, so in UI-test mode it names the admitted zones alone, never every other zone of the account.
    func fetchScope(excluding zoneIDs: Set<CKRecordZone.ID>) -> CKSyncEngine.FetchChangesOptions.Scope {
      guard isEnforced else { return .allExcluding(.init(zoneIDs)) }
      return .zoneIDs(.init(zoneIDs.filter { admits($0.zoneName) }))
    }
  }

  /// Every call that names the zone asks the guard first and, when refused, never reaches `base`.
  final class UITestGuardedZone: CloudKitZoneClient {
    private let base: any CloudKitZoneClient
    private let zoneGuard: UITestZoneGuard

    init(_ base: any CloudKitZoneClient, zoneGuard: UITestZoneGuard) {
      self.base = base
      self.zoneGuard = zoneGuard
    }

    var configuration: CloudKitConfiguration { base.configuration }

    func ensureZone() async throws(CloudKitZoneError) {
      try admit()
      try await base.ensureZone()
    }

    func fetchChanges(since token: CloudKitChangeToken?) async throws(CloudKitZoneError) -> CloudKitChangeBatch {
      try admit()
      return try await base.fetchChanges(since: token)
    }

    func fetch(_ names: [CloudKitRecordName]) async throws(CloudKitZoneError) -> [CloudKitRecordName: Result<CloudKitObjectRecord, CloudKitZoneError>] {
      try admit()
      return try await base.fetch(names)
    }

    func save(
      _ records: [CloudKitObjectRecord], mode: CloudKitSaveMode
    ) async throws(CloudKitZoneError) -> [CloudKitRecordName: Result<CloudKitRecordSummary, CloudKitZoneError>] {
      try admit()
      return try await base.save(records, mode: mode)
    }

    func delete(_ names: [CloudKitRecordName]) async throws(CloudKitZoneError) -> [CloudKitRecordName: Result<Void, CloudKitZoneError>] {
      try admit()
      return try await base.delete(names)
    }

    func accountStatus() async throws(CloudKitZoneError) -> CloudKitAccountStatus {
      try await base.accountStatus()
    }

    func currentUserRecordName() async throws(CloudKitZoneError) -> String {
      try await base.currentUserRecordName()
    }

    func events() -> AsyncStream<CloudKitZoneEvent> {
      base.events()
    }

    private func admit() throws(CloudKitZoneError) {
      let zoneName = base.configuration.zoneName
      guard zoneGuard.admits(zoneName) else { throw .zoneOutsideUITest(zoneName) }
    }
  }
#endif
