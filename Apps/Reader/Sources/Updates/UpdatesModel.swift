import Foundation
import Observation
import ReaderCore
import ShadowAppShell

nonisolated struct UpdateJob: Equatable, Sendable {
  let novel: NovelID
  let source: UUID?
  let plan: AvailableUpdate?
}

nonisolated struct UpdateReview: Equatable, Identifiable, Sendable {
  let update: AvailableUpdate
  let isMetered: Bool

  var id: NovelID { update.novel }
  var bytes: Int { update.bytesToDownload }
}

/// Cancelling keeps the engine's finished files, so the next attempt resumes rather than downloading them again.
@Observable
final class UpdatesModel {
  let list = ReadObserver<UpdatesList>()
  let followed = ReadObserver<LibraryList>()
  private(set) var queue: [UpdateJob] = []
  private(set) var running: NovelID?
  private(set) var activity: [NovelID: UpdateActivity] = [:]
  private(set) var failures: [NovelID: PresentedError] = [:]
  private(set) var isChecking = false
  private(set) var checkFailure: PresentedError?
  private(set) var planning: NovelID?
  var review: UpdateReview?
  var replacing: UpdatesListItem?
  var unfollowing: UpdatesListItem?
  var failure: PresentedError?
  @ObservationIgnored let service: any UpdateService
  @ObservationIgnored let library: ReaderLibrary?
  @ObservationIgnored private let sideEffects: any UpdateSideEffects
  @ObservationIgnored private let conditions: any DeviceConditionsProvider
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var isObserving = false
  @ObservationIgnored private var listRetry: AsyncStream<Void>.Continuation?

  init(
    service: any UpdateService, library: ReaderLibrary? = nil, sideEffects: any UpdateSideEffects = NoUpdateSideEffects(),
    conditions: any DeviceConditionsProvider = FixedDeviceConditions(conditions: DeviceConditions())
  ) {
    self.service = service
    self.library = library
    self.sideEffects = sideEffects
    self.conditions = conditions
  }

  var groups: [UpdatesGroup] { list.state.value.map(UpdatesSections.groups) ?? [] }

  var failingSources: [UpdatesListSource] { list.state.value.map(UpdatesSections.failingSources) ?? [] }

  var lastChecked: Date? { list.state.value.flatMap(UpdatesSections.newestCheck) }

  /// `UpdatesList.available` already leaves out updates too large to download.
  var availableCount: Int { list.state.value?.available.count ?? 0 }

  var pendingBytes: Int { list.state.value?.bytesToDownload ?? 0 }

  var isRunning: Bool { worker != nil }

  var canUpdateAll: Bool { !updatable.isEmpty }

  private var updatable: [AvailableUpdate] {
    (list.state.value?.available ?? []).filter { !isQueued($0.novel) }
  }

  func item(_ novel: NovelID) -> UpdatesListItem? {
    list.state.value?.items.first { $0.novel == novel }
  }

  func isQueued(_ novel: NovelID) -> Bool {
    running == novel || queue.contains { $0.novel == novel }
  }

  func activity(of item: UpdatesListItem) -> UpdateActivity? {
    if let mine = activity[item.novel] { return mine }
    if case .updating(let activity) = item.state { return activity }
    return nil
  }

  func observe() async {
    guard !isObserving else { return }
    isObserving = true
    defer { isObserving = false }
    guard let reads = library?.reads else { return await observeList() }
    async let updates: Void = observeList()
    async let works: Void = followed.run { reads.observeList(LibraryQuery(followedOnly: true)) }
    _ = await (updates, works)
  }

  func retryList() {
    listRetry?.yield()
  }

