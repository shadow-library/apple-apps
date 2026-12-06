import Foundation
import ShadowStore
import Synchronization

public struct LibraryReads: Sendable {
  private let stores: ReaderStores
  private let device: DeviceID
  private let presence: any ContentPresence
  private let ordering: any ChapterOrdering
  private let policy: ProgressPolicy

  public init(stores: ReaderStores, device: DeviceID, presence: any ContentPresence = NoContent(), ordering: any ChapterOrdering = NoContent(), policy: ProgressPolicy = .standard)
  {
    self.stores = stores
    self.device = device
    self.presence = presence
    self.ordering = ordering
    self.policy = policy
  }

  public func list(_ query: LibraryQuery = LibraryQuery()) async throws(LibraryError) -> LibraryList {
    try await load { try await $0.list(query) }
  }

  public func observeList(_ query: LibraryQuery = LibraryQuery()) -> AsyncThrowingStream<LibraryList, any Error> {
    observe { try await $0.list(query) }
  }

  public func continueReading() async throws(LibraryError) -> ContinueReadingEntry? {
    try await load { try await $0.continueReading() }
  }

  public func observeContinueReading() -> AsyncThrowingStream<ContinueReadingEntry?, any Error> {
    observe { try await $0.continueReading() }
  }

  public func detail(of novel: NovelID) async throws(LibraryError) -> NovelDetail? {
    try await load { try await $0.detail(of: novel) }
  }

  public func observeDetail(of novel: NovelID) -> AsyncThrowingStream<NovelDetail?, any Error> {
    observe { try await $0.detail(of: novel) }
  }

  public func shelves() async throws(LibraryError) -> ShelfList {
    try await load { $0.shelfList() }
  }

  public func observeShelves() -> AsyncThrowingStream<ShelfList, any Error> {
    observe { $0.shelfList() }
  }

  public func conflict(for novel: NovelID) async throws(LibraryError) -> ProgressConflict? {
    try await load { try await $0.conflict(for: novel) }
  }

  public func observeConflict(for novel: NovelID) -> AsyncThrowingStream<ProgressConflict?, any Error> {
    observe { try await $0.conflict(for: novel) }
  }

  private func builder(_ snapshot: LibrarySnapshot) -> ReadBuilder {
    ReadBuilder(snapshot: snapshot, device: device, presence: presence, ordering: ordering, policy: policy)
  }

  private func load<Output: Sendable>(_ build: @Sendable (ReadBuilder) async throws -> Output) async throws(LibraryError) -> Output {
    do {
      let snapshot = try await stores.main.read { transaction in try LibrarySnapshot.read(in: transaction) }
      return try await build(builder(snapshot))
    } catch {
      throw LibraryError(error)
    }
  }

  private func observe<Output: Sendable & Equatable>(_ build: @escaping @Sendable (ReadBuilder) async throws -> Output) -> AsyncThrowingStream<Output, any Error> {
    let (stream, continuation) = AsyncThrowingStream<Output, any Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let (main, presence) = (stores.main, presence)
    let (device, ordering, policy) = (device, ordering, policy)
    let task = Task {
      let inbox = ObservationInbox()
      let cache = OrderCache()
      await withTaskGroup(of: Void.self) { group in
        group.addTask {
          do {
            for try await snapshot in main.observeReads({ transaction in try LibrarySnapshot.read(in: transaction) }) { inbox.deposit(snapshot: snapshot) }
            inbox.deposit(finished: true)
          } catch {
            inbox.deposit(failure: error)
          }
        }
        group.addTask {
          for await _ in presence.changes() { inbox.depositContentChange() }
        }
        var snapshot: LibrarySnapshot?
        var last: Output?
        for await _ in inbox.wakeups {
          let batch = inbox.drain()
          if batch.contentChanged { cache.clear() }
          if let latest = batch.snapshot { snapshot = latest }
          if let snapshot {
            do {
              let builder = ReadBuilder(snapshot: snapshot, device: device, presence: presence, ordering: ordering, policy: policy, cache: cache)
              let output = try await build(builder)
              if output != last { continuation.yield(output) }
              last = output
            } catch {
              continuation.finish(throwing: LibraryError(error))
              break
            }
          }
          if let failure = batch.failure {
            continuation.finish(throwing: LibraryError(failure))
            break
          }
          if batch.finished { break }
        }
        continuation.finish()
        group.cancelAll()
      }
    }
    continuation.onTermination = { @Sendable _ in task.cancel() }
    return stream
  }
}

