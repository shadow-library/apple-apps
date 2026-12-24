import GRDB
import ShadowCore

/// What a purge of another device that says what it had seen took from here.
public struct RemotePurge: Sendable {
  /// The entity as it was here until then.
  public let before: EntityState
  /// The clocks in `before` of what the purging device had not seen.
  public let unseen: Set<HLCTimestamp>
  /// Whether everything the purging device had seen was here. A purge can come before what a third device wrote, and a base holds nothing else of its entity.
  public let isWhole: Bool
}

extension MergeRoutine {
  /// Nil when the record deletes nothing that is here, or does not say what its device had seen. Call it before the record is applied.
  func remotePurge(by record: ChangeRecord, in db: Database) throws(StoreError) -> RemotePurge? {
    guard record.kind == .purge, let sight = PurgeSight(fields: record.fields), registry[record.entity] != nil else { return nil }
    guard let before = try StateLoader(registry: registry).entity(record.ref, scope: .vault, in: db), !before.isPurged else { return nil }
    let here = PurgeSight(before.clocks)
    return RemotePurge(before: before, unseen: Set(before.clocks.filter { !sight.covers($0) }), isWhole: sight.newest.values.allSatisfy(here.covers))
  }
}
