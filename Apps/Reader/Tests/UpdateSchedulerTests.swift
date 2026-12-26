import Foundation
import ReaderCore
import Synchronization
import Testing

@testable import Reader

nonisolated final class MemorySettings: ReaderSettingsStore {
  private let record: Mutex<ReaderSettingsRecord?>

  init(_ record: ReaderSettingsRecord? = nil) {
    self.record = Mutex(record)
  }

  func observe() -> AsyncThrowingStream<ReaderSettingsRecord?, any Error> {
    let current = record.withLock { $0 }
    return AsyncThrowingStream { continuation in
      continuation.yield(current)
      continuation.finish()
    }
  }

  func current() async throws -> ReaderSettingsRecord? { record.withLock { $0 } }

  func update(_ change: @escaping @Sendable (inout ReaderSettingsRecord) -> Void) async throws {
    record.withLock { stored in
      var next = stored ?? ReaderSettingsRecord()
      change(&next)
      stored = next
    }
  }
}

nonisolated final class RecordingNotifier: UpdateNotifier {
  private let notified = Mutex<[[NovelID]]>([])
  private let current: Mutex<NotificationPermission>
  private let requests = Mutex(0)
  private let answer: NotificationPermission

  init(_ permission: NotificationPermission = .granted, answer: NotificationPermission = .granted) {
    current = Mutex(permission)
    self.answer = answer
  }

  var timesAsked: Int { requests.withLock { $0 } }

  func set(_ permission: NotificationPermission) {
    current.withLock { $0 = permission }
  }

  var batches: [[NovelID]] { notified.withLock { $0 } }

  func permission() async -> NotificationPermission { current.withLock { $0 } }

  func requestPermission() async -> NotificationPermission {
    requests.withLock { $0 += 1 }
    set(answer)
    return answer
  }

  func notify(_ fresh: [AvailableUpdate]) async {
    notified.withLock { $0.append(fresh.map(\.novel)) }
  }
}

@Suite("UpdateScheduler", TestTimeLimit.standard)
@MainActor
struct UpdateSchedulerTests {
  private static let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair")

  private static func settings(daily: Bool = true, wifiOnly: Bool = true, notifies: Bool = true, downloads: Bool = false, limit: Int? = nil) -> ReaderSettingsRecord {
    var record = ReaderSettingsRecord()
    record.apply(
      UpdatePolicy(
        schedule: daily ? .daily : .manual, checksOnWiFiOnly: wifiOnly, notifiesNewChapters: notifies, downloadsAutomatically: downloads,
        automaticDownloadLimitBytes: limit ?? UpdatePolicy.defaultAutomaticDownloadLimitBytes))
    return record
  }

  private struct Run {
    let result: AutomaticCheck
    let notified: [[NovelID]]
    let downloads: [NovelID]
    let indexRequests: Int
  }

  private func run(
    _ record: ReaderSettingsRecord?, conditions: DeviceConditions = DeviceConditions(), reading: Set<String> = [], at instant: Date = CatalogHarness.now
  ) async throws -> Run {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let engine = harness.engine(at: instant)
    try await harness.availableUpdates([Self.stair], source: source, engine: engine)
    let notifier = RecordingNotifier()
    let reading = try Set(reading.map(LibraryHarness.novel))
    let downloads = Mutex<[NovelID]>([])
    let scheduler = UpdateScheduler(
      service: engine, settings: MemorySettings(record), conditions: FixedConditions(conditions: conditions), notifier: notifier, readingNovels: { reading },
      download: { plans in downloads.withLock { $0 += plans.map(\.novel) } }, clock: { instant })
    let result = await scheduler.runIfDue()
    #expect(scheduler.last == result)
    return Run(result: result, notified: notifier.batches, downloads: downloads.withLock { $0 }, indexRequests: harness.site.requests(to: "updates.json"))
  }

  @Test("should not check on the manual schedule")
  func shouldStayManual() async throws {
    let run = try await run(Self.settings(daily: false))
    #expect(run.result == .manualSchedule)
    #expect(run.indexRequests == 0)
  }

  @Test(
    "should not check when the device refuses automatic work",
    arguments: [
      DeviceConditions(isOnline: false), DeviceConditions(isMetered: true), DeviceConditions(isLowPower: true),
    ])
  func shouldRespectConditions(conditions: DeviceConditions) async throws {
    let run = try await run(Self.settings(), conditions: conditions)
    #expect(run.result == .conditionsRefused)
    #expect(run.indexRequests == 0)
    #expect(run.notified.isEmpty)
  }

