import Foundation
import OSLog
import ReaderCore

nonisolated protocol UpdateService: Sendable {
  func observeList() -> AsyncThrowingStream<UpdatesList, any Error>
  func check(sources: Set<UUID>?) async throws(UpdateError) -> UpdateCheckReport
  func update(for novel: NovelID, from source: UUID?) async throws(UpdateError) -> AvailableUpdate
  func apply(_ update: AvailableUpdate, progress: @escaping @Sendable (UpdateProgress) -> Void) async throws(UpdateError) -> UpdateOutcome
  func dueSources(policy: UpdatePolicy, now: Date, conditions: DeviceConditions) async throws(UpdateError) -> Set<UUID>
  func follow(_ entry: ShardEntry, from source: UUID) async throws(UpdateError)
  func forget(source: UUID) async throws(UpdateError)
  func forget(novel: NovelID) async throws(UpdateError)
}

extension UpdateEngine: UpdateService {}

nonisolated protocol UpdateSideEffects: Sendable {
  func indexed(_ outcome: UpdateOutcome) async
}

extension UpdateSideEffects {
  /// Detached from the caller's cancellation, since `ChapterIndexer` drops its work once its task is cancelled and the update is already stored.
  func indexedRegardless(_ outcome: UpdateOutcome) async {
    await Task { await indexed(outcome) }.value
  }
}

/// Unfollowing also forgets the update ledger's rows and staged files for the novel; a failure there is only logged, since the follow flag is the record.
nonisolated enum UpdateUnfollow {
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "updates")

  static func forget(_ novel: NovelID, in service: (any UpdateService)?) async {
    do throws(UpdateError) {
      try await service?.forget(novel: novel)
    } catch {
      log.error("forgetting an unfollowed novel's updates failed: \(error.code, privacy: .public)")
    }
  }
}

nonisolated struct NoUpdateSideEffects: UpdateSideEffects {
  func indexed(_ outcome: UpdateOutcome) async {}
}

/// An index failure is only logged: the update is stored, and Rebuild Index in Search picks the chapters up.
nonisolated struct SearchIndexingUpdateSideEffects: UpdateSideEffects {
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "updates")

  let indexer: ChapterIndexer
  let reads: ContentReads

  func indexed(_ outcome: UpdateOutcome) async {
    guard let imported = outcome.imported else { return }
    do {
      try await indexer.apply(outcome: imported, reads: reads)
    } catch {
      Self.log.error("search indexing after update failed: \(error.code, privacy: .public)")
    }
  }
}

nonisolated enum NotificationPermission: Sendable {
  case notAsked
  case granted
  case denied
}

nonisolated protocol UpdateNotifier: Sendable {
  func permission() async -> NotificationPermission
  func requestPermission() async -> NotificationPermission
  func notify(_ fresh: [AvailableUpdate]) async
}

nonisolated struct NoUpdateNotifier: UpdateNotifier {
  func permission() async -> NotificationPermission { .notAsked }

  func requestPermission() async -> NotificationPermission { .denied }

  func notify(_ fresh: [AvailableUpdate]) async {}
}

nonisolated protocol DeviceConditionsProvider: Sendable {
  func current() async -> DeviceConditions
}

nonisolated struct FixedDeviceConditions: DeviceConditionsProvider {
  let conditions: DeviceConditions

  func current() async -> DeviceConditions { conditions }
}
