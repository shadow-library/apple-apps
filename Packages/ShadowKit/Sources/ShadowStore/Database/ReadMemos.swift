import GRDB
import Synchronization

/// Names one value computed only from a read's committed state; see ``ReadTransaction/memoized(_:_:)``.
public struct ReadMemoKey: Hashable, Sendable {
  public let name: String

  public init(_ name: String) {
    self.name = name
  }
}

/// Values computed from one committed state of a store, released when the generation moves on. The generation is a sequence lock: odd while a commit
/// is in flight, moved on by every commit, so a read that finds it even and unchanged on both sides of taking its snapshot saw exactly the state of that
/// generation. Only commits through this observer's connection move it.
final class ReadMemos: TransactionObserver, Sendable {
  private struct Entries {
    var generation: UInt64 = 0
    var values: [ReadMemoKey: any Sendable] = [:]
  }

  private let generation = Atomic<UInt64>(0)
  private let entries = Mutex(Entries())

  var current: UInt64 {
    generation.load(ordering: .sequentiallyConsistent)
  }

  func value(_ key: ReadMemoKey, at generation: UInt64) -> (any Sendable)? {
    entries.withLock { $0.generation == generation ? $0.values[key] : nil }
  }

  func keep(_ value: any Sendable, as key: ReadMemoKey, at generation: UInt64) {
    entries.withLock { entries in
      guard generation >= entries.generation else { return }
      if generation > entries.generation { entries = Entries(generation: generation) }
      entries.values[key] = value
    }
  }

  func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { false }

  func databaseDidChange(with event: DatabaseEvent) {}

  func databaseWillCommit() throws {
    let started = current
    if started.isMultiple(of: 2) { generation.store(started + 1, ordering: .sequentiallyConsistent) }
  }

  func databaseDidCommit(_ db: Database) {
    move(to: (current | 1) + 1)
  }

  func databaseDidRollback(_ db: Database) {
    let started = current
    if !started.isMultiple(of: 2) { move(to: started + 1) }
  }

  private func move(to next: UInt64) {
    generation.store(next, ordering: .sequentiallyConsistent)
    // Returned so the released values are freed after the lock, not under it.
    _ = entries.withLock { entries in
      defer { entries = Entries(generation: next) }
      return entries.values
    }
  }
}

extension ReadTransaction {
  /// `compute`'s value for this transaction's committed state, shared with every later read of the same state under `key` until the store's next
  /// commit. `compute` must read only through this transaction and depend on nothing else, and one key names one computation. A read taken beside a
  /// commit in flight, or a transaction built outside ``VaultStore/read(_:)`` and ``VaultStore/observeReads(_:)``, always computes.
  ///
  /// Only commits through this `VaultStore` are seen: use it only on a store that no other connection or process writes, or a read can return the value
  /// from before another writer's commit.
  public func memoized<Value: Sendable, Failure: Error>(_ key: ReadMemoKey, _ compute: () throws(Failure) -> Value) throws(Failure) -> Value {
    guard let memo else { return try compute() }
    if let kept = memo.memos.value(key, at: memo.generation) as? Value { return kept }
    let value = try compute()
    memo.memos.keep(value, as: key, at: memo.generation)
    return value
  }
}