private struct ObservationBatch {
  var snapshot: LibrarySnapshot?
  var contentChanged = false
  var failure: (any Error)?
  var finished = false
}

private final class ObservationInbox: Sendable {
  let wakeups: AsyncStream<Void>
  private let signal: AsyncStream<Void>.Continuation
  private let batch = Mutex(ObservationBatch())

  init() {
    (wakeups, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
  }

  func deposit(snapshot: LibrarySnapshot) { put { $0.snapshot = snapshot } }

  func deposit(failure: any Error) { put { $0.failure = failure } }

  func deposit(finished: Bool) { put { $0.finished = finished } }

  func depositContentChange() { put { $0.contentChanged = true } }

  func drain() -> ObservationBatch {
    batch.withLock { current in
      defer { current = ObservationBatch() }
      return current
    }
  }

  private func put(_ change: (inout ObservationBatch) -> Void) {
    batch.withLock { change(&$0) }
    signal.yield()
  }
}

final class OrderCache: Sendable {
  private struct Key: Hashable {
    let novel: NovelID
    let revision: String?
    let chapterCount: Int
  }

  private let orders = Mutex([Key: [ChapterID]?]())

  func clear() { orders.withLock { $0.removeAll() } }

  func order(for work: WorkRecord, fetch: () async throws -> [ChapterID]?) async -> [ChapterID]? {
    let key = Key(novel: work.novel, revision: work.revision, chapterCount: work.chapterCount)
    if let cached = orders.withLock({ $0[key] }) { return cached }
    guard let fetched = try? await fetch() else { return nil }
    orders.withLock { $0[key] = .some(fetched) }
    return fetched
  }
}

struct ReadBuilder: Sendable {
  let snapshot: LibrarySnapshot
  let device: DeviceID
  let presence: any ContentPresence
  let ordering: any ChapterOrdering
  let policy: ProgressPolicy
  var cache = OrderCache()

