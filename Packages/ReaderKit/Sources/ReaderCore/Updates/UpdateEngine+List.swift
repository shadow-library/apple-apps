import Foundation
import ShadowStore
import Synchronization

enum CachedPlan: Sendable {
  case update(AvailableUpdate)
  case localRevision
}

private struct LibraryToken: Sendable, Equatable {
  let works: [ReaderEntry<WorkRecord>]
  let sources: [ReaderEntry<SourceRecord>]
}

private struct ContentToken: Sendable, Equatable {
  let books: [ReaderEntry<BookRecord>]
  let ledger: UpdateLedgerSnapshot
}

/// What the list is built from apart from updates under way: rebuilt only when the stores change, with activity laid over it.
struct UpdatesListBasis: Sendable {
  fileprivate let library: FollowedLibrary
  fileprivate let snapshot: UpdateLedgerSnapshot
  fileprivate let plans: [NovelID: CachedPlan]
}

private struct ListWakeups {
  var stores = false
  var activity = false
}

private final class ListInbox: Sendable {
  let wakeups: AsyncStream<Void>
  private let signal: AsyncStream<Void>.Continuation
  private let pending = Mutex(ListWakeups())

  init() {
    (wakeups, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
  }

  func storesChanged() { put { $0.stores = true } }

  func activityChanged() { put { $0.activity = true } }

  func drain() -> ListWakeups {
    pending.withLock { current in
      defer { current = ListWakeups() }
      return current
    }
  }

  private func put(_ change: (inout ListWakeups) -> Void) {
    pending.withLock { change(&$0) }
    signal.yield()
  }
}

extension UpdateEngine {
  public func available() async throws(UpdateError) -> [AvailableUpdate] {
    let library = try await followedLibrary()
    let plans = try await cachedPlans(library.onDevice, snapshot: try await ledger.snapshot())
    return plans.values.compactMap { plan in
      guard case .update(let update) = plan, update.limitExceeded == nil else { return nil }
      return update
    }.sorted { $0.novel < $1.novel }
  }

  public func list() async throws(UpdateError) -> UpdatesList {
    list(from: try await listBasis())
  }

  /// Emits the list now and again after the library, the content store or this device's update ledger changes, and when an update under way moves to
  /// another phase or, within a phase, at most every ``activityInterval``.
  public nonisolated func observeList() -> AsyncThrowingStream<UpdatesList, any Error> {
    let (stream, continuation) = AsyncThrowingStream<UpdatesList, any Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let (main, content) = (stores.main, stores.content)
    let task = Task {
      let inbox = ListInbox()
      await withTaskGroup(of: Void.self) { group in
        group.addTask {
          do {
            for try await _ in main.observeReads({ transaction in try Self.libraryToken(in: transaction) }) { inbox.storesChanged() }
          } catch {
            continuation.finish(throwing: UpdateError(storing: error))
          }
        }
        group.addTask {
          do {
            for try await _ in content.observeReads({ transaction in try Self.contentToken(in: transaction) }) { inbox.storesChanged() }
          } catch {
            continuation.finish(throwing: UpdateError(storing: error))
          }
        }
        group.addTask {
          for await _ in await self.activityChanges() { inbox.activityChanged() }
        }
        var basis: UpdatesListBasis?
        var last: UpdatesList?
        for await _ in inbox.wakeups {
          let wakeups = inbox.drain()
          do throws(UpdateError) {
            if wakeups.stores || basis == nil { basis = try await self.listBasis() }
            guard let basis else { continue }
            let list = await self.list(from: basis)
            if list != last { continuation.yield(list) }
            last = list
          } catch {
            continuation.finish(throwing: error)
            break
          }
        }
        group.cancelAll()
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in task.cancel() }
    return stream
  }

  func listBasis() async throws(UpdateError) -> UpdatesListBasis {
    listBuilds += 1
    let library = try await followedLibrary()
    let snapshot = try await ledger.snapshot()
    return UpdatesListBasis(library: library, snapshot: snapshot, plans: try await cachedPlans(library.onDevice, snapshot: snapshot))
  }

  func list(from basis: UpdatesListBasis) -> UpdatesList {
    let (library, snapshot) = (basis.library, basis.snapshot)
    let items = library.works.map { work in
      let row = snapshot.row(work.source, work.novel)
      let failure = row.failure.flatMap { $0 == UpdateError.notInCatalogCode ? nil : UpdateItemFailure(code: $0, at: row.failedAt) }
      return UpdatesListItem(
        novel: work.novel, source: work.source, title: work.record.title, state: state(of: work, row: row, plan: basis.plans[work.novel], library: library),
        failure: failure, lastCheckedAt: snapshot.sources[work.source]?.checkedAt, updatedFromSourceAt: row.appliedAt)
    }.sorted { ($0.title.localizedLowercase, $0.novel) < ($1.title.localizedLowercase, $1.novel) }
    let followed = Dictionary(grouping: library.works, by: \.source)
    let sources = library.sources.values.filter { followed[$0.id] != nil }.map { source in
      let status = snapshot.sources[source.id]
      return UpdatesListSource(
        source: source.id, name: source.name, followed: followed[source.id]?.count ?? 0, checkedAt: status?.checkedAt, failureCode: status?.failureCode,
        failedAt: status?.failedAt, retryAfter: status?.failureCode == nil ? nil : status?.retryAfter)
    }.sorted { ($0.name.localizedLowercase, $0.source.uuidString) < ($1.name.localizedLowercase, $1.source.uuidString) }
    return UpdatesList(items: items, sources: sources)
  }

  private func state(of work: FollowedWork, row: WorkLedgerRow, plan: CachedPlan?, library: FollowedLibrary) -> UpdateItemState {
    if let current = activity[work.novel] { return .updating(current) }
    if library.sources[work.source] == nil { return .sourceRemoved }
    if work.stored == nil { return .notDownloaded }
    if row.failure == UpdateError.notInCatalogCode { return .notInCatalog }
    if row.plan?.verifies(work.storedRevision) != true { return .notChecked }
    switch plan {
    case .update(let update): return update.limitExceeded.map { .tooLarge(update, $0) } ?? .available(update)
    case .localRevision: return .localRevision
    case nil: return .upToDate
    }
  }

  /// What the last check left to do, planned again from the mirror's manifests against what is stored now, without asking any catalog.
  private func cachedPlans(_ works: [FollowedWork], snapshot: UpdateLedgerSnapshot) async throws(UpdateError) -> [NovelID: CachedPlan] {
    var plans = [NovelID: CachedPlan]()
    var candidates = [UpdateCandidate]()
    for work in works {
      let row = snapshot.row(work.source, work.novel)
      if let plan = row.plan, plan.from == work.storedRevision, plan.revision != work.storedRevision, !plan.replaces {
        plans[work.novel] = .localRevision
      } else if let candidate = try await cachedCandidate(work, newest: nil, row: row) {
        candidates.append(candidate)
      }
    }
    for blueprint in try await blueprints(candidates, snapshot: snapshot) where blueprint.update.hasChanges {
      plans[blueprint.update.novel] = .update(blueprint.update)
    }
    return plans
  }

  private static func libraryToken(in transaction: borrowing ReadTransaction) throws -> LibraryToken {
    LibraryToken(
      works: try WorkRecord.listing(in: transaction).entries.filter { $0.record.followed }, sources: try SourceRecord.listing(in: transaction).entries)
  }

  private static func contentToken(in transaction: borrowing ReadTransaction) throws -> ContentToken {
    ContentToken(books: try BookRecord.listing(in: transaction).entries, ledger: try UpdateLedger.snapshot(in: transaction.database))
  }
}
