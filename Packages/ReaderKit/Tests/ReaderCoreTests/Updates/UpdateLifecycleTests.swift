import Foundation
import Testing

@testable import ReaderCore

@Suite("UpdateEngine lifecycle", TestTimeLimit.standard)
struct UpdateLifecycleTests {
  private typealias Fixture = ReaderStoreFixture

  private static let first = SiteNovel()
  private static let other = SiteNovel(id: "lantern-keeper-77aa", title: "Lantern Keeper")
  private static let third = FixtureChapter.numbered(3, "# Low Water\n\nThe harbour emptied overnight.")

  private static func next(_ novel: SiteNovel) -> SiteNovel {
    novel.with {
      $0.revision = "rev-2"
      $0.chapters.append(third)
    }
  }

  private static func idle(_ engine: UpdateEngine) async {
    let changes = await engine.activityChanges()
    if await engine.activity.isEmpty { return }
    for await _ in changes where await engine.activity.isEmpty { return }
  }

  @Test func shouldStopApplyingWhenTheConsumerStopsListening() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.first)
      try await harness.followAndDownload(Self.other)
      try harness.site.publish([Self.next(Self.first), Self.next(Self.other)])
      let gate = StageGate()
      let engine = harness.engine { stage async throws(UpdateError) in
        if stage == .downloaded { await gate.wait() }
      }
      let updates = try await engine.check().available

      for await event in engine.applying(updates) {
        if case .started = event { break }
      }
      await gate.open()
      await Self.idle(engine)
      #expect(try await harness.book(Self.first)?.revision == "rev-1")
      #expect(try await harness.book(Self.other)?.revision == "rev-1")
      #expect(try await engine.workStatuses().allSatisfy { $0.failureCode == nil })
    }
  }

  @Test func shouldClearTheLedgerAndDownloadsOfAForgottenNovelOrSource() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.first)
      try await harness.followAndDownload(Self.other)
      try harness.site.publish([Self.next(Self.first), Self.next(Self.other)])
      let engine = harness.engine { stage async throws(UpdateError) in
        if stage == .downloaded { throw .cancelled }
      }
      for update in try await engine.check().available { _ = try? await engine.apply(update) }
      #expect(harness.folders(of: harness.source).count == 2)
      #expect(try await engine.workStatuses().count == 2)

      try await engine.forget(novel: try Fixture.novel(Self.first.id))
      #expect(harness.folders(of: harness.source).count == 1)
      #expect(try await engine.workStatuses().map(\.novel.text) == [Self.other.id])

      try await engine.forget(source: harness.source)
      #expect(harness.folders(of: harness.source).isEmpty)
      #expect(try await engine.workStatuses().isEmpty)
      #expect(try await engine.sourceStatuses().isEmpty)
    }
  }

  @Test func shouldDropDownloadsOfSourcesNoLongerKeptAndRowsOfUnfollowedNovels() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.first)
      try await harness.followAndDownload(Self.other)
      try harness.site.publish([Self.next(Self.first), Self.next(Self.other)])
      let stopping = harness.engine { stage async throws(UpdateError) in
        if stage == .downloaded { throw .cancelled }
      }
      for update in try await stopping.check().available { _ = try? await stopping.apply(update) }

      try await LibraryWrites(stores: harness.stores, clock: { UpdateHarness.now }).follow(try Fixture.novel(Self.other.id), false)
      _ = try await stopping.check()
      #expect(harness.folders(of: harness.source).count == 1)
      #expect(try await stopping.workStatuses().map(\.novel.text) == [Self.first.id])

      try await stopping.forgetSources(keeping: [])
      #expect(harness.folders(of: harness.source).isEmpty)
      #expect(try await stopping.sourceStatuses().isEmpty)
    }
  }

  @Test func shouldBackOffFromASourceThatCannotBeReached() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      try await harness.followAndDownload(Self.first)
      let policy = UpdatePolicy()
      let conditions = DeviceConditions()
      let engine = harness.engine()
      _ = try await engine.check()
      let checked = try #require(try await engine.sourceStatuses().first?.checkedThrough)
      #expect(try await engine.dueSources(policy: policy, now: UpdateHarness.now.addingTimeInterval(60), conditions: conditions).isEmpty)
      #expect(try await engine.dueSources(policy: policy, now: UpdateHarness.now.addingTimeInterval(UpdatePolicy.checkInterval), conditions: conditions) == [harness.source])
      #expect(try await engine.dueSources(policy: policy, now: UpdateHarness.now, conditions: DeviceConditions(isMetered: true)).isEmpty)

      harness.site.fail("index.json")
      for failures in 1...3 {
        let failedAt = UpdateHarness.now.addingTimeInterval(Double(failures) * 1_000)
        let failing = harness.engine(at: failedAt)
        let report = try await failing.check()
        #expect(report.checkedSources.isEmpty)
        #expect(report.failures.map(\.error.code) == ["catalog.unavailable"])
        let status = try #require(try await failing.sourceStatuses().first)
        #expect(status.consecutiveFailures == failures)
        #expect(status.checkedThrough == checked)
        let wait = UpdatePolicy.firstRetry * Double(1 << (failures - 1))
        #expect(status.retryAfter == failedAt.addingTimeInterval(wait))
        #expect(try await failing.dueSources(policy: policy, now: failedAt.addingTimeInterval(wait - 1), conditions: conditions).isEmpty)
        #expect(try await failing.dueSources(policy: policy, now: failedAt.addingTimeInterval(wait), conditions: conditions) == [harness.source])
      }
    }
  }

  @Test func shouldCapTheBackOffAtTheCheckInterval() {
    let failedAt = UpdateHarness.now
    #expect(UpdatePolicy.retryAfter(failedAt: failedAt, consecutiveFailures: 1) == failedAt.addingTimeInterval(UpdatePolicy.firstRetry))
    #expect(UpdatePolicy.retryAfter(failedAt: failedAt, consecutiveFailures: 40) == failedAt.addingTimeInterval(UpdatePolicy.checkInterval))
  }
}
