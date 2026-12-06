import Foundation
import ShadowReading
import ShadowStore

public struct ProgressOutcome: Hashable, Sendable {
  public let position: ReadingPosition
  public let bookEnd: BookEnd
  public let markedFinished: Bool
}

public actor ProgressRecorder {
  private let novel: NovelID
  private let device: DeviceID
  private let stores: ReaderStores
  private let ordering: any ChapterOrdering
  private let clock: LibraryClock
  private let policy: ProgressPolicy
  private let autoFinish: Bool
  private var tracker: ProgressTracker
  private var isWriting = false
  private var waiters = [CheckedContinuation<Void, Never>]()

  public init(
    novel: NovelID, device: DeviceID, stores: ReaderStores, ordering: any ChapterOrdering = NoContent(), clock: @escaping LibraryClock,
    policy: ProgressPolicy = .standard, debounce: ProgressDebounce = .standard, autoFinish: Bool = false
  ) {
    self.novel = novel
    self.device = device
    self.stores = stores
    self.ordering = ordering
    self.clock = clock
    self.policy = policy
    self.autoFinish = autoFinish
    tracker = ProgressTracker(policy: policy, debounce: debounce)
  }

  @discardableResult
  public func record(position: ReadingPosition, at now: TimeInterval) async throws(LibraryError) -> ProgressOutcome? {
    tracker.observe(position, at: now)
    guard tracker.isWriteDue(at: now) else { return nil }
    await acquire()
    defer { release() }
    guard tracker.isWriteDue(at: now) else { return nil }
    return try await write(tracker.take(at: now))
  }

  @discardableResult
  public func flush() async throws(LibraryError) -> ProgressOutcome? {
    await acquire()
    defer { release() }
    return try await write(tracker.take(at: nil))
  }

  private func acquire() async {
    guard isWriting else {
      isWriting = true
      return
    }
    await withCheckedContinuation { waiters.append($0) }
  }

  private func release() {
    guard !waiters.isEmpty else {
      isWriting = false
      return
    }
    waiters.removeFirst().resume()
  }

  private func write(_ position: ReadingPosition?) async throws(LibraryError) -> ProgressOutcome? {
    guard let position else { return nil }
    do {
      return try await persist(position)
    } catch {
      tracker.restore(position)
      throw error
    }
  }

  private func persist(_ position: ReadingPosition) async throws(LibraryError) -> ProgressOutcome {
    let order: [ChapterID]?
    do {
      order = try await ordering.chapterIDs(for: novel)
    } catch {
      throw .content(error)
    }
    let (novel, device, policy, autoFinish) = (novel, device, policy, autoFinish)
    let now = clock().epochMillis
    do {
      return try await stores.main.write { transaction in
        guard let work = try LibraryWrites.liveRecord(WorkRecord.read(key: .work(novel), in: transaction), ref: ReaderKey.work(novel).ref) else {
          throw LibraryError.notInLibrary(novel)
        }
        let key = ReaderKey.progress(novel, device: device.id)
        let existing = try ReadingProgressRecord.read(key: key, in: transaction).entry?.record
        let furthest = Self.furthest(existing: existing?.furthest, position: position, order: order, policy: policy)
        try ReadingProgressRecord(novel: novel, device: device.id, position: position, furthest: furthest, updatedAtMillis: now, deviceName: device.name)
          .save(in: &transaction)
        let before = try ReadingStatusRecord.read(key: .status(novel), in: transaction).entry?.record.status
        let isEligible = before == nil || before == .known(.planned) || before == .known(.reading)
        if isEligible, before != .known(.reading) { try LibraryWrites.applyStatus(.reading, of: novel, now: now, in: &transaction) }
        let reachedEnd = order.map { policy.hasReachedEnd(of: position, chapterOrder: $0) } ?? false
        let bookEnd = policy.bookEnd(status: Self.publication(of: work), reachedEnd: reachedEnd)
        let marksFinished = autoFinish && isEligible && bookEnd == .finished
        if marksFinished { try LibraryWrites.applyStatus(.finished, of: novel, now: now, in: &transaction) }
        return ProgressOutcome(position: position, bookEnd: bookEnd, markedFinished: marksFinished)
      }
    } catch {
      throw LibraryError(error)
    }
  }

  private static func furthest(existing: FurthestPosition?, position: ReadingPosition, order: [ChapterID]?, policy: ProgressPolicy) -> FurthestPosition {
    let candidate = FurthestPosition(chapter: position.chapter, fraction: position.fraction)
    guard let existing else { return candidate }
    if let order { return policy.furthest(current: existing, candidate: candidate, chapterOrder: order) }
    return existing.chapter == candidate.chapter && candidate.fraction > existing.fraction ? candidate : existing
  }

  private static func publication(of work: WorkRecord) -> ReadingStatus {
    switch work.publicationStatus {
    case .known(.ongoing): .ongoing
    case .known(.completed): .completed
    case .known(.hiatus): .hiatus
    case .unknown(let text): .unknown(text)
    case nil: .unknown("unspecified")
    }
  }
}
