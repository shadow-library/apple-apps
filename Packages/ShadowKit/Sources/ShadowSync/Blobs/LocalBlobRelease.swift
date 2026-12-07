import Foundation
import GRDB
import ShadowCore
import ShadowStore

public enum LocalBlobRelease: Sendable, Equatable {
  case released(count: Int, bytes: Int)
  /// The store has joined sync, or cannot show it never did (it has no lifecycle record), so its blobs are freed only by the sync collector.
  case managedBySync
}

extension VaultBlobs {
  /// The ids among `ids` whose file this device holds, as ``localURL(of:)`` would answer, in one read.
  public func held(among ids: some Sequence<BlobID>) async throws(BlobError) -> Set<BlobID> {
    let wanted = Set(ids)
    guard !wanted.isEmpty else { return [] }
    let recorded: Set<BlobID>
    do {
      recorded = try await store.read { transaction in
        Set(try SyncBlobTable.rows(in: Set(SyncBlobState.allCases), in: transaction.database).map(\.id)).intersection(wanted)
      }
    } catch {
      throw .store(error)
    }
    let files = BlobFiles(directory: directory)
    return recorded.filter(files.exists)
  }

  /// Frees, on a store that has never joined sync, every blob nothing in its current state names and that was put at least `minimumAge` ago: the file
  /// first, by its recorded name, then its row, all inside one write, so no record can come to name it meanwhile. The change log is not read: no replica
  /// has applied it yet, and the change that stopped naming a blob travels with the one that named it. A put whose record is still to be written is
  /// younger than `minimumAge`; a row whose file is already gone is dropped; a file that cannot be removed keeps its row for the next run.
  public func releaseUnnamed(olderThan minimumAge: Duration) async throws(BlobError) -> LocalBlobRelease {
    let files = BlobFiles(directory: directory)
    let cutoff = BlobFiles.millis(store.wallClock()) - max(0, minimumAge.milliseconds)
    let registry = store.registry
    do {
      return try await store.write { transaction in
        let database = transaction.database
        guard try Self.hasNeverJoinedSync(database) else { return .managedBySync }
        let rows = try SyncBlobTable.rows(in: Set(SyncBlobState.allCases), in: database)
        guard rows.allSatisfy({ $0.state == .pending }) else { return .managedBySync }
        let candidates = rows.filter { $0.added <= cutoff }
        guard !candidates.isEmpty else { return .released(count: 0, bytes: 0) }
        let matcher = BlobIDMatcher(candidates.map(\.id))
        var named = Set<BlobID>()
        try ReadTransaction(database: database, registry: registry).forEachStateBytes { matcher.scan($0, into: &named) }
        var count = 0
        var bytes = 0
        for row in candidates where !named.contains(row.id) {
          let existed = files.exists(row.id)
          files.remove(row.id)
          guard !files.exists(row.id) else { continue }
          try SyncBlobTable.remove(row.id, in: database)
          guard existed else { continue }
          count += 1
          bytes += row.size
        }
        return .released(count: count, bytes: bytes)
      }
    } catch {
      throw .store(error)
    }
  }

  private static func hasNeverJoinedSync(_ database: Database) throws -> Bool {
    guard try database.tableExists("sync_replica_lifecycle") else { return false }
    return try ReplicaLifecyclePhase.load(database) == .fresh
  }
}