  private func observeList() async {
    let service = service
    let (retries, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    listRetry = continuation
    defer {
      listRetry = nil
      continuation.finish()
    }
    var requests = retries.makeAsyncIterator()
    repeat {
      await list.run { service.observeList() }
      guard case .failed = list.state else { return }
    } while await requests.next() != nil
  }

  func coverRequest(for item: UpdatesListItem) -> CoverRequest {
    if let entry = followed.state.value?.items.first(where: { $0.work.novel == item.novel }) { return CoverRequest(item: entry) }
    return CoverRequest(novel: item.novel, title: item.title, author: nil, firstTag: nil, revision: nil)
  }

  func check() async {
    guard !isChecking else { return }
    isChecking = true
    defer { isChecking = false }
    do {
      _ = try await service.check(sources: nil)
      checkFailure = nil
    } catch {
      if !Self.isCancellation(error) { checkFailure = UpdateErrors.presented(error) }
    }
  }

  func dismissCheckFailure() {
    checkFailure = nil
  }

  func updateAll() {
    enqueue(updatable.map { UpdateJob(novel: $0.novel, source: $0.source, plan: $0) })
  }

  func prepareReview(of item: UpdatesListItem) async {
    if let update = item.update, case .available = item.state {
      review = UpdateReview(update: update, isMetered: await conditions.current().isMetered)
      return
    }
    guard planning == nil else { return }
    planning = item.novel
    defer { planning = nil }
    do {
      let update = try await service.update(for: item.novel, from: item.source)
      review = UpdateReview(update: update, isMetered: await conditions.current().isMetered)
    } catch {
      if !Self.isCancellation(error) { failure = UpdateErrors.presented(error) }
    }
  }

  func confirm(_ review: UpdateReview) {
    self.review = nil
    guard review.update.limitExceeded == nil else { return }
    enqueue([UpdateJob(novel: review.update.novel, source: review.update.source, plan: review.update)])
  }

  func update(_ item: UpdatesListItem) {
    enqueue([UpdateJob(novel: item.novel, source: item.source, plan: item.update)])
  }

  func retry(_ novel: NovelID) {
    let item = item(novel)
    enqueue([UpdateJob(novel: novel, source: item?.source, plan: nil)])
  }

  func enqueue(_ jobs: [UpdateJob]) {
    let fresh = jobs.filter { !isQueued($0.novel) }
    guard !fresh.isEmpty else { return }
    for job in fresh { failures[job.novel] = nil }
    queue.append(contentsOf: fresh)
    guard worker == nil else { return }
    worker = Task { await drain() }
  }

  func cancel() {
    queue.removeAll()
    worker?.cancel()
  }

  func settle() async {
    while let worker { await worker.value }
  }

  func unfollow(_ item: UpdatesListItem) async {
    guard let library else { return }
    do {
      try await library.writes.follow(item.novel, false)
    } catch {
      failure = LibraryErrors.presented(error)
      return
    }
    await UpdateUnfollow.forget(item.novel, in: service)
  }

  /// `cancel()` empties the queue itself, so a job enqueued while a cancelled worker winds down is kept and run by the next worker.
  private func drain() async {
    while !queue.isEmpty, !Task.isCancelled {
      let job = queue.removeFirst()
      running = job.novel
      await run(job)
      running = nil
      activity[job.novel] = nil
    }
    worker = queue.isEmpty ? nil : Task { await drain() }
  }

  private func run(_ job: UpdateJob) async {
    activity[job.novel] = .preparing
    do {
      let plan: AvailableUpdate
      if let given = job.plan {
        plan = given
      } else {
        plan = try await service.update(for: job.novel, from: job.source)
      }
      if let limit = plan.limitExceeded { throw UpdateError.exceedsLimit(limit) }
      let (events, sink) = AsyncStream<UpdateProgress>.makeStream()
      let progress = Task { for await event in events { record(event) } }
      defer { progress.cancel() }
      let outcome: UpdateOutcome
      do {
        outcome = try await service.apply(plan) { sink.yield($0) }
      } catch {
        sink.finish()
        await progress.value
        throw error
      }
      sink.finish()
      await progress.value
      await sideEffects.indexedRegardless(outcome)
    } catch {
      guard !Self.isCancellation(error) else { return }
      failures[job.novel] = UpdateErrors.presented(error)
    }
  }

  private func record(_ event: UpdateProgress) {
    switch event {
    case .started(let novel, _, _): activity[novel] = .preparing
    case .downloading(let novel, let received, let total): activity[novel] = .downloading(received: received, total: total)
    case .applying(let novel): activity[novel] = .applying
    case .applied, .failed: break
    }
  }

  static func isCancellation(_ error: any Error) -> Bool {
    CatalogErrors.isCancellation(error)
  }
}
