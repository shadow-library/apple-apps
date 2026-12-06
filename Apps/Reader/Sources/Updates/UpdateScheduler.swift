import Foundation
import OSLog
import ReaderCore

nonisolated enum AutomaticCheck: Equatable, Sendable {
  case manualSchedule
  case conditionsRefused
  case nothingDue
  case busy
  case checked(sources: Set<UUID>, fresh: Int, downloads: Int)
  case failed(code: String)
}

@Observable
final class UpdateScheduler {
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "updates")

  private(set) var last: AutomaticCheck?
  @ObservationIgnored private let service: any UpdateService
  @ObservationIgnored private let settings: any ReaderSettingsStore
  @ObservationIgnored private let conditions: any DeviceConditionsProvider
  @ObservationIgnored private let notifier: any UpdateNotifier
  @ObservationIgnored private let readingNovels: @Sendable () async -> Set<NovelID>
  @ObservationIgnored private let download: ([AvailableUpdate]) -> Void
  @ObservationIgnored private let clock: @Sendable () -> Date
  @ObservationIgnored private var isRunning = false

  init(
    service: any UpdateService, settings: any ReaderSettingsStore, conditions: any DeviceConditionsProvider, notifier: any UpdateNotifier = NoUpdateNotifier(),
    readingNovels: @escaping @Sendable () async -> Set<NovelID> = { [] }, download: @escaping ([AvailableUpdate]) -> Void = { _ in },
    clock: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.service = service
    self.settings = settings
    self.conditions = conditions
    self.notifier = notifier
    self.readingNovels = readingNovels
    self.download = download
    self.clock = clock
  }

  convenience init(
    updates: UpdatesModel, settings: any ReaderSettingsStore, conditions: any DeviceConditionsProvider, notifier: any UpdateNotifier, library: LibraryReads,
    clock: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.init(
      service: updates.service, settings: settings, conditions: conditions, notifier: notifier,
      readingNovels: {
        let list = try? await library.list(LibraryQuery(status: .reading))
        return Set(list?.items.map(\.work.novel) ?? [])
      },
      download: { [weak updates] plans in updates?.enqueue(plans.map { UpdateJob(novel: $0.novel, source: $0.source, plan: $0) }) }, clock: clock)
  }

  @discardableResult
  func runIfDue() async -> AutomaticCheck {
    guard !isRunning else { return .busy }
    isRunning = true
    defer { isRunning = false }
    let result = await evaluate()
    last = result
    return result
  }

  private func evaluate() async -> AutomaticCheck {
    let policy: UpdatePolicy
    do {
      policy = UpdatePolicy(settings: try await settings.current())
    } catch {
      Self.log.error("automatic check could not read the update settings")
      return .failed(code: "reader_update.settings_unreadable")
    }
    guard policy.schedule == .daily else { return .manualSchedule }
    let conditions = await conditions.current()
    guard policy.permitsAutomaticWork(conditions) else { return .conditionsRefused }
    do throws(UpdateError) {
      let due = try await service.dueSources(policy: policy, now: clock(), conditions: conditions)
      guard !due.isEmpty else { return .nothingDue }
      let report = try await service.check(sources: due)
      if policy.notifiesNewChapters, !report.fresh.isEmpty { await notifier.notify(report.fresh) }
      let reading = policy.downloadsAutomatically ? await readingNovels() : []
      let downloads = report.available.filter { policy.shouldDownloadAutomatically($0, isReading: reading.contains($0.novel), conditions: conditions) }
      if !downloads.isEmpty { download(downloads) }
      return .checked(sources: due, fresh: report.fresh.count, downloads: downloads.count)
    } catch {
      if error.isCancellation { return .busy }
      Self.log.error("automatic check failed: \(error.code, privacy: .public)")
      return .failed(code: error.code)
    }
  }
}
