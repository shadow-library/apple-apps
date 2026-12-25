import CloudKit
import Foundation
import OSLog
import ShadowCore
import Synchronization

/// The sync engine's delegate: it sends nothing, keeps the engine away from the vault zones' records, saves the engine's state and turns its events into
/// each zone's `CloudKitZoneEvent`s.
final class CKSyncEngineBridge: CKSyncEngineDelegate {
  private static let logger = Logger(category: "ShadowSyncCloudKit.Engine")

  private let events: [CKRecordZone.ID: Broadcast<CloudKitZoneEvent>]
  private let stateURL: URL
  private let hintedDuringFetch = Mutex<Set<CKRecordZone.ID>>([])

  init(zoneIDs: Set<CKRecordZone.ID>, stateURL: URL) {
    events = Dictionary(uniqueKeysWithValues: zoneIDs.map { ($0, Broadcast<CloudKitZoneEvent>()) })
    self.stateURL = stateURL
  }

  /// `zoneID` is one of the zones the bridge was made with.
  func events(of zoneID: CKRecordZone.ID) -> AsyncStream<CloudKitZoneEvent> {
    guard let events = events[zoneID] else { preconditionFailure("the sync engine passes on no events of the zone \(zoneID.zoneName)") }
    return events.stream()
  }

  func savedState() -> CKSyncEngine.State.Serialization? {
    guard let data = try? Data(contentsOf: stateURL) else { return nil }
    return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
  }

  func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
    switch event {
    case .stateUpdate(let update):
      save(update.stateSerialization)
    case .accountChange(let change):
      guard let mapped = Self.accountChange(change.changeType) else { return }
      for zone in events.values { zone.yield(.accountChanged(mapped)) }
    case .fetchedDatabaseChanges(let changes):
      for deletion in changes.deletions { noteDeletion(of: deletion.zoneID, Self.loss(deletion.reason)) }
      noteChanges(in: Set(changes.modifications.map(\.zoneID)))
    case .fetchedRecordZoneChanges(let changes):
      noteChanges(in: Set(changes.modifications.map(\.record.recordID.zoneID) + changes.deletions.map(\.recordID.zoneID)))
    case .willFetchChanges:
      noteFetchStarted()
    case .didFetchChanges:
      noteFetchFinished()
    default:
      return
    }
  }

  func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
    nil
  }

  func nextFetchChangesOptions(_ context: CKSyncEngine.FetchChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.FetchChangesOptions {
    var options = context.options
    options.scope = Self.fetchScope(excluding: Set(events.keys))
    return options
  }

  static func fetchScope(excluding zoneIDs: Set<CKRecordZone.ID>) -> CKSyncEngine.FetchChangesOptions.Scope {
    #if DEBUG
      UITestZoneGuard.current.fetchScope(excluding: zoneIDs)
    #else
      .allExcluding(Array(zoneIDs))
    #endif
  }

  func noteDeletion(of zoneID: CKRecordZone.ID, _ loss: CloudKitZoneLoss) {
    events[zoneID]?.yield(.zoneDeleted(loss))
  }

  func noteChanges(in zoneIDs: Set<CKRecordZone.ID>) {
    hintedDuringFetch.withLock { $0.formUnion(zoneIDs) }
    for zoneID in zoneIDs { events[zoneID]?.yield(.remoteChange) }
  }

  func noteFetchStarted() {
    hintedDuringFetch.withLock { $0 = [] }
  }

  /// The engine says nothing of the zones it was told to skip, so every fetch ends with a look at each.
  func noteFetchFinished() {
    noteChanges(in: Set(events.keys).subtracting(hintedDuringFetch.withLock { $0 }))
  }

  private func save(_ state: CKSyncEngine.State.Serialization) {
    do {
      try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(state).write(to: stateURL, options: [.atomic])
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      var url = stateURL
      try url.setResourceValues(values)
    } catch {
      Self.logger.error("CloudKit engine state not saved: \(error.localizedDescription, privacy: .public)")
    }
  }

  private static func accountChange(_ change: CKSyncEngine.Event.AccountChange.ChangeType) -> CloudKitAccountChange? {
    switch change {
    case .signIn(let current): .signedIn(current: current.recordName)
    case .signOut(let previous): .signedOut(previous: previous.recordName)
    case .switchAccounts(let previous, let current): .switched(previous: previous.recordName, current: current.recordName)
    @unknown default: nil
    }
  }

  private static func loss(_ reason: CKDatabase.DatabaseChange.Deletion.Reason) -> CloudKitZoneLoss {
    switch reason {
    case .purged: .purged
    case .encryptedDataReset: .encryptedDataReset
    case .deleted: .missing
    @unknown default: .missing
    }
  }
}