  @Test("should check on a metered connection when Wi-Fi only is off")
  func shouldCheckOnMeteredWhenAllowed() async throws {
    let run = try await run(Self.settings(wifiOnly: false), conditions: DeviceConditions(isMetered: true))
    guard case .checked(_, let fresh, let downloads) = run.result else {
      Issue.record("expected a check, found \(run.result)")
      return
    }
    #expect(fresh == 1)
    #expect(downloads == 0)
  }

  @Test("should check due catalogs with the default settings and announce new chapters")
  func shouldCheckAndNotify() async throws {
    let run = try await run(nil)
    guard case .checked(let sources, let fresh, let downloads) = run.result else {
      Issue.record("expected a check, found \(run.result)")
      return
    }
    #expect(sources.count == 1)
    #expect(fresh == 1)
    #expect(downloads == 0)
    #expect(run.notified == [[try LibraryHarness.novel(Self.stair.id)]])
    #expect(run.downloads.isEmpty)
  }

  @Test("should stay quiet when the owner turned notifications off")
  func shouldNotNotifyWhenOff() async throws {
    let run = try await run(Self.settings(notifies: false))
    #expect(run.notified.isEmpty)
  }

  @Test("should download automatically only a novel being read, within the size limit")
  func shouldDownloadWithinLimits() async throws {
    let stair = try LibraryHarness.novel(Self.stair.id)
    #expect(try await run(Self.settings(downloads: true), reading: [Self.stair.id]).downloads == [stair])
    #expect(try await run(Self.settings(downloads: true), reading: []).downloads.isEmpty)
    #expect(try await run(Self.settings(downloads: true, limit: 1), reading: [Self.stair.id]).downloads.isEmpty)
    #expect(try await run(Self.settings(downloads: false), reading: [Self.stair.id]).downloads.isEmpty)
  }

  @Test("should not check a catalog again within a day")
  func shouldWaitForTheNextDay() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let engine = harness.engine()
    try await harness.availableUpdates([Self.stair], source: source, engine: engine)
    let scheduler = UpdateScheduler(service: engine, settings: MemorySettings(), conditions: FixedConditions(), clock: { CatalogHarness.now })
    guard case .checked = await scheduler.runIfDue() else {
      Issue.record("expected the first run to check")
      return
    }
    #expect(await scheduler.runIfDue() == .nothingDue)
  }
}

@Suite("SettingsModel", TestTimeLimit.standard)
@MainActor
struct SettingsModelTests {
  @Test("should forget a novel's update rows when it is unfollowed in Settings, and keep them when it is followed")
  func shouldForgetOnUnfollow() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair")
    try harness.site.publish([stair])
    let source = try await harness.addSource()
    let updates = ScriptedUpdates(engine: harness.engine())
    try await updates.follow(try harness.site.entry(stair), from: source)
    let model = SettingsModel(
      context: SettingsContext(
        settings: MemorySettings(), catalog: harness.service(updates: updates), library: harness.library, notifier: NoUpdateNotifier(), storage: nil))
    let novel = try LibraryHarness.novel(stair.id)

    await model.setFollowed(novel, true)
    #expect(updates.forgotten.isEmpty)
    await model.setFollowed(novel, false)
    #expect(updates.forgotten == [novel])
    #expect(try await harness.library.reads.detail(of: novel)?.followed == false)
    #expect(model.failure == nil)
  }

  private func model(_ harness: CatalogHarness, notifier: RecordingNotifier) -> SettingsModel {
    SettingsModel(
      context: SettingsContext(settings: MemorySettings(), catalog: harness.service(), library: harness.library, notifier: notifier, storage: nil))
  }

  @Test("should read notifications as off until they are allowed, and ask only when they are turned on")
  func shouldAskOnlyWhenTurnedOn() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let notifier = RecordingNotifier(.notAsked)
    let model = model(harness, notifier: notifier)

    await model.readNotificationPermission()
    #expect(model.policy.notifiesNewChapters)
    #expect(!model.notifies)
    #expect(!model.notificationsDenied)
    #expect(notifier.timesAsked == 0)

    await model.setNotifies(true)
    #expect(notifier.timesAsked == 1)
    #expect(model.notifies)
  }

  @Test("should say that notifications are blocked for as long as the system blocks them")
  func shouldKeepSayingDenied() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let notifier = RecordingNotifier(.denied, answer: .denied)
    let model = model(harness, notifier: notifier)

    await model.readNotificationPermission()
    #expect(model.notificationsDenied)
    #expect(!model.notifies)

    notifier.set(.granted)
    await model.readNotificationPermission()
    #expect(!model.notificationsDenied)
    #expect(model.notifies)
  }
}
