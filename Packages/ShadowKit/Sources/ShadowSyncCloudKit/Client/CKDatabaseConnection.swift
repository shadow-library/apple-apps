import CloudKit
import Foundation

/// A container's private database as this process reaches it. A `CKSyncEngine` owns the database subscription, push-driven and scheduled fetches of database
/// changes and account events, and its state is saved at `engineStateURL`. CloudKit allows one such engine per database, so the clients of the container's
/// zones share it; it is told to skip the records of `zones`, which those clients fetch themselves.
final class CKDatabaseConnection: Sendable {
  let container: CKContainer
  let database: CKDatabase

  private let zoneIDs: Set<CKRecordZone.ID>
  private let bridge: CKSyncEngineBridge
  private let engine: CKSyncEngine
  private let claim: CloudKitEngineClaim

  init(containerIdentifier: String, zones: [CloudKitConfiguration], engineStateURL: URL) throws(CloudKitConfigurationError) {
    guard let claim = CloudKitEngineClaim.claim(containerIdentifier) else { throw .engineAlreadyRunning(containerIdentifier) }
    self.claim = claim
    let container = CKContainer(identifier: containerIdentifier)
    let database = container.privateCloudDatabase
    let zoneIDs = Set(zones.map(Self.zoneID))
    let bridge = CKSyncEngineBridge(zoneIDs: zoneIDs, stateURL: engineStateURL)
    self.container = container
    self.database = database
    self.zoneIDs = zoneIDs
    self.bridge = bridge
    engine = CKSyncEngine(CKSyncEngine.Configuration(database: database, stateSerialization: bridge.savedState(), delegate: bridge))
  }

  static func zoneID(of zone: CloudKitConfiguration) -> CKRecordZone.ID {
    CKRecordZone.ID(zoneName: zone.zoneName, ownerName: CKCurrentUserDefaultName)
  }

  func events(of zoneID: CKRecordZone.ID) -> AsyncStream<CloudKitZoneEvent> {
    bridge.events(of: zoneID)
  }

  func refresh() async {
    try? await engine.fetchChanges(CKSyncEngine.FetchChangesOptions(scope: CKSyncEngineBridge.fetchScope(excluding: zoneIDs)))
  }
}