  func list(_ query: LibraryQuery) async throws -> LibraryList {
    let items = try await allItems()
    let search = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
    let matching = items.filter { item in
      if let status = query.status, item.status?.known != status { return false }
      if let shelf = query.shelf, !item.shelves.contains(shelf) { return false }
      if query.followedOnly, !item.work.followed { return false }
      return search.isEmpty || item.work.title.range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
    return LibraryList(items: matching.sorted(by: Self.ordered(by: query.sort)))
  }

  func continueReading() async throws -> ContinueReadingEntry? {
    let candidates = try await allItems().filter { item in
      guard item.progress != nil else { return false }
      return item.status?.known != .finished && item.status?.known != .dropped
    }
    guard let item = candidates.max(by: { ($0.lastReadAtMillis ?? 0, $1.work.novel) < ($1.lastReadAtMillis ?? 0, $0.work.novel) }), let progress = item.progress else { return nil }
    return ContinueReadingEntry(item: item, anchor: progress.currentAnchor)
  }

  func detail(of novel: NovelID) async throws -> NovelDetail? {
    guard let work = snapshot.works.first(where: { $0.novel == novel }) else { return nil }
    let item = try await item(for: work, onDevice: installed())
    let shelves = snapshot.shelves.filter { item.shelves.contains($0.id) }
    return NovelDetail(item: item, bookmarks: snapshot.bookmarks.filter { $0.novel == novel }, shelves: shelves)
  }

  func shelfList() -> ShelfList {
    let live = Set(snapshot.works.map(\.novel))
    let counts = snapshot.statuses.values.filter { live.contains($0.novel) }.flatMap(\.shelves).reduce(into: [UUID: Int]()) { $0[$1, default: 0] += 1 }
    return ShelfList(shelves: snapshot.shelves.map { ShelfSummary(shelf: $0, count: counts[$0.id] ?? 0) })
  }

  func conflict(for novel: NovelID) async throws -> ProgressConflict? {
    guard snapshot.works.contains(where: { $0.novel == novel }), let rows = snapshot.progress[novel] else { return nil }
    guard let local = rows.first(where: { $0.device == device.id }).map(DeviceProgress.init), let work = snapshot.works.first(where: { $0.novel == novel }),
      let order = await chapterOrder(of: work)
    else { return nil }
    let ahead = rows.filter { $0.device != device.id && $0.updatedAtMillis > local.updatedAtMillis }.map(DeviceProgress.init).filter {
      policy.isSignificantlyAhead(remote: $0.position, local: local.position, chapterOrder: order)
    }
    guard let remote = ahead.max(by: { ($0.updatedAtMillis, $0.device.uuidString) < ($1.updatedAtMillis, $1.device.uuidString) }) else { return nil }
    guard let remoteIndex = order.firstIndex(of: remote.position.chapter), let localIndex = order.firstIndex(of: local.position.chapter) else { return nil }
    return ProgressConflict(novel: novel, local: local, remote: remote, chaptersAhead: remoteIndex - localIndex)
  }

  private func installed() async throws -> Set<NovelID> {
    do {
      return try await presence.novelsOnDevice()
    } catch {
      throw LibraryError.content(error)
    }
  }

  private func chapterOrder(of work: WorkRecord) async -> [ChapterID]? {
    await cache.order(for: work) { try await ordering.chapterIDs(for: work.novel) }
  }

  private func allItems() async throws -> [LibraryItem] {
    let onDevice = try await installed()
    var items = [LibraryItem]()
    for work in snapshot.works { items.append(try await item(for: work, onDevice: onDevice)) }
    return items
  }

  private func item(for work: WorkRecord, onDevice: Set<NovelID>) async throws -> LibraryItem {
    let rows = snapshot.progress[work.novel] ?? []
    let liveShelves = Set(snapshot.shelves.map(\.id))
    let order = rows.isEmpty ? nil : await chapterOrder(of: work)
    let progress = MergedProgress.merge(rows: rows, chapterOrder: order, policy: policy)
    let status = snapshot.statuses[work.novel]
    let total = max(work.chapterCount, order?.count ?? 0)
    let index = progress?.furthestChapterIndex
    var bookFraction: Double?
    if let index, let progress, total > 0 { bookFraction = min(1, (Double(index) + progress.furthest.fraction.value) / Double(total)) }
    return LibraryItem(
      work: work, status: status?.status, rating: status?.rating, shelves: (status?.shelves ?? []).filter(liveShelves.contains), addedAtMillis: status?.addedAtMillis,
      finishedAtMillis: status?.finishedAtMillis, progress: progress, bookFraction: bookFraction, newChapters: index.map { max(0, total - $0 - 1) },
      isOnDevice: onDevice.contains(work.novel))
  }

  private static func ordered(by sort: LibrarySort) -> (LibraryItem, LibraryItem) -> Bool {
    switch sort {
    case .recent:
      {
        ($0.lastReadAtMillis ?? .min, $0.addedAtMillis ?? .min, $1.work.title, $1.work.novel) > (
          $1.lastReadAtMillis ?? .min, $1.addedAtMillis ?? .min, $0.work.title, $0.work.novel
        )
      }
    case .title: { ($0.work.title.lowercased(), $0.work.novel) < ($1.work.title.lowercased(), $1.work.novel) }
    case .progress: { ($0.bookFraction ?? -1, $1.work.title, $1.work.novel) > ($1.bookFraction ?? -1, $0.work.title, $0.work.novel) }
    case .dateAdded: { ($0.addedAtMillis ?? .min, $1.work.title, $1.work.novel) > ($1.addedAtMillis ?? .min, $0.work.title, $0.work.novel) }
    }
  }
}
