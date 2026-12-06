import Foundation
import ReaderCore
import ShadowStore

/// Update preferences live in the synced settings record, since `UpdatePolicy(settings:)` reads them there.
nonisolated protocol ReaderSettingsStore: Sendable {
  func observe() -> AsyncThrowingStream<ReaderSettingsRecord?, any Error>
  func current() async throws -> ReaderSettingsRecord?
  func update(_ change: @escaping @Sendable (inout ReaderSettingsRecord) -> Void) async throws
}

nonisolated struct LibrarySettingsStore: ReaderSettingsStore {
  let stores: ReaderStores
  let writes: LibraryWrites

  func observe() -> AsyncThrowingStream<ReaderSettingsRecord?, any Error> {
    stores.main.observeReads { transaction in try ReaderSettingsRecord.read(in: transaction).entry?.record }
  }

  func current() async throws -> ReaderSettingsRecord? {
    try await stores.main.read { transaction in try ReaderSettingsRecord.read(in: transaction).entry?.record }
  }

  func update(_ change: @escaping @Sendable (inout ReaderSettingsRecord) -> Void) async throws {
    try await writes.updateSettings(change)
  }
}

extension ReaderSettingsRecord {
  nonisolated mutating func apply(_ policy: UpdatePolicy) {
    checksInBackground = policy.schedule == .daily
    checksOnWiFiOnly = policy.checksOnWiFiOnly
    notifiesNewChapters = policy.notifiesNewChapters
    downloadsAutomatically = policy.downloadsAutomatically
    automaticDownloadLimitBytes = policy.automaticDownloadLimitBytes
  }
}
